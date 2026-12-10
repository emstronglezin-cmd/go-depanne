import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_exception.dart';
import '../core/backend_gate.dart';
import '../core/local_backend_scope.dart';
import '../models/financial_models.dart';
import '../models/monetization_settings.dart';
import '../models/technician_profile.dart';
import 'local_store.dart';

class TechnicianService {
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

  Future<TechnicianProfile?> load(String uid) async {
    if (_local) return LocalStore.instance.technician(uid);
    final row =
        await _db.from('technicians').select().eq('id', uid).maybeSingle();
    if (row == null) return null;
    var profile = TechnicianProfile.fromRow(Map<String, dynamic>.from(row));
    if (_db.auth.currentUser?.id == uid) {
      final priv = await _db
          .from('technician_private')
          .select()
          .eq('id', uid)
          .maybeSingle();
      if (priv != null) {
        profile = profile.mergePrivate(Map<String, dynamic>.from(priv));
      }
    }
    return profile;
  }

  Stream<TechnicianProfile?> watch(String uid) async* {
    if (_local) {
      yield* LocalStore.instance.watchTechnician(uid);
      return;
    }
    yield await load(uid);
    final tech =
        _db.from('technicians').stream(primaryKey: ['id']).eq('id', uid);
    final mine = _db.auth.currentUser?.id == uid;
    if (!mine) {
      yield* tech.map((rows) {
        if (rows.isEmpty) return null;
        return TechnicianProfile.fromRow(Map<String, dynamic>.from(rows.first));
      });
      return;
    }
    final priv =
        _db.from('technician_private').stream(primaryKey: ['id']).eq('id', uid);
    yield* Stream.multi((controller) {
      List<Map<String, dynamic>>? techRows;
      List<Map<String, dynamic>>? privRows;
      void emit() {
        if (techRows == null) return;
        if (techRows!.isEmpty) {
          controller.add(null);
          return;
        }
        var profile = TechnicianProfile.fromRow(
            Map<String, dynamic>.from(techRows!.first));
        if (privRows != null && privRows!.isNotEmpty) {
          profile =
              profile.mergePrivate(Map<String, dynamic>.from(privRows!.first));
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
    if (_local)
      return LocalStore.instance
          .watch(LocalStore.instance.availableTechnicians);
    return _db.from('technicians').stream(primaryKey: ['id']).map((rows) {
      return rows
          .where((row) => row['verified'] == true && row['available'] == true)
          .map((row) =>
              TechnicianProfile.fromRow(Map<String, dynamic>.from(row)))
          .toList();
    });
  }

  Stream<List<TechnicianProfile>> watchPendingValidation() {
    if (_local)
      return LocalStore.instance.watch(LocalStore.instance.pendingTechnicians);
    return _db.from('technicians').stream(primaryKey: ['id']).map((rows) {
      return rows
          .where((row) =>
              row['verification_status'] == 'pending' ||
              row['verification_status'] == 'under_review')
          .map((row) =>
              TechnicianProfile.fromRow(Map<String, dynamic>.from(row)))
          .toList();
    });
  }

  Stream<MonetizationSettings> watchSettings() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.settings);
    return _db
        .from('settings')
        .stream(primaryKey: ['id'])
        .eq('id', 'monetization')
        .map((rows) {
          if (rows.isEmpty) return const MonetizationSettings();
          return MonetizationSettings.fromRow(
              Map<String, dynamic>.from(rows.first));
        });
  }

  Stream<List<KycReviewEntry>> watchKycReviews(String uid) {
    if (_local)
      return LocalStore.instance
          .watch(() => LocalStore.instance.kycReviews(uid));
    return _db
        .from('kyc_reviews')
        .stream(primaryKey: ['id'])
        .eq('technician_id', uid)
        .map((rows) {
          final items = rows
              .map((r) => KycReviewEntry.fromRow(Map<String, dynamic>.from(r)))
              .toList();
          items.sort((a, b) => (b.createdAt ?? DateTime(2000))
              .compareTo(a.createdAt ?? DateTime(2000)));
          return items;
        });
  }

  Stream<List<TechnicianEntitlement>> watchEntitlements(String uid) {
    if (_local)
      return LocalStore.instance
          .watch(() => LocalStore.instance.entitlements(uid));
    return _db
        .from('technician_entitlements')
        .stream(primaryKey: ['id'])
        .eq('technician_id', uid)
        .map((rows) {
          final items = rows
              .map((r) =>
                  TechnicianEntitlement.fromRow(Map<String, dynamic>.from(r)))
              .toList();
          items.sort((a, b) => (b.createdAt ?? DateTime(2000))
              .compareTo(a.createdAt ?? DateTime(2000)));
          return items;
        });
  }

  Stream<List<FinancialLedgerEntry>> watchLedger(String uid) {
    if (_local)
      return LocalStore.instance
          .watch(() => LocalStore.instance.ledger(technicianId: uid));
    return _db
        .from('financial_ledger')
        .stream(primaryKey: ['id'])
        .eq('technician_id', uid)
        .map((rows) {
          final items = rows
              .map((r) =>
                  FinancialLedgerEntry.fromRow(Map<String, dynamic>.from(r)))
              .toList();
          items.sort((a, b) => (b.createdAt ?? DateTime(2000))
              .compareTo(a.createdAt ?? DateTime(2000)));
          return items;
        });
  }

  Stream<List<MissionDispute>> watchMissionDisputes(String missionId) {
    if (_local) {
      return LocalStore.instance
          .watch(() => LocalStore.instance.disputes(missionId: missionId));
    }
    return _db
        .from('mission_disputes')
        .stream(primaryKey: ['id'])
        .eq('mission_id', missionId)
        .map((rows) => rows
            .map((r) => MissionDispute.fromRow(Map<String, dynamic>.from(r)))
            .toList());
  }

  Future<void> setAvailability(String uid, bool available) async {
    if (_local) {
      await LocalStore.instance.mergeTechnician(uid, {'available': available});
      return;
    }
    try {
      await _db
          .from('technicians')
          .update({'available': available}).eq('id', uid);
    } on PostgrestException catch (e) {
      throw AppException(e.message);
    }
  }

  Future<void> updateZone({
    required String uid,
    required double radiusKm,
    required double lat,
    required double lng,
    required String city,
  }) async {
    if (_local) {
      await LocalStore.instance.mergeTechnician(uid, {
        'zoneRadiusKm': radiusKm,
        'lat': lat,
        'lng': lng,
        'city': city,
      });
      return;
    }
    try {
      await _db.from('technicians').update({
        'zone_radius_km': radiusKm,
        'lat': lat,
        'lng': lng,
        'city': city,
      }).eq('id', uid);
    } on PostgrestException catch (e) {
      throw AppException(e.message);
    }
  }

  Future<void> updateProfileFields({
    required String uid,
    required String name,
    required String phone,
    required String city,
    bool technician = false,
  }) async {
    if (_local) {
      await LocalStore.instance
          .mergeTechnician(uid, {'name': name, 'city': city});
      return;
    }
    await _db.from('profiles').update({
      'name': name,
      'phone': phone,
      'city': city,
    }).eq('id', uid);
    if (technician) {
      await _db.from('technicians').update({
        'name': name,
        'city': city,
      }).eq('id', uid);
    }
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
      await LocalStore.instance.mergeTechnician(uid, {
        'name': name,
        'bio': bio,
        'services': services,
        'indicativePrice': indicativePrice,
        'city': city,
        if (photoUrl != null) 'photoUrl': photoUrl,
        if (payoutPhone != null) 'payoutPhone': payoutPhone,
        if (payoutNetwork != null) 'payoutNetwork': payoutNetwork,
      });
      return;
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
    if (_local)
      return LocalStore.instance.mergeTechnician(uid, {'photoUrl': url});
    return _db
        .from('technicians')
        .update({'photo_url': url.isEmpty ? null : url}).eq('id', uid);
  }
}
