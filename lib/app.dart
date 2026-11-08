import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/theme.dart';
import 'providers/auth_provider.dart';
import 'screens/admin/admin_shell.dart';
import 'screens/auth/complete_profile_screen.dart';
import 'screens/auth/welcome_screen.dart';
import 'screens/client/client_shell.dart';
import 'screens/mission/mission_detail_screen.dart';
import 'screens/setup/setup_screen.dart';
import 'screens/technician/technician_shell.dart';
import 'services/notification_service.dart';

class GoDepanneApp extends StatefulWidget {
  const GoDepanneApp({super.key});

  @override
  State<GoDepanneApp> createState() => _GoDepanneAppState();
}

class _GoDepanneAppState extends State<GoDepanneApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  NotificationService? _notifications;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    if (auth.firebaseReady) {
      _notifications = NotificationService();
      _notifications!.opened().listen(_openFromMessage);
    }
  }

  void _openFromMessage(RemoteMessage message) {
    final id = message.data['missionId'];
    if (id is String && id.isNotEmpty) {
      _navigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => MissionDetailScreen(missionId: id)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'Go Dépanne',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: const _Gate(),
    );
  }
}

class _Gate extends StatelessWidget {
  const _Gate();

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.firebaseReady) return const SetupScreen();
    if (auth.loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: AppColors.forest)),
      );
    }
    if (auth.user == null && auth.needsProfile) {
      return const CompleteProfileScreen();
    }
    final user = auth.user;
    if (user == null) return const WelcomeScreen();
    if (user.blocked) {
      return const _BlockedScreen();
    }
    if (auth.pendingMissionId != null) {
      final id = auth.pendingMissionId!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        auth.consumeMissionDeepLink();
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => MissionDetailScreen(missionId: id)),
        );
      });
    }
    if (user.isAdmin) return const AdminShell();
    if (user.isTechnician) return const TechnicianShell();
    return const ClientShell();
  }
}

class _BlockedScreen extends StatelessWidget {
  const _BlockedScreen();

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
                'Ce compte a été bloqué par l’administration Go Dépanne. Écrivez à support@godepanne.bf si vous pensez qu’il s’agit d’une erreur.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: 24),
              TextButton(
                onPressed: () => context.read<AuthProvider>().signOut(),
                child: const Text('Se déconnecter'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
