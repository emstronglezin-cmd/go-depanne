import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app/theme/app_theme.dart';
import 'core/backend_gate.dart';
import 'core/local_backend_scope.dart';
import 'features/admin/admin_space.dart';
import 'features/authentication/auth_flow.dart';
import 'features/client/client_space.dart';
import 'features/missions/mission_flow.dart';
import 'features/settings/backend_unavailable_page.dart';
import 'features/settings/location_lifecycle_guard.dart';
import 'features/settings/legal_page.dart';
import 'features/settings/maintenance_page.dart';
import 'features/technician/technician_space.dart';
import 'models/app_notice.dart';
import 'models/app_settings.dart';
import 'models/app_user.dart';
import 'models/monetization_settings.dart';
import 'providers/auth_provider.dart';
import 'services/admin_service.dart';
import 'services/notification_service.dart';
import 'services/technician_service.dart';
import 'shared/widgets/kit.dart';

class GoDepanneApp extends StatefulWidget {
  const GoDepanneApp({super.key});

  @override
  State<GoDepanneApp> createState() => _GoDepanneAppState();
}

class _GoDepanneAppState extends State<GoDepanneApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  NotificationService? _notifications;
  StreamSubscription<AppNotice>? _noticeSub;
  StreamSubscription<String>? _openedSub;
  StreamSubscription<AppNotice>? _foregroundSub;
  String? _startedFor;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    if (auth.backendReady && !LocalBackendScope.isInstalled) {
      _notifications = context.read<NotificationService>();
      _noticeSub = _notifications!.incoming().listen(_showNotice);
      _foregroundSub = _notifications!.foregroundMessages.listen(_showNotice);
      // Tap sur une notification : application fermée, en arrière-plan ou ouverte.
      _openedSub = _notifications!.openedMissions.listen(_openMission);
      auth.addListener(_syncPushForUser);
      _syncPushForUser();
    }
  }

  /// Demande la permission push **après la connexion**, jamais au premier écran.
  void _syncPushForUser() {
    final auth = context.read<AuthProvider>();
    final uid = auth.user?.id;
    if (uid == null) {
      if (_startedFor != null) {
        _startedFor = null;
        unawaited(_notifications?.stop() ?? Future<void>.value());
      }
      return;
    }
    if (_startedFor == uid) return;
    _startedFor = uid;
    unawaited(_notifications?.startForUser(uid) ?? Future<void>.value());
  }

  void _openMission(String missionId) {
    _navigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => MissionDetailPage(missionId: missionId),
      ),
    );
  }

  @override
  void dispose() {
    _noticeSub?.cancel();
    _openedSub?.cancel();
    _foregroundSub?.cancel();
    context.read<AuthProvider>().removeListener(_syncPushForUser);
    _notifications?.dispose();
    super.dispose();
  }

  void _showNotice(AppNotice notice) {
    final messenger = _messengerKey.currentState;
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(notice.title),
        action: notice.missionId == null
            ? null
            : SnackBarAction(
                label: 'Ouvrir',
                onPressed: () {
                  _navigatorKey.currentState?.push(
                    MaterialPageRoute(
                      builder: (_) =>
                          MissionDetailPage(missionId: notice.missionId!),
                    ),
                  );
                },
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _messengerKey,
      title: 'Go Dépanne',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home:
          const ServerGate(child: LocationLifecycleGuard(child: SessionGate())),
    );
  }
}

/// Bloque l'application quand le serveur est nécessaire mais injoignable.
///
/// En production, aucun écran de données n'est affiché sans backend : c'est ce
/// qui garantit qu'aucune opération réelle ne bascule en local.
class ServerGate extends StatelessWidget {
  const ServerGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final env = LocalBackendScope.env;
    if (LocalBackendScope.isInstalled) return child;
    if (env.isProduction && !BackendGate.ready) {
      return BackendUnavailablePage(
        onRetry: () async {
          await retrySupabaseStartup();
        },
      );
    }
    return child;
  }
}

class SessionGate extends StatelessWidget {
  const SessionGate({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (auth.loading) {
      return const Scaffold(
          backgroundColor: AppColors.night, body: LoadingCenter());
    }
    if (auth.user == null && auth.needsProfile)
      return const CompleteProfilePage();
    final user = auth.user;
    if (user == null) return const WelcomePage();
    if (user.blocked) return const _BlockedPage();
    if (auth.pendingMissionId != null) {
      final id = auth.pendingMissionId!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        auth.consumeMissionDeepLink();
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => MissionDetailPage(missionId: id)),
        );
      });
    }
    Widget home = StreamBuilder<MonetizationSettings>(
      stream: context.read<TechnicianService>().watchSettings(),
      initialData: const MonetizationSettings(),
      builder: (context, snapshot) {
        final settings = snapshot.data ?? const MonetizationSettings();
        if (user.cguVersionAccepted != settings.cguVersion) {
          return CguConsentGate(user: user, settings: settings);
        }
        if (user.isAdmin) return const AdminShell();
        if (user.isTechnician) return const TechnicianShell();
        return const ClientShell();
      },
    );
    // L'administration traverse la maintenance ; tous les autres comptes
    // voient l'écran d'information tant que le mode est actif.
    if (!user.isAdmin) {
      home = MaintenanceGate(user: user, child: home);
    }
    return home;
  }
}

/// Affiche l'écran de maintenance aux comptes non-admin tant que le mode est
/// actif. Ce n'est pas une frontière de sécurité (les règles RLS du serveur le
/// restent) : un écran d'information alimenté par le flux `app_settings`, qui
/// disparaît dès que l'administration désactive le mode.
class MaintenanceGate extends StatelessWidget {
  const MaintenanceGate({super.key, required this.user, required this.child});

  final AppUser user;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppSettings>(
      stream: LocalBackendScope.isInstalled
          ? const Stream<AppSettings>.empty()
          : context.read<AdminService>().watchAppSettings(),
      initialData: AppSettings.off,
      builder: (context, snapshot) {
        final settings = snapshot.data ?? AppSettings.off;
        if (settings.maintenanceEnabled) {
          return MaintenancePage(message: settings.maintenanceMessage);
        }
        return child;
      },
    );
  }
}

class _BlockedPage extends StatelessWidget {
  const _BlockedPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.block_rounded,
                  size: 48, color: AppColors.danger),
              const SizedBox(height: 16),
              const Text(
                'Compte suspendu',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'Ce compte a été bloqué. Écrivez à support@godepanne.bf si vous pensez qu’il s’agit d’une erreur.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: 24),
              PrimaryButton(
                label: 'Se déconnecter',
                onPressed: () => context.read<AuthProvider>().signOut(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
