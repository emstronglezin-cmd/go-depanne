import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalog.dart';
import '../../core/formatters.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/mission.dart';
import '../../providers/auth_provider.dart';
import '../../services/mission_service.dart';
import '../../widgets/ui.dart';
import '../mission/mission_detail_screen.dart';

class MissionsTab extends StatelessWidget {
  const MissionsTab({super.key, this.technician = false});

  final bool technician;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const SizedBox.shrink();
    final stream = technician
        ? context.read<MissionService>().watchTechnician(user.id)
        : context.read<MissionService>().watchClient(user.id);
    return Scaffold(
      appBar: AppBar(
          title: Text(technician ? 'Mes interventions' : 'Mes demandes')),
      body: StreamBuilder<List<Mission>>(
        stream: stream,
        builder: (context, snap) {
          final items = snap.data ?? const <Mission>[];
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(
                child: CircularProgressIndicator(color: AppColors.forest));
          }
          if (items.isEmpty) {
            return EmptyView(
              title: technician ? 'Pas encore de mission' : 'Aucune demande',
              body: technician
                  ? 'Activez votre disponibilité pour recevoir les demandes proches.'
                  : 'Choisissez un métier depuis l’accueil pour envoyer une demande.',
              icon: Icons.receipt_long_outlined,
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            itemCount: items.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final mission = items[index];
              final service = serviceById(mission.serviceType);
              return GdCard(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => MissionDetailScreen(missionId: mission.id),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(service.icon, color: service.color),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(service.label,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        StatusChip(status: mission.status),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(mission.description,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(formatWhen(mission.createdAt),
                            style: const TextStyle(
                                color: AppColors.muted, fontSize: 12)),
                        const Spacer(),
                        Text(formatFcfa(mission.billablePrice),
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
