import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  /// Suivi suspendu (application en arrière-plan sans consentement, ou
  /// utilisateur qui a coupé le partage). Aucune position n'est demandée.
  bool _suspended = false;
  bool get suspended => _suspended;

  /// Consentement explicite au partage continu pendant une mission active.
  bool backgroundConsented = false;

  /// Vrai si une mission est en cours pour cet utilisateur.
  bool hasOngoingMission = false;

  /// Coupe le suivi : utilisé à l'entrée en arrière-plan sans consentement.
  void suspend() {
    _suspended = true;
    notifyListeners();
  }

  void resume() {
    _suspended = false;
    notifyListeners();
  }

  /// Le partage continu en arrière-plan est-il réellement autorisé ?
  bool get backgroundTrackingAllowed =>
      backgroundConsented && hasOngoingMission;

  void setBackgroundConsent(bool value) {
    backgroundConsented = value;
    notifyListeners();
  }

  /// Vrai si l'utilisateur a accepté le partage continu en arrière-plan.
  /// Persisté par utilisateur, révocable à tout moment.
  Future<void> loadConsent(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    backgroundConsented = prefs.getBool(_consentKey(uid)) ?? false;
    notifyListeners();
  }

  Future<void> saveConsent(String uid, bool value) async {
    backgroundConsented = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_consentKey(uid), value);
    notifyListeners();
  }

  String _consentKey(String uid) => 'godepanne.location.background.$uid';

  Future<void> refresh({String? uid, bool persist = true}) async {
    if (_suspended) return;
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
