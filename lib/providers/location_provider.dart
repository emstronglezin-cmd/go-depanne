import 'package:flutter/foundation.dart';

import '../core/app_config.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';

class LocationProvider extends ChangeNotifier {
  LocationProvider({LocationService? service, AuthService? auth})
      : _service = service ?? LocationService(),
        _auth = auth ?? AuthService();

  final LocationService _service;
  final AuthService _auth;

  double lat = AppConfig.defaultLat;
  double lng = AppConfig.defaultLng;
  String? address;
  String city = AppConfig.defaultCity;
  bool loading = false;
  String? error;
  bool ready = false;

  Future<void> refresh({String? uid, bool persist = true}) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final fix = await _service.current();
      lat = fix.lat;
      lng = fix.lng;
      address = fix.address;
      if (fix.city != null && fix.city!.isNotEmpty) city = fix.city!;
      ready = true;
      if (persist && uid != null) {
        await _auth.updateLocation(uid, lat, lng, city);
      }
    } catch (e) {
      error = e.toString().replaceFirst('AppException: ', '');
    } finally {
      loading = false;
      notifyListeners();
    }
  }
}
