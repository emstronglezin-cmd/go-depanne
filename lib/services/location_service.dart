import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

import '../core/app_exception.dart';

class LocationFix {
  const LocationFix({
    required this.lat,
    required this.lng,
    this.address,
    this.city,
  });

  final double lat;
  final double lng;
  final String? address;
  final String? city;
}

class LocationService {
  LocationSettings _settings() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        forceLocationManager: true,
        timeLimit: const Duration(seconds: 12),
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      timeLimit: Duration(seconds: 12),
    );
  }

  Future<LocationFix> current() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      throw AppException('Activez la localisation du téléphone.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw AppException(
        'Autorisez la localisation pour trouver un dépanneur proche.',
      );
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: _settings(),
    );
    String? address;
    String? city;
    try {
      final marks = await Geocoding().placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );
      if (marks.isNotEmpty) {
        final mark = marks.first;
        final locality = mark.locality?.trim() ?? '';
        final area = mark.subAdministrativeArea?.trim() ?? '';
        city = locality.isNotEmpty ? locality : (area.isNotEmpty ? area : null);
        final parts = <String>[
          if ((mark.street ?? '').trim().isNotEmpty) mark.street!.trim(),
          if ((mark.subLocality ?? '').trim().isNotEmpty)
            mark.subLocality!.trim(),
          if (locality.isNotEmpty) locality,
        ];
        address = parts.join(', ');
      }
    } catch (_) {
      address = null;
    }
    return LocationFix(
      lat: position.latitude,
      lng: position.longitude,
      address: address,
      city: city,
    );
  }
}
