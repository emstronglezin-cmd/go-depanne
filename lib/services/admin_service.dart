import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/app_user.dart';
import '../models/mission.dart';
import '../models/monetization_settings.dart';

class AdminService {
  AdminService({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  Stream<List<AppUser>> watchUsers() {
    return _db
        .collection('users')
        .orderBy('createdAt', descending: true)
        .limit(150)
        .snapshots()
        .map((s) => s.docs.map(AppUser.fromDoc).toList());
  }

  Stream<List<Mission>> watchMissions() {
    return _db
        .collection('missions')
        .orderBy('createdAt', descending: true)
        .limit(80)
        .snapshots()
        .map((s) => s.docs.map(Mission.fromDoc).toList());
  }

  Stream<MonetizationSettings> watchSettings() {
    return _db
        .collection('settings')
        .doc('monetization')
        .snapshots()
        .map(MonetizationSettings.fromDoc);
  }

  Stream<Map<String, dynamic>> watchStats() {
    return _db.collection('stats').doc('global').snapshots().map((doc) {
      return doc.data() ?? {};
    });
  }

  Future<void> saveSettings(MonetizationSettings settings) {
    return _db.collection('settings').doc('monetization').set(settings.toMap());
  }
}
