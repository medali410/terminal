import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'services/api_service.dart';
import 'add_technician_page.dart';
import 'technician_profile_page.dart';
import 'dart:async';

class MachineDetailPage extends StatefulWidget {
  final String machineId;
  final String? machineName;
  final String? viewerRole;
  final String? viewerName;
  const MachineDetailPage({
    super.key,
    required this.machineId,
    this.machineName,
    this.viewerRole,
    this.viewerName,
  });

  @override
  State<MachineDetailPage> createState() => _MachineDetailPageState();
}

class _MachineDetailPageState extends State<MachineDetailPage> {
  late io.Socket _socket;
  late String _machineId;
  late Set<String> _acceptedMachineIds;
  final TextEditingController _teamChatController = TextEditingController();
  final List<Map<String, dynamic>> _teamChatMessages = <Map<String, dynamic>>[];
  int _unreadTeamMessages = 0;
  late Future<List<Map<String, dynamic>>> _historyFuture;

  double _thermal = 0;
  double _pressure = 0;
  double _power = 0;
  double _rpm = 0;
  double _torque = 0;
  double _toolWear = 0;
  double _ultrasonic = 0;
  double _presence = 0;
  double _magnetic = 0;
  double _infrared = 0;
  int _wifiRssi = 0;
  String _zone = 'Zone inconnue';
  DateTime? _lastMqttPacketAt;
  int _mqttPacketCount = 0;

  int _iaProbPanne = 0;
  String _iaNiveau = 'INCONNU';
  String _iaPanneType = '—';
  double? _iaRulEstime;
  double? _iaRulHeuresIndicatif;
  String _machineIaMotorType = 'EL_M';
  final TextEditingController _adminRulScaleController = TextEditingController();
  String _adminIaMotor = 'EL_M';
  bool _savingIaProfile = false;
  bool _requiresStop = false;
  String _notificationMessage = '';
  final List<double> _riskHistory = <double>[];

  String _motor3dAsset = 'assets/images/motor_3d_default.png';
  bool _panneAlertSent = false;
  bool _machineStopped = false;
  bool _isStoppingMachine = false;

  String _sideTab = 'dashboard';
  List<Map<String, dynamic>>? _techniciansForMachine;
  bool _loadingTechnicians = false;

  static const _bg = Color(0xFF10102B);
  static const _panel = Color(0xFF1D1D38);
  static const _panel2 = Color(0xFF272743);
  static const _panel3 = Color(0xFF32324E);
  static const _orange = Color(0xFFFF6E00);
  static const _orangeLight = Color(0xFFFFB692);
  static const _cyan = Color(0xFF75D1FF);
  static const _text = Color(0xFFE2DFFF);
  static const _muted = Color(0xFFE2BFB0);
  static const _green = Color(0xFF66BB6A);
  static const _red = Color(0xFFFFB4AB);

  @override
  void initState() {
    super.initState();
    _machineId = widget.machineId.trim();
    _acceptedMachineIds = _buildAcceptedMachineIds(_machineId, widget.machineName);
    _historyFuture = ApiService.getTelemetryHistory(_machineId, limit: 20);
    _loadInitialTelemetry();
    _initSocket();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMachineIaProfile());
  }

  Set<String> _buildAcceptedMachineIds(String baseId, String? machineName) {
    final ids = <String>{baseId};
    final n = (machineName ?? '').toLowerCase();
    if (n.contains('dzli')) {
      ids.add('MAC_NEW_01');
      ids.add('MAC-1775750118162');
    }
    if (n.contains('expresse')) {
      ids.add('MAC_EXP');
    }
    // Also accept normalized uppercase of provided ID.
    ids.add(baseId.toUpperCase());
    return ids;
  }

  double _toDouble(dynamic v, [double fb = 0]) {
    if (v == null) return fb;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? fb;
  }

  Future<void> _loadInitialTelemetry() async {
    try {
      final data = await ApiService.getLatestTelemetry(_machineId);
      if (!mounted || data == null) return;
      _applyTelemetry(data, fromLiveStream: false);
    } catch (_) {}
  }

  void _applyTelemetry(Map<String, dynamic> data, {bool fromLiveStream = false}) {
    if (!mounted) return;
    final m = data['metrics'] as Map<String, dynamic>?;
    final fs = data['failureScenario'] as Map<String, dynamic>?;
    setState(() {
      _thermal = _toDouble(data['temperature'] ?? m?['thermal'], _thermal);
      _pressure = _toDouble(data['pressure'] ?? m?['pressure'], _pressure);
      final pw = data['power'] ?? m?['power'];
      if (pw != null) {
        final rp = _toDouble(pw, 0);
        // Le backend envoie souvent couple×rpm en « unités grandes » (> ~3000) : affichage kW.
        _power = rp > 3000 ? rp / 1000.0 : rp;
      }
      _rpm = _toDouble(data['rpm'] ?? m?['rpm'], _rpm);
      _torque = _toDouble(data['torque'] ?? m?['torque'], _torque);
      _toolWear = _toDouble(
          data['tool_wear'] ?? data['toolWear'] ?? m?['tool_wear'] ?? m?['toolWear'], _toolWear);
      _ultrasonic = _toDouble(data['ultrasonic'] ?? m?['ultrasonic'], _ultrasonic);
      _presence = _toDouble(data['presence'] ?? m?['presence'], _presence);
      _magnetic = _toDouble(data['magnetic'] ?? m?['magnetic'], _magnetic);
      _infrared = _toDouble(data['infrared'] ?? m?['infrared'], _infrared);
      _wifiRssi = _toDouble(data['wifiRssi'] ?? m?['wifiRssi'], _wifiRssi.toDouble()).round();
      _zone = (data['zone'] ?? data['locationZone'] ?? _zone).toString();
      if (fromLiveStream) {
        _lastMqttPacketAt = DateTime.now();
        _mqttPacketCount += 1;
      }

      final prob = data['prob_panne'] ?? data['panne_probability'] ?? data['scenarioProbPanne'] ?? fs?['scenarioProbPanne'];
      if (prob != null) {
        final p = _toDouble(prob, 0);
        _iaProbPanne = p <= 1 ? (p * 100).round().clamp(0, 100) : p.round().clamp(0, 100);
        _riskHistory.add(_iaProbPanne.toDouble());
        if (_riskHistory.length > 30) _riskHistory.removeAt(0);
      }
      _iaNiveau = (data['niveau'] ??
              (_iaProbPanne >= 70 ? 'CRITIQUE' : _iaProbPanne >= 40 ? 'SURVEILLANCE' : 'NORMAL'))
          .toString();
      _iaPanneType = (data['panne_type'] ?? data['scenarioLabel'] ?? fs?['scenarioLabel'] ?? _iaPanneType).toString();
      final rul = data['rul_estime'] ?? data['rul'];
      if (rul != null) _iaRulEstime = _toDouble(rul, _iaRulEstime ?? 0);
      final rh = data['rul_heures_indicatif'];
      if (rh != null) {
        _iaRulHeuresIndicatif = _toDouble(rh, 0);
      } else {
        _iaRulHeuresIndicatif = null;
      }
      final tia = data['type_moteur_ia'];
      if (tia != null && tia.toString().trim().isNotEmpty) {
        _machineIaMotorType = tia.toString();
      }
      _requiresStop = (data['requires_stop'] == true) || _iaProbPanne >= 75;
      _notificationMessage = (data['notification_message'] ?? '').toString();
    });
    _checkAutoAlert();
  }

  void _checkAutoAlert() {
    if (_iaProbPanne >= 60 && !_panneAlertSent) {
      _panneAlertSent = true;
      final alertText = _iaProbPanne >= 75
          ? '[ALERTE CRITIQUE] Machine $_machineId : PANNE IMMINENTE (risque $_iaProbPanne%). Arrêt immédiat recommandé.'
          : '[ALERTE CRITIQUE] Machine $_machineId : risque de panne $_iaProbPanne%. Intervention recommandée sous 24h.';

      _socket.emit('panne_alert', {
        'machineId': _machineId,
        'riskPercent': _iaProbPanne,
        'alertText': alertText,
      });

      _socket.emit('chat_message', {
        'roomId': _teamRoomId,
        'from': 'system',
        'senderName': 'Système IA',
        'text': alertText,
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF4A0A0A),
            duration: const Duration(seconds: 6),
            content: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Color(0xFFFFDAD6)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    alertText,
                    style: GoogleFonts.inter(color: const Color(0xFFFFDAD6), fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }
    if (_iaProbPanne < 60) {
      _panneAlertSent = false;
    }
  }

  void _initSocket() {
    _socket = io.io('http://localhost:3001', <String, dynamic>{
      'transports': ['websocket'],
      'autoConnect': true,
    });
    _socket.on('nouvelle_prediction', (raw) {
      try {
        final d = raw is String ? jsonDecode(raw) : raw;
        if (d is! Map) return;
        final data = Map<String, dynamic>.from(d);
        final incomingId = (data['machineId'] ?? data['id'] ?? '').toString();
        if (!_acceptedMachineIds.contains(incomingId)) return;
        _applyTelemetry(data, fromLiveStream: true);
      } catch (_) {}
    });
    _socket.onConnect((_) {
      _socket.emit('join_chat_room', {'roomId': _teamRoomId});
    });
    _socket.on('chat_message', (raw) {
      try {
        final data = raw is String ? jsonDecode(raw) : raw;
        if (data is! Map) return;
        final msg = Map<String, dynamic>.from(data);
        if ((msg['roomId'] ?? '').toString() != _teamRoomId) return;
        if (!mounted) return;
        setState(() {
          _teamChatMessages.add(msg);
          final incomingSender = (msg['senderName'] ?? '').toString();
          if (incomingSender != _senderName) {
            _unreadTeamMessages += 1;
          }
          if (_teamChatMessages.length > 200) {
            _teamChatMessages.removeAt(0);
          }
        });
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _teamChatController.dispose();
    _adminRulScaleController.dispose();
    _socket.dispose();
    super.dispose();
  }

  Future<void> _loadMachineIaProfile() async {
    try {
      final info = await ApiService.getMachineInfo(_machineId);
      if (!mounted) return;
      var mt = (info['motorType'] ?? 'EL_M').toString().trim().toUpperCase();
      if (mt != 'EL_S' && mt != 'EL_M' && mt != 'EL_L') mt = 'EL_M';
      final scale = info['rulHoursPerModelUnit'];
      setState(() {
        _machineIaMotorType = mt;
        _adminIaMotor = mt;
        _adminRulScaleController.text =
            scale != null && scale.toString().trim().isNotEmpty ? scale.toString() : '';
      });
    } catch (_) {}
  }

  Future<void> _saveIaMotorProfile() async {
    if (!_canEditIaMotorProfile) return;
    setState(() => _savingIaProfile = true);
    try {
      final raw = _adminRulScaleController.text.trim();
      final scale = raw.isEmpty ? null : double.tryParse(raw);
      await ApiService.updateMachine(_machineId, {
        'motorType': _adminIaMotor,
        'rulHoursPerModelUnit': (scale != null && scale > 0) ? scale : null,
      });
      if (!mounted) return;
      await _loadMachineIaProfile();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Profil IA machine enregistré', style: GoogleFonts.inter()),
            backgroundColor: const Color(0xFF1B5E20),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur: $e', style: GoogleFonts.inter()),
            backgroundColor: const Color(0xFF4A0A0A),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingIaProfile = false);
    }
  }

  bool get _canEditIaMotorProfile =>
      ApiService.canManageFleet ||
      _senderRole == 'superadmin' ||
      _senderRole == 'admin' ||
      _senderRole == 'company_admin';

  String _rulKpiLabel() {
    if (_iaRulHeuresIndicatif != null) {
      return '${_iaRulHeuresIndicatif!.toStringAsFixed(1)} h (indicatif, calibration)';
    }
    if (_iaRulEstime != null) {
      return '${_iaRulEstime!.toStringAsFixed(1)} (sortie modèle, non convertie en h)';
    }
    return 'N/A';
  }

  String get _teamRoomId => 'team_machine_${_machineId.toUpperCase()}';

  String get _senderRole {
    final r = (widget.viewerRole ?? 'user').toLowerCase().trim();
    if (r.isEmpty) return 'user';
    return r;
  }

  String get _senderName {
    final explicit = (widget.viewerName ?? '').trim();
    if (explicit.isNotEmpty) return explicit;
    switch (_senderRole) {
      case 'technician':
        return 'Technicien';
      case 'client':
        return 'Client';
      case 'conception':
        return 'Conception';
      default:
        return 'Utilisateur';
    }
  }

  bool get _canControlMachine =>
      ApiService.canManageFleet ||
      _senderRole == 'superadmin' ||
      _senderRole == 'admin' ||
      _senderRole == 'company_admin' ||
      _senderRole == 'technician' ||
      _senderRole == 'conception';

  Future<void> _emergencyStopMachine() async {
    if (_isStoppingMachine) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _panel2,
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Color(0xFFFFDAD6), size: 24),
            const SizedBox(width: 10),
            Text(
              'ARRÊT D\'URGENCE',
              style: GoogleFonts.inter(color: _text, fontWeight: FontWeight.w900, fontSize: 18),
            ),
          ],
        ),
        content: Text(
          'Voulez-vous vraiment arrêter la machine $_machineId ?\n\n'
          'Cette action enverra un signal d\'arrêt immédiat au moteur. '
          'Seul un technicien sur site pourra redémarrer la machine.',
          style: GoogleFonts.inter(color: _muted, fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Annuler', style: GoogleFonts.inter(color: _muted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD32F2F),
              foregroundColor: Colors.white,
            ),
            child: Text('CONFIRMER L\'ARRÊT', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isStoppingMachine = true);
    try {
      await ApiService.stopMachine(
        _machineId,
        reason: 'Arrêt d\'urgence - Risque panne: $_iaProbPanne%',
        stoppedBy: _senderName,
      );

      _socket.emit('machine_stop', {
        'machineId': _machineId,
        'stoppedBy': _senderName,
        'role': _senderRole,
        'reason': 'Arrêt d\'urgence - Risque panne: $_iaProbPanne%',
      });

      _socket.emit('chat_message', {
        'roomId': _teamRoomId,
        'from': _senderRole,
        'senderName': 'Système',
        'text': '⚠️ ARRÊT D\'URGENCE déclenché par $_senderName ($_senderRole). '
            'Machine $_machineId arrêtée. Risque de panne: $_iaProbPanne%.',
      });

      if (mounted) {
        setState(() {
          _machineStopped = true;
          _isStoppingMachine = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF1B5E20),
            duration: const Duration(seconds: 5),
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Machine $_machineId arrêtée avec succès.',
                    style: GoogleFonts.inter(color: Colors.white, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isStoppingMachine = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF4A0A0A),
            content: Text(
              'Erreur: ${e.toString().replaceAll('Exception: ', '')}',
              style: GoogleFonts.inter(color: const Color(0xFFFFDAD6)),
            ),
          ),
        );
      }
    }
  }

  Color get _riskColor => _iaProbPanne >= 70 ? _red : (_iaProbPanne >= 40 ? const Color(0xFFFFD166) : _green);

  String get _riskLabelFr {
    if (_iaProbPanne >= 70) return 'RISQUE ÉLEVÉ';
    if (_iaProbPanne >= 40) return 'SURVEILLANCE';
    return 'RISQUE FAIBLE';
  }

  String get _iaAdviceMessage {
    if (_requiresStop) {
      return _notificationMessage.isNotEmpty
          ? _notificationMessage
          : 'ARRET IMMEDIAT RECOMMANDE: risque de panne critique. Controlez la machine tres vite.';
    }
    if (_iaProbPanne >= 70) {
      return 'Risque de panne moteur: ${_iaProbPanne}%. Intervention recommandee sous 24h.';
    }
    if (_iaProbPanne >= 40) {
      return 'Alerte preventive: risque ${_iaProbPanne}%. Controle recommande sous 48h.';
    }
    return 'Machine stable: risque ${_iaProbPanne}%. Continuer la surveillance normale.';
  }

  IconData get _iaAdviceIcon {
    if (_requiresStop) return Icons.stop_circle_outlined;
    if (_iaProbPanne >= 70) return Icons.warning_amber_rounded;
    if (_iaProbPanne >= 40) return Icons.info_outline;
    return Icons.verified;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Row(
          children: [
            _leftNav(),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    _topNav(),
                    const SizedBox(height: 16),
                    Expanded(
                      child: _sideTab == 'technicians'
                          ? _technicianListPanel()
                          : _sideTab == 'maintenance'
                              ? _maintenancePanel()
                              : ListView(
                                  children: [
                                    _motor3dSection(),
                                    const SizedBox(height: 10),
                                    LayoutBuilder(
                                      builder: (context, c) {
                                        final right = c.maxWidth > 1150;
                                        return right
                                            ? Row(children: [Expanded(flex: 7, child: _sensorsPanel()), const SizedBox(width: 10), Expanded(flex: 5, child: _aiPanel())])
                                            : Column(children: [_sensorsPanel(), const SizedBox(height: 10), _aiPanel()]);
                                      },
                                    ),
                                    const SizedBox(height: 10),
                                    _historyPanel(),
                                  ],
                                ),
                    ),
                    const SizedBox(height: 12),
                    _bottomTicker(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topNav() {
    return Row(
      children: [
        Text('KINETIC_OBSERVATORY', style: GoogleFonts.inter(fontWeight: FontWeight.w900, color: _orange)),
        const Spacer(),
        _messageBellButton(),
        const SizedBox(width: 8),
        TextButton.icon(
          onPressed: _openTeamMessenger,
          icon: const Icon(Icons.forum_outlined, size: 16, color: _cyan),
          label: Text(
            'Messagerie équipe',
            style: GoogleFonts.spaceGrotesk(fontSize: 11, color: _cyan),
          ),
        ),
        const SizedBox(width: 8),
        const Icon(Icons.notifications_active_outlined, color: _muted, size: 18),
        const SizedBox(width: 10),
        const Icon(Icons.settings, color: _muted, size: 18),
      ],
    );
  }

  Widget _messageBellButton() {
    return InkWell(
      onTap: _openTeamMessenger,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white12),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            const Center(
              child: Icon(Icons.mark_chat_unread_outlined, color: _cyan, size: 18),
            ),
            if (_unreadTeamMessages > 0)
              Positioned(
                right: -4,
                top: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: _red,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _unreadTeamMessages > 99 ? '99+' : '$_unreadTeamMessages',
                    style: GoogleFonts.inter(
                      fontSize: 9,
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _openTeamMessenger() {
    setState(() => _unreadTeamMessages = 0);
    _socket.emit('join_chat_room', {'roomId': _teamRoomId});
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _panel2,
        title: Text(
          'Messagerie machine $_machineId',
          style: GoogleFonts.inter(color: _text, fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 220,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _panel,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white10),
                ),
                child: ListView(
                  children: _teamChatMessages
                      .map(
                        (m) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            '${m['senderName'] ?? 'User'}: ${m['text'] ?? ''}',
                            style: GoogleFonts.inter(color: _text, fontSize: 12),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _teamChatController,
                style: GoogleFonts.inter(color: _text),
                decoration: InputDecoration(
                  hintText: 'Écrire un message au client/technicien/conception...',
                  hintStyle: GoogleFonts.inter(color: _muted.withOpacity(0.8), fontSize: 12),
                  border: const OutlineInputBorder(),
                ),
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
          ElevatedButton(
            onPressed: () {
              final text = _teamChatController.text.trim();
              if (text.isEmpty) return;
              _socket.emit('chat_message', {
                'roomId': _teamRoomId,
                'from': _senderRole,
                'senderName': _senderName,
                'text': text,
              });
              _teamChatController.clear();
            },
            child: const Text('Envoyer'),
          ),
        ],
      ),
    );
  }

  Widget _leftNav() {
    return Container(
      width: 220,
      color: _panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Container(
                width: 36, height: 36,
                decoration: BoxDecoration(color: _orange.withOpacity(0.15), borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.precision_manufacturing_rounded, color: _orange, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_machineId, style: GoogleFonts.spaceGrotesk(fontSize: 11, color: _orangeLight, fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
                  Text('Machine active', style: GoogleFonts.spaceGrotesk(fontSize: 9, color: _green, fontWeight: FontWeight.w600)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('NAVIGATION', style: GoogleFonts.spaceGrotesk(fontSize: 9, color: _muted.withOpacity(0.5), letterSpacing: 2, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 8),
          _navItem('DASHBOARD', Icons.dashboard_rounded, 'dashboard'),
          _navItem('TECHNICIENS', Icons.engineering_rounded, 'technicians'),
          _navItem('MAINTENANCE', Icons.build_circle_rounded, 'maintenance'),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: _panel2, borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                Container(
                  width: 8, height: 8,
                  decoration: BoxDecoration(
                    color: _machineStopped ? _red : _green,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: (_machineStopped ? _red : _green).withOpacity(0.5), blurRadius: 6)],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _machineStopped ? 'Arrêtée' : 'En marche',
                    style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _machineStopped ? _red : _green, fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navItem(String label, IconData icon, String tab) {
    final active = _sideTab == tab;
    return InkWell(
      onTap: () {
        setState(() => _sideTab = tab);
        if (tab == 'technicians' && _techniciansForMachine == null && !_loadingTechnicians) {
          _loadTechniciansForMachine();
        }
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: active ? _orange.withOpacity(0.10) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: active ? Border.all(color: _orange.withOpacity(0.3)) : null,
        ),
        child: Row(children: [
          Icon(icon, size: 16, color: active ? _orange : _muted.withOpacity(0.6)),
          const SizedBox(width: 10),
          Text(label, style: GoogleFonts.spaceGrotesk(fontSize: 10, color: active ? _orangeLight : _muted, letterSpacing: 1.2, fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
        ]),
      ),
    );
  }

  Future<void> _loadTechniciansForMachine() async {
    setState(() => _loadingTechnicians = true);
    try {
      final all = await ApiService.getTechnicians();
      final filtered = all.where((t) {
        final mids = (t['machineIds'] as List?)?.map((e) => e.toString()).toList() ?? [];
        return mids.any((mid) => _acceptedMachineIds.contains(mid) || mid == _machineId);
      }).toList();
      if (mounted) setState(() { _techniciansForMachine = filtered; _loadingTechnicians = false; });
    } catch (e) {
      if (mounted) setState(() { _techniciansForMachine = []; _loadingTechnicians = false; });
    }
  }

  Widget _motor3dSection() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _panel2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _machineStopped ? _red.withOpacity(0.5) : Colors.white10),
        boxShadow: _machineStopped
            ? [BoxShadow(color: _red.withOpacity(0.1), blurRadius: 20, spreadRadius: 1)]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 3, height: 22, color: _orange),
              const SizedBox(width: 8),
              Text('MODÈLE 3D DU MOTEUR',
                  style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w900, color: _text)),
              const Spacer(),
              if (_machineStopped)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _red.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _red.withOpacity(0.6)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.stop_circle, color: _red, size: 14),
                      const SizedBox(width: 6),
                      Text('MACHINE ARRÊTÉE',
                          style: GoogleFonts.spaceGrotesk(
                              fontSize: 10, color: _red, fontWeight: FontWeight.w700, letterSpacing: 1)),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _riskColor.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _riskColor.withOpacity(0.5)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(width: 8, height: 8,
                          decoration: BoxDecoration(color: _riskColor, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text(_riskLabelFr,
                          style: GoogleFonts.spaceGrotesk(
                              fontSize: 10, color: _riskColor, fontWeight: FontWeight.w700, letterSpacing: 1)),
                    ],
                  ),
                ),
              const SizedBox(width: 10),
              if (_canControlMachine) ...[
                _emergencyStopButton(),
                const SizedBox(width: 10),
              ],
              ElevatedButton.icon(
                onPressed: _changeMotorImage,
                icon: const Icon(Icons.image_outlined, size: 16),
                label: Text('Changer image',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _orange,
                  foregroundColor: const Color(0xFF341100),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                constraints: const BoxConstraints(maxHeight: 320),
                decoration: BoxDecoration(
                  color: _bg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _machineStopped ? _red.withOpacity(0.4) : _riskColor.withOpacity(0.2)),
                  boxShadow: [
                    BoxShadow(
                      color: (_machineStopped ? _red : _riskColor).withOpacity(0.08),
                      blurRadius: 30,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    Image.asset(
                      _motor3dAsset,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => SizedBox(
                        height: 280,
                        width: double.infinity,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.precision_manufacturing, size: 80, color: _muted.withOpacity(0.3)),
                              const SizedBox(height: 12),
                              Text('Espace réservé — Modèle 3D',
                                  style: GoogleFonts.inter(color: _muted, fontSize: 14, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 6),
                              Text('Le viewer 3D interactif sera intégré ici',
                                  style: GoogleFonts.spaceGrotesk(color: _muted.withOpacity(0.6), fontSize: 11)),
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                decoration: BoxDecoration(
                                  color: _panel.withOpacity(0.8),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: _orange.withOpacity(0.3)),
                                ),
                                child: Text('GLFW / Three.js — Bientôt disponible',
                                    style: GoogleFonts.spaceGrotesk(
                                        color: _orange.withOpacity(0.7), fontSize: 10, letterSpacing: 1)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_machineStopped)
                      Positioned.fill(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.5),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.power_off, color: _red, size: 48),
                                const SizedBox(height: 8),
                                Text('MOTEUR ARRÊTÉ',
                                    style: GoogleFonts.inter(
                                        color: _red, fontSize: 20, fontWeight: FontWeight.w900)),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _motorInfoChip('Machine', _machineId, _cyan),
              const SizedBox(width: 10),
              _motorInfoChip('Zone', _zone, _orange),
              const SizedBox(width: 10),
              _motorInfoChip('Temp.', '${_thermal.toStringAsFixed(1)}°C',
                  _thermal >= 75 ? _red : _green),
              const SizedBox(width: 10),
              _motorInfoChip('Risque IA', '$_iaProbPanne%', _riskColor),
              const SizedBox(width: 10),
              _motorInfoChip('Statut', _machineStopped ? 'ARRÊTÉ' : 'EN MARCHE',
                  _machineStopped ? _red : _green),
            ],
          ),
        ],
      ),
    );
  }

  Widget _emergencyStopButton() {
    if (_machineStopped) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: _red.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _red.withOpacity(0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.power_off, size: 16, color: _red),
            const SizedBox(width: 6),
            Text('ARRÊTÉ', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: _red)),
          ],
        ),
      );
    }

    final isUrgent = _iaProbPanne >= 70;
    return ElevatedButton.icon(
      onPressed: _isStoppingMachine ? null : _emergencyStopMachine,
      icon: _isStoppingMachine
          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
          : const Icon(Icons.power_settings_new, size: 18),
      label: Text(
        isUrgent ? 'ARRÊT D\'URGENCE' : 'ARRÊTER MACHINE',
        style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: isUrgent ? const Color(0xFFD32F2F) : _green,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        elevation: isUrgent ? 6 : 2,
        shadowColor: isUrgent ? const Color(0xFFD32F2F).withOpacity(0.5) : null,
      ),
    );
  }

  Widget _motorInfoChip(String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Text(label,
              style: GoogleFonts.spaceGrotesk(
                  fontSize: 9, color: _muted, letterSpacing: 1)),
          const SizedBox(height: 2),
          Text(value,
              style: GoogleFonts.inter(
                  fontSize: 13, color: accent, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  void _changeMotorImage() {
    final images = [
      'assets/images/motor_3d_default.png',
    ];
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _panel2,
        title: Text('Changer l\'image 3D du moteur',
            style: GoogleFonts.inter(color: _text, fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: 500,
          height: 280,
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: images.length,
            itemBuilder: (_, i) {
              final selected = _motor3dAsset == images[i];
              return GestureDetector(
                onTap: () {
                  setState(() => _motor3dAsset = images[i]);
                  Navigator.pop(ctx);
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: _panel,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selected ? _orange : Colors.white10,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: Image.asset(images[i], fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const Center(child: Icon(Icons.broken_image, color: _muted))),
                  ),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  Widget _sensorsPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(width: 3, height: 18, decoration: BoxDecoration(color: _orange, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 8),
            Text('CAPTEURS LIVE', style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: _text, letterSpacing: 1.0)),
            const SizedBox(width: 8),
            Container(
              width: 6, height: 6,
              decoration: BoxDecoration(
                color: _lastMqttPacketAt != null ? _green : _red,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: (_lastMqttPacketAt != null ? _green : _red).withOpacity(0.5), blurRadius: 6)],
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: _panel2, borderRadius: BorderRadius.circular(16)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.wifi, size: 10, color: _muted.withOpacity(0.6)),
                const SizedBox(width: 4),
                Text('$_wifiRssi dBm · $_zone', style: GoogleFonts.spaceGrotesk(fontSize: 9, color: _muted)),
              ]),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: _panel,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white10),
          ),
          child: Row(children: [
            Icon(
              _lastMqttPacketAt == null ? Icons.sync_disabled_rounded : Icons.sensors_rounded,
              size: 11,
              color: _lastMqttPacketAt == null ? _red : _green,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _lastMqttPacketAt == null
                    ? 'En attente MQTT · $_machineId'
                    : 'MQTT · $_machineId · $_mqttPacketCount paquets · ${_lastMqttPacketAt!.hour.toString().padLeft(2, '0')}:${_lastMqttPacketAt!.minute.toString().padLeft(2, '0')}:${_lastMqttPacketAt!.second.toString().padLeft(2, '0')}',
                style: GoogleFonts.spaceGrotesk(fontSize: 9, color: _lastMqttPacketAt == null ? _red.withOpacity(0.8) : _green.withOpacity(0.85), fontWeight: FontWeight.w600),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 4,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: 2.6,
          children: [
            _sensorTile('Temperature', '${_thermal.toStringAsFixed(1)} °C', Icons.thermostat_rounded, _thermal >= 75 ? _red : _cyan),
            _sensorTile(
              'Pression',
              _pressure > 0 && _pressure < 2
                  ? '${_pressure.toStringAsFixed(3)} bar'
                  : '${_pressure.toStringAsFixed(1)} bar',
              Icons.speed_rounded,
              _cyan,
            ),
            _sensorTile('Puissance', '${_power.toStringAsFixed(2)} kW', Icons.bolt_rounded, const Color(0xFFFFD54F)),
            _sensorTile('RPM', '${_rpm.toStringAsFixed(0)} tr/min', Icons.rotate_right_rounded, _cyan),
            _sensorTile('Présence', _presence >= 0.5 ? 'Détectée' : 'Absente', _presence >= 0.5 ? Icons.person_rounded : Icons.person_off_rounded, _presence >= 0.5 ? _green : _red),
            _sensorTile('Couple', '${_torque.toStringAsFixed(1)} Nm', Icons.settings_input_component_rounded, const Color(0xFFB39DDB)),
            _sensorTile('Usure outil', _toolWear <= 0 ? '—' : _toolWear.toStringAsFixed(0), Icons.build_circle_rounded, _orangeLight),
            _sensorTile('Signal WiFi', '$_wifiRssi dBm', Icons.wifi_rounded, _cyan),
          ],
        ),
      ],
    );
  }

  Widget _sensorTile(String label, String value, IconData icon, Color accent) {
    return Container(
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
              color: accent.withOpacity(0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(label, style: GoogleFonts.spaceGrotesk(fontSize: 11, color: _muted.withOpacity(0.7), fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text(value, style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: _text), overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _technicianListPanel() {
    if (_loadingTechnicians) {
      return const Center(child: Padding(padding: EdgeInsets.all(60), child: CircularProgressIndicator(color: _orange)));
    }
    final techs = _techniciansForMachine ?? [];
    return ListView(
      padding: const EdgeInsets.all(4),
      children: [
        Row(children: [
          Container(width: 3, height: 18, decoration: BoxDecoration(color: _orange, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Text('TECHNICIENS', style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: _text, letterSpacing: 1.0)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: _panel2, borderRadius: BorderRadius.circular(12)),
            child: Text('${techs.length}', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: _orange)),
          ),
          const Spacer(),
          TextButton.icon(
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => AddTechnicianPage(onBack: () {
                _loadTechniciansForMachine();
                Navigator.pop(context);
              })));
            },
            icon: const Icon(Icons.person_add_rounded, size: 14, color: _orange),
            label: Text('Ajouter', style: GoogleFonts.spaceGrotesk(fontSize: 11, color: _orange, fontWeight: FontWeight.w600)),
          ),
        ]),
        const SizedBox(height: 12),
        if (techs.isEmpty)
          Container(
            padding: const EdgeInsets.all(40),
            decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white10)),
            child: Column(children: [
              const Icon(Icons.engineering_rounded, size: 40, color: _panel3),
              const SizedBox(height: 12),
              Text('Aucun technicien assigné', style: GoogleFonts.inter(fontSize: 13, color: _muted, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Ajoutez un technicien pour cette machine', style: GoogleFonts.spaceGrotesk(fontSize: 11, color: _muted.withOpacity(0.6))),
            ]),
          )
        else
          ...techs.map((t) => _technicianCard(t)),
      ],
    );
  }

  Widget _technicianCard(Map<String, dynamic> tech) {
    final name = tech['name']?.toString() ?? 'Sans nom';
    final email = tech['email']?.toString() ?? '';
    final phone = tech['phone']?.toString() ?? '';
    final specialty = tech['specialty']?.toString() ?? 'Généraliste';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: InkWell(
        onTap: () {
          Navigator.push(context, MaterialPageRoute(
            builder: (_) => const TechnicianProfilePage(),
            settings: RouteSettings(arguments: {
              'viewerRole': 'superadmin',
              'name': tech['name'] ?? '',
              'id': tech['technicianId'] ?? tech['_id'] ?? '',
              'email': tech['email'] ?? '',
              'phone': tech['phone'] ?? '',
              'specialization': tech['specialty'] ?? 'Technicien',
              'status': 'EN SERVICE',
              'machineIds': tech['machineIds'] ?? [],
              'loginPassword': tech['loginPassword'] ?? '********',
              'location': tech['location'] ?? '',
            }),
          ));
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 42, height: 42,
              decoration: BoxDecoration(color: _cyan.withOpacity(0.10), borderRadius: BorderRadius.circular(12)),
              child: Center(child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?', style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: _cyan))),
            ),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: _text)),
              const SizedBox(height: 3),
              Row(children: [
                Icon(Icons.work_rounded, size: 11, color: _muted.withOpacity(0.5)),
                const SizedBox(width: 4),
                Text(specialty, style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _muted.withOpacity(0.7))),
                if (email.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Icon(Icons.email_rounded, size: 11, color: _muted.withOpacity(0.5)),
                  const SizedBox(width: 4),
                  Flexible(child: Text(email, style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _muted.withOpacity(0.7)), overflow: TextOverflow.ellipsis)),
                ],
              ]),
              if (phone.isNotEmpty) ...[
                const SizedBox(height: 2),
                Row(children: [
                  Icon(Icons.phone_rounded, size: 11, color: _muted.withOpacity(0.5)),
                  const SizedBox(width: 4),
                  Text(phone, style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _muted.withOpacity(0.7))),
                ]),
              ],
            ])),
            const Icon(Icons.chevron_right_rounded, size: 20, color: _panel3),
          ]),
        ),
      ),
    );
  }

  Widget _maintenancePanel() {
    final maintenanceList = <Map<String, String>>[
      {'type': 'Préventive', 'date': '15/04/2026', 'status': 'Planifiée', 'desc': 'Inspection thermique programmée', 'tech': 'Auto'},
      {'type': 'Corrective', 'date': '12/04/2026', 'status': 'Terminée', 'desc': 'Remplacement capteur pression', 'tech': 'Intervention'},
      {'type': 'Prédictive', 'date': '10/04/2026', 'status': 'Terminée', 'desc': 'Analyse vibrations — seuil critique détecté par IA', 'tech': 'IA'},
      {'type': 'Préventive', 'date': '05/04/2026', 'status': 'Terminée', 'desc': 'Lubrification paliers moteur', 'tech': 'Planifié'},
      {'type': 'Corrective', 'date': '28/03/2026', 'status': 'Terminée', 'desc': 'Réparation fuite circuit hydraulique', 'tech': 'Urgence'},
    ];

    return ListView(
      padding: const EdgeInsets.all(4),
      children: [
        Row(children: [
          Container(width: 3, height: 18, decoration: BoxDecoration(color: _orange, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Text('MAINTENANCE', style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: _text, letterSpacing: 1.0)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: _panel2, borderRadius: BorderRadius.circular(12)),
            child: Text('${maintenanceList.length}', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: _orange)),
          ),
        ]),
        const SizedBox(height: 12),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 3,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: 2.8,
          children: [
            _maintenanceStat('Total', '${maintenanceList.length}', Icons.assignment_rounded, _cyan),
            _maintenanceStat('En cours', '${maintenanceList.where((m) => m['status'] == 'Planifiée').length}', Icons.schedule_rounded, const Color(0xFFFFD54F)),
            _maintenanceStat('Terminées', '${maintenanceList.where((m) => m['status'] == 'Terminée').length}', Icons.check_circle_rounded, _green),
          ],
        ),
        const SizedBox(height: 14),
        ...maintenanceList.map((m) => _maintenanceCard(m)),
      ],
    );
  }

  Widget _maintenanceStat(String label, String value, IconData icon, Color accent) {
    return Container(
      decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white.withOpacity(0.06))),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(children: [
        Container(
          width: 34, height: 34,
          decoration: BoxDecoration(color: accent.withOpacity(0.10), borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, size: 16, color: accent),
        ),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(label, style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _muted.withOpacity(0.6), fontWeight: FontWeight.w500)),
          Text(value, style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: _text)),
        ]),
      ]),
    );
  }

  Widget _maintenanceCard(Map<String, String> m) {
    final isActive = m['status'] == 'Planifiée';
    final typeColor = m['type'] == 'Corrective' ? _red
        : m['type'] == 'Prédictive' ? const Color(0xFFB39DDB)
        : _cyan;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isActive ? _orange.withOpacity(0.3) : Colors.white.withOpacity(0.06)),
      ),
      child: InkWell(
        onTap: () => _showMaintenanceDetail(m),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 42, height: 42,
              decoration: BoxDecoration(color: typeColor.withOpacity(0.10), borderRadius: BorderRadius.circular(12)),
              child: Icon(
                m['type'] == 'Corrective' ? Icons.build_rounded
                    : m['type'] == 'Prédictive' ? Icons.psychology_rounded
                    : Icons.event_rounded,
                size: 20, color: typeColor,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: typeColor.withOpacity(0.12), borderRadius: BorderRadius.circular(4)),
                  child: Text(m['type']!, style: GoogleFonts.spaceGrotesk(fontSize: 9, color: typeColor, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: (isActive ? _orange : _green).withOpacity(0.12), borderRadius: BorderRadius.circular(4)),
                  child: Text(m['status']!, style: GoogleFonts.spaceGrotesk(fontSize: 9, color: isActive ? _orange : _green, fontWeight: FontWeight.w700)),
                ),
              ]),
              const SizedBox(height: 5),
              Text(m['desc']!, style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: _text)),
              const SizedBox(height: 3),
              Row(children: [
                Icon(Icons.calendar_today_rounded, size: 10, color: _muted.withOpacity(0.5)),
                const SizedBox(width: 4),
                Text(m['date']!, style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _muted.withOpacity(0.7))),
                const SizedBox(width: 12),
                Icon(Icons.label_rounded, size: 10, color: _muted.withOpacity(0.5)),
                const SizedBox(width: 4),
                Text(m['tech']!, style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _muted.withOpacity(0.7))),
              ]),
            ])),
            const Icon(Icons.chevron_right_rounded, size: 20, color: _panel3),
          ]),
        ),
      ),
    );
  }

  void _showMaintenanceDetail(Map<String, String> m) {
    final isActive = m['status'] == 'Planifiée';
    final typeColor = m['type'] == 'Corrective' ? _red
        : m['type'] == 'Prédictive' ? const Color(0xFFB39DDB)
        : _cyan;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _panel2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(children: [
          Icon(Icons.build_circle_rounded, color: typeColor, size: 22),
          const SizedBox(width: 10),
          Text('Détail maintenance', style: GoogleFonts.inter(color: _text, fontWeight: FontWeight.w800, fontSize: 16)),
        ]),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _detailRow('Type', m['type']!, typeColor),
            _detailRow('Statut', m['status']!, isActive ? _orange : _green),
            _detailRow('Date', m['date']!, _text),
            _detailRow('Description', m['desc']!, _text),
            _detailRow('Source', m['tech']!, _muted),
            const SizedBox(height: 16),
            if (isActive)
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.check_circle_rounded, size: 16),
                  label: Text('Marquer comme terminée', style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
                  style: ElevatedButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), padding: const EdgeInsets.symmetric(vertical: 12)),
                ),
              ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Fermer', style: GoogleFonts.inter(color: _muted)))],
      ),
    );
  }

  Widget _detailRow(String label, String value, Color valueColor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 90, child: Text(label, style: GoogleFonts.spaceGrotesk(fontSize: 11, color: _muted.withOpacity(0.6), fontWeight: FontWeight.w600))),
        Expanded(child: Text(value, style: GoogleFonts.inter(fontSize: 12, color: valueColor, fontWeight: FontWeight.w600))),
      ]),
    );
  }

  Widget _aiPanel() {
    return SizedBox(
      height: 640,
      child: Container(
      decoration: BoxDecoration(
        color: _panel2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
        boxShadow: [
          BoxShadow(
            color: _riskColor.withOpacity(0.12),
            blurRadius: 24,
            spreadRadius: 0.5,
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
          Row(children: [
            Container(width: 3, height: 22, color: _orange),
            const SizedBox(width: 8),
            Text('ANALYSE IA PRÉDICTIVE', style: GoogleFonts.inter(fontSize: 26, fontWeight: FontWeight.w900, color: _text)),
          ]),
          const SizedBox(height: 18),
          Center(
            child: SizedBox(
              width: 180,
              height: 180,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(value: 1, strokeWidth: 8, color: _panel3),
                  CircularProgressIndicator(value: (_iaProbPanne / 100).clamp(0.0, 1.0), strokeWidth: 10, color: _riskColor),
                  Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('$_iaProbPanne%', style: GoogleFonts.inter(fontSize: 44, fontWeight: FontWeight.w900, color: _riskColor)),
                      Text(_riskLabelFr, style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _muted, letterSpacing: 1.1)),
                    ]),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(10)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('TRAJECTOIRE DE RISQUE', style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _muted, letterSpacing: 1.2)),
                    const Spacer(),
                    Text('${_iaProbPanne}% actuel', style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _riskColor, fontWeight: FontWeight.w700)),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 70,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _RiskTrendPainter(
                      values: _riskHistory.isEmpty ? [10, 14, 18, 22, 35] : _riskHistory,
                      lineColor: _riskColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_machineStopped) _machineStoppedBanner(),
          if (_machineStopped) const SizedBox(height: 10),
          if (_requiresStop && !_machineStopped) _stopAlertBanner(),
          if (_requiresStop && !_machineStopped) const SizedBox(height: 10),
          _kpiRow('Niveau', _iaNiveau),
          _kpiRow('Type de panne', _iaPanneType),
          _kpiRow('Type moteur (IA)', _machineIaMotorType),
          _kpiRow('RUL / horizon', _rulKpiLabel()),
          if (_canEditIaMotorProfile) ...[
            const SizedBox(height: 12),
            _adminIaMotorCard(),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.construction),
              label: Text(
                _iaProbPanne >= 70
                    ? 'Planifier maintenance immediate'
                    : 'Planifier controle preventif',
                textAlign: TextAlign.center,
                style: GoogleFonts.spaceGrotesk(fontWeight: FontWeight.w700, letterSpacing: 0.4, fontSize: 12),
              ),
              style: ElevatedButton.styleFrom(backgroundColor: _orange, foregroundColor: const Color(0xFF341100), padding: const EdgeInsets.symmetric(vertical: 14)),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _panel,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _riskColor.withOpacity(0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(_iaAdviceIcon, size: 16, color: _riskColor),
                    const SizedBox(width: 8),
                    Text(
                      'Message IA',
                      style: GoogleFonts.spaceGrotesk(
                        fontSize: 11,
                        letterSpacing: 0.8,
                        color: _riskColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _iaAdviceMessage,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    color: _text,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }

  Widget _historyPanel() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _panel2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'HISTORIQUE DES VALEURS',
                style: GoogleFonts.spaceGrotesk(
                  color: _orangeLight,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () {
                  setState(() {
                    _historyFuture = ApiService.getTelemetryHistory(_machineId, limit: 20);
                  });
                },
                child: const Text('Actualiser'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _historyFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                );
              }
              if (snapshot.hasError) {
                return Text(
                  'Erreur historique',
                  style: GoogleFonts.inter(color: _red),
                );
              }
              final rows = snapshot.data ?? const <Map<String, dynamic>>[];
              if (rows.isEmpty) {
                return Text(
                  'Aucune donnée historique.',
                  style: GoogleFonts.inter(color: _muted),
                );
              }
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingTextStyle: GoogleFonts.spaceGrotesk(color: _muted, fontSize: 11),
                  dataTextStyle: GoogleFonts.inter(color: _text, fontSize: 12),
                  columns: const [
                    DataColumn(label: Text('Heure')),
                    DataColumn(label: Text('Temp °C')),
                    DataColumn(label: Text('Pression')),
                    DataColumn(label: Text('Puissance')),
                    DataColumn(label: Text('Risque IA %')),
                  ],
                  rows: rows.map((m) {
                    final ts = (m['createdAt'] ?? '').toString();
                    final t = _formatTimestamp(ts);
                    final temp = _toDouble(m['temperature'] ?? m['thermal']);
                    final pressure = _toDouble(m['pressure']);
                    final power = _toDouble(m['power']);
                    final riskRaw = m['prob_panne'] ?? m['panne_probability'] ?? m['scenarioProbPanne'] ?? 0;
                    final riskNum = riskRaw is num ? riskRaw.toDouble() : double.tryParse(riskRaw.toString()) ?? 0;
                    final risk = riskNum <= 1 ? (riskNum * 100) : riskNum;
                    return DataRow(cells: [
                      DataCell(Text(t)),
                      DataCell(Text(temp.toStringAsFixed(1))),
                      DataCell(Text(pressure.toStringAsFixed(2))),
                      DataCell(Text(power.toStringAsFixed(2))),
                      DataCell(Text(risk.toStringAsFixed(0))),
                    ]);
                  }).toList(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(String raw) {
    if (raw.isEmpty) return '--';
    final dt = DateTime.tryParse(raw);
    if (dt == null) return raw;
    final d = dt.toLocal();
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    final ss = d.second.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    final mo = d.month.toString().padLeft(2, '0');
    return '$dd/$mo $hh:$mm:$ss';
  }

  Widget _adminIaMotorCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _panel3,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _cyan.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.admin_panel_settings, size: 16, color: _cyan),
              const SizedBox(width: 8),
              Text(
                'Profil IA machine',
                style: GoogleFonts.spaceGrotesk(
                  fontSize: 11,
                  letterSpacing: 0.9,
                  color: _cyan,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Le modèle reçoit ce type (embedding) et la calibration RUL pour l\'affichage en heures.',
            style: GoogleFonts.inter(fontSize: 11, color: _muted, height: 1.35),
          ),
          const SizedBox(height: 10),
          Text('Famille IA', style: GoogleFonts.spaceGrotesk(fontSize: 9, color: _muted)),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _panel2,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white10),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _adminIaMotor,
                isExpanded: true,
                dropdownColor: _panel2,
                style: GoogleFonts.inter(color: _text, fontSize: 13),
                items: const [
                  DropdownMenuItem(value: 'EL_S', child: Text('EL_S (L)')),
                  DropdownMenuItem(value: 'EL_M', child: Text('EL_M (M)')),
                  DropdownMenuItem(value: 'EL_L', child: Text('EL_L (H)')),
                ],
                onChanged: _savingIaProfile
                    ? null
                    : (v) {
                        if (v == null) return;
                        setState(() => _adminIaMotor = v);
                      },
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Heures par unité RUL modèle (vide = pas de conversion)',
            style: GoogleFonts.spaceGrotesk(fontSize: 9, color: _muted),
          ),
          const SizedBox(height: 4),
          TextField(
            controller: _adminRulScaleController,
            enabled: !_savingIaProfile,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: GoogleFonts.inter(color: _text, fontSize: 14),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: _panel2,
              hintText: 'ex: 0.05',
              hintStyle: GoogleFonts.inter(color: _muted.withOpacity(0.5)),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _savingIaProfile ? null : _saveIaMotorProfile,
              style: ElevatedButton.styleFrom(
                backgroundColor: _cyan,
                foregroundColor: const Color(0xFF0A1628),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              child: _savingIaProfile
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text('Enregistrer profil IA', style: GoogleFonts.inter(fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(child: Text(k, style: GoogleFonts.spaceGrotesk(fontSize: 10, color: _muted, letterSpacing: 1.2))),
          Text(v, style: GoogleFonts.inter(fontSize: 13, color: _text, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _machineStoppedBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B5E20), Color(0xFF2E7D32)],
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _green.withOpacity(0.6)),
        boxShadow: [
          BoxShadow(color: _green.withOpacity(0.15), blurRadius: 12, spreadRadius: 1),
        ],
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: Colors.white, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MACHINE ARRÊTÉE EN TOUTE SÉCURITÉ',
                  style: GoogleFonts.spaceGrotesk(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Un technicien sur site doit redémarrer la machine manuellement.',
                  style: GoogleFonts.inter(
                    color: Colors.white.withOpacity(0.8),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stopAlertBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF4A0A0A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _red.withOpacity(0.9)),
      ),
      child: Row(
        children: [
          const Icon(Icons.emergency, color: Color(0xFFFFDAD6), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'ARRET MOTEUR RECOMMANDE - Controle immediat requis',
              style: GoogleFonts.spaceGrotesk(
                color: const Color(0xFFFFDAD6),
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomTicker() {
    final logs = <String>[
      '[${_hhmmss(DateTime.now())}] MQTT packets=$_mqttPacketCount',
      '[${_hhmmss(DateTime.now())}] Temp=${_thermal.toStringAsFixed(1)}°C',
      '[${_hhmmss(DateTime.now())}] Pression=${_pressure.toStringAsFixed(1)} bar',
      '[${_hhmmss(DateTime.now())}] IA risque=$_iaProbPanne% ($_iaNiveau)',
      '[${_hhmmss(DateTime.now())}] Type panne=$_iaPanneType',
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Text(
          logs.join('   •   '),
          style: GoogleFonts.spaceGrotesk(
            fontSize: 10,
            letterSpacing: 0.6,
            color: _muted.withOpacity(0.85),
          ),
        ),
      ),
    );
  }

  String _hhmmss(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';
}

class _RiskTrendPainter extends CustomPainter {
  final List<double> values;
  final Color lineColor;
  const _RiskTrendPainter({required this.values, required this.lineColor});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final minV = values.reduce((a, b) => a < b ? a : b);
    final maxV = values.reduce((a, b) => a > b ? a : b);
    final range = (maxV - minV).abs() < 0.001 ? 1.0 : (maxV - minV);
    final dx = size.width / (values.length - 1);

    final path = Path();
    for (int i = 0; i < values.length; i++) {
      final x = i * dx;
      final norm = (values[i] - minV) / range;
      final y = size.height - (norm * (size.height - 8)) - 4;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    final lastX = (values.length - 1) * dx;
    final lastNorm = (values.last - minV) / range;
    final lastY = size.height - (lastNorm * (size.height - 8)) - 4;
    canvas.drawCircle(Offset(lastX, lastY), 3.5, Paint()..color = lineColor);
  }

  @override
  bool shouldRepaint(covariant _RiskTrendPainter oldDelegate) {
    return oldDelegate.values != values || oldDelegate.lineColor != lineColor;
  }
}
