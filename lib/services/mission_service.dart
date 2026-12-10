import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_exception.dart';
import '../core/backend_gate.dart';
import '../core/local_backend_scope.dart';
import '../models/chat_message.dart';
import '../models/mission.dart';
import 'local_store.dart';

class MissionService {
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

  Stream<List<Mission>> watchClient(String uid) {
    if (_local) {
      return LocalStore.instance
          .watch(() => LocalStore.instance.missions(clientId: uid));
    }
    return _db
        .from('my_missions_view')
        .stream(primaryKey: ['id'])
        .eq('client_id', uid)
        .map((rows) => _missions(rows));
  }

  Stream<List<Mission>> watchTechnician(String uid) {
    if (_local) {
      return LocalStore.instance
          .watch(() => LocalStore.instance.missions(technicianId: uid));
    }
    return _db
        .from('my_missions_view')
        .stream(primaryKey: ['id'])
        .eq('technician_id', uid)
        .map((rows) => _missions(rows));
  }

  /// Missions ouvertes vues par un dépanneur.
  ///
  /// Passe par `open_missions_view` : position arrondie à ~500 m, adresse
  /// tronquée, ni téléphone ni coordonnées exactes (règle serveur, pas UI).
  Stream<List<Mission>> watchOpenBroadcasts() {
    if (_local) {
      return LocalStore.instance
          .watch(() => LocalStore.instance.missions(status: 'pending'));
    }
    return _db.from('open_missions_view').stream(
        primaryKey: ['id']).map((rows) => _missions(rows, exactAddress: false));
  }

  Stream<Mission?> watchOne(String id) {
    if (_local)
      return LocalStore.instance
          .watch(() => LocalStore.instance.oneMission(id));
    return _db
        .from('my_missions_view')
        .stream(primaryKey: ['id'])
        .eq('id', id)
        .map((rows) {
          if (rows.isEmpty) return null;
          return Mission.fromRow(Map<String, dynamic>.from(rows.first));
        });
  }

  List<Mission> _missions(List<Map<String, dynamic>> rows,
      {bool exactAddress = true}) {
    final list = rows
        .map((row) => Mission.fromRow(
              Map<String, dynamic>.from(row),
              id: row['id'] as String?,
            ))
        .map(
            (mission) => exactAddress ? mission : mission.withoutExactAddress())
        .toList();
    list.sort((a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
        .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
    if (list.length > 50) return list.sublist(0, 50);
    return list;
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
    try {
      final row = await _db
          .from('missions')
          .insert({
            'client_id': clientId,
            'client_name': clientName,
            'technician_id': technicianId,
            'service_type': serviceType,
            'description': description.trim(),
            'address': address.trim(),
            'city': city,
            'lat': lat,
            'lng': lng,
            'indicative_price': indicativePrice,
            'photo_url': photoUrl,
            'status': 'pending',
            'payment_status': 'unpaid',
            'payment_method': 'none',
            'commission_amount': 0,
            'commission_paid': false,
            'payout_status': 'none',
          })
          .select('id')
          .single();
      return row['id'] as String;
    } on PostgrestException catch (e) {
      throw AppException(e.message);
    }
  }

  Future<void> attachPhoto(String missionId, String url) {
    if (_local) return LocalStore.instance.attachPhoto(missionId, url);
    return _db.from('missions').update({'photo_url': url}).eq('id', missionId);
  }

  Stream<List<ChatMessage>> watchMessages(String missionId) {
    if (_local)
      return LocalStore.instance
          .watch(() => LocalStore.instance.messages(missionId));
    return _db
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('mission_id', missionId)
        .map((rows) {
          final list = rows
              .map((row) => ChatMessage.fromRow(Map<String, dynamic>.from(row)))
              .toList();
          list.sort((a, b) =>
              (a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(
                  b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
          if (list.length > 200) return list.sublist(list.length - 200);
          return list;
        });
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
    try {
      await _db.from('messages').insert({
        'mission_id': missionId,
        'sender_id': senderId,
        'body': trimmed,
        'type': 'text',
      });
    } on PostgrestException catch (e) {
      throw AppException(e.message);
    }
  }
}
