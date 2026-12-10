import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../../app/theme/app_theme.dart';
import '../../core/app_config.dart';
import '../../core/catalog.dart';
import '../../core/geo.dart';
import '../../models/mission.dart';
import '../../models/technician_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/mission_service.dart';
import '../../services/technician_service.dart';
import '../../shared/widgets/kit.dart';
import '../missions/mission_flow.dart';
import '../profile/profile_flow.dart';

class ClientShell extends StatefulWidget {
  const ClientShell({super.key});

  @override
  State<ClientShell> createState() => _ClientShellState();
}

class _ClientShellState extends State<ClientShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      const ClientHomePage(),
      const _MissionList(openChat: false),
      const _MissionList(openChat: true),
      const ProfilePage(),
    ];
    return Scaffold(
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Accueil',
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment_rounded),
            label: 'Missions',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble_rounded),
            label: 'Messages',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profil',
          ),
        ],
      ),
    );
  }
}

class ClientHomePage extends StatelessWidget {
  const ClientHomePage({super.key});

  int _rankTech(TechnicianProfile tech) {
    if (tech.isFeatured) return 0;
    if (tech.isPremium) return 1;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final location = context.watch<LocationProvider>();
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          NightHeader(
            title:
                'Bonjour${user == null ? '' : ', ${user.name.split(' ').first}'}',
            subtitle: location.ready
                ? 'Position utilisée pour les dépanneurs proches.'
                : 'Autorisez la localisation pour voir qui est proche.',
            trailing: IconButton(
              onPressed: user == null
                  ? null
                  : () async {
                      final places = context.read<LocationProvider>();
                      await places.refresh(uid: user.id);
                      if (context.mounted && places.error != null) {
                        showNotice(context, places.error!, error: true);
                      }
                    },
              icon: const Icon(Icons.my_location, color: AppColors.emerald),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 108,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              scrollDirection: Axis.horizontal,
              itemCount: serviceCatalog.length,
              separatorBuilder: (context, index) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final service = serviceCatalog[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CreateMissionPage(serviceId: service.id),
                    ),
                  ),
                  child: Container(
                    width: 132,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.paper,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(service.icon, color: AppColors.emeraldDeep),
                        const Spacer(),
                        Text(service.label,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Autour de vous',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const NearbyPage()),
                  ),
                  child: const Text('Carte'),
                ),
              ],
            ),
          ),
          StreamBuilder<List<TechnicianProfile>>(
            stream: context.read<TechnicianService>().watchAvailable(),
            builder: (context, snap) {
              final techs = (snap.data ?? const <TechnicianProfile>[])
                  .where((tech) => tech.hasLocation)
                  .toList()
                ..sort((a, b) {
                  final tierCmp = _rankTech(a).compareTo(_rankTech(b));
                  if (tierCmp != 0) return tierCmp;
                  final left =
                      distanceKm(location.lat, location.lng, a.lat!, a.lng!);
                  final right =
                      distanceKm(location.lat, location.lng, b.lat!, b.lng!);
                  return left.compareTo(right);
                });
              if (techs.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: SoftCard(
                      child:
                          Text('Aucun technicien disponible pour le moment.')),
                );
              }
              return Column(
                children: [
                  for (final tech in techs.take(8))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                      child: _TechTile(
                        tech: tech,
                        originLat: location.lat,
                        originLng: location.lng,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TechTile extends StatelessWidget {
  const _TechTile({
    required this.tech,
    required this.originLat,
    required this.originLng,
  });

  final TechnicianProfile tech;
  final double originLat;
  final double originLng;

  @override
  Widget build(BuildContext context) {
    final distance = tech.hasLocation
        ? distanceKm(originLat, originLng, tech.lat!, tech.lng!)
        : null;
    return SoftCard(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => TechnicianPublicPage(technicianId: tech.id)),
      ),
      child: Row(
        children: [
          PersonAvatar(url: tech.photoUrl, name: tech.name),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(tech.name,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (tech.isFeatured)
                      const StatusPill(label: 'Mis en avant', tone: 'live'),
                    if (tech.isPremium)
                      const StatusPill(label: 'Premium', tone: 'good'),
                  ],
                ),
                Text(
                  tech.services.map((id) => serviceById(id).label).join(' · '),
                  style: const TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          Text(
            formatDistance(distance),
            style: const TextStyle(
                fontWeight: FontWeight.w700, color: AppColors.emeraldDeep),
          ),
        ],
      ),
    );
  }
}

class NearbyPage extends StatelessWidget {
  const NearbyPage({super.key, this.serviceId});

  final String? serviceId;

  @override
  Widget build(BuildContext context) {
    final location = context.watch<LocationProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Autour de vous')),
      body: StreamBuilder<List<TechnicianProfile>>(
        stream: context.read<TechnicianService>().watchAvailable(),
        builder: (context, snap) {
          final techs =
              (snap.data ?? const <TechnicianProfile>[]).where((tech) {
            if (!tech.hasLocation) return false;
            if (serviceId == null) return true;
            return tech.services.contains(serviceId);
          }).toList();
          if (!AppConfig.hasMapsKey) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                const Text(
                  'La liste est réelle. La carte Google s’affiche seulement si une clé Maps est fournie au build.',
                  style: TextStyle(color: AppColors.muted, height: 1.4),
                ),
                const SizedBox(height: 12),
                if (techs.isEmpty)
                  const SoftCard(child: Text('Aucun technicien disponible.'))
                else
                  for (final tech in techs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _TechTile(
                        tech: tech,
                        originLat: location.lat,
                        originLng: location.lng,
                      ),
                    ),
              ],
            );
          }
          return GoogleMap(
            initialCameraPosition: CameraPosition(
                target: LatLng(location.lat, location.lng), zoom: 12),
            myLocationEnabled: location.ready,
            markers: {
              for (final tech in techs)
                Marker(
                  markerId: MarkerId(tech.id),
                  position: LatLng(tech.lat!, tech.lng!),
                  infoWindow: InfoWindow(title: tech.name),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) =>
                            TechnicianPublicPage(technicianId: tech.id)),
                  ),
                ),
            },
          );
        },
      ),
    );
  }
}

class TechnicianPublicPage extends StatelessWidget {
  const TechnicianPublicPage({super.key, required this.technicianId});

  final String technicianId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profil dépanneur')),
      body: StreamBuilder(
        stream: context.read<TechnicianService>().watch(technicianId),
        builder: (context, snap) {
          final tech = snap.data;
          if (tech == null) return const LoadingCenter();
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Row(
                children: [
                  PersonAvatar(url: tech.photoUrl, name: tech.name, radius: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tech.name,
                            style: const TextStyle(
                                fontSize: 22, fontWeight: FontWeight.w700)),
                        Text(tech.city,
                            style: const TextStyle(color: AppColors.muted)),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            StatusPill(
                              label: tech.verified
                                  ? 'Vérifié · ${tech.rating.toStringAsFixed(1)} (${tech.reviewCount})'
                                  : 'Non vérifié',
                              tone: tech.verified ? 'good' : 'warn',
                            ),
                            if (tech.isPremium)
                              const StatusPill(label: 'Premium', tone: 'good'),
                            if (tech.isFeatured)
                              const StatusPill(
                                  label: 'Mis en avant', tone: 'live'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                  tech.services.map((id) => serviceById(id).label).join(' · ')),
              if (tech.bio.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(tech.bio, style: const TextStyle(height: 1.4)),
              ],
              const SizedBox(height: 8),
              PriceLabel(tech.indicativePrice),
              const SizedBox(height: 16),
              PrimaryButton(
                label: 'Demander une intervention',
                onPressed: tech.services.isEmpty
                    ? null
                    : () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CreateMissionPage(
                              serviceId: tech.services.first,
                              technicianId: tech.id,
                            ),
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

class _MissionList extends StatelessWidget {
  const _MissionList({required this.openChat});

  final bool openChat;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const Scaffold(body: LoadingCenter());
    return Scaffold(
      appBar: AppBar(title: Text(openChat ? 'Messages' : 'Missions')),
      body: StreamBuilder<List<Mission>>(
        stream: context.read<MissionService>().watchClient(user.id),
        builder: (context, snap) {
          final items = (snap.data ?? const <Mission>[]).where((mission) {
            if (!openChat) return true;
            return mission.technicianId != null && mission.status != 'pending';
          }).toList();
          if (items.isEmpty) {
            return EmptyState(
              title: openChat ? 'Aucune conversation' : 'Aucune mission',
              body: openChat
                  ? 'Le chat s’ouvre après qu’un technicien a accepté.'
                  : 'Choisissez un métier depuis l’accueil pour créer une demande.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            itemCount: items.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final mission = items[index];
              return SoftCard(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => openChat
                        ? ChatPage(missionId: mission.id)
                        : MissionDetailPage(missionId: mission.id),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      serviceById(mission.serviceType).label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(mission.description,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 6),
                    StatusPill(
                      label: missionStatusLabel(mission.status),
                      tone: mission.isActive ? 'live' : 'neutral',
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
