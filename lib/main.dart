import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide FunctionsClient;

import 'app.dart';
import 'core/backend_gate.dart';
import 'core/supabase_config.dart';
import 'providers/auth_provider.dart';
import 'providers/location_provider.dart';
import 'services/admin_service.dart';
import 'services/auth_service.dart';
import 'services/functions_client.dart';
import 'services/local_store.dart';
import 'services/mission_service.dart';
import 'services/storage_service.dart';
import 'services/technician_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = _friendlyError;
  await LocalStore.instance.load();
  await _startSupabase();
  runApp(const GoDepanneRoot());
}

Future<void> _startSupabase() async {
  if (!SupabaseConfig.isConfigured) {
    BackendGate.ready = false;
    BackendGate.failure =
        'Les clés Supabase sont absentes. L’application ne peut pas joindre le serveur.';
    return;
  }
  try {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
      ),
    );
    BackendGate.ready = true;
    BackendGate.failure = null;
  } catch (error) {
    BackendGate.ready = false;
    BackendGate.failure = error.toString();
  }
}

class GoDepanneRoot extends StatelessWidget {
  const GoDepanneRoot({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider(create: (_) => AuthService()),
        Provider(create: (_) => MissionService()),
        Provider(create: (_) => TechnicianService()),
        Provider(create: (_) => StorageService()),
        Provider(create: (_) => FunctionsClient()),
        Provider(create: (_) => AdminService()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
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
