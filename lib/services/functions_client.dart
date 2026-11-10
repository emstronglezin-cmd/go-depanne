import 'package:cloud_functions/cloud_functions.dart';

import '../core/app_config.dart';
import '../core/app_exception.dart';
import '../core/firebase_gate.dart';
import 'local_store.dart';

class FunctionsClient {
  FunctionsClient({FirebaseFunctions? functions}) : _functions = functions;

  final FirebaseFunctions? _functions;

  FirebaseFunctions get _live =>
      _functions ??
      FirebaseFunctions.instanceFor(region: AppConfig.functionsRegion);

  Future<Map<String, dynamic>> call(
    String name, [
    Map<String, dynamic>? data,
  ]) async {
    if (!FirebaseGate.ready) {
      return LocalStore.instance.call(name, data ?? {});
    }
    try {
      final result = await _live.httpsCallable(name).call(data ?? {});
      final raw = result.data;
      if (raw is Map) {
        return raw.map((key, value) => MapEntry(key.toString(), value));
      }
      return {'ok': true, 'data': raw};
    } on FirebaseFunctionsException catch (e) {
      throw AppException(e.message ?? 'Opération impossible pour le moment.');
    }
  }
}
