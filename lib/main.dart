import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide FunctionsClient;

import 'app.dart';
import 'core/app_env.dart';
import 'core/backend_gate.dart';
import 'core/local_backend_scope.dart';
import 'core/pending_actions.dart';
import 'core/supabase_config.dart';
import 'providers/auth_provider.dart';
import 'providers/location_provider.dart';
import 'services/admin_service.dart';
import 'services/auth_service.dart';
import 'services/functions_client.dart';
import 'services/mission_service.dart';
import 'services/notification_service.dart';
import 'services/storage_service.dart';
import 'services/technician_service.dart';

/// Démarrage choisi explicitement au build :
/// `--dart-define=USE_LOCAL_BACKEND=true` (refusé en production).
const _forceLocalBackend = bool.fromEnvironment('USE_LOCAL_BACKEND');

final _pendingActions = PendingActionsQueue();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = _friendlyError;

  final env = AppEnv.current;
  LocalBackendScope.env = env;

  final bootstrap = await BackendBootstrap.run(env: env);
  // Firebase doit être prêt avant runApp pour recevoir un tap « app fermée ».
  await NotificationService.initializeFirebase();
  runApp(GoDepanneRoot(bootstrap: bootstrap));
}

/// Prépare le backend : magasin local explicitement demandé, ou Supabase.
///
/// Aucune bascule silencieuse : un échec Supabase n'active jamais le mode local.
/// En production, une configuration incomplète lève [ConfigError] et le
/// démarrage s'arrête.
class BackendBootstrap {
  BackendBootstrap._(
      {required this.env, required this.usingLocal, this.failure});

  final AppEnv env;
  final bool usingLocal;
  final String? failure;

  bool get serverReady => BackendGate.serverReady;

  static Future<BackendBootstrap> run({required AppEnv env}) async {
    BackendGate.reset();
    await _pendingActions.load();

    if (env.isProduction && _forceLocalBackend) {
      throw ConfigError(
        'USE_LOCAL_BACKEND est interdit en production : le build doit joindre Supabase.',
      );
    }

    final config = SupabaseConfig(
      url: const String.fromEnvironment('SUPABASE_URL').trim(),
      publishableKey:
          const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY').trim(),
      env: env,
    );
    config.validate();

    final wantsLocal =
        env.allowsLocalBackend && (_forceLocalBackend || !config.isConfigured);
    if (wantsLocal) {
      await LocalBackendScope.install();
      BackendGate.markLocal();
      debugPrint(
          '[GoDépanne] backend local de développement (env: ${env.name})');
      return BackendBootstrap._(env: env, usingLocal: true);
    }

    try {
      await Supabase.initialize(
        url: config.url,
        publishableKey: config.publishableKey,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
      );
      BackendGate.markReady();
      return BackendBootstrap._(env: env, usingLocal: false);
    } catch (error) {
      BackendGate.markUnavailable(error.toString());
      debugPrint('[GoDépanne] Supabase indisponible : $error');
      return BackendBootstrap._(
        env: env,
        usingLocal: false,
        failure: env.verboseErrors ? error.toString() : null,
      );
    }
  }
}

class GoDepanneRoot extends StatelessWidget {
  const GoDepanneRoot({super.key, required this.bootstrap});

  final BackendBootstrap bootstrap;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<BackendBootstrap>.value(value: bootstrap),
        Provider(create: (_) => AuthService()),
        Provider(create: (_) => MissionService()),
        Provider(create: (_) => TechnicianService()),
        Provider(create: (_) => StorageService()),
        Provider(create: (_) => FunctionsClient()),
        Provider(create: (_) => AdminService()),
        Provider(create: (_) => NotificationService()),
        ChangeNotifierProvider<PendingActionsQueue>.value(
            value: _pendingActions),
        ChangeNotifierProvider(
          create: (context) => AuthProvider(
            notifications: context.read<NotificationService>(),
          ),
        ),
        ChangeNotifierProvider(create: (_) => LocationProvider()),
      ],
      child: const GoDepanneApp(),
    );
  }
}

Widget _friendlyError(FlutterErrorDetails details) {
  return const Material(
    color: Color(0xFF8C1D18),
    child: SafeArea(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'Go Dépanne n’a pas pu afficher cet écran. Fermez l’application et rouvrez-la.',
          style: TextStyle(color: Colors.white, fontSize: 18, height: 1.4),
        ),
      ),
    ),
  );
}
