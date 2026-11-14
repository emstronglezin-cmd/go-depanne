import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/app_theme.dart';
import '../../core/app_config.dart';
import '../../core/catalog.dart';
import '../../core/formatters.dart';
import '../../core/money.dart';
import '../../models/mission.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/functions_client.dart';
import '../../services/mission_service.dart';
import '../../services/technician_service.dart';
import '../../shared/widgets/kit.dart';
import '../missions/mission_flow.dart';
import '../payments/payment_flow.dart';
import '../profile/profile_flow.dart';
import '../verification/documents_page.dart';

class TechnicianShell extends StatefulWidget {
  const TechnicianShell({super.key});

  @override
  State<TechnicianShell> createState() => _TechnicianShellState();
}

class _TechnicianShellState extends State<TechnicianShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = const [
      TechnicianHomePage(),
      TechnicianJobsPage(),
      EarningsPage(),
      ProfilePage(),
    ];
    return Scaffold(
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Accueil'),
          NavigationDestination(icon: Icon(Icons.assignment_outlined), selectedIcon: Icon(Icons.assignment_rounded), label: 'Missions'),
          NavigationDestination(icon: Icon(Icons.payments_outlined), selectedIcon: Icon(Icons.payments_rounded), label: 'Revenus'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person_rounded), label: 'Profil'),
        ],
      ),
    );
  }
}

class TechnicianHomePage extends StatelessWidget {
  const TechnicianHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const Scaffold(body: LoadingCenter());
    return Scaffold(
      body: StreamBuilder(
        stream: context.read<TechnicianService>().watch(user.id),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
            return const LoadingCenter();
          }
          final tech = snap.data;
          if (tech == null) {
            return const EmptyState(
              title: 'Dossier incomplet',
              body: 'Ouvrez le profil et enregistrez vos métiers.',
            );
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              NightHeader(
                title: tech.available ? 'Disponible' : 'Indisponible',
                subtitle: tech.verified
                    ? 'Les demandes ouvertes de vos métiers apparaissent ici.'
                    : 'Votre dossier doit être validé avant d’accepter une mission.',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Column(
                  children: [
                    SoftCard(
                      child: Column(
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Disponible pour des missions'),
                            value: tech.available,
                            onChanged: (value) async {
                              final technicians = context.read<TechnicianService>();
                              try {
                                await technicians.setAvailability(user.id, value);
                              } catch (e) {
                                if (context.mounted) showNotice(context, '$e', error: true);
                              }
                            },
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text('Rayon d’intervention : ${tech.zoneRadiusKm.round()} km'),
                          ),
                          Slider(
                            value: tech.zoneRadiusKm.clamp(1, 80).toDouble(),
                            min: 1,
                            max: 80,
                            onChanged: (value) {},
                            onChangeEnd: (value) async {
                              if (tech.lat == null || tech.lng == null) {
                                if (context.mounted) {
                                  showNotice(context, 'Mettez d’abord à jour votre position.', error: true);
                                }
                                return;
                              }
                              final technicians = context.read<TechnicianService>();
                              try {
                                await technicians.updateZone(
                                  uid: user.id,
                                  radiusKm: value,
                                  lat: tech.lat!,
                                  lng: tech.lng!,
                                  city: tech.city,
                                );
                              } catch (e) {
                                if (context.mounted) showNotice(context, '$e', error: true);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    PrimaryButton(
                      label: 'Mettre à jour ma position',
                      secondary: true,
                      icon: Icons.my_location,
                      onPressed: () async {
                        final places = context.read<LocationProvider>();
                        await places.refresh(uid: user.id);
                        if (!context.mounted) return;
                        if (places.error != null) {
                          showNotice(context, places.error!, error: true);
                          return;
                        }
                        final technicians = context.read<TechnicianService>();
                        try {
                          await technicians.updateZone(
                            uid: user.id,
                            radiusKm: tech.zoneRadiusKm,
                            lat: places.lat,
                            lng: places.lng,
                            city: places.city,
                          );
                          if (context.mounted) showNotice(context, 'Zone mise à jour.');
                        } catch (e) {
                          if (context.mounted) showNotice(context, '$e', error: true);
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    PrimaryButton(
                      label: 'Documents de vérification',
                      secondary: true,
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DocumentsPage())),
                    ),
                    const SizedBox(height: 16),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Demandes ouvertes', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
              StreamBuilder<List<Mission>>(
                stream: context.read<MissionService>().watchOpenBroadcasts(),
                builder: (context, missionSnap) {
                  final items = (missionSnap.data ?? const <Mission>[])
                      .where((mission) => tech.services.contains(mission.serviceType))
                      .toList();
                  if (items.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(20),
                      child: SoftCard(child: Text('Aucune demande compatible pour le moment.')),
                    );
                  }
                  return Column(
                    children: [
                      for (final mission in items)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                          child: _JobCard(mission: mission),
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class TechnicianJobsPage extends StatelessWidget {
  const TechnicianJobsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const Scaffold(body: LoadingCenter());
    return Scaffold(
      appBar: AppBar(title: const Text('Mes missions')),
      body: StreamBuilder<List<Mission>>(
        stream: context.read<MissionService>().watchTechnician(user.id),
        builder: (context, snap) {
          final items = snap.data ?? const <Mission>[];
          if (items.isEmpty) {
            return const EmptyState(
              title: 'Aucune mission assignée',
              body: 'Les missions que vous acceptez apparaîtront ici, avec leur historique.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            itemCount: items.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) => _JobCard(mission: items[index]),
          );
        },
      ),
    );
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.mission});

  final Mission mission;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => MissionDetailPage(missionId: mission.id)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(serviceById(mission.serviceType).label, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(mission.description, maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 6),
          Text(formatWhen(mission.createdAt), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          const SizedBox(height: 8),
          StatusPill(label: missionStatusLabel(mission.status), tone: mission.isActive ? 'live' : 'neutral'),
        ],
      ),
    );
  }
}

class EarningsPage extends StatelessWidget {
  const EarningsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const Scaffold(body: LoadingCenter());
    return Scaffold(
      appBar: AppBar(title: const Text('Revenus')),
      body: StreamBuilder(
        stream: context.read<TechnicianService>().watch(user.id),
        builder: (context, techSnap) {
          final tech = techSnap.data;
          return StreamBuilder<List<Mission>>(
            stream: context.read<MissionService>().watchTechnician(user.id),
            builder: (context, snap) {
              final done = (snap.data ?? const <Mission>[]).where((mission) => mission.status == 'completed').toList();
              final sum = done.fold<int>(0, (total, mission) => total + mission.billablePrice);
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  SoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Encaissé sur les missions terminées', style: TextStyle(color: AppColors.muted)),
                        PriceLabel(tech?.totalEarnings ?? sum, size: 30),
                        Text('Commission due : ${formatFcfa(tech?.commissionDue ?? 0)}'),
                      ],
                    ),
                  ),
                  if ((tech?.commissionDue ?? 0) > 0) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'La commission est calculée par le serveur. Le paiement ne sera confirmé qu’après vérification SasPay.',
                      style: TextStyle(color: AppColors.muted, height: 1.35),
                    ),
                    const SizedBox(height: 8),
                    PrimaryButton(
                      label: 'Payer la commission',
                      onPressed: done.isEmpty
                          ? null
                          : () {
                              final due = done.where((mission) => mission.paymentStatus == 'cash' && !mission.commissionPaid);
                              final target = due.isEmpty ? done.first : due.first;
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => PaymentPage(missionId: target.id, kind: 'commission'),
                                ),
                              );
                            },
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (done.isEmpty)
                    const SoftCard(child: Text('Aucun revenu enregistré.'))
                  else
                    for (final mission in done)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SoftCard(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => MissionDetailPage(missionId: mission.id)),
                          ),
                          child: Row(
                            children: [
                              Expanded(child: Text(serviceById(mission.serviceType).label)),
                              Text(formatFcfa(mission.billablePrice), style: const TextStyle(fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                      ),
                  const SizedBox(height: 8),
                  PrimaryButton(
                    label: 'Visibilité',
                    secondary: true,
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VisibilityPage())),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class VisibilityPage extends StatelessWidget {
  const VisibilityPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Visibilité')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Les options numériques passent par le store, sauf si le serveur autorise explicitement SasPay pour ces packs.',
            style: TextStyle(color: AppColors.muted, height: 1.4),
          ),
          const SizedBox(height: 16),
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Premium 30 jours', style: TextStyle(fontWeight: FontWeight.w700)),
                Text(formatFcfa(AppConfig.premiumPrice)),
                const SizedBox(height: 8),
                PrimaryButton(label: 'Demander Premium', onPressed: () => _buy(context, 'subscription')),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Mise en avant 7 jours', style: TextStyle(fontWeight: FontWeight.w700)),
                Text(formatFcfa(AppConfig.boostPrice)),
                const SizedBox(height: 8),
                PrimaryButton(label: 'Demander la mise en avant', secondary: true, onPressed: () => _buy(context, 'boost')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _buy(BuildContext context, String type) async {
    final functions = context.read<FunctionsClient>();
    try {
      final data = await functions.call('createPayment', {'type': type, 'method': 'checkout'});
      final url = data['checkoutUrl'] as String? ?? '';
      if (!context.mounted) return;
      if (url.isEmpty) {
        showNotice(context, 'Le serveur n’a pas ouvert de paiement. Aucun achat n’est marqué comme réussi.');
        return;
      }
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (context.mounted) {
        showNotice(context, 'Page ouverte. Le pack ne sera actif qu’après confirmation serveur.');
      }
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
  }
}
