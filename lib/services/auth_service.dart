import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../core/app_exception.dart';
import '../core/firebase_gate.dart';
import '../core/formatters.dart';
import '../models/app_user.dart';
import 'local_store.dart';

class AuthService {
  AuthService({FirebaseAuth? auth, FirebaseFirestore? firestore})
      : _authOverride = auth,
        _dbOverride = firestore;

  final FirebaseAuth? _authOverride;
  final FirebaseFirestore? _dbOverride;

  bool get _local => !FirebaseGate.ready;

  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;

  /// Identifiant de session, sans lire Firebase tant qu’il n’est pas prêt.
  Stream<String?> watchSession() {
    if (_local) return LocalStore.instance.watchSession();
    return _auth.authStateChanges().map((user) => user?.uid);
  }

  String? get currentUid =>
      _local ? LocalStore.instance.sessionUid : _auth.currentUser?.uid;

  String? get localSmsHint => _local ? LocalStore.instance.lastSmsHint : null;

  Future<AppUser?> loadProfile(String uid) async {
    if (_local) return LocalStore.instance.profile(uid);
    final doc = await _db.collection('users').doc(uid).get();
    if (!doc.exists) return null;
    return AppUser.fromDoc(doc);
  }

  Stream<AppUser?> profileStream(String uid) {
    if (_local) return LocalStore.instance.watchProfile(uid);
    return _db.collection('users').doc(uid).snapshots().map((doc) {
      if (!doc.exists) return null;
      return AppUser.fromDoc(doc);
    });
  }

  Future<void> signInEmail(String email, String password) async {
    if (_local) {
      await LocalStore.instance.signInEmail(email, password);
      return;
    }
    try {
      await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on FirebaseAuthException catch (e) {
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
      );
      return;
    }
    try {
      final cred = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      await cred.user?.updateDisplayName(name.trim());
      await _createProfile(
        uid: cred.user!.uid,
        name: name.trim(),
        email: email.trim(),
        phone: normalizeBfPhone(phone),
        role: role,
        city: city,
        services: services,
        indicativePrice: indicativePrice,
        bio: bio,
      );
    } on FirebaseAuthException catch (e) {
      throw AppException(_authMessage(e));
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
    final user = _auth.currentUser;
    if (user == null) throw AppException('Session expirée.');
    await user.updateDisplayName(name.trim());
    await _createProfile(
      uid: user.uid,
      name: name.trim(),
      email: user.email,
      phone: normalizeBfPhone(phone),
      role: role,
      city: city,
      services: services,
      indicativePrice: indicativePrice,
      bio: bio,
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
  }) async {
    final safeRole = role == 'technician' ? 'technician' : 'client';
    final batch = _db.batch();
    batch.set(_db.collection('users').doc(uid), {
      'name': name,
      'role': safeRole,
      'email': email,
      'phone': phone,
      'city': city,
      'blocked': false,
      'createdAt': FieldValue.serverTimestamp(),
      'lastSeen': FieldValue.serverTimestamp(),
    });
    if (safeRole == 'technician') {
      batch.set(_db.collection('technicians').doc(uid), {
        'name': name,
        'services': services.isEmpty ? ['autres'] : services,
        'bio': bio.trim(),
        'city': city,
        'rating': 0,
        'reviewCount': 0,
        'indicativePrice': indicativePrice,
        'available': false,
        'verified': false,
        'verificationStatus': 'pending',
        'zoneRadiusKm': 15,
        'totalEarnings': 0,
        'commissionDue': 0,
        'commissionRate': 0.10,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  Future<void> sendReset(String email) async {
    if (_local) {
      await LocalStore.instance.sendReset(email);
      return;
    }
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw AppException(_authMessage(e));
    }
  }

  Future<void> verifyPhone({
    required String phone,
    required void Function(String verificationId) onCodeSent,
    required void Function(AppException error) onError,
    required void Function(PhoneAuthCredential credential) onAutoVerified,
  }) async {
    if (_local) {
      try {
        final id = await LocalStore.instance.startPhone(phone);
        onCodeSent(id);
      } on AppException catch (e) {
        onError(e);
      }
      return;
    }
    await _auth.verifyPhoneNumber(
      phoneNumber: normalizeBfPhone(phone),
      timeout: const Duration(seconds: 60),
      verificationCompleted: onAutoVerified,
      verificationFailed: (e) => onError(AppException(_authMessage(e))),
      codeSent: (verificationId, _) => onCodeSent(verificationId),
      codeAutoRetrievalTimeout: (_) {},
    );
  }

  Future<void> confirmPhoneCode(String verificationId, String sms) {
    return LocalStore.instance.confirmPhone(verificationId, sms);
  }

  Future<void> signInWithCredential(PhoneAuthCredential credential) async {
    try {
      await _auth.signInWithCredential(credential);
    } on FirebaseAuthException catch (e) {
      throw AppException(_authMessage(e));
    }
  }

  PhoneAuthCredential credentialFromCode(String verificationId, String sms) {
    return PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: sms.trim(),
    );
  }

  Future<void> signOut() {
    if (_local) return LocalStore.instance.signOut();
    return _auth.signOut();
  }

  Future<void> touch(String uid) {
    if (_local) return LocalStore.instance.touch(uid);
    return _db.collection('users').doc(uid).set({
      'lastSeen': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> saveToken(String uid, String token) {
    if (_local) return Future<void>.value();
    return _db.collection('users').doc(uid).set({
      'fcmToken': token,
    }, SetOptions(merge: true));
  }

  Future<void> updatePhoto(String uid, String url) {
    if (_local) return LocalStore.instance.updatePhoto(uid, url);
    return _db.collection('users').doc(uid).set({
      'photoUrl': url,
    }, SetOptions(merge: true));
  }

  Future<void> updateLocation(
      String uid, double lat, double lng, String? city) {
    if (_local) return LocalStore.instance.updateLocation(uid, lat, lng, city);
    return _db.collection('users').doc(uid).set({
      'location': GeoPoint(lat, lng),
      if (city != null && city.isNotEmpty) 'city': city,
      'lastSeen': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  String _authMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'Adresse e-mail invalide.';
      case 'user-disabled':
        return 'Ce compte est désactivé.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'E-mail ou mot de passe incorrect.';
      case 'email-already-in-use':
        return 'Un compte existe déjà avec cet e-mail.';
      case 'weak-password':
        return 'Mot de passe trop court. 8 caractères minimum.';
      case 'too-many-requests':
        return 'Trop de tentatives. Réessayez dans quelques minutes.';
      case 'network-request-failed':
        return 'Connexion impossible. Vérifiez le réseau.';
      case 'invalid-phone-number':
        return 'Numéro invalide. Utilisez un numéro burkinabè, ex. 70 12 34 56.';
      case 'invalid-verification-code':
        return 'Code SMS incorrect.';
      case 'session-expired':
        return 'Le code a expiré. Demandez-en un nouveau.';
      default:
        return e.message ?? 'Authentification impossible.';
    }
  }
}
