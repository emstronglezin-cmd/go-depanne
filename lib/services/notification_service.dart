import 'package:firebase_messaging/firebase_messaging.dart';

class NotificationService {
  NotificationService({FirebaseMessaging? messaging})
      : _messaging = messaging ?? FirebaseMessaging.instance;

  final FirebaseMessaging _messaging;

  Future<void> requestPermission() async {
    await _messaging.requestPermission(alert: true, badge: true, sound: true);
  }

  // getToken reste la valeur acceptée par admin.messaging().send({ token }).
  Future<String?> token() =>
      // ignore: deprecated_member_use
      _messaging.getToken();

  Stream<String> tokenRefresh() =>
      // ignore: deprecated_member_use
      _messaging.onTokenRefresh;

  Stream<RemoteMessage> foreground() => FirebaseMessaging.onMessage;

  Stream<RemoteMessage> opened() => FirebaseMessaging.onMessageOpenedApp;

  Future<RemoteMessage?> initial() => _messaging.getInitialMessage();
}
