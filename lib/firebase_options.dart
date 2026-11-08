import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Remplacez ce fichier avec `flutterfire configure`.
/// Tant que la clé commence par REPLACE, l'application affiche l'écran
/// de configuration au lieu d'appeler Firebase.
class DefaultFirebaseOptions {
  static bool get isConfigured {
    final key = currentPlatform.apiKey;
    return key.isNotEmpty && !key.startsWith('REPLACE');
  }

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        return ios;
      default:
        return android;
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'REPLACE_WITH_FIREBASE_ANDROID_API_KEY',
    appId: '1:000000000000:android:0000000000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'go-depanne',
    storageBucket: 'go-depanne.appspot.com',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'REPLACE_WITH_FIREBASE_IOS_API_KEY',
    appId: '1:000000000000:ios:0000000000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'go-depanne',
    storageBucket: 'go-depanne.appspot.com',
    iosBundleId: 'com.godepanne.app',
  );

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'REPLACE_WITH_FIREBASE_WEB_API_KEY',
    appId: '1:000000000000:web:0000000000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'go-depanne',
    authDomain: 'go-depanne.firebaseapp.com',
    storageBucket: 'go-depanne.appspot.com',
  );
}
