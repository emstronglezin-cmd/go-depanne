import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/firebase_gate.dart';
import '../models/app_user.dart';
import '../models/mission.dart';
import '../models/monetization_settings.dart';
import 'local_store.dart';

class AdminService {
  AdminService({FirebaseFirestore? firestore}) : _dbOverride = firestore;

  final FirebaseFirestore? _dbOverride;

  bool get _local => !FirebaseGate.ready;

  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;

  Stream<List<AppUser>> watchUsers() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.users);
    return _db
        .collection('users')
        .orderBy('createdAt', descending: true)
        .limit(150)
        .snapshots()
        .map((s) => s.docs.map(AppUser.fromDoc).toList());
  }

  Stream<List<Mission>> watchMissions() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.missions);
    return _db
        .collection('missions')
        .orderBy('createdAt', descending: true)
        .limit(80)
        .snapshots()
        .map((s) => s.docs.map(Mission.fromDoc).toList());
  }

  Stream<MonetizationSettings> watchSettings() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.settings);
    return _db
        .collection('settings')
        .doc('monetization')
        .snapshots()
        .map(MonetizationSettings.fromDoc);
  }

  Stream<Map<String, dynamic>> watchStats() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.stats);
    return _db.collection('stats').doc('global').snapshots().map((doc) {
      return doc.data() ?? {};
    });
  }

  Future<void> saveSettings(MonetizationSettings settings) {
    if (_local) return LocalStore.instance.saveSettings(settings);
    return _db.collection('settings').doc('monetization').set(settings.toMap());
  }
}
