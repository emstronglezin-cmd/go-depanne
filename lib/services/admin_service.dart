import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/backend_gate.dart';
import '../models/app_user.dart';
import '../models/mission.dart';
import '../models/monetization_settings.dart';
import 'local_store.dart';

class AdminService {
  bool get _local => !BackendGate.ready;

  SupabaseClient get _db => Supabase.instance.client;

  Stream<List<AppUser>> watchUsers() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.users);
    return _db.from('profiles').stream(primaryKey: ['id']).map((rows) {
      final list = rows.map((row) => AppUser.fromRow(Map<String, dynamic>.from(row))).toList();
      list.sort((a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
      if (list.length > 150) return list.sublist(0, 150);
      return list;
    });
  }

  Stream<List<Mission>> watchMissions() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.missions);
    return _db.from('missions').stream(primaryKey: ['id']).map((rows) {
      final list = rows.map((row) => Mission.fromRow(Map<String, dynamic>.from(row))).toList();
      list.sort((a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
      if (list.length > 80) return list.sublist(0, 80);
      return list;
    });
  }

  Stream<MonetizationSettings> watchSettings() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.settings);
    return _db.from('settings').stream(primaryKey: ['id']).eq('id', 'monetization').map((rows) {
      if (rows.isEmpty) return const MonetizationSettings();
      return MonetizationSettings.fromRow(Map<String, dynamic>.from(rows.first));
    });
  }

  Stream<Map<String, dynamic>> watchStats() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.stats);
    return _db.from('stats').stream(primaryKey: ['id']).eq('id', 'global').map((rows) {
      if (rows.isEmpty) return <String, dynamic>{};
      final row = Map<String, dynamic>.from(rows.first);
      return {
        'missionsCount': row['missions_count'] ?? 0,
        'usersCount': row['users_count'] ?? 0,
        'revenueXof': row['revenue_xof'] ?? 0,
        'activeTechnicians': row['active_technicians'] ?? 0,
      };
    });
  }

  Future<void> saveSettings(MonetizationSettings settings) {
    if (_local) return LocalStore.instance.saveSettings(settings);
    return _db.from('settings').update(settings.toMap()).eq('id', 'monetization');
  }
}
