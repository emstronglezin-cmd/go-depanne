import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/backend_gate.dart';
import '../models/technician_profile.dart';
import 'local_store.dart';

class TechnicianService {
  bool get _local => !BackendGate.ready;

  SupabaseClient get _db => Supabase.instance.client;

  Stream<TechnicianProfile?> watch(String uid) {
    if (_local) return LocalStore.instance.watchTechnician(uid);
    final tech = _db.from('technicians').stream(primaryKey: ['id']).eq('id', uid);
    final mine = _db.auth.currentUser?.id == uid;
    if (!mine) {
      return tech.map((rows) {
        if (rows.isEmpty) return null;
        return TechnicianProfile.fromRow(Map<String, dynamic>.from(rows.first));
      });
    }
    final priv = _db.from('technician_private').stream(primaryKey: ['id']).eq('id', uid);
    return Stream.multi((controller) {
      List<Map<String, dynamic>>? techRows;
      List<Map<String, dynamic>>? privRows;
      void emit() {
        if (techRows == null) return;
        if (techRows!.isEmpty) {
          controller.add(null);
          return;
        }
        var profile = TechnicianProfile.fromRow(Map<String, dynamic>.from(techRows!.first));
        if (privRows != null && privRows!.isNotEmpty) {
          profile = profile.mergePrivate(Map<String, dynamic>.from(privRows!.first));
        }
        controller.add(profile);
      }

      final left = tech.listen(
        (rows) {
          techRows = rows;
          emit();
        },
        onError: controller.addError,
      );
      final right = priv.listen(
        (rows) {
          privRows = rows;
          emit();
        },
        onError: controller.addError,
      );
      controller.onCancel = () {
        left.cancel();
        right.cancel();
      };
    });
  }

  Stream<List<TechnicianProfile>> watchAvailable() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.availableTechnicians);
    return _db.from('technicians').stream(primaryKey: ['id']).map((rows) {
      return rows
          .where((row) => row['verified'] == true && row['available'] == true)
          .map((row) => TechnicianProfile.fromRow(Map<String, dynamic>.from(row)))
          .toList();
    });
  }

  Stream<List<TechnicianProfile>> watchPendingValidation() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.pendingTechnicians);
    return _db.from('technicians').stream(primaryKey: ['id']).map((rows) {
      return rows
          .where((row) => row['verification_status'] == 'pending')
          .map((row) => TechnicianProfile.fromRow(Map<String, dynamic>.from(row)))
          .toList();
    });
  }

  Future<void> setAvailability(String uid, bool available) {
    if (_local) return LocalStore.instance.mergeTechnician(uid, {'available': available});
    return _db.from('technicians').update({'available': available}).eq('id', uid);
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
    return _db.from('technicians').update({
      'zone_radius_km': radiusKm,
      'lat': lat,
      'lng': lng,
      'city': city,
    }).eq('id', uid);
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
  }) async {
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
    await _db.from('technicians').update({
      'name': name,
      'bio': bio,
      'services': services,
      'indicative_price': indicativePrice,
      'city': city,
      if (photoUrl != null) 'photo_url': photoUrl,
    }).eq('id', uid);
    if (payoutPhone != null || payoutNetwork != null) {
      await _db.from('technician_private').update({
        if (payoutPhone != null) 'payout_phone': payoutPhone,
        if (payoutNetwork != null) 'payout_network': payoutNetwork,
      }).eq('id', uid);
    }
  }

  Future<void> setPhoto(String uid, String url) {
    if (_local) return LocalStore.instance.mergeTechnician(uid, {'photoUrl': url});
    return _db.from('technicians').update({'photo_url': url}).eq('id', uid);
  }

  Future<void> saveIdentityPath(String uid, String path) {
    if (_local) {
      return LocalStore.instance.mergeTechnician(uid, {
        'idDocumentPath': path,
        'verificationStatus': 'pending',
        'verified': false,
      });
    }
    return _db.from('technician_private').update({
      'id_document_path': path,
    }).eq('id', uid);
  }
}
