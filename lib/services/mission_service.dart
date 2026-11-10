import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/app_exception.dart';
import '../core/firebase_gate.dart';
import '../models/chat_message.dart';
import '../models/mission.dart';
import 'local_store.dart';

class MissionService {
  MissionService({FirebaseFirestore? firestore}) : _dbOverride = firestore;

  final FirebaseFirestore? _dbOverride;

  bool get _local => !FirebaseGate.ready;

  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;

  Stream<List<Mission>> watchClient(String uid) {
    if (_local) return LocalStore.instance.watch(() => LocalStore.instance.missions(clientId: uid));
    return _db
        .collection('missions')
        .where('clientId', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map((s) => s.docs.map(Mission.fromDoc).toList());
  }

  Stream<List<Mission>> watchTechnician(String uid) {
    if (_local) {
      return LocalStore.instance.watch(() => LocalStore.instance.missions(technicianId: uid));
    }
    return _db
        .collection('missions')
        .where('technicianId', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map((s) => s.docs.map(Mission.fromDoc).toList());
  }

  Stream<List<Mission>> watchOpenBroadcasts() {
    if (_local) {
      return LocalStore.instance.watch(
        () => LocalStore.instance.missions(status: 'pending'),
      );
    }
    return _db
        .collection('missions')
        .where('status', isEqualTo: 'pending')
        .orderBy('createdAt', descending: true)
        .limit(40)
        .snapshots()
        .map((s) => s.docs.map(Mission.fromDoc).toList());
  }

  Stream<Mission?> watchOne(String id) {
    if (_local) return LocalStore.instance.watch(() => LocalStore.instance.oneMission(id));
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
    if (_local) {
      return LocalStore.instance.createMission(
        clientId: clientId,
        clientName: clientName,
        serviceType: serviceType,
        description: description,
        address: address,
        city: city,
        lat: lat,
        lng: lng,
        indicativePrice: indicativePrice,
        technicianId: technicianId,
        photoUrl: photoUrl,
      );
    }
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
    if (_local) return LocalStore.instance.attachPhoto(missionId, url);
    return _db.collection('missions').doc(missionId).set({
      'photoUrl': url,
    }, SetOptions(merge: true));
  }

  Stream<List<ChatMessage>> watchMessages(String missionId) {
    if (_local) return LocalStore.instance.watch(() => LocalStore.instance.messages(missionId));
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
    if (_local) {
      await LocalStore.instance.sendMessage(
        missionId: missionId,
        senderId: senderId,
        text: text,
      );
      return;
    }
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
