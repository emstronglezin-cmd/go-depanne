import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_exception.dart';
import '../core/backend_gate.dart';
import '../core/local_backend_scope.dart';
import '../models/app_notice.dart';

/// Handler des messages reçus **application fermée ou en arrière-plan**.
///
/// Doit être une fonction de premier niveau (exigence Firebase), et ne peut pas
/// toucher à l'interface. On y prépare seulement le cache du dernier événement.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (error) {
    debugPrint('[push] Firebase indisponible en arrière-plan : $error');
  }
  // Rien d'autre : à la réouverture, le tap est traité par `NotificationService`.
  debugPrint('[push] message en arrière-plan : ${message.messageId}');
}

/// Notifications réelles : FCM (Android + iOS), enregistrement du jeton dans
/// `device_tokens`, révocation à la déconnexion, et ouverture de la mission au
/// tap (application fermée, en arrière-plan ou au premier plan).
///
/// Tant que les fichiers Firebase (`google-services.json`,
/// `GoogleService-Info.plist`) ne sont pas présents — un contributeur sans
/// secrets, ou la CI — le service se désactive proprement : l'application
/// fonctionne, les notifications in-app (Realtime) continuent.
class NotificationService {
  NotificationService();

  static bool _firebaseReady = false;
  static bool _initialized = false;

  /// Firebase a-t-il pu démarrer ? Faux sans fichiers de configuration.
  static bool get firebaseReady => _firebaseReady;

  final _openedMission = StreamController<String>.broadcast();
  final _foreground = StreamController<AppNotice>.broadcast();

  StreamSubscription<String>? _tokenSub;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedSub;
  String? _lastToken;

  SupabaseClient get _db {
    if (!BackendGate.serverReady) {
      throw AppException(BackendGate.userMessage);
    }
    return Supabase.instance.client;
  }

  /// Démarre Firebase. À appeler **avant** `runApp`, une seule fois.
  ///
  /// Ne lève jamais : sans configuration, on continue sans push.
  static Future<void> initializeFirebase() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      _firebaseReady = true;
      debugPrint('[push] Firebase initialisé.');
    } catch (error) {
      _firebaseReady = false;
      debugPrint('[push] Firebase non configuré : $error');
    }
  }

  /// Missions ouvertes par un tap sur une notification.
  Stream<String> get openedMissions => _openedMission.stream;

  /// Notifications reçues application au premier plan.
  Stream<AppNotice> get foregroundMessages => _foreground.stream;

  /// Demande la permission. À appeler **après la connexion**, pas au premier
  /// écran : c'est aussi ce que recommande Apple et Google.
  Future<bool> requestPermission() async {
    if (!_firebaseReady) return false;
    try {
      final messaging = FirebaseMessaging.instance;
      if (Platform.isIOS) {
        final settings = await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
          provisional: false,
        );
        return settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
      }
      final settings = await messaging.requestPermission();
      return settings.authorizationStatus == AuthorizationStatus.authorized;
    } catch (error) {
      debugPrint('[push] permission refusée ou indisponible : $error');
      return false;
    }
  }

  /// Jeton d'enregistrement FCM courant (`null` si Firebase n'est pas configuré).
  ///
  /// Utilise `register()` + `onRegistered` (API actuelle de firebase_messaging 17).
  /// Le jeton peut mettre quelques secondes à arriver sur un réseau lent : on
  /// attend jusqu'à [timeout] puis on renvoie `null` sans bloquer l'application.
  Future<String?> token({Duration timeout = const Duration(seconds: 12)}) async {
    if (!_firebaseReady) return null;
    try {
      final messaging = FirebaseMessaging.instance;
      final ready = await messaging.onRegistered.first.timeout(timeout, onTimeout: () => '');
      if (ready.isNotEmpty) return _remember(ready);
      await messaging.register();
      final registered =
          await messaging.onRegistered.first.timeout(timeout, onTimeout: () => '');
      if (registered.isEmpty) {
        debugPrint('[push] enregistrement FCM non confirmé dans le délai.');
        return null;
      }
      return _remember(registered);
    } catch (error) {
      debugPrint('[push] jeton indisponible : $error');
      return null;
    }
  }

  String _remember(String id) {
    _lastToken = id;
    return id;
  }

  /// Rafraîchissements du jeton d'enregistrement.
  Stream<String> tokenRefresh() {
    if (!_firebaseReady) return const Stream<String>.empty();
    return FirebaseMessaging.instance.onRegistered;
  }

  /// Active l'ensemble : permission, enregistrement du jeton, écoute des taps.
  ///
  /// À appeler après la connexion. Idempotent : un second appel met simplement à
  /// jour le jeton.
  Future<void> startForUser(String uid) async {
    if (!_firebaseReady || LocalBackendScope.isInstalled || !BackendGate.ready) {
      return;
    }
    final allowed = await requestPermission();
    if (!allowed) {
      debugPrint('[push] permission refusée : aucun jeton enregistré.');
      return;
    }
    final value = await token();
    if (value != null && value.isNotEmpty) {
      await saveDeviceToken(token: value, platform: _platform());
      _lastToken = value;
    }
    _tokenSub ??= tokenRefresh().listen((fresh) async {
      if (fresh.isEmpty) return;
      _lastToken = fresh;
      await saveDeviceToken(token: fresh, platform: _platform());
    });

    FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    _foregroundSub ??= FirebaseMessaging.onMessage.listen((message) {
      _foreground.add(_noticeFrom(message));
    });
    _openedSub ??= FirebaseMessaging.onMessageOpenedApp.listen((message) {
      final missionId = _missionId(message);
      if (missionId != null) _openedMission.add(missionId);
    });

    // Cas où l'application était complètement fermée.
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    final initialMission = initial == null ? null : _missionId(initial);
    if (initialMission != null) _openedMission.add(initialMission);
  }

  /// Rétracte l'appareil : suppression du jeton et arrêt des écoutes.
  ///
  /// Appelé à la déconnexion et à la suppression de compte. Lève en cas d'échec
  /// silencieux impossible : on laisse l'erreur remonter au journal de l'app.
  Future<void> stop() async {
    await _tokenSub?.cancel();
    await _foregroundSub?.cancel();
    await _openedSub?.cancel();
    _tokenSub = null;
    _foregroundSub = null;
    _openedSub = null;
    final current = _lastToken;
    if (current != null && current.isNotEmpty) {
      await removeDeviceToken(current);
    }
    _lastToken = null;
  }

  /// Enregistre un jeton réel. N'invente rien : sans jeton ou sans session,
  /// aucun enregistrement.
  Future<void> saveDeviceToken({
    required String token,
    required String platform,
  }) async {
    if (LocalBackendScope.isInstalled || !BackendGate.ready || token.length < 20) return;
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return;
    if (platform != 'android' && platform != 'ios') return;
    try {
      await _db.from('device_tokens').upsert({
        'user_id': uid,
        'token': token,
        'platform': platform,
        'device_model': _deviceModel,
        'app_version': const String.fromEnvironment('FLUTTER_BUILD_NAME'),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'token');
    } on PostgrestException catch (error) {
      debugPrint('[push] enregistrement du jeton refusé : ${error.message}');
    }
  }

  Future<void> removeDeviceToken(String token) async {
    if (LocalBackendScope.isInstalled || !BackendGate.ready || token.isEmpty) return;
    try {
      await _db.from('device_tokens').delete().eq('token', token);
      await FirebaseMessaging.instance.unregister();
    } catch (error) {
      debugPrint('[push] suppression du jeton impossible : $error');
    }
  }

  /// Notifications in-app (Realtime), utilisées quand l'application est ouverte.
  Stream<AppNotice> incoming() {
    if (LocalBackendScope.isInstalled || !BackendGate.ready) return const Stream.empty();
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return const Stream.empty();
    final seen = <String>{};
    var first = true;
    return _db.from('notifications').stream(primaryKey: ['id']).eq('user_id', uid).expand((rows) {
      if (first) {
        first = false;
        for (final row in rows) {
          final id = row['id'];
          if (id is String) seen.add(id);
        }
        return const <AppNotice>[];
      }
      final fresh = <AppNotice>[];
      for (final row in rows) {
        final id = row['id'];
        if (id is! String || !seen.add(id)) continue;
        final mission = row['mission_id'];
        fresh.add(AppNotice(
          title: row['title'] as String? ?? 'Go Dépanne',
          body: row['body'] as String? ?? '',
          missionId: mission is String && mission.isNotEmpty ? mission : null,
        ));
      }
      return fresh;
    });
  }

  void dispose() {
    _openedMission.close();
    _foreground.close();
    _tokenSub?.cancel();
    _foregroundSub?.cancel();
    _openedSub?.cancel();
  }

  String _platform() => Platform.isIOS ? 'ios' : 'android';

  String get _deviceModel {
    if (Platform.isIOS) return 'iOS';
    final model = const String.fromEnvironment('DEVICE_MODEL');
    return model.isEmpty ? 'Android' : model;
  }

  AppNotice _noticeFrom(RemoteMessage message) {
    final notification = message.notification;
    return AppNotice(
      title: notification?.title ?? 'Go Dépanne',
      body: notification?.body ?? '',
      missionId: _missionId(message),
    );
  }

  /// Identifiant de mission transporté en donnée, validé comme UUID.
  String? _missionId(RemoteMessage message) {
    final raw = message.data['missionId'] ?? message.data['mission_id'];
    if (raw is! String) return null;
    final uuid = RegExp(r'^[0-9a-fA-F-]{36}$');
    return uuid.hasMatch(raw) ? raw : null;
  }
}
