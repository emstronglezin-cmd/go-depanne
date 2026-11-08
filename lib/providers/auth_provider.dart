import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import '../models/app_user.dart';
import '../services/auth_service.dart';
import '../services/notification_service.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider({AuthService? auth, NotificationService? notifications})
      : _auth = auth ?? AuthService(),
        _notifications = notifications ?? NotificationService() {
    if (!DefaultFirebaseOptions.isConfigured) {
      loading = false;
      return;
    }
    _authSub = _auth.authState().listen(_onAuth);
  }

  final AuthService _auth;
  final NotificationService _notifications;
  StreamSubscription<User?>? _authSub;
  StreamSubscription<AppUser?>? _profileSub;
  StreamSubscription<String>? _tokenSub;

  bool loading = true;
  bool busy = false;
  AppUser? user;
  String? error;
  String? pendingMissionId;

  bool get firebaseReady => DefaultFirebaseOptions.isConfigured;
  bool get needsProfile =>
      firebaseReady && !loading && _signedIn && user == null;
  bool get _signedIn => _auth.current != null;

  Future<void> _onAuth(User? firebaseUser) async {
    await _profileSub?.cancel();
    await _tokenSub?.cancel();
    if (firebaseUser == null) {
      user = null;
      loading = false;
      notifyListeners();
      return;
    }
    _profileSub = _auth.profileStream(firebaseUser.uid).listen((profile) {
      user = profile;
      loading = false;
      notifyListeners();
    }, onError: (Object e) {
      error = e.toString();
      loading = false;
      notifyListeners();
    });
    unawaited(_bindNotifications(firebaseUser.uid));
    unawaited(_auth.touch(firebaseUser.uid));
  }

  Future<void> _bindNotifications(String uid) async {
    try {
      await _notifications.requestPermission();
      final token = await _notifications.token();
      if (token != null) await _auth.saveToken(uid, token);
      _tokenSub = _notifications.tokenRefresh().listen((value) {
        _auth.saveToken(uid, value);
      });
      final initial = await _notifications.initial();
      final missionId = initial?.data['missionId'];
      if (missionId is String && missionId.isNotEmpty) {
        pendingMissionId = missionId;
        notifyListeners();
      }
    } catch (_) {
      // Les notifications ne doivent pas bloquer la connexion.
    }
  }

  void consumeMissionDeepLink() {
    pendingMissionId = null;
  }

  Future<void> run(Future<void> Function() action) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } catch (e) {
      error = e.toString().replaceFirst('AppException: ', '');
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> signOut() => _auth.signOut();

  @override
  void dispose() {
    _authSub?.cancel();
    _profileSub?.cancel();
    _tokenSub?.cancel();
    super.dispose();
  }
}
