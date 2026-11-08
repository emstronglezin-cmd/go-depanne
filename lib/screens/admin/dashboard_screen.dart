import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/mission.dart';
import '../../services/admin_service.dart';
import '../../widgets/ui.dart';
import '../mission/mission_detail_screen.dart';

class AdminDashboard extends StatelessWidget {
  const AdminDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    final admin = context.read<AdminService>();
    return Scaffold(
      appBar: AppBar(title: const Text('Tableau de bord')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          StreamBuilder<Map<String, dynamic>>(
            stream: admin.watchStats(),
            builder: (context, snap) {
              final stats = snap.data ?? {};
              final missions = (stats['missionsCount'] as num?)?.toInt() ?? 0;
              final revenue = (stats['revenueXof'] as num?)?.toInt() ?? 0;
              final users = (stats['usersCount'] as num?)?.toInt() ?? 0;
              final active = (stats['activeTechnicians'] as num?)?.toInt() ?? 0;
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: _Metric('Missions', '$missions')),
                      const SizedBox(width: 10),
                      Expanded(child: _Metric('Revenus', formatFcfa(revenue))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _Metric('Comptes', '$users')),
                      const SizedBox(width: 10),
                      Expanded(child: _Metric('Dépanneurs actifs', '$active')),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          const SectionTitle('Dernières missions'),
          const SizedBox(height: 8),
          StreamBuilder<List<Mission>>(
            stream: admin.watchMissions(),
            builder: (context, snap) {
              final items = snap.data ?? const <Mission>[];
              if (items.isEmpty) {
                return const Text('Aucune mission pour le moment.');
              }
              return Column(
                children: [
                  for (final mission in items.take(12))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GdCard(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) =>
                                  MissionDetailScreen(missionId: mission.id)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                                child: Text(mission.clientName,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700))),
                            StatusChip(status: mission.status),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          const Text(
            'Les totaux viennent du document stats/global, mis à jour par les fonctions. Ils ne sont pas calculés par le téléphone.',
            style:
                TextStyle(color: AppColors.muted, fontSize: 12, height: 1.35),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return GdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          const SizedBox(height: 6),
          Text(value,
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
