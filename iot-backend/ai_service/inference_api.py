"""
DALI IA Inference Service  v2.0

Serves two models behind a single /api/predict endpoint:
  1. LSTM multi-output model  (panne, rul, anomalie, scenario)
  2. GRU autoencoder          (unsupervised anomaly score)

The caller may send a *single* reading (backward-compatible) or a
*window* of recent readings.  When a single reading arrives the service
maintains a per-machine ring-buffer so the LSTM still receives a full
temporal window.
"""

import json
import os
from collections import deque
from pathlib import Path
from typing import Dict, List, Optional

import joblib
import numpy as np
import tensorflow as tf
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field


# ---------------------------------------------------------------------------
# Artifact loading
# ---------------------------------------------------------------------------

def _first_existing(paths: List[Path]) -> Path:
    for p in paths:
        if p.exists():
            return p
    raise FileNotFoundError(f"No artifacts directory found among: {paths}")


def _first_file(paths: List[Path]) -> Path:
    for p in paths:
        if p.exists():
            return p
    raise FileNotFoundError(f"Required artifact not found among: {paths}")


def _load_json(path: Path) -> Dict:
    return json.loads(path.read_text(encoding="utf-8"))


BASE_DIR = Path(__file__).resolve().parent
PROJECT_ROOT = BASE_DIR.parent.parent

DEFAULT_ARTIFACTS = _first_existing([
    PROJECT_ROOT / "modele_moteur_ia_inspect" / "models_v3_lstm",
    PROJECT_ROOT / "modele_moteur_ia_inspect" / "models_v2_step4",
    PROJECT_ROOT / "modele_moteur_ia_inspect" / "models_v2_over",
    PROJECT_ROOT / "modele_moteur_ia_inspect" / "models_v2",
    PROJECT_ROOT / "modele_moteur_ia_inspect" / "models",
])
ARTIFACTS_DIR = Path(os.getenv("MODEL_ARTIFACTS_DIR", str(DEFAULT_ARTIFACTS)))

metadata   = _load_json(ARTIFACTS_DIR / "metadata.json")
scaler     = joblib.load(ARTIFACTS_DIR / "scaler.pkl")
le_type    = joblib.load(_first_file([ARTIFACTS_DIR / "le_type.pkl", ARTIFACTS_DIR / "le_type_moteur.pkl"]))
le_scenario = joblib.load(ARTIFACTS_DIR / "le_scenario.pkl")

model_path = _first_file([
    ARTIFACTS_DIR / "best_model_v3.keras",
    ARTIFACTS_DIR / "best_model_v2.keras",
    ARTIFACTS_DIR / "best_model.keras",
    ARTIFACTS_DIR / "model_universel.keras",
])
model = tf.keras.models.load_model(model_path, compile=False)

MODEL_VERSION = metadata.get("version", "legacy")
IS_LSTM       = metadata.get("model_type") == "lstm"
WINDOW_SIZE   = int(metadata.get("window_size", 1))

CAPTEURS_BASE = [
    "temperature", "pression", "puissance", "vibration",
    "presence", "magnetique", "infrarouge",
]
CAPTEURS = metadata.get("capteurs", CAPTEURS_BASE)
RUL_MAX  = float(metadata.get("rul_max", 1.0))

# Autoencoder (optional)
ae_model     = None
ae_threshold = 0.0
ae_path = ARTIFACTS_DIR / "autoencoder.keras"
ae_metrics_path = ARTIFACTS_DIR / "autoencoder_metrics.json"
if ae_path.exists():
    ae_model = tf.keras.models.load_model(ae_path, compile=False)
    if ae_metrics_path.exists():
        ae_meta = _load_json(ae_metrics_path)
        ae_threshold = float(ae_meta.get("threshold", 0.01))

# Per-machine ring-buffers (for LSTM windowing at inference)
_buffers: Dict[str, deque] = {}

print(f"[inference_api] model={MODEL_VERSION}, lstm={IS_LSTM}, window={WINDOW_SIZE}, "
      f"autoencoder={'loaded' if ae_model else 'none'}, artifacts={ARTIFACTS_DIR}")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _map_machine_type(raw: str) -> str:
    t = (raw or "EL_M").upper()
    if t in le_type.classes_:
        return t
    compact = {"L": "EL_S", "M": "EL_M", "H": "EL_L"}
    return compact.get(t, "EL_M")


def _feature_dict(inp: "PredictInput") -> Dict[str, float]:
    rpm_safe  = max(inp.rpm, 1.0)
    max_wear  = max(inp.max_wear_reference, 1.0)
    base = {
        "temperature": inp.temperature,
        "pression":    inp.pression if inp.pression is not None else (inp.torque / rpm_safe),
        "puissance":   inp.puissance if inp.puissance is not None else (inp.torque * inp.rpm),
        "vibration":   inp.vibration if inp.vibration is not None else (inp.rpm / 1000.0),
        "presence":    inp.presence,
        "magnetique":  inp.magnetique,
        "infrarouge":  inp.infrarouge if inp.infrarouge is not None else inp.process_temperature,
    }
    if len(CAPTEURS) > 7:
        base["delta_temp"]    = inp.process_temperature - inp.air_temperature
        base["power_norm"]    = (inp.torque * inp.rpm) / rpm_safe
        base["wear_ratio"]    = min(max(inp.tool_wear / max_wear, 0.0), 1.0)
        base["torque_per_rpm"] = inp.torque / rpm_safe
    return base


def _get_buffer(machine_id: str) -> deque:
    if machine_id not in _buffers:
        _buffers[machine_id] = deque(maxlen=WINDOW_SIZE)
    return _buffers[machine_id]


def _build_window(machine_id: str, features_vec: np.ndarray) -> np.ndarray:
    """Append new vector to ring buffer and return a (1, window_size, n_features) array."""
    buf = _get_buffer(machine_id)
    buf.append(features_vec.copy())
    arr = list(buf)
    while len(arr) < WINDOW_SIZE:
        arr.insert(0, arr[0].copy())
    window = np.array(arr[-WINDOW_SIZE:], dtype=np.float32)
    return window.reshape(1, WINDOW_SIZE, -1)


# ---------------------------------------------------------------------------
# Pydantic input
# ---------------------------------------------------------------------------

class SensorReading(BaseModel):
    temperature: float = 25.0
    pression: float | None = None
    puissance: float | None = None
    vibration: float | None = None
    presence: float = 1.0
    magnetique: float = 0.6
    infrarouge: float | None = None


class PredictInput(BaseModel):
    machineId: str = "MAC_A01"
    type_moteur: str = "EL_M"

    temperature: float = 25.0
    pression: float | None = None
    puissance: float | None = None
    vibration: float | None = None
    presence: float = 1.0
    magnetique: float = 0.6
    infrarouge: float | None = None

    air_temperature: float = 298.0
    process_temperature: float = 303.0
    torque: float = 40.0
    rpm: float = 1500.0
    tool_wear: float = 50.0
    max_wear_reference: float = Field(default=250.0, ge=1.0)

    window: Optional[List[SensorReading]] = None


# ---------------------------------------------------------------------------
# FastAPI
# ---------------------------------------------------------------------------

app = FastAPI(title="DALI IA Inference Service", version="2.0.0")


@app.get("/api/health")
def health():
    return {
        "status": "ok",
        "model_version": MODEL_VERSION,
        "is_lstm": IS_LSTM,
        "window_size": WINDOW_SIZE,
        "autoencoder": ae_model is not None,
        "artifacts_dir": str(ARTIFACTS_DIR),
        "capteurs": CAPTEURS,
    }


@app.post("/api/predict")
def predict(payload: PredictInput):
    try:
        fdict = _feature_dict(payload)
        mapped_type = _map_machine_type(payload.type_moteur)
        x_type = le_type.transform([mapped_type]).astype(np.int32)

        # Build feature vector(s) and scale
        if IS_LSTM:
            base_vec = np.array([float(fdict.get(c, 0.0)) for c in CAPTEURS_BASE], dtype=np.float32)
            scaled_vec = scaler.transform(base_vec.reshape(1, -1)).reshape(-1).astype(np.float32)
            x_window = _build_window(payload.machineId, scaled_vec)

            pred_panne, pred_rul, pred_anomalie, pred_scenario = model.predict(
                {"capteurs_seq": x_window, "type_moteur": x_type}, verbose=0,
            )
        else:
            x = np.array([[float(fdict.get(c, 0.0)) for c in CAPTEURS]], dtype=np.float32)
            x_scaled = scaler.transform(x).astype(np.float32)
            pred_panne, pred_rul, pred_anomalie, pred_scenario = model.predict(
                {"capteurs": x_scaled, "type_moteur": x_type}, verbose=0,
            )

        panne_probability   = float(pred_panne.reshape(-1)[0])
        anomalie_probability = float(pred_anomalie.reshape(-1)[0])
        rul_estime          = float(pred_rul.reshape(-1)[0] * RUL_MAX)
        scen_idx            = int(np.argmax(pred_scenario, axis=1)[0])
        scen_label          = str(le_scenario.inverse_transform([scen_idx])[0])
        scen_conf           = float(np.max(pred_scenario, axis=1)[0])

        # --- Autoencoder anomaly score ---
        ae_anomaly_score = 0.0
        ae_is_anomaly = False
        if ae_model is not None and IS_LSTM:
            base_only = np.array([float(fdict.get(c, 0.0)) for c in CAPTEURS_BASE], dtype=np.float32)
            base_scaled = scaler.transform(base_only.reshape(1, -1)).reshape(-1).astype(np.float32)
            buf = _get_buffer(payload.machineId)
            ae_buf = list(buf)
            while len(ae_buf) < WINDOW_SIZE:
                ae_buf.insert(0, ae_buf[0].copy() if ae_buf else base_scaled.copy())
            ae_window = np.array(ae_buf[-WINDOW_SIZE:], dtype=np.float32)
            n_feats_ae = ae_model.input_shape[-1]
            ae_window = ae_window[:, :n_feats_ae]
            ae_input = ae_window.reshape(1, WINDOW_SIZE, n_feats_ae)
            ae_recon = ae_model.predict(ae_input, verbose=0)
            ae_anomaly_score = float(np.mean((ae_input - ae_recon) ** 2))
            ae_is_anomaly = ae_anomaly_score > ae_threshold

        # Boost panne probability if autoencoder flags anomaly
        if ae_is_anomaly:
            boost = min(0.2, ae_anomaly_score / max(ae_threshold, 1e-6) * 0.1)
            panne_probability = min(1.0, panne_probability + boost)
            anomalie_probability = min(1.0, anomalie_probability + boost)

        result = {
            "machineId": payload.machineId,
            "model_version": MODEL_VERSION,
            "panne_probability": panne_probability,
            "anomalie_probability": anomalie_probability,
            "rul_estime": rul_estime,
            "scenario_label": scen_label,
            "scenario_confidence": scen_conf,
            "prediction": 1 if panne_probability >= 0.5 else 0,
            "prob_panne": round(panne_probability * 100.0, 2),
            "niveau": (
                "CRITIQUE" if panne_probability >= 0.8
                else "ELEVE" if panne_probability >= 0.6
                else "SURVEILLANCE" if panne_probability >= 0.4
                else "NORMAL"
            ),
            "panne_type": scen_label,
            "ae_anomaly_score": round(ae_anomaly_score, 6),
            "ae_is_anomaly": ae_is_anomaly,
            "ae_threshold": ae_threshold,
        }
        return result

    except Exception as exc:
        raise HTTPException(status_code=500, detail=f"Inference failed: {exc}") from exc
