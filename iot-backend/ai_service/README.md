# DALI IA Inference Service

Service Python FastAPI qui expose le modele de maintenance predictive.

## 1) Installer les dependances

```bash
python -m pip install -r "iot-backend/ai_service/requirements.txt"
```

## 2) Variables optionnelles

- `MODEL_ARTIFACTS_DIR`: dossier contenant:
  - `best_model_v2.keras`
  - `scaler.pkl`
  - `le_type.pkl`
  - `le_scenario.pkl`
  - `metadata.json`
- `ML_SERVER`: deja lu cote Node (`http://localhost:5000` par defaut)

Exemple PowerShell:

```powershell
$env:MODEL_ARTIFACTS_DIR="C:\Users\ASUS\Desktop\dali_pfe\modele_moteur_ia_inspect\models_v2_step4"
```

## 3) Demarrer le service IA

```bash
cd "iot-backend/ai_service"
uvicorn inference_api:app --host 0.0.0.0 --port 5000
```

## 4) Demarrer le backend Node

```bash
npm start
```

## 5) Tester prediction

POST `http://localhost:3001/api/predict`

```json
{
  "machineId": "MAC_A01",
  "type_moteur": "EL_M",
  "temperature": 58.2,
  "pressure": 120,
  "power": 4200,
  "vibration": 2.1,
  "presence": 1,
  "magnetic": 0.7,
  "infrared": 62.5,
  "rpm": 1750,
  "torque": 45,
  "tool_wear": 95
}
```

La reponse inclut `prediction`, `prob_panne`, `niveau`, `panne_type`, `rul_estime`.
