import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_exception.dart';
import '../core/backend_gate.dart';
import '../core/local_backend_scope.dart';
import '../models/app_user.dart';
import '../models/app_settings.dart';
import '../models/financial_models.dart';
import '../models/mission.dart';
import '../models/monetization_settings.dart';
import '../models/technician_profile.dart';
import 'local_store.dart';

class AdminService {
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

  Stream<List<AppUser>> watchUsers() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.users);
    return _db.from('profiles').stream(primaryKey: ['id']).map((rows) {
      final list = rows
          .map((row) => AppUser.fromRow(Map<String, dynamic>.from(row)))
          .toList();
      list.sort((a, b) => (b.createdAt ??
              DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
      if (list.length > 150) return list.sublist(0, 150);
      return list;
    });
  }

  Stream<List<Mission>> watchMissions() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.missions);
    return _db.from('missions').stream(primaryKey: ['id']).map((rows) {
      final list = rows
          .map((row) => Mission.fromRow(Map<String, dynamic>.from(row)))
          .toList();
      list.sort((a, b) => (b.createdAt ??
              DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
      if (list.length > 80) return list.sublist(0, 80);
      return list;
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

  Stream<Map<String, dynamic>> watchStats() {
    if (_local) return LocalStore.instance.watch(LocalStore.instance.stats);
    return _db
        .from('stats')
        .stream(primaryKey: ['id'])
        .eq('id', 'global')
        .map((rows) {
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

  Stream<List<TechnicianProfile>> watchAllTechnicians() {
    if (_local)
      return LocalStore.instance.watch(LocalStore.instance.allTechnicians);
    final techsStream = _db.from('technicians').stream(primaryKey: ['id']);
    final privStream =
        _db.from('technician_private').stream(primaryKey: ['id']);
    return Stream.multi((controller) {
      List<Map<String, dynamic>>? techRows;
      List<Map<String, dynamic>>? privRows;

      void emit() {
        if (techRows == null) return;
        final privById = <String, Map<String, dynamic>>{
          for (final row in privRows ?? const <Map<String, dynamic>>[])
            if (row['id'] is String)
              row['id'] as String: Map<String, dynamic>.from(row),
        };
        final list = techRows!.map((row) {
          final tech =
              TechnicianProfile.fromRow(Map<String, dynamic>.from(row));
          return tech.mergePrivate(privById[tech.id]);
        }).toList();
        list.sort((a, b) => (b.createdAt ??
                DateTime.fromMillisecondsSinceEpoch(0))
            .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
        controller.add(list);
      }

      final left = techsStream.listen(
        (rows) {
          techRows = rows;
          emit();
        },
        onError: controller.addError,
      );
      final right = privStream.listen(
        (rows) {
          privRows = rows;
          emit();
        },
        onError: (_) {
          // Keep public technician list functional even if private stream delays
          privRows ??= const [];
          emit();
        },
      );
      controller.onCancel = () {
        left.cancel();
        right.cancel();
      };
    });
  }

  Future<AdminKycDossier> loadKycDossier(String uid) async {
    if (_local) return LocalStore.instance.adminKycDossier(uid);
    final techRow =
        await _db.from('technicians').select().eq('id', uid).maybeSingle();
    if (techRow == null) throw AppException('Dossier introuvable.');
    final privRow = await _db
        .from('technician_private')
        .select()
        .eq('id', uid)
        .maybeSingle();
    final profRow =
        await _db.from('profiles').select().eq('id', uid).maybeSingle();
    final revRows = await _db
        .from('kyc_reviews')
        .select()
        .eq('technician_id', uid)
        .order('created_at', ascending: false);

    var tech = TechnicianProfile.fromRow(Map<String, dynamic>.from(techRow));
    if (privRow != null) {
      tech = tech.mergePrivate(Map<String, dynamic>.from(privRow));
    }
    final user = profRow == null
        ? null
        : AppUser.fromRow(Map<String, dynamic>.from(profRow));
    final reviews = revRows
        .map((r) => KycReviewEntry.fromRow(Map<String, dynamic>.from(r)))
        .toList();
    return AdminKycDossier(technician: tech, user: user, reviews: reviews);
  }

  Stream<List<MissionDispute>> watchDisputes() {
    if (_local)
      return LocalStore.instance.watch(() => LocalStore.instance.disputes());
    return _db.from('mission_disputes').stream(primaryKey: ['id']).map((rows) {
      final items = rows
          .map((r) => MissionDispute.fromRow(Map<String, dynamic>.from(r)))
          .toList();
      items.sort((a, b) => (b.createdAt ?? DateTime(2000))
          .compareTo(a.createdAt ?? DateTime(2000)));
      return items;
    });
  }

  Stream<List<FinancialLedgerEntry>> watchRecentLedger() {
    if (_local)
      return LocalStore.instance.watch(() => LocalStore.instance.ledger());
    return _db.from('financial_ledger').stream(primaryKey: ['id']).map((rows) {
      final items = rows
          .map(
              (r) => FinancialLedgerEntry.fromRow(Map<String, dynamic>.from(r)))
          .toList();
      items.sort((a, b) => (b.createdAt ?? DateTime(2000))
          .compareTo(a.createdAt ?? DateTime(2000)));
      if (items.length > 80) return items.sublist(0, 80);
      return items;
    });
  }

  /// Réglages globaux (mode maintenance). Flux public : tous les comptes
  /// authentifiés lisent la ligne ; seule l'administration la modifie, via
  /// [setMaintenance]. Hors serveur (démo locale), la maintenance n'existe pas.
  Stream<AppSettings> watchAppSettings() {
    if (_local) return const Stream<AppSettings>.empty();
    return _db
        .from('app_settings')
        .stream(primaryKey: ['id'])
        .eq('id', 'app')
        .map((rows) => rows.isEmpty
            ? const AppSettings()
            : AppSettings.fromRow(Map<String, dynamic>.from(rows.first)));
  }

  /// Active ou désactive le mode maintenance.
  ///
  /// Le serveur ([`set_maintenance`](SECURITY DEFINER)) refuse la demande si
  /// l'appelant n'est pas administrateur ou si sa session n'a pas franchi la
  /// double authentification (`aal2`). L'interface appelle donc toujours
  /// `ensureAdminMfa` avant, pour proposer l'enrôlement au lieu d'une erreur.
  Future<void> setMaintenance({
    required bool enabled,
    required String message,
  }) async {
    if (_local) throw AppException(BackendGate.userMessage);
    try {
      await _db.rpc('set_maintenance', params: {
        'p_enabled': enabled,
        'p_message': message,
      });
    } on PostgrestException catch (e) {
      throw AppException(e.message);
    }
  }

  Future<void> saveSettings(MonetizationSettings settings) async {
    if (_local) {
      await LocalStore.instance.saveSettings(settings);
      return;
    }
    try {
      await _db
          .from('settings')
          .update(settings.toMap())
          .eq('id', 'monetization');
    } on PostgrestException catch (e) {
      throw AppException(e.message);
    }
  }
}
