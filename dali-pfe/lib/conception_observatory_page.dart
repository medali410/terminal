import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'client_position_page.dart';
import 'machine_detail_ai_page.dart';
import 'services/api_service.dart';

/// Tableau de bord conception « The Observatory » — détail machine + sidebar (PWA / web / mobile).
class ConceptionObservatoryPage extends StatefulWidget {
  const ConceptionObservatoryPage({super.key});

  @override
  State<ConceptionObservatoryPage> createState() => _ConceptionObservatoryPageState();
}

class _ConceptionObservatoryPageState extends State<ConceptionObservatoryPage> with SingleTickerProviderStateMixin {
  static const _bg = Color(0xFF10102B);
  static const _surface = Color(0xFF1D1D38);
  static const _surfaceLow = Color(0xFF191934);
  static const _surfaceHigh = Color(0xFF272743);
  static const _surfaceHighest = Color(0xFF32324E);
  static const _surfaceLowest = Color(0xFF0B0B26);
  static const _onSurface = Color(0xFFE2DFFF);
  static const _onVariant = Color(0xFFE2BFB0);
  static const _primary = Color(0xFFFFB692);
  static const _primaryContainer = Color(0xFFFF6E00);
  static const _secondary = Color(0xFF75D1FF);
  static const _tertiary = Color(0xFFEFB1F9);
  static const _outlineVariant = Color(0xFF594136);
  static const _green = Color(0xFF66BB6A);
  static const _error = Color(0xFFFFB4AB);
  static const _errorContainer = Color(0xFF93000A);

  static const _turbineImg =
      'https://lh3.googleusercontent.com/aida-public/AB6AXuDl1msCjQDtGAZTvSAiL-NUSawW7_HVF6IyjQ9vK4pBQGdvVvKPgpB88Q6EoP_zf0hXs74O6aiao0u5CY1MjOo7QexAwSqR_5FIgfXLH_ztljKqzTmqxAjzz5zydcCOPLuvsktyqeuh5RDMLB6pKm-Fm4VcWRNpHDFi98gN_470tdJn9yixKsekBRiB_m7CuPjAAGiRt16jGIeqVP_4a1Dh7PW0Xp-Q9O9JDCCHk6VCiCVzVe_FaKzwxRhf68qYK0jwe3Q5rpdCoz8';

  Map<String, dynamic>? _args;
  int _navIndex = 4;
  Future<Map<String, dynamic>>? _workspaceFuture;
  List<Map<String, dynamic>> _machines = [];
  Map<String, dynamic>? _clientInfo;
  String _displayName = 'Concepteur';
  String? _selectedMachineId;
  Map<String, dynamic>? _machineRow;
  Map<String, dynamic>? _latest;
  List<Map<String, dynamic>> _history = [];
  int _healthPct = 94;
  int _probPanne = 12;
  String _iaHint =
      'L\'IA analyse les capteurs en temps réel. Connectez des données MQTT pour enrichir les prédictions.';
  bool _pressureAlert = false;
  Timer? _pollTimer;
  bool _loadingTelemetry = false;
  late AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final a = ModalRoute.of(context)?.settings.arguments;
    if (a is Map<String, dynamic>) {
      _args = Map<String, dynamic>.from(a);
      _displayName = (_args!['username'] ?? _args!['name'] ?? _args!['email'] ?? 'Concepteur').toString();
    }
    _workspaceFuture ??= _loadWorkspace();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _pulseCtrl.dispose();
    super.dispose();
  }

  /// Panneau type maquette HTML (blur + calque).
  Widget _glassPanel({required Widget child, EdgeInsetsGeometry padding = const EdgeInsets.all(0)}) {
    return ClipRRect(
      borderRadius: BorderRadius.zero,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF32324E).withValues(alpha: 0.58),
            border: Border.all(color: _outlineVariant.withValues(alpha: 0.12)),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> _loadWorkspace() async {
    final data = await ApiService.getConceptionWorkspace();
    if (!mounted) return data;
    setState(() {
      _machines = (data['machines'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      final c = data['client'];
      _clientInfo = c is Map ? Map<String, dynamic>.from(c) : null;
      if (_selectedMachineId == null && _machines.isNotEmpty) {
        _selectedMachineId = _machineIdOf(_machines.first);
        _machineRow = _machines.first;
      }
    });
    if (_selectedMachineId != null) {
      await _refreshTelemetry(_selectedMachineId!);
      _startPoll();
    }
    return data;
  }

  String _machineIdOf(Map<String, dynamic> m) {
    return (m['id'] ?? m['machineId'] ?? m['_id'] ?? '').toString();
  }

  void _startPoll() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final id = _selectedMachineId;
      if (id != null && mounted) _refreshTelemetry(id);
    });
  }

  Future<void> _refreshTelemetry(String machineId) async {
    setState(() => _loadingTelemetry = true);
    try {
      final latest = await ApiService.getLatestTelemetry(machineId);
      final hist = await ApiService.getTelemetryHistory(machineId, limit: 40);
      Map<String, dynamic>? pred;
      try {
        if (latest != null) {
          final m = latest['metrics'] as Map<String, dynamic>?;
          pred = await ApiService.predictMachine(
            {
              'temperature': latest['temperature'] ?? m?['thermal'] ?? 0,
              'pressure': latest['pressure'] ?? m?['pressure'] ?? 0,
              'vibration': latest['vibration'] ?? m?['vibration'] ?? 0,
              'power': latest['power'] ?? m?['power'] ?? 0,
            },
            machineId: machineId,
          );
        }
      } catch (_) {}
      if (!mounted) return;
      final prob = _toInt(pred?['prob_panne'] ?? pred?['failureProbability'], 12);
      final health = (100 - prob).clamp(60, 100);
      final p = _toDouble(latest?['pressure'] ?? (latest?['metrics'] as Map?)?['pressure'], 4.2);
      setState(() {
        _latest = latest;
        _history = hist;
        _probPanne = prob;
        _healthPct = health;
        _pressureAlert = p > 4.5;
        if (pred != null) {
          final expl = (pred['message'] ?? pred['explanation'] ?? '').toString();
          if (expl.isNotEmpty) _iaHint = expl;
        }
        _loadingTelemetry = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingTelemetry = false);
    }
  }

  double _toDouble(dynamic v, double fb) {
    if (v == null) return fb;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? fb;
  }

  int _toInt(dynamic v, int fb) {
    if (v == null) return fb;
    if (v is num) return v.round().clamp(0, 100);
    return int.tryParse(v.toString()) ?? fb;
  }

  double _metric(String key, double fb) {
    final L = _latest;
    if (L == null) return fb;
    final m = L['metrics'];
    if (m is Map && m[key] != null) return _toDouble(m[key], fb);
    return _toDouble(L[key], fb);
  }

  Future<void> _logout() async {
    await ApiService.clearAuth();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => false);
  }

  void _openFullMachineIa() {
    final id = _selectedMachineId;
    if (id == null || id.isEmpty) return;
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => MachineDetailPage(
          machineId: id,
          machineName: (_machineRow?['name'] ?? '').toString(),
          viewerRole: 'conception',
          viewerName: _displayName,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w > 960;
    final sidebar = _buildSidebar(isWide);

    return Scaffold(
      backgroundColor: _bg,
      drawer: isWide ? null : Drawer(child: sidebar),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _workspaceFuture,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting && _machines.isEmpty) {
            return const Center(child: CircularProgressIndicator(color: _primaryContainer));
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('${snap.error}', style: GoogleFonts.spaceGrotesk(color: _onVariant)),
              ),
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isWide) SizedBox(width: 288, child: sidebar),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTopBar(isWide),
                    Expanded(
                      child: Container(
                        color: _surface,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                          child: _buildMainBody(isWide),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSidebar(bool isWide) {
    Widget nav(int idx, IconData icon, String label) {
      final active = _navIndex == idx;
      return Material(
        color: active ? _primaryContainer.withValues(alpha: 0.1) : Colors.transparent,
        child: InkWell(
          onTap: () {
            setState(() => _navIndex = idx);
            if (!isWide) Navigator.pop(context);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            decoration: BoxDecoration(
              border: Border(right: BorderSide(color: active ? _primaryContainer : Colors.transparent, width: 2)),
            ),
            child: Row(
              children: [
                Icon(icon, size: 22, color: active ? _primaryContainer : _onVariant.withValues(alpha: 0.6)),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label.toUpperCase(),
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                      letterSpacing: 0.6,
                      color: active ? _primaryContainer : _onVariant.withValues(alpha: 0.65),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      color: _surfaceLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isWide)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 48, 16, 8),
              child: IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, color: _onSurface),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(28, isWide ? 32 : 8, 28, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('The Observatory', style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w900, color: _onSurface)),
                const SizedBox(height: 4),
                Text(
                  'INDUSTRIAL INTELLIGENCE',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: _onSurface.withValues(alpha: 0.6),
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          nav(0, Icons.business_outlined, 'Client'),
          nav(1, Icons.precision_manufacturing_outlined, 'Machine'),
          nav(2, Icons.location_on_outlined, 'Localisation'),
          nav(3, Icons.settings_input_component, 'Détail Capteur'),
          nav(4, Icons.analytics_outlined, 'Détailler Machine'),
          const Spacer(),
          const Divider(height: 1, color: Colors.white10),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: _surfaceHighest,
                  child: Text(_displayName.isNotEmpty ? _displayName[0].toUpperCase() : '?', style: GoogleFonts.inter(color: _primary, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_displayName, style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.bold, color: _onSurface)),
                      Text('CONNECTÉ', style: GoogleFonts.spaceGrotesk(fontSize: 9, letterSpacing: 2, color: _onVariant)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: TextButton.icon(
              onPressed: _logout,
              icon: const Icon(Icons.logout, size: 18, color: _onVariant),
              label: Text('Déconnexion', style: GoogleFonts.inter(color: _onVariant, fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(bool isWide) {
    final unit = (_machineRow?['name'] ?? _selectedMachineId ?? '—').toString();
    final initial = _displayName.isNotEmpty ? _displayName[0].toUpperCase() : '?';
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          height: 64,
          alignment: Alignment.center,
          padding: EdgeInsets.fromLTRB(isWide ? 24 : 8, 0, 16, 0),
          decoration: BoxDecoration(
            color: _bg.withValues(alpha: 0.6),
            border: Border(bottom: BorderSide(color: _outlineVariant.withValues(alpha: 0.15))),
          ),
          child: Row(
            children: [
              if (!isWide)
                IconButton(
                  onPressed: () => Scaffold.of(context).openDrawer(),
                  icon: const Icon(Icons.menu, color: _onSurface),
                ),
              Text('Predictive IoT', style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.bold, color: _onSurface)),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                width: 1,
                height: 18,
                color: _outlineVariant.withValues(alpha: 0.3),
              ),
              Expanded(
                child: Text(
                  'UNIT-04 // ${unit.toUpperCase()}',
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.spaceGrotesk(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.4,
                    color: _onSurface,
                  ),
                ),
              ),
              if (isWide)
                SizedBox(
                  width: 256,
                  child: TextField(
                    style: GoogleFonts.spaceGrotesk(fontSize: 10, letterSpacing: 1.8, color: _onSurface),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: _surfaceLowest,
                      hintText: 'RECHERCHE SYSTÈME...',
                      hintStyle: GoogleFonts.spaceGrotesk(fontSize: 9, color: _onVariant.withValues(alpha: 0.35)),
                      prefixIcon: Icon(Icons.search, size: 18, color: _onVariant.withValues(alpha: 0.5)),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                    ),
                  ),
                ),
              IconButton(
                onPressed: () {},
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(Icons.notifications_active_outlined, color: _primaryContainer),
                    Positioned(
                      right: 2,
                      top: 2,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(color: _error, shape: BoxShape.circle),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(onPressed: () {}, icon: Icon(Icons.settings_outlined, color: _onVariant.withValues(alpha: 0.85))),
              IconButton(
                onPressed: () {},
                icon: CircleAvatar(
                  radius: 16,
                  backgroundColor: _surfaceHighest,
                  child: Text(initial, style: GoogleFonts.inter(color: _primary, fontWeight: FontWeight.w800, fontSize: 14)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMainBody(bool isWide) {
    switch (_navIndex) {
      case 0:
        return _panelClient();
      case 1:
        return _panelMachines();
      case 2:
        return _panelLocalisation();
      case 3:
        return _panelCapteurs();
      default:
        return _panelMachineDetail(isWide);
    }
  }

  Widget _panelClient() {
    final name = (_clientInfo?['name'] ?? '—').toString();
    final cid = (_clientInfo?['clientId'] ?? _args?['companyId'] ?? '').toString();
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('CLIENT RATTACHÉ', style: GoogleFonts.spaceGrotesk(fontSize: 10, letterSpacing: 2, color: _onVariant)),
          const SizedBox(height: 16),
          Text(name, style: GoogleFonts.inter(fontSize: 22, fontWeight: FontWeight.w800, color: _onSurface)),
          const SizedBox(height: 8),
          Text('Réf. client : $cid', style: GoogleFonts.spaceGrotesk(color: _secondary)),
        ],
      ),
    );
  }

  Widget _panelMachines() {
    if (_machines.isEmpty) {
      return _card(child: Text('Aucune machine assignée à ce compte.', style: GoogleFonts.inter(color: _onVariant)));
    }
    return Wrap(
      spacing: 16,
      runSpacing: 16,
      children: _machines.map((m) {
        final id = _machineIdOf(m);
        final sel = id == _selectedMachineId;
        return InkWell(
          onTap: () {
            setState(() {
              _selectedMachineId = id;
              _machineRow = m;
              _navIndex = 4;
            });
            _refreshTelemetry(id);
            _startPoll();
          },
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 220,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _surfaceLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: sel ? _primaryContainer : _outlineVariant.withValues(alpha: 0.2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.precision_manufacturing, color: sel ? _primaryContainer : _secondary),
                const SizedBox(height: 12),
                Text((m['name'] ?? id).toString(), style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: _onSurface)),
                Text(id, style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _onVariant)),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _panelLocalisation() {
    final cid = (_clientInfo?['clientId'] ?? _args?['companyId'] ?? '').toString();
    final name = (_clientInfo?['name'] ?? 'Client').toString();
    if (cid.isEmpty) {
      return _card(child: Text('Aucun client associé (companyId).', style: GoogleFonts.inter(color: _onVariant)));
    }
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('LOCALISATION DU PARC', style: GoogleFonts.spaceGrotesk(fontSize: 10, letterSpacing: 2, color: _onVariant)),
          const SizedBox(height: 12),
          Text(name, style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.bold, color: _onSurface)),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () {
              Navigator.push<void>(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ClientPositionPage(clientName: name, clientData: {'clientId': cid}),
                ),
              );
            },
            icon: const Icon(Icons.map_outlined),
            label: const Text('Ouvrir la vue localisation'),
            style: FilledButton.styleFrom(backgroundColor: _primaryContainer, foregroundColor: const Color(0xFF582100)),
          ),
        ],
      ),
    );
  }

  Widget _panelCapteurs() {
    final t = _metric('thermal', 142.8);
    final p = _metric('pressure', 4.12);
    final v = _metric('vibration', 0.02);
    final deb = _metric('ultrasonic', 850);
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('CAPTEURS (DERNIÈRE TÉLÉMÉTRIE)', style: GoogleFonts.spaceGrotesk(fontSize: 10, letterSpacing: 2, color: _onVariant)),
          const SizedBox(height: 20),
          _sensorRow('Thermique', '${t.toStringAsFixed(1)} °C', Icons.thermostat, _primary),
          _sensorRow('Pression', '${p.toStringAsFixed(2)} bar', Icons.compress, _secondary),
          _sensorRow('Vibration', '${v.toStringAsFixed(2)} mm/s', Icons.vibration, _tertiary),
          _sensorRow('Débit / prox.', deb.toStringAsFixed(0), Icons.waves, _onVariant),
        ],
      ),
    );
  }

  Widget _sensorRow(String label, String value, IconData icon, Color c) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Icon(icon, color: c, size: 22),
          const SizedBox(width: 16),
          Expanded(child: Text(label, style: GoogleFonts.inter(color: _onVariant))),
          Text(value, style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: _onSurface)),
        ],
      ),
    );
  }

  Widget _panelMachineDetail(bool isWide) {
    if (_selectedMachineId == null || _selectedMachineId!.isEmpty) {
      return _card(child: Text('Sélectionnez une machine dans l’onglet « Machine ».', style: GoogleFonts.inter(color: _onVariant)));
    }
    final title = (_machineRow?['name'] ?? _selectedMachineId).toString();
    final sub = (_machineRow?['type'] ?? 'Générateur thermique haute pression').toString();
    final t = _metric('thermal', 142.8);
    final p = _metric('pressure', 4.12);
    final v = _metric('vibration', 0.02);
    final deb = _metric('ultrasonic', 850);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (_, __) {
                          final p = Curves.easeOutCubic.transform(_pulseCtrl.value);
                          return Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: _green,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: _green.withValues(alpha: 0.45),
                                  blurRadius: 6 + p * 14,
                                  spreadRadius: p * 3,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          title.toUpperCase(),
                          style: GoogleFonts.inter(fontSize: 26, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic, color: _onSurface),
                        ),
                      ),
                      if (_loadingTelemetry) ...[const SizedBox(width: 12), const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _primaryContainer))],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('$sub // $_selectedMachineId', style: GoogleFonts.spaceGrotesk(fontSize: 12, letterSpacing: 1.2, color: _onVariant)),
                ],
              ),
            ),
            Wrap(
              spacing: 10,
              children: [
                OutlinedButton(
                  onPressed: () {},
                  style: OutlinedButton.styleFrom(foregroundColor: _onSurface, side: BorderSide(color: _outlineVariant.withValues(alpha: 0.35))),
                  child: Text('LOGS SYSTÈME', style: GoogleFonts.spaceGrotesk(fontSize: 10, letterSpacing: 1.5)),
                ),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: _openFullMachineIa,
                    borderRadius: BorderRadius.circular(8),
                    child: Ink(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [_primaryContainer, _primary],
                        ),
                        boxShadow: [
                          BoxShadow(color: _primaryContainer.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 4)),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        child: Text(
                          'INTERVENTION IA',
                          style: GoogleFonts.spaceGrotesk(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.5, color: Color(0xFF582100)),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 24),
        if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 8, child: _hero3d(t, p, isWide: true)),
              const SizedBox(width: 20),
              Expanded(flex: 4, child: Column(children: [_predictiveCard(), const SizedBox(height: 16), _alertCard()])),
            ],
          )
        else ...[
          _hero3d(t, p, isWide: false),
          const SizedBox(height: 16),
          _predictiveCard(),
          const SizedBox(height: 16),
          _alertCard(),
        ],
        const SizedBox(height: 20),
        _telemetryStrip(t, p, v, deb),
        const SizedBox(height: 20),
        _historyChart(),
      ],
    );
  }

  Widget _hero3d(double t, double p, {required bool isWide}) {
    return Container(
      height: isWide ? 500 : 360,
      decoration: BoxDecoration(
        color: _surfaceLow,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: _outlineVariant.withValues(alpha: 0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [_bg, Colors.transparent]))),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Image.network(_turbineImg, fit: BoxFit.contain, opacity: const AlwaysStoppedAnimation(0.85)),
          ),
          Positioned(
            top: 100,
            left: 72,
            child: Row(
              children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: _primary, shape: BoxShape.circle, boxShadow: [BoxShadow(color: _primary.withValues(alpha: 0.4), blurRadius: 8)])),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: _surfaceHighest.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(4)),
                  child: Text('TEMP_CORE: ${t.toStringAsFixed(0)}°C', style: GoogleFonts.spaceGrotesk(fontSize: 9, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          Positioned(
            bottom: 120,
            right: 48,
            child: Row(
              children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: _secondary, shape: BoxShape.circle, boxShadow: [BoxShadow(color: _secondary.withValues(alpha: 0.4), blurRadius: 8)])),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: _surfaceHighest.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(4)),
                  child: Text('PRESS_VALVE: ${p.toStringAsFixed(1)} BAR', style: GoogleFonts.spaceGrotesk(fontSize: 9, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          Positioned(
            left: 16,
            bottom: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _legendLine(_primary, 'ZONE DE CHALEUR CRITIQUE'),
                const SizedBox(height: 6),
                _legendLine(_secondary, 'FLUX DE LIQUIDE'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendLine(Color c, String s) {
    return Row(
      children: [
        Container(width: 36, height: 1, color: c),
        const SizedBox(width: 8),
        Text(s, style: GoogleFonts.spaceGrotesk(fontSize: 9, letterSpacing: 1.2, color: _onVariant)),
      ],
    );
  }

  String _revisionLabel() {
    final raw = _machineRow?['updatedAt'] ?? _machineRow?['installDate'];
    if (raw == null) return '—';
    try {
      final d = DateTime.parse(raw.toString()).toLocal();
      const mois = ['janv', 'févr', 'mars', 'avr', 'mai', 'juin', 'juil', 'août', 'sept', 'oct', 'nov', 'déc'];
      return '${d.day} ${mois[d.month - 1]} ${d.year}';
    } catch (_) {
      return '—';
    }
  }

  Widget _predictiveCard() {
    return _glassPanel(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('SANTÉ PRÉDICTIVE', style: GoogleFonts.spaceGrotesk(fontSize: 10, letterSpacing: 2.2, color: _onVariant)),
              Icon(Icons.psychology_rounded, color: _secondary, size: 22),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$_healthPct', style: GoogleFonts.inter(fontSize: 56, fontWeight: FontWeight.w900, color: _onSurface, height: 1)),
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text('%', style: GoogleFonts.inter(fontSize: 20, color: _onVariant)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: _healthPct / 100,
              minHeight: 4,
              backgroundColor: _surfaceHighest,
              color: _secondary,
            ),
          ),
          const SizedBox(height: 16),
          Text.rich(
            TextSpan(
              style: GoogleFonts.inter(fontSize: 13, height: 1.45, color: _onVariant),
              children: [
                const TextSpan(
                  text:
                      "L'IA détecte une anomalie mineure de vibration dans le palier B. Probabilité de maintenance requise sous 14 jours : ",
                ),
                TextSpan(
                  text: '$_probPanne%',
                  style: GoogleFonts.inter(color: _primary, fontWeight: FontWeight.w800),
                ),
                const TextSpan(text: '.\n'),
                TextSpan(text: _iaHint),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Divider(color: Colors.white10, height: 1),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('PROCHAINE RÉVISION', style: GoogleFonts.spaceGrotesk(fontSize: 9, letterSpacing: 1.6, color: _onVariant)),
              Text(_revisionLabel(), style: GoogleFonts.spaceGrotesk(fontSize: 10, fontWeight: FontWeight.w600, color: _onSurface)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _alertCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _errorContainer.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: _error),
              const SizedBox(width: 8),
              Text('ALERTE SYSTÈME', style: GoogleFonts.spaceGrotesk(fontSize: 10, letterSpacing: 2, color: _error, fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _pressureAlert ? 'Pic de pression détecté sur la vanne de décharge V-12.' : 'Aucune alerte critique sur les seuils courants.',
            style: GoogleFonts.inter(fontSize: 12, color: _error.withValues(alpha: 0.85)),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {},
              style: FilledButton.styleFrom(backgroundColor: _error, foregroundColor: const Color(0xFF690005)),
              child: Text('RÉSOUDRE L\'INCIDENT', style: GoogleFonts.spaceGrotesk(fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _telemetryStrip(double t, double p, double v, double deb) {
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth > 900 ? 4 : 2;
        final w = (c.maxWidth - (cols - 1) * 16) / cols;
        return Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            _telTile('Thermique', t, '°C', Icons.thermostat, _primary, w, const [0.4, 0.6, 0.55, 0.7, 0.85]),
            _telTile('Pression', p, 'BAR', Icons.compress, _secondary, w, const [0.8, 0.75, 0.82, 0.78, 0.8]),
            _telTile('Vibration', v, 'MM/S', Icons.vibration, _tertiary, w, const [0.2, 0.15, 0.25, 0.3, 0.15]),
            _telTile('Débit', deb, 'L/MIN', Icons.waves, _onVariant, w, const [0.6, 0.62, 0.58, 0.6, 0.61]),
          ],
        );
      },
    );
  }

  Widget _telTile(String label, double val, String unit, IconData icon, Color accent, double width, List<double> bars) {
    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: _surfaceLow, borderRadius: BorderRadius.circular(4)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(label.toUpperCase(), style: GoogleFonts.spaceGrotesk(fontSize: 9, letterSpacing: 1.5, color: _onVariant)),
                Icon(icon, size: 18, color: accent),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  val >= 100 ? val.toStringAsFixed(0) : val.toStringAsFixed(val < 1 ? 2 : 1),
                  style: GoogleFonts.spaceGrotesk(fontSize: 28, fontWeight: FontWeight.bold, color: _onSurface),
                ),
                const SizedBox(width: 6),
                Text(unit, style: GoogleFonts.spaceGrotesk(fontSize: 11, color: _onVariant)),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 32,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: List.generate(5, (i) {
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: Container(
                        height: 32 * bars[i].clamp(0.05, 1.0),
                        decoration: BoxDecoration(
                          color: i == 4 ? accent : accent.withValues(alpha: 0.22),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _historyChart() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(color: _surfaceLow, borderRadius: BorderRadius.circular(4)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('ANALYSE DE PERFORMANCE HISTORIQUE', style: GoogleFonts.spaceGrotesk(fontSize: 10, letterSpacing: 2, color: _onSurface)),
              Row(
                children: [
                  _dotLegend('Température', _primary),
                  const SizedBox(width: 16),
                  _dotLegend('Pression', _secondary),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 200,
            child: CustomPaint(
              painter: _HistoryPainter(_history),
              size: const Size(double.infinity, 200),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: ['08:00', '10:00', '12:00', '14:00', '16:00', '18:00', '20:00']
                .map((e) => Text(e, style: GoogleFonts.spaceGrotesk(fontSize: 9, color: _onVariant.withValues(alpha: 0.5))))
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _dotLegend(String s, Color c) {
    return Row(
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(s.toUpperCase(), style: GoogleFonts.spaceGrotesk(fontSize: 9, color: _onVariant)),
      ],
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(color: _surfaceLow, borderRadius: BorderRadius.circular(12), border: Border.all(color: _outlineVariant.withValues(alpha: 0.1))),
      child: child,
    );
  }
}

class _HistoryPainter extends CustomPainter {
  final List<Map<String, dynamic>> history;
  _HistoryPainter(this.history);

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = const Color(0xFF594136).withValues(alpha: 0.12)..strokeWidth = 1;
    for (var y = 0.0; y <= size.height; y += 50) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (history.length < 2) {
      final p1 = Paint()..color = const Color(0xFFFFB692).withValues(alpha: 0.85)..strokeWidth = 2..style = PaintingStyle.stroke;
      final p2 = Paint()..color = const Color(0xFF75D1FF).withValues(alpha: 0.85)..strokeWidth = 2..style = PaintingStyle.stroke;
      canvas.drawPath(_demoPath(size, 0.55, 0.35), p1);
      canvas.drawPath(_demoPath(size, 0.4, 0.5), p2);
      return;
    }
    final n = history.length;
    final temps = <double>[];
    final press = <double>[];
    for (final h in history) {
      final m = h['metrics'];
      double t = 0, p = 0;
      if (m is Map) {
        t = (m['thermal'] as num?)?.toDouble() ?? 0;
        p = (m['pressure'] as num?)?.toDouble() ?? 0;
      }
      t = t > 0 ? t : (h['temperature'] as num?)?.toDouble() ?? 0;
      p = p > 0 ? p : (h['pressure'] as num?)?.toDouble() ?? 0;
      temps.add(t);
      press.add(p);
    }
    void drawSeries(List<double> vals, Color color) {
      if (vals.isEmpty) return;
      final minV = vals.reduce(math.min);
      final maxV = vals.reduce(math.max);
      final span = (maxV - minV).abs() < 1e-6 ? 1.0 : (maxV - minV);
      final path = Path();
      for (var i = 0; i < vals.length; i++) {
        final x = size.width * (i / (n - 1));
        final ny = (vals[i] - minV) / span;
        final y = size.height * (0.85 - ny * 0.7);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.9)..strokeWidth = 2..style = PaintingStyle.stroke);
    }

    drawSeries(temps, const Color(0xFFFFB692));
    drawSeries(press, const Color(0xFF75D1FF));
  }

  Path _demoPath(Size size, double phase, double amp) {
    final path = Path();
    for (var i = 0; i <= 40; i++) {
      final x = size.width * (i / 40);
      final y = size.height * (0.5 + amp * math.sin(i / 5 + phase * 10));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path;
  }

  @override
  bool shouldRepaint(covariant _HistoryPainter oldDelegate) => oldDelegate.history != history;
}
