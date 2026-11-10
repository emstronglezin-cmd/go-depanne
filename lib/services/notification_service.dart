import 'package:firebase_messaging/firebase_messaging.dart';

import '../core/firebase_gate.dart';

class NotificationService {
  NotificationService({FirebaseMessaging? messaging}) : _messaging = messaging;

  final FirebaseMessaging? _messaging;

  FirebaseMessaging get _live => _messaging ?? FirebaseMessaging.instance;

  Future<void> requestPermission() async {
    if (!FirebaseGate.ready) return;
    await _live.requestPermission(alert: true, badge: true, sound: true);
  }

  // getToken reste la valeur acceptée par admin.messaging().send({ token }).
  Future<String?> token() {
    if (!FirebaseGate.ready) return Future<String?>.value();
    // ignore: deprecated_member_use
    return _live.getToken();
  }

  Stream<String> tokenRefresh() {
    if (!FirebaseGate.ready) return const Stream.empty();
    // ignore: deprecated_member_use
    return _live.onTokenRefresh;
  }

  Stream<RemoteMessage> foreground() {
    if (!FirebaseGate.ready) return const Stream.empty();
    return FirebaseMessaging.onMessage;
  }

  Stream<RemoteMessage> opened() {
    if (!FirebaseGate.ready) return const Stream.empty();
    return FirebaseMessaging.onMessageOpenedApp;
  }

  Future<RemoteMessage?> initial() {
    if (!FirebaseGate.ready) return Future<RemoteMessage?>.value();
    return _live.getInitialMessage();
  }
}
