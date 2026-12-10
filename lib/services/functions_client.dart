import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_exception.dart';
import '../core/backend_gate.dart';
import '../core/local_backend_scope.dart';
import '../core/pending_actions.dart';

class FunctionsClient {
  SupabaseClient get _db {
    if (!BackendGate.serverReady) {
      throw AppException(BackendGate.userMessage);
    }
    return Supabase.instance.client;
  }

  Future<Map<String, dynamic>> call(
    String name, [
    Map<String, dynamic>? data,
  ]) async {
    final payload = data ?? <String, dynamic>{};
    if (LocalBackendScope.isInstalled) {
      return LocalBackendScope.store!.call(name, payload);
    }
    if (!BackendGate.ready) {
      // Aucun repli local : une opération sensible échoue franchement, les
      // autres peuvent partir dans la file d'attente de l'appelant.
      throw AppException(
        SensitiveOperations.isBlocked(name)
            ? 'Cette opération nécessite le serveur. Réessayez une fois connecté.'
            : BackendGate.userMessage,
      );
    }
    try {
      switch (name) {
        case 'createPayment':
          return await _function('create-saspay-payment', payload);
        case 'verifyPayment':
          return await _function('verify-saspay-payment', payload);
        case 'listPaymentNetworks':
          return await _function('list-payment-networks', payload);
        case 'confirmPaymentOtp':
          return await _function('confirm-saspay-otp', payload);
        case 'deleteMyAccount':
          return await _function('delete-account', payload);
        case 'respondToMission':
          return await _rpc('respond_to_mission', {
            'p_mission_id': payload['missionId'],
            'p_accept': payload['accept'] == true,
            'p_agreed_price': payload['agreedPrice'],
          });
        case 'updateMissionStatus':
          return await _rpc('update_mission_status', {
            'p_mission_id': payload['missionId'],
            'p_status': payload['status'],
            'p_reason': payload['reason'],
          });
        case 'declareCashPayment':
          return await _rpc('declare_cash_payment', {
            'p_mission_id': payload['missionId'],
          });
        case 'rateMission':
          return await _rpc('rate_mission', {
            'p_mission_id': payload['missionId'],
            'p_rating': payload['rating'],
            'p_review': payload['review'],
          });
        case 'saveKycDraftSide':
          return await _rpc('save_kyc_draft_side', {
            'p_side': payload['side'],
            'p_path': payload['path'],
            'p_doc_type': payload['docType'] ?? 'cnib',
            'p_mime': payload['mime'] ?? 'image/jpeg',
            'p_size': payload['size'] ?? 0,
          });
        case 'clearKycSide':
          return await _rpc('clear_kyc_side', {
            'p_side': payload['side'],
          });
        case 'submitKycDossier':
          return await _rpc('submit_kyc_dossier', {
            'p_doc_type': payload['docType'],
          });
        case 'startKycReview':
          return await _rpc('start_kyc_review', {
            'p_uid': payload['uid'],
          });
        case 'reviewKycDossier':
          return await _rpc('review_kyc_dossier', {
            'p_uid': payload['uid'],
            'p_decision': payload['decision'],
            'p_note': payload['note'],
          });
        case 'validateTechnician':
          return await _rpc('validate_technician', {
            'p_uid': payload['uid'],
            'p_approved': payload['approved'] == true,
            'p_note': payload['note'],
          });
        case 'openCommissionDispute':
          return await _rpc('open_commission_dispute', {
            'p_mission_id': payload['missionId'],
            'p_reason': payload['reason'],
            'p_claimed_amount': payload['claimedAmount'],
          });
        case 'resolveCommissionDispute':
          return await _rpc('resolve_commission_dispute', {
            'p_dispute_id': payload['disputeId'],
            'p_status': payload['status'],
            'p_adjustment_delta': payload['adjustmentDelta'] ?? 0,
            'p_note': payload['note'],
          });
        case 'acceptCgu':
          return await _rpc('accept_cgu', {
            'p_version': payload['version'],
          });
        case 'blockUser':
          return await _function('admin-ops', {
            'action': payload['blocked'] == true ? 'block' : 'unblock',
            'uid': payload['uid'],
          });
        case 'setUserBlocked':
          return await _rpc('set_user_blocked', {
            'p_uid': payload['uid'],
            'p_blocked': payload['blocked'] == true,
          });
        case 'canClaimAdmin':
        case 'claimAdmin':
          // L'auto-promotion administrateur est supprimée : elle contournait la
          // double authentification et dépendait d'une simple liste d'e-mails.
          // Le rôle est désormais posé par le serveur (`promote_admin`).
          throw AppException(
            'La promotion administrateur se fait par un administrateur existant.',
          );
        case 'sendPush':
          return await _function('dispatch-push', payload);
        default:
          throw AppException('Opération inconnue.');
      }
    } on PostgrestException catch (e) {
      throw AppException(e.message);
    } on FunctionException catch (e) {
      throw AppException(_functionMessage(e));
    }
  }

  Future<Map<String, dynamic>> _rpc(
      String name, Map<String, dynamic> params) async {
    final raw = await _db.rpc(name, params: params);
    if (raw is Map) {
      return raw.map((key, value) => MapEntry(key.toString(), value));
    }
    return {'ok': true, 'data': raw};
  }

  Future<Map<String, dynamic>> _function(
      String name, Map<String, dynamic> body) async {
    final response = await _db.functions.invoke(name, body: body);
    final data = response.data;
    if (response.status >= 400) {
      throw AppException(
          _bodyMessage(data) ?? 'Opération impossible pour le moment.');
    }
    if (data is Map) {
      return data.map((key, value) => MapEntry(key.toString(), value));
    }
    return {'ok': true, 'data': data};
  }

  String _functionMessage(FunctionException error) {
    final details = error.details;
    return _bodyMessage(details) ??
        error.reasonPhrase ??
        'Opération impossible pour le moment.';
  }

  String? _bodyMessage(dynamic data) {
    if (data is Map &&
        data['message'] is String &&
        (data['message'] as String).isNotEmpty) {
      return data['message'] as String;
    }
    if (data is String && data.isNotEmpty) return data;
    return null;
  }
}
