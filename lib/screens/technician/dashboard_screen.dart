import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalog.dart';
import '../../core/geo.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/mission.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/mission_service.dart';
import '../../services/technician_service.dart';
import '../../widgets/ui.dart';
import '../mission/mission_detail_screen.dart';
import 'documents_screen.dart';
import 'premium_screen.dart';
import 'zone_screen.dart';

class TechnicianDashboard extends StatelessWidget {
  const TechnicianDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const SizedBox.shrink();
    final location = context.watch<LocationProvider>();
    return Scaffold(
      body: SafeArea(
        child: StreamBuilder(
          stream: context.read<TechnicianService>().watch(user.id),
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
              return const Center(
                  child: CircularProgressIndicator(color: AppColors.forest));
            }
            final tech = snap.data;
            if (tech == null) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Votre dossier métier n’est pas encore créé. Ouvrez le profil et enregistrez vos métiers.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              children: [
                Text(tech.name,
                    style: const TextStyle(
                        fontSize: 28, fontWeight: FontWeight.w700)),
                Text(tech.city, style: const TextStyle(color: AppColors.muted)),
                const SizedBox(height: 16),
                if (!tech.verified)
                  GdCard(
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const DocumentsScreen())),
                    child: Row(
                      children: [
                        Icon(
                          tech.verificationStatus == 'rejected'
                              ? Icons.error_outline
                              : Icons.badge_outlined,
                          color: AppColors.goldDeep,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            tech.verificationStatus == 'rejected'
                                ? 'Dossier refusé. ${tech.rejectionNote ?? 'Renvoyez une pièce lisible.'}'
                                : 'Compte en attente de validation. Envoyez votre pièce d’identité pour recevoir des missions.',
                            style: const TextStyle(height: 1.35),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                GdCard(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Disponibilité',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              tech.available
                                  ? 'Vous recevez les demandes proches.'
                                  : 'Vous êtes hors ligne.',
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: tech.available,
                        activeThumbColor: AppColors.forest,
                        onChanged: tech.verified
                            ? (v) => context
                                .read<TechnicianService>()
                                .setAvailability(user.id, v)
                            : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                        child: _Stat(
                            label: 'Revenus',
                            value: formatFcfa(tech.totalEarnings))),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _Stat(
                            label: 'Commission due',
                            value: formatFcfa(tech.commissionDue))),
                  ],
                ),
                const SizedBox(height: 16),
                const SectionTitle('Demandes ouvertes'),
                const SizedBox(height: 8),
                StreamBuilder<List<Mission>>(
                  stream: context.read<MissionService>().watchOpenBroadcasts(),
                  builder: (context, missionSnap) {
                    final mine = context.read<AuthProvider>().user?.id;
                    final items =
                        (missionSnap.data ?? const <Mission>[]).where((m) {
                      if (m.technicianId != null && m.technicianId != mine) {
                        return false;
                      }
                      if (!tech.services.contains(m.serviceType)) return false;
                      if (!tech.hasLocation) return m.technicianId == mine;
                      final km = distanceKm(tech.lat!, tech.lng!, m.lat, m.lng);
                      return km <= tech.zoneRadiusKm || m.technicianId == mine;
                    }).toList();
                    if (items.isEmpty) {
                      return const GdCard(
                        child: Text(
                            'Aucune demande dans votre zone pour le moment.'),
                      );
                    }
                    return Column(
                      children: [
                        for (final mission in items.take(8))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: GdCard(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => MissionDetailScreen(
                                        missionId: mission.id)),
                              ),
                              child: Row(
                                children: [
                                  Icon(serviceById(mission.serviceType).icon,
                                      color: AppColors.forest),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                            serviceById(mission.serviceType)
                                                .label,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700)),
                                        Text(
                                          mission.description,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              color: AppColors.muted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(formatFcfa(mission.indicativePrice),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                GdButton(
                  label: 'Zone d’intervention',
                  secondary: true,
                  icon: Icons.radar_rounded,
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const ZoneScreen())),
                ),
                const SizedBox(height: 8),
                GdButton(
                  label:
                      tech.isPremium ? 'Compte premium actif' : 'Mise en avant',
                  secondary: true,
                  icon: Icons.bolt_rounded,
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const PremiumScreen())),
                ),
                if (location.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(location.error!,
                        style: const TextStyle(color: AppColors.danger)),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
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
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
