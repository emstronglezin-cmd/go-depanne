import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/technician_profile.dart';

class TechnicianService {
  TechnicianService({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  Stream<TechnicianProfile?> watch(String uid) {
    return _db.collection('technicians').doc(uid).snapshots().map((doc) {
      if (!doc.exists) return null;
      return TechnicianProfile.fromDoc(doc);
    });
  }

  Stream<List<TechnicianProfile>> watchAvailable() {
    return _db
        .collection('technicians')
        .where('verified', isEqualTo: true)
        .where('available', isEqualTo: true)
        .limit(80)
        .snapshots()
        .map((snap) => snap.docs.map(TechnicianProfile.fromDoc).toList());
  }

  Stream<List<TechnicianProfile>> watchPendingValidation() {
    return _db
        .collection('technicians')
        .where('verificationStatus', isEqualTo: 'pending')
        .limit(50)
        .snapshots()
        .map((snap) => snap.docs.map(TechnicianProfile.fromDoc).toList());
  }

  Future<void> setAvailability(String uid, bool available) {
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
    return _db.collection('technicians').doc(uid).set({
      'photoUrl': url,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> saveIdentityPath(String uid, String path) {
    return _db.collection('technicians').doc(uid).set({
      'idDocumentPath': path,
      'verificationStatus': 'pending',
      'verified': false,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
