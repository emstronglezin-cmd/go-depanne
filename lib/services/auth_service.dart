import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_config.dart';
import '../core/app_exception.dart';
import '../core/backend_gate.dart';
import '../core/local_backend_scope.dart';
import '../core/formatters.dart';
import '../core/supabase_config.dart';
import '../models/app_user.dart';
import 'local_store.dart';

class AuthService {
  /// Backend local explicitement injecté au démarrage (jamais en production).
  bool get _local => LocalBackendScope.isInstalled;

  /// Client Supabase, uniquement si le serveur a démarré. Hors ligne, on lève
  /// une [AppException] lisible plutôt que de laisser fuiter l'assertion du SDK.
  SupabaseClient get _db {
    if (!BackendGate.serverReady) {
      throw AppException(BackendGate.userMessage);
    }
    return Supabase.instance.client;
  }

  Stream<String?> watchSession() {
    if (_local) return LocalStore.instance.watchSession();
    if (!BackendGate.serverReady) return const Stream<String?>.empty();
    return Supabase.instance.client.auth.onAuthStateChange
        .map((event) => event.session?.user.id);
  }

  String? get currentUid {
    if (_local) return LocalStore.instance.sessionUid;
    if (!BackendGate.serverReady) return null;
    return Supabase.instance.client.auth.currentUser?.id;
  }

  Future<AppUser?> loadProfile(String uid) async {
    if (_local) return LocalStore.instance.profile(uid);
    final row = await _db.from('profiles').select().eq('id', uid).maybeSingle();
    if (row == null) return null;
    return AppUser.fromRow(Map<String, dynamic>.from(row));
  }

  Stream<AppUser?> profileStream(String uid) async* {
    if (_local) {
      yield* LocalStore.instance.watchProfile(uid);
      return;
    }
    yield await loadProfile(uid);
    yield* _db
        .from('profiles')
        .stream(primaryKey: ['id'])
        .eq('id', uid)
        .map((rows) {
          if (rows.isEmpty) return null;
          return AppUser.fromRow(Map<String, dynamic>.from(rows.first));
        });
  }

  Future<void> signInEmail(String email, String password) async {
    final normalized = email.trim().toLowerCase();
    if (_local) {
      await LocalStore.instance.signInEmail(normalized, password);
      return;
    }
    try {
      await _db.auth.signInWithPassword(email: normalized, password: password);
    } on AuthException catch (e) {
      throw AppException(_authMessage(e));
    }
  }

  Future<void> registerEmail({
    required String name,
    required String email,
    required String password,
    required String phone,
    required String role,
    required String city,
    required List<String> services,
    required int indicativePrice,
    required String bio,
    String cguVersion = AppConfig.cguVersion,
  }) async {
    if (_local) {
      await LocalStore.instance.registerEmail(
        name: name,
        email: email,
        password: password,
        phone: phone,
        role: role,
        city: city,
        services: services,
        indicativePrice: indicativePrice,
        bio: bio,
        cguVersion: cguVersion,
      );
      return;
    }
    try {
      final response = await _db.auth.signUp(
        email: email.trim().toLowerCase(),
        password: password,
        data: {
          'name': name.trim(),
          'role': role == 'technician' ? 'technician' : 'client',
          'phone': normalizeBfPhone(phone),
          'city': city,
          'services': services.isEmpty ? ['autres'] : services,
          'bio': bio.trim(),
          'indicative_price': indicativePrice,
          'cgu_version': cguVersion,
        },
      );
      final user = response.user;
      if (user == null) {
        throw AppException('Création du compte impossible.');
      }
      if (response.session == null) {
        throw AppException(
          'Un e-mail de confirmation a été envoyé. Ouvrez-le, puis reconnectez-vous.',
        );
      }
      await _createProfile(
        uid: user.id,
        name: name.trim(),
        email: email.trim().toLowerCase(),
        phone: normalizeBfPhone(phone),
        role: role,
        city: city,
        services: services,
        indicativePrice: indicativePrice,
        bio: bio,
        cguVersion: cguVersion,
      );
    } on AuthException catch (e) {
      throw AppException(_authMessage(e));
    } on PostgrestException catch (e) {
      throw AppException(e.message);
    }
  }

  Future<void> completeProfile({
    required String name,
    required String phone,
    required String role,
    required String city,
    required List<String> services,
    required int indicativePrice,
    required String bio,
    String cguVersion = AppConfig.cguVersion,
  }) async {
    if (_local) {
      await LocalStore.instance.completeProfile(
        name: name,
        phone: phone,
        role: role,
        city: city,
        services: services,
        indicativePrice: indicativePrice,
        bio: bio,
      );
      return;
    }
    final user = _db.auth.currentUser;
    if (user == null) throw AppException('Session expirée.');
    await _createProfile(
      uid: user.id,
      name: name.trim(),
      email: user.email,
      phone: normalizeBfPhone(phone),
      role: role,
      city: city,
      services: services,
      indicativePrice: indicativePrice,
      bio: bio,
      cguVersion: cguVersion,
    );
  }

  Future<void> _createProfile({
    required String uid,
    required String name,
    required String? email,
    required String phone,
    required String role,
    required String city,
    required List<String> services,
    required int indicativePrice,
    required String bio,
    required String cguVersion,
  }) async {
    final safeRole = role == 'technician' ? 'technician' : 'client';
    await _db.from('profiles').upsert({
      'id': uid,
      'name': name,
      'role': safeRole,
      'email': email,
      'phone': phone,
      'city': city,
      'blocked': false,
      'cgu_version_accepted': cguVersion,
      'cgu_accepted_at': DateTime.now().toUtc().toIso8601String(),
    });
    if (safeRole == 'technician') {
      await _db.from('technicians').upsert({
        'id': uid,
        'name': name,
        'services': services.isEmpty ? ['autres'] : services,
        'bio': bio.trim(),
        'city': city,
        'rating': 0,
        'review_count': 0,
        'indicative_price': indicativePrice,
        'available': false,
        'verified': false,
        'verification_status': 'not_submitted',
        'zone_radius_km': 15,
      });
    }
  }

  Future<void> sendReset(String email) async {
    if (_local) {
      await LocalStore.instance.sendReset(email);
      return;
    }
    try {
      await _db.auth.resetPasswordForEmail(
        email.trim().toLowerCase(),
        redirectTo: SupabaseConfig.defaultAuthRedirect,
      );
    } on AuthException catch (e) {
      throw AppException(_authMessage(e));
    }
  }

  Future<bool> phoneAuthEnabled() async {
    if (_local) return false;
    try {
      final raw = await _db.rpc('phone_auth_enabled');
      return raw == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> verifyPhone({
    required String phone,
    required void Function(String verificationId) onCodeSent,
    required void Function(AppException error) onError,
  }) async {
    if (_local || !await phoneAuthEnabled()) {
      onError(AppException(
        'La vérification SMS n’est pas activée. Créez un compte avec votre e-mail.',
      ));
      return;
    }
    final normalized = normalizeBfPhone(phone);
    try {
      await _db.auth.signInWithOtp(phone: normalized);
      onCodeSent(normalized);
    } on AuthException catch (e) {
      onError(AppException(_authMessage(e)));
    }
  }

  Future<void> confirmPhoneCode({
    required String phone,
    required String sms,
  }) async {
    try {
      await _db.auth.verifyOTP(
        phone: phone,
        token: sms.trim(),
        type: OtpType.sms,
      );
    } on AuthException catch (e) {
      throw AppException(_authMessage(e));
    }
  }

  Future<void> signOut() {
    if (_local) return LocalStore.instance.signOut();
    return _db.auth.signOut();
  }

  Future<void> touch(String uid) {
    if (_local) return LocalStore.instance.touch(uid);
    return _db.from('profiles').update({
      'last_seen': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', uid);
  }

  Future<void> saveToken(String uid, String token) {
    if (_local || token.isEmpty) return Future<void>.value();
    return _db.from('profiles').update({'push_token': token}).eq('id', uid);
  }

  Future<void> updatePhoto(String uid, String url) {
    if (_local) return LocalStore.instance.updatePhoto(uid, url);
    return _db
        .from('profiles')
        .update({'photo_url': url.isEmpty ? null : url}).eq('id', uid);
  }

  Future<void> updateLocation(
    String uid,
    double lat,
    double lng,
    String? city,
  ) async {
    if (_local) return LocalStore.instance.updateLocation(uid, lat, lng, city);
    await _db.from('profiles').update({
      'lat': lat,
      'lng': lng,
      if (city != null && city.isNotEmpty) 'city': city,
      'last_seen': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', uid);
    final profile = await loadProfile(uid);
    if (profile?.isTechnician != true) return;
    await _db.from('technician_locations').upsert({
      'technician_id': uid,
      'lat': lat,
      'lng': lng,
    });
  }

  String _authMessage(AuthException e) {
    final text = e.message.toLowerCase();
    if (text.contains('invalid login') ||
        text.contains('invalid credentials')) {
      return 'E-mail ou mot de passe incorrect.';
    }
    if (text.contains('already registered') ||
        text.contains('already been registered')) {
      return 'Un compte existe déjà avec cet e-mail.';
    }
    if (text.contains('password')) {
      return 'Mot de passe trop court. 8 caractères minimum.';
    }
    if (text.contains('email')) {
      return 'Adresse e-mail invalide.';
    }
    if (text.contains('phone') ||
        text.contains('sms') ||
        text.contains('otp')) {
      return 'La vérification SMS n’est pas encore activée. Créez un compte avec votre e-mail.';
    }
    if (text.contains('rate') || text.contains('too many')) {
      return 'Trop de tentatives. Réessayez dans quelques minutes.';
    }
    if (text.contains('network') || text.contains('fetch')) {
      return 'Connexion impossible. Vérifiez le réseau.';
    }
    return e.message;
  }
}
