import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'core/firebase_gate.dart';
import 'core/theme.dart';
import 'firebase_options.dart';
import 'providers/auth_provider.dart';
import 'providers/location_provider.dart';
import 'screens/setup/setup_screen.dart';
import 'services/admin_service.dart';
import 'services/auth_service.dart';
import 'services/functions_client.dart';
import 'services/mission_service.dart';
import 'services/storage_service.dart';
import 'services/technician_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (!DefaultFirebaseOptions.isConfigured) return;
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = _friendlyError;
  await _startFirebase();
  runApp(const GoDepanneRoot());
}

Future<void> _startFirebase() async {
  if (!DefaultFirebaseOptions.isConfigured) {
    FirebaseGate.ready = false;
    FirebaseGate.failure =
        'Les clés Firebase sont encore les valeurs REPLACE. L’application ne peut pas appeler Firebase.';
    return;
  }
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    FirebaseGate.ready = true;
    FirebaseGate.failure = null;
  } catch (error) {
    FirebaseGate.ready = false;
    FirebaseGate.failure = error.toString();
  }
}

class GoDepanneRoot extends StatelessWidget {
  const GoDepanneRoot({super.key});

  @override
  Widget build(BuildContext context) {
    // Ne jamais créer AuthService / Firestore tant que initializeApp n’a pas
    // réussi : leurs constructeurs lisent Firebase*.instance et provoquent
    // l’écran rouge [core/no-app].
    if (!FirebaseGate.ready) {
      return MaterialApp(
        title: 'Go Dépanne',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: SetupScreen(failure: FirebaseGate.failure),
      );
    }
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
          'Go Dépanne n’a pas pu afficher cet écran. Fermez l’application et rouvrez-la : la configuration s’affiche à la place de l’écran rouge Firebase.',
          style: TextStyle(color: Colors.white, fontSize: 18, height: 1.4),
        ),
      ),
    ),
  );
}
