import 'package:cloud_functions/cloud_functions.dart';

import '../core/app_config.dart';
import '../core/app_exception.dart';

class FunctionsClient {
  FunctionsClient({FirebaseFunctions? functions})
      : _functions = functions ??
            FirebaseFunctions.instanceFor(region: AppConfig.functionsRegion);

  final FirebaseFunctions _functions;

  Future<Map<String, dynamic>> call(
    String name, [
    Map<String, dynamic>? data,
  ]) async {
    try {
      final result = await _functions.httpsCallable(name).call(data ?? {});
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
