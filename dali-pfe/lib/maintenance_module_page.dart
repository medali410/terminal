import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'add_concepteur_page.dart';
import 'add_maintenance_agent_page.dart';
import 'concepteur_detail_page.dart';
import 'services/api_service.dart';

/// Onglets : ordres de maintenance, concepteurs ; super-admin : personnel maintenance (Mongo).
class MaintenanceModulePage extends StatefulWidget {
  /// Avec AppBar + retour (ouvert depuis l’écran Conception autonome).
  final bool standalone;

  const MaintenanceModulePage({super.key, this.standalone = false});

  @override
  State<MaintenanceModulePage> createState() => _MaintenanceModulePageState();
}

class _MaintenanceModulePageState extends State<MaintenanceModulePage> {
  static const _bg = Color(0xFF10102B);
  static const _surface = Color(0xFF1D1D38);
  static const _onSurface = Color(0xFFE2DFFF);
  static const _onVariant = Color(0xFFE2BFB0);
  static const _primary = Color(0xFFFF6E00);
  static const _secondary = Color(0xFF75D1FF);

  int get _tabCount => ApiService.isSuperAdmin ? 3 : 2;

  TabBar _tabBar() {
    return TabBar(
      indicatorColor: _primary,
      labelColor: _primary,
      unselectedLabelColor: _onVariant,
      labelStyle: GoogleFonts.spaceGrotesk(fontWeight: FontWeight.bold, fontSize: 11, letterSpacing: 1),
      tabs: ApiService.isSuperAdmin
          ? const [
              Tab(text: 'ORDRES DE MAINTENANCE'),
              Tab(text: 'CONCEPTEURS'),
              Tab(text: 'PERSONNEL MAINT.'),
            ]
          : const [
              Tab(text: 'ORDRES DE MAINTENANCE'),
              Tab(text: 'CONCEPTEURS'),
            ],
    );
  }

  List<Widget> _tabChildren() {
    final base = <Widget>[
      _MaintenanceOrdersTab(
        bg: _bg,
        surface: _surface,
        onSurface: _onSurface,
        onVariant: _onVariant,
        primary: _primary,
        secondary: _secondary,
      ),
      _ConcepteursTab(
        bg: _bg,
        surface: _surface,
        onSurface: _onSurface,
        onVariant: _onVariant,
        primary: _primary,
        secondary: _secondary,
        onRefresh: () => setState(() {}),
      ),
    ];
    if (ApiService.isSuperAdmin) {
      base.add(
        _MaintenancePersonnelTab(
          bg: _bg,
          surface: _surface,
          onSurface: _onSurface,
          onVariant: _onVariant,
          primary: _primary,
          secondary: _secondary,
        ),
      );
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.standalone) {
      return DefaultTabController(
        length: _tabCount,
        key: ValueKey<int>(_tabCount),
        child: Scaffold(
          backgroundColor: _bg,
          appBar: AppBar(
            backgroundColor: _bg,
            foregroundColor: _onSurface,
            elevation: 0,
            title: Text('Maintenance', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(48),
              child: Material(color: _surface, child: _tabBar()),
            ),
          ),
          body: TabBarView(children: _tabChildren()),
        ),
      );
    }

    return DefaultTabController(
      length: _tabCount,
      key: ValueKey<int>(_tabCount),
      child: Container(
        color: _bg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(color: _surface, child: _tabBar()),
            Expanded(child: TabBarView(children: _tabChildren())),
          ],
        ),
      ),
    );
  }
}

class _MaintenanceOrdersTab extends StatefulWidget {
  final Color bg;
  final Color surface;
  final Color onSurface;
  final Color onVariant;
  final Color primary;
  final Color secondary;

  const _MaintenanceOrdersTab({
    required this.bg,
    required this.surface,
    required this.onSurface,
    required this.onVariant,
    required this.primary,
    required this.secondary,
  });

  @override
  State<_MaintenanceOrdersTab> createState() => _MaintenanceOrdersTabState();
}

class _MaintenanceOrdersTabState extends State<_MaintenanceOrdersTab> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = ApiService.getMaintenanceOrders();
  }

  String _statusFr(String? s) {
    switch ((s ?? '').toUpperCase()) {
      case 'PENDING':
        return 'En attente';
      case 'IN_PROGRESS':
        return 'En cours';
      case 'COMPLETED':
        return 'Terminé';
      default:
        return s ?? '—';
    }
  }

  Color _priorityColor(String? p) {
    switch ((p ?? '').toUpperCase()) {
      case 'CRITICAL':
        return const Color(0xFFFFB4AB);
      case 'HIGH':
        return widget.primary;
      case 'LOW':
        return widget.secondary;
      default:
        return widget.onVariant;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: widget.bg,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: Color(0xFFFF6E00)));
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${snap.error}', style: GoogleFonts.spaceGrotesk(color: widget.onVariant), textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => setState(() => _future = ApiService.getMaintenanceOrders()),
                      child: const Text('Réessayer'),
                    ),
                  ],
                ),
              ),
            );
          }
          final rows = snap.data ?? [];
          if (rows.isEmpty) {
            return Center(
              child: Text(
                'Aucun ordre de maintenance enregistré.',
                style: GoogleFonts.inter(color: widget.onVariant),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(24),
            itemCount: rows.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              final r = rows[i];
              final desc = (r['description'] ?? '').toString();
              final machineId = (r['machineId'] ?? '—').toString();
              final companyId = (r['companyId'] ?? '—').toString();
              final st = _statusFr(r['status']?.toString());
              final pr = (r['priority'] ?? 'MEDIUM').toString();
              return Material(
                color: widget.surface,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.build_circle_outlined, color: widget.secondary, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              machineId,
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                color: widget.onSurface,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: _priorityColor(pr).withOpacity(0.15),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              st,
                              style: GoogleFonts.spaceGrotesk(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: _priorityColor(pr),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        desc,
                        style: GoogleFonts.spaceGrotesk(fontSize: 13, color: widget.onVariant, height: 1.35),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Client: $companyId · Priorité: $pr',
                        style: GoogleFonts.spaceGrotesk(fontSize: 11, color: widget.onVariant.withOpacity(0.85)),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ConcepteursTab extends StatefulWidget {
  final Color bg;
  final Color surface;
  final Color onSurface;
  final Color onVariant;
  final Color primary;
  final Color secondary;
  final VoidCallback onRefresh;

  const _ConcepteursTab({
    required this.bg,
    required this.surface,
    required this.onSurface,
    required this.onVariant,
    required this.primary,
    required this.secondary,
    required this.onRefresh,
  });

  @override
  State<_ConcepteursTab> createState() => _ConcepteursTabState();
}

class _ConcepteursTabState extends State<_ConcepteursTab> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = ApiService.getConcepteurs();
  }

  void _reload() {
    setState(() => _future = ApiService.getConcepteurs());
    widget.onRefresh();
  }

  Widget _fabAjouterConcepteur(BuildContext context) {
    return FloatingActionButton.extended(
      onPressed: () async {
        final ok = await Navigator.push<bool>(
          context,
          MaterialPageRoute(builder: (_) => const AddConcepteurPage()),
        );
        if (ok == true && context.mounted) _reload();
      },
      backgroundColor: widget.primary,
      icon: const Icon(Icons.person_add_outlined, color: Colors.white),
      label: Text(
        'AJOUTER CONCEPTEUR',
        style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 11),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: widget.bg,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: Color(0xFFFF6E00)));
          }
          if (snap.hasError) {
            final err = '${snap.error}';
            return Stack(
              children: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(err, style: GoogleFonts.spaceGrotesk(color: widget.onVariant), textAlign: TextAlign.center),
                        if (err.contains('404'))
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              'Route API introuvable : lancez le serveur Node du projet (dossier iot-backend) avec « npm start » — pas predictive-gemini-api.js. Redémarrez après mise à jour.',
                              style: GoogleFonts.spaceGrotesk(fontSize: 11, color: widget.onSurface, height: 1.35),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        const SizedBox(height: 12),
                        TextButton(onPressed: _reload, child: const Text('Réessayer')),
                      ],
                    ),
                  ),
                ),
                if (ApiService.isSuperAdmin)
                  Positioned(
                    right: 24,
                    bottom: 24,
                    child: _fabAjouterConcepteur(context),
                  ),
              ],
            );
          }
          final rows = snap.data ?? [];
          return Stack(
            children: [
              rows.isEmpty
                  ? Center(child: Text('Aucun concepteur.', style: GoogleFonts.inter(color: widget.onVariant)))
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(24, 24, 24, ApiService.isSuperAdmin ? 100 : 24),
                      itemCount: rows.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        final r = rows[i];
                        final id = (r['id'] ?? '').toString();
                        final email = (r['email'] ?? '').toString();
                        final username = (r['username'] ?? '').toString();
                        return Material(
                          color: widget.surface,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: id.isEmpty
                                ? null
                                : () async {
                                    await Navigator.push<void>(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => ConcepteurDetailPage(concepteurId: id),
                                      ),
                                    );
                                    _reload();
                                  },
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: widget.primary.withOpacity(0.2),
                                    child: Text(
                                      username.isNotEmpty ? username[0].toUpperCase() : '?',
                                      style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: widget.primary),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          username,
                                          style: GoogleFonts.inter(
                                            fontWeight: FontWeight.w700,
                                            color: widget.onSurface,
                                            fontSize: 15,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          email,
                                          style: GoogleFonts.spaceGrotesk(fontSize: 12, color: widget.onVariant),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(Icons.chevron_right, color: widget.onVariant.withOpacity(0.5)),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
              if (ApiService.isSuperAdmin)
                Positioned(
                  right: 24,
                  bottom: 24,
                  child: _fabAjouterConcepteur(context),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Liste du personnel maintenance (collection Mongo) — super-admin uniquement.
class _MaintenancePersonnelTab extends StatefulWidget {
  final Color bg;
  final Color surface;
  final Color onSurface;
  final Color onVariant;
  final Color primary;
  final Color secondary;

  const _MaintenancePersonnelTab({
    required this.bg,
    required this.surface,
    required this.onSurface,
    required this.onVariant,
    required this.primary,
    required this.secondary,
  });

  @override
  State<_MaintenancePersonnelTab> createState() => _MaintenancePersonnelTabState();
}

class _MaintenancePersonnelTabState extends State<_MaintenancePersonnelTab> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = ApiService.getMaintenanceAgents();
  }

  void _reload() {
    setState(() => _future = ApiService.getMaintenanceAgents());
  }

  String _machineSummary(Map<String, dynamic> r) {
    final labels = r['machineLabels'];
    if (labels is List && labels.isNotEmpty) {
      return labels.map((e) {
        if (e is Map && e['name'] != null) return e['name'].toString();
        return e.toString();
      }).join(', ');
    }
    final ids = r['machineIds'];
    if (ids is List && ids.isNotEmpty) return '${ids.length} machine(s)';
    return '—';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: widget.bg,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: Color(0xFFFF6E00)));
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${snap.error}',
                      style: GoogleFonts.spaceGrotesk(color: widget.onVariant),
                      textAlign: TextAlign.center,
                    ),
                    TextButton(onPressed: _reload, child: const Text('Réessayer')),
                  ],
                ),
              ),
            );
          }
          final rows = snap.data ?? [];
          return Stack(
            children: [
              rows.isEmpty
                  ? Center(
                      child: Text(
                        'Aucun agent maintenance enregistré.',
                        style: GoogleFonts.inter(color: widget.onVariant),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(24, 24, 24, 100),
                      itemCount: rows.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, i) {
                        final r = rows[i];
                        final fn = (r['firstName'] ?? '').toString();
                        final ln = (r['lastName'] ?? '').toString();
                        final name = '$fn $ln'.trim();
                        final email = (r['email'] ?? '').toString();
                        final client = (r['clientName'] ?? r['clientId'] ?? '—').toString();
                        final loc = (r['location'] ?? '').toString();
                        final addr = (r['address'] ?? '').toString();
                        final mid = (r['maintenanceAgentId'] ?? r['id'] ?? '').toString();
                        return Material(
                          color: widget.surface,
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.badge_outlined, color: widget.secondary, size: 22),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        name.isEmpty ? '—' : name,
                                        style: GoogleFonts.inter(
                                          fontWeight: FontWeight.w700,
                                          color: widget.onSurface,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                    if (mid.isNotEmpty)
                                      Text(
                                        mid,
                                        style: GoogleFonts.spaceGrotesk(
                                          fontSize: 10,
                                          color: widget.onVariant,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(email, style: GoogleFonts.spaceGrotesk(fontSize: 12, color: widget.onVariant)),
                                const SizedBox(height: 10),
                                Text(
                                  'Client: $client',
                                  style: GoogleFonts.spaceGrotesk(fontSize: 12, color: widget.onSurface, height: 1.3),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Machines: ${_machineSummary(r)}',
                                  style: GoogleFonts.spaceGrotesk(fontSize: 12, color: widget.secondary, height: 1.3),
                                ),
                                if (loc.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      'Localisation: $loc',
                                      style: GoogleFonts.spaceGrotesk(fontSize: 11, color: widget.onVariant),
                                    ),
                                  ),
                                if (addr.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      'Adresse: $addr',
                                      style: GoogleFonts.spaceGrotesk(fontSize: 11, color: widget.onVariant),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
              Positioned(
                right: 24,
                bottom: 24,
                child: FloatingActionButton.extended(
                  onPressed: () async {
                    final ok = await Navigator.push<bool>(
                      context,
                      MaterialPageRoute(builder: (_) => const AddMaintenanceAgentPage()),
                    );
                    if (ok == true && context.mounted) _reload();
                  },
                  backgroundColor: widget.primary,
                  icon: const Icon(Icons.person_add_alt_1, color: Colors.white),
                  label: Text(
                    'AJOUTER AGENT',
                    style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 11),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
