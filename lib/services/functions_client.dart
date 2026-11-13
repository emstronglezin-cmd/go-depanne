import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_exception.dart';
import '../core/backend_gate.dart';
import 'local_store.dart';

class FunctionsClient {
  SupabaseClient get _db => Supabase.instance.client;

  Future<Map<String, dynamic>> call(
    String name, [
    Map<String, dynamic>? data,
  ]) async {
    final payload = data ?? <String, dynamic>{};
    if (!BackendGate.ready) {
      return LocalStore.instance.call(name, payload);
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
        case 'validateTechnician':
          return await _rpc('validate_technician', {
            'p_uid': payload['uid'],
            'p_approved': payload['approved'] == true,
            'p_note': payload['note'],
          });
        case 'setUserBlocked':
          return await _rpc('set_user_blocked', {
            'p_uid': payload['uid'],
            'p_blocked': payload['blocked'] == true,
          });
        case 'claimAdmin':
          return await _rpc('claim_admin', const {});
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

  Future<Map<String, dynamic>> _rpc(String name, Map<String, dynamic> params) async {
    final raw = await _db.rpc(name, params: params);
    if (raw is Map) {
      return raw.map((key, value) => MapEntry(key.toString(), value));
    }
    return {'ok': true, 'data': raw};
  }

  Future<Map<String, dynamic>> _function(String name, Map<String, dynamic> body) async {
    final response = await _db.functions.invoke(name, body: body);
    final data = response.data;
    if (response.status >= 400) {
      throw AppException(_bodyMessage(data) ?? 'Opération impossible pour le moment.');
    }
    if (data is Map) {
      return data.map((key, value) => MapEntry(key.toString(), value));
    }
    return {'ok': true, 'data': data};
  }

  String _functionMessage(FunctionException error) {
    final details = error.details;
    return _bodyMessage(details) ?? error.reasonPhrase ?? 'Opération impossible pour le moment.';
  }

  String? _bodyMessage(dynamic data) {
    if (data is Map && data['message'] is String && (data['message'] as String).isNotEmpty) {
      return data['message'] as String;
    }
    if (data is String && data.isNotEmpty) return data;
    return null;
  }
}
