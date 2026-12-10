import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/backend_gate.dart';
import '../core/local_backend_scope.dart';
import '../models/app_notice.dart';

class NotificationService {
  SupabaseClient get _db => Supabase.instance.client;

  Future<void> requestPermission() async {}

  Future<String?> token() async => null;

  Stream<String> tokenRefresh() => const Stream.empty();

  /// Enregistre un jeton réel d'appareil. N'invente rien : sans jeton, aucun enregistrement.
  Future<void> saveDeviceToken({
    required String token,
    required String platform,
  }) async {
    if (LocalBackendScope.isInstalled || !BackendGate.ready || token.length < 20) return;
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return;
    if (platform != 'android' && platform != 'ios') return;
    await _db.from('device_tokens').upsert({
      'user_id': uid,
      'token': token,
      'platform': platform,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'token');
  }

  Future<void> removeDeviceToken(String token) async {
    if (LocalBackendScope.isInstalled || !BackendGate.ready || token.isEmpty) return;
    await _db.from('device_tokens').delete().eq('token', token);
  }

  Stream<AppNotice> incoming() {
    if (LocalBackendScope.isInstalled || !BackendGate.ready) return const Stream.empty();
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return const Stream.empty();
    final seen = <String>{};
    var first = true;
    return _db.from('notifications').stream(primaryKey: ['id']).eq('user_id', uid).expand((rows) {
      if (first) {
        first = false;
        for (final row in rows) {
          final id = row['id'];
          if (id is String) seen.add(id);
        }
        return const <AppNotice>[];
      }
      final fresh = <AppNotice>[];
      for (final row in rows) {
        final id = row['id'];
        if (id is! String || !seen.add(id)) continue;
        final mission = row['mission_id'];
        fresh.add(AppNotice(
          title: row['title'] as String? ?? 'Go Dépanne',
          body: row['body'] as String? ?? '',
          missionId: mission is String && mission.isNotEmpty ? mission : null,
        ));
      }
      return fresh;
    });
  }
}
