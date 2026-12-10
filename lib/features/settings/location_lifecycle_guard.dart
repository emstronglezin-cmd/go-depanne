import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/location_tracking_policy.dart';
import '../../services/mission_service.dart';

/// Coupe la géolocalisation dès que l'application quitte le premier plan.
///
/// Sans consentement explicite pour une mission en cours, aucune position n'est
/// demandée ni transmise en arrière-plan : la permission « toujours » n'est donc
/// jamais sollicitée par surprise.
class LocationLifecycleGuard extends StatefulWidget {
  const LocationLifecycleGuard({super.key, required this.child});

  final Widget child;

  @override
  State<LocationLifecycleGuard> createState() => _LocationLifecycleGuardState();
}

class _LocationLifecycleGuardState extends State<LocationLifecycleGuard>
    with
        BackgroundLocationPause<LocationLifecycleGuard>,
        WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncPolicy());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      onLifecycleState(state);

  @override
  bool get allowBackgroundTracking {
    final places = context.read<LocationProvider>();
    return LocationTrackingPolicy(
      userId: context.read<AuthProvider>().user?.id ?? '',
      ongoingMissionIds:
          places.hasOngoingMission ? const {'mission-active'} : const {},
      consented: places.backgroundConsented,
    ).backgroundAllowed;
  }

  /// Recalcule `hasOngoingMission` à partir des missions visibles.
  Future<void> _syncPolicy() async {
    if (!mounted) return;
    final user = context.read<AuthProvider>().user;
    if (user == null) return;
    final places = context.read<LocationProvider>();
    final missions = context.read<MissionService>();
    await places.loadConsent(user.id);
    final stream = user.isTechnician
        ? missions.watchTechnician(user.id)
        : missions.watchClient(user.id);
    final active = (await stream.first).where((m) => m.isActive).toList();
    if (!mounted) return;
    places.hasOngoingMission = active.isNotEmpty;
    if (!places.backgroundTrackingAllowed) places.resume();
  }

  @override
  void onPauseTracking() => context.read<LocationProvider>().suspend();

  @override
  void onResumeTracking() => context.read<LocationProvider>().resume();

  @override
  Widget build(BuildContext context) => widget.child;
}
