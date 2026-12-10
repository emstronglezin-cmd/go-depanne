import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/backend_gate.dart';
import '../models/app_user.dart';
import '../services/auth_service.dart';
import '../services/notification_service.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider({AuthService? auth, NotificationService? notifications})
      : _auth = auth ?? AuthService(),
        _notifications = notifications {
    final existing = _auth.currentUid;
    if (existing != null) {
      unawaited(_onSession(existing));
    } else {
      loading = false;
    }
    _sessionSub = _auth.watchSession().listen(_onSession);
  }

  final AuthService _auth;
  final NotificationService? _notifications;
  String? _pushUser;
  StreamSubscription<String?>? _sessionSub;
  StreamSubscription<AppUser?>? _profileSub;

  bool loading = true;
  bool busy = false;
  AppUser? user;
  String? error;
  String? pendingMissionId;

  bool get backendReady => BackendGate.ready;
  bool get needsProfile => !loading && _signedIn && user == null;
  bool get _signedIn => _auth.currentUid != null;

  Future<void> _onSession(String? uid) async {
    await _profileSub?.cancel();
    if (uid == null) {
      user = null;
      loading = false;
      notifyListeners();
      return;
    }
    _profileSub = _auth.profileStream(uid).listen((profile) {
      if (profile == null && user != null && user!.id == uid) {
        loading = false;
        notifyListeners();
        return;
      }
      user = profile;
      loading = false;
      error = null;
      notifyListeners();
    }, onError: (Object e) {
      error = e.toString().replaceFirst('AppException: ', '');
      loading = false;
      notifyListeners();
    });
    if (BackendGate.ready) {
      unawaited(_auth.touch(uid));
    }
    if (_pushUser != uid) {
      _pushUser = uid;
      // Permission demandée après la connexion, jamais au premier écran.
      unawaited(_notifications?.startForUser(uid) ?? Future<void>.value());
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

  Future<void> signOut() async {
    _pushUser = null;
    await _notifications?.stop();
    await _profileSub?.cancel();
    _profileSub = null;
    user = null;
    error = null;
    loading = false;
    notifyListeners();
    await _auth.signOut();
  }

  @override
  void dispose() {
    _sessionSub?.cancel();
    _profileSub?.cancel();
    super.dispose();
  }
}
