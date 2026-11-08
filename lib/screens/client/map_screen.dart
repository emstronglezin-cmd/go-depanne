import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../../core/geo.dart';
import '../../core/theme.dart';
import '../../models/technician_profile.dart';
import '../../providers/location_provider.dart';
import '../../services/technician_service.dart';
import 'technician_profile_screen.dart';

class NearbyMapScreen extends StatelessWidget {
  const NearbyMapScreen({super.key, this.serviceId});

  final String? serviceId;

  @override
  Widget build(BuildContext context) {
    final location = context.watch<LocationProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Autour de vous')),
      body: StreamBuilder<List<TechnicianProfile>>(
        stream: context.read<TechnicianService>().watchAvailable(),
        builder: (context, snap) {
          final techs = (snap.data ?? const <TechnicianProfile>[]).where((t) {
            if (!t.hasLocation) return false;
            if (serviceId == null) return true;
            return t.services.contains(serviceId);
          }).toList();
          final markers = <Marker>{
            Marker(
              markerId: const MarkerId('me'),
              position: LatLng(location.lat, location.lng),
              infoWindow: const InfoWindow(title: 'Vous'),
              icon: BitmapDescriptor.defaultMarkerWithHue(
                  BitmapDescriptor.hueAzure),
            ),
            for (final tech in techs)
              Marker(
                markerId: MarkerId(tech.id),
                position: LatLng(tech.lat!, tech.lng!),
                infoWindow: InfoWindow(
                  title: tech.name,
                  snippet: formatDistance(
                    distanceKm(
                        location.lat, location.lng, tech.lat!, tech.lng!),
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          TechnicianProfileScreen(technicianId: tech.id),
                    ),
                  ),
                ),
                icon: BitmapDescriptor.defaultMarkerWithHue(
                  tech.isFeatured
                      ? BitmapDescriptor.hueYellow
                      : BitmapDescriptor.hueGreen,
                ),
              ),
          };
          return Stack(
            children: [
              GoogleMap(
                initialCameraPosition: CameraPosition(
                  target: LatLng(location.lat, location.lng),
                  zoom: 13,
                ),
                myLocationEnabled: location.ready,
                myLocationButtonEnabled: true,
                markers: markers,
                onMapCreated: (_) {},
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: Material(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      techs.isEmpty
                          ? 'Aucun dépanneur localisé pour l’instant. La carte a besoin d’une clé Google Maps pour s’afficher.'
                          : '${techs.length} dépanneur${techs.length > 1 ? 's' : ''} sur la carte. Touchez un repère pour le profil.',
                      style: const TextStyle(height: 1.35),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
