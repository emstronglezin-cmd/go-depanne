import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/firebase_gate.dart';
import '../models/technician_profile.dart';
import 'local_store.dart';

class TechnicianService {
  TechnicianService({FirebaseFirestore? firestore}) : _dbOverride = firestore;

  final FirebaseFirestore? _dbOverride;

  bool get _local => !FirebaseGate.ready;

  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;

  Stream<TechnicianProfile?> watch(String uid) {
    if (_local) return LocalStore.instance.watchTechnician(uid);
    return _db.collection('technicians').doc(uid).snapshots().map((doc) {
      if (!doc.exists) return null;
      return TechnicianProfile.fromDoc(doc);
    });
  }

  Stream<List<TechnicianProfile>> watchAvailable() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.availableTechnicians);
    return _db
        .collection('technicians')
        .where('verified', isEqualTo: true)
        .where('available', isEqualTo: true)
        .limit(80)
        .snapshots()
        .map((snap) => snap.docs.map(TechnicianProfile.fromDoc).toList());
  }

  Stream<List<TechnicianProfile>> watchPendingValidation() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.pendingTechnicians);
    return _db
        .collection('technicians')
        .where('verificationStatus', isEqualTo: 'pending')
        .limit(50)
        .snapshots()
        .map((snap) => snap.docs.map(TechnicianProfile.fromDoc).toList());
  }

  Future<void> setAvailability(String uid, bool available) {
    if (_local) {
      return LocalStore.instance.mergeTechnician(uid, {'available': available});
    }
    return _db.collection('technicians').doc(uid).set({
      'available': available,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> updateZone({
    required String uid,
    required double radiusKm,
    required double lat,
    required double lng,
    required String city,
  }) {
    if (_local) {
      return LocalStore.instance.mergeTechnician(uid, {
        'zoneRadiusKm': radiusKm,
        'lat': lat,
        'lng': lng,
        'city': city,
      });
    }
    return _db.collection('technicians').doc(uid).set({
      'zoneRadiusKm': radiusKm,
      'baseLocation': GeoPoint(lat, lng),
      'city': city,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> updatePublicProfile({
    required String uid,
    required String name,
    required String bio,
    required List<String> services,
    required int indicativePrice,
    required String city,
    String? photoUrl,
    String? payoutPhone,
    String? payoutNetwork,
  }) {
    if (_local) {
      return LocalStore.instance.mergeTechnician(uid, {
        'name': name,
        'bio': bio,
        'services': services,
        'indicativePrice': indicativePrice,
        'city': city,
        if (photoUrl != null) 'photoUrl': photoUrl,
        if (payoutPhone != null) 'payoutPhone': payoutPhone,
        if (payoutNetwork != null) 'payoutNetwork': payoutNetwork,
      });
    }
    return _db.collection('technicians').doc(uid).set({
      'name': name,
      'bio': bio,
      'services': services,
      'indicativePrice': indicativePrice,
      'city': city,
      if (photoUrl != null) 'photoUrl': photoUrl,
      if (payoutPhone != null) 'payoutPhone': payoutPhone,
      if (payoutNetwork != null) 'payoutNetwork': payoutNetwork,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> setPhoto(String uid, String url) {
    if (_local) return LocalStore.instance.mergeTechnician(uid, {'photoUrl': url});
    return _db.collection('technicians').doc(uid).set({
      'photoUrl': url,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> saveIdentityPath(String uid, String path) {
    if (_local) {
      return LocalStore.instance.mergeTechnician(uid, {
        'idDocumentPath': path,
        'verificationStatus': 'pending',
        'verified': false,
      });
    }
    return _db.collection('technicians').doc(uid).set({
      'idDocumentPath': path,
      'verificationStatus': 'pending',
      'verified': false,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
