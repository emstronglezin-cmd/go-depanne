import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/app_exception.dart';
import '../models/chat_message.dart';
import '../models/mission.dart';

class MissionService {
  MissionService({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  Stream<List<Mission>> watchClient(String uid) {
    return _db
        .collection('missions')
        .where('clientId', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map((s) => s.docs.map(Mission.fromDoc).toList());
  }

  Stream<List<Mission>> watchTechnician(String uid) {
    return _db
        .collection('missions')
        .where('technicianId', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map((s) => s.docs.map(Mission.fromDoc).toList());
  }

  Stream<List<Mission>> watchOpenBroadcasts() {
    return _db
        .collection('missions')
        .where('status', isEqualTo: 'pending')
        .orderBy('createdAt', descending: true)
        .limit(40)
        .snapshots()
        .map((s) => s.docs.map(Mission.fromDoc).toList());
  }

  Stream<Mission?> watchOne(String id) {
    return _db.collection('missions').doc(id).snapshots().map((doc) {
      if (!doc.exists) return null;
      return Mission.fromDoc(doc);
    });
  }

  Future<String> create({
    required String clientId,
    required String clientName,
    required String serviceType,
    required String description,
    required String address,
    required String city,
    required double lat,
    required double lng,
    required int indicativePrice,
    String? technicianId,
    String? photoUrl,
  }) async {
    if (description.trim().length < 8) {
      throw AppException('Décrivez le problème en quelques mots.');
    }
    final ref = _db.collection('missions').doc();
    await ref.set({
      'clientId': clientId,
      'clientName': clientName,
      'technicianId': technicianId,
      'serviceType': serviceType,
      'description': description.trim(),
      'address': address.trim(),
      'city': city,
      'location': GeoPoint(lat, lng),
      'indicativePrice': indicativePrice,
      'photoUrl': photoUrl,
      'status': 'pending',
      'paymentStatus': 'unpaid',
      'paymentMethod': 'none',
      'commissionAmount': 0,
      'commissionPaid': false,
      'payoutStatus': 'none',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  Future<void> attachPhoto(String missionId, String url) {
    return _db.collection('missions').doc(missionId).set({
      'photoUrl': url,
    }, SetOptions(merge: true));
  }

  Stream<List<ChatMessage>> watchMessages(String missionId) {
    return _db
        .collection('missions')
        .doc(missionId)
        .collection('messages')
        .orderBy('createdAt')
        .limit(200)
        .snapshots()
        .map((s) => s.docs.map(ChatMessage.fromDoc).toList());
  }

  Future<void> sendMessage({
    required String missionId,
    required String senderId,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    await _db.collection('missions').doc(missionId).collection('messages').add({
      'senderId': senderId,
      'text': trimmed,
      'type': 'text',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
