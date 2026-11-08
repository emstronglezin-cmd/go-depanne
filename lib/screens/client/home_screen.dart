import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalog.dart';
import '../../core/geo.dart';
import '../../core/theme.dart';
import '../../models/technician_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/mission_service.dart';
import '../../services/technician_service.dart';
import '../../widgets/ui.dart';
import '../mission/create_request_screen.dart';
import '../mission/mission_detail_screen.dart';
import 'technician_profile_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final location = context.watch<LocationProvider>();
    final first = (user?.name ?? 'vous').split(' ').first;
    return Scaffold(
      body: SafeArea(
        child: StreamBuilder(
          stream: user == null
              ? null
              : context.read<MissionService>().watchClient(user.id),
          builder: (context, missionSnap) {
            final active = (missionSnap.data ?? const [])
                .where((m) => m.isActive || m.isOpen)
                .toList();
            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                      decoration: BoxDecoration(
                        color: AppColors.forestDeep,
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bonjour $first',
                            style: const TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Qui doit passer ?',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 28,
                                fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.location_on_outlined,
                                    color: AppColors.gold, size: 18),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    location.ready
                                        ? (location.address ?? location.city)
                                        : location.loading
                                            ? 'Localisation…'
                                            : location.city,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600),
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
                if (active.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                      child: GdCard(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                MissionDetailScreen(missionId: active.first.id),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.timelapse_rounded,
                                color: AppColors.goldDeep),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Demande en cours',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700)),
                                  Text(
                                    serviceById(active.first.serviceType).label,
                                    style:
                                        const TextStyle(color: AppColors.muted),
                                  ),
                                ],
                              ),
                            ),
                            StatusChip(status: active.first.status),
                          ],
                        ),
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 20, 20, 8),
                    child: SectionTitle('Quel dépannage ?'),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 1.15,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final service = serviceCatalog[index];
                        return ServiceTile(
                          service: service,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  CreateRequestScreen(serviceId: service.id),
                            ),
                          ),
                        );
                      },
                      childCount: serviceCatalog.length,
                    ),
                  ),
                ),
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 22, 20, 8),
                    child: SectionTitle('Dépanneurs disponibles'),
                  ),
                ),
                SliverToBoxAdapter(
                  child: StreamBuilder<List<TechnicianProfile>>(
                    stream: context.read<TechnicianService>().watchAvailable(),
                    builder: (context, snap) {
                      final all = snap.data ?? const <TechnicianProfile>[];
                      final ranked = [...all]..sort((a, b) {
                          final da = a.hasLocation
                              ? distanceKm(
                                  location.lat, location.lng, a.lat!, a.lng!)
                              : 9999.0;
                          final db = b.hasLocation
                              ? distanceKm(
                                  location.lat, location.lng, b.lat!, b.lng!)
                              : 9999.0;
                          if (a.isFeatured != b.isFeatured) {
                            return a.isFeatured ? -1 : 1;
                          }
                          return da.compareTo(db);
                        });
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                              child: CircularProgressIndicator(
                                  color: AppColors.forest)),
                        );
                      }
                      if (ranked.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 20),
                          child: GdCard(
                            child: Text(
                              'Aucun dépanneur disponible pour le moment. Vous pouvez quand même envoyer une demande : elle sera proposée dès qu’un professionnel se connecte.',
                              style: TextStyle(height: 1.4),
                            ),
                          ),
                        );
                      }
                      return Column(
                        children: [
                          for (final tech in ranked.take(6))
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                              child: TechnicianCard(
                                profile: tech,
                                distanceKm: tech.hasLocation
                                    ? distanceKm(location.lat, location.lng,
                                        tech.lat!, tech.lng!)
                                    : null,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => TechnicianProfileScreen(
                                        technicianId: tech.id),
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(height: 24),
                        ],
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
