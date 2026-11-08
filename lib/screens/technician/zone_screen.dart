import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_config.dart';
import '../../core/catalog.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/technician_service.dart';
import '../../widgets/ui.dart';

class ZoneScreen extends StatefulWidget {
  const ZoneScreen({super.key});

  @override
  State<ZoneScreen> createState() => _ZoneScreenState();
}

class _ZoneScreenState extends State<ZoneScreen> {
  double _radius = 15;
  String _city = AppConfig.defaultCity;
  bool _ready = false;
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final uid = context.watch<AuthProvider>().user?.id;
    final location = context.watch<LocationProvider>();
    if (uid == null) return const SizedBox.shrink();
    return Scaffold(
      appBar: AppBar(title: const Text('Zone')),
      body: StreamBuilder(
        stream: context.read<TechnicianService>().watch(uid),
        builder: (context, snap) {
          final tech = snap.data;
          if (tech != null && !_ready) {
            _radius = tech.zoneRadiusKm;
            _city = tech.city;
            _ready = true;
          }
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Où intervenez-vous ?',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                location.ready
                    ? 'Position actuelle utilisée comme centre : ${location.address ?? location.city}.'
                    : 'Activez la localisation pour centrer la zone sur vous.',
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue:
                    burkinaCities.contains(_city) ? _city : burkinaCities.first,
                decoration: const InputDecoration(labelText: 'Ville'),
                items: [
                  for (final city in burkinaCities)
                    DropdownMenuItem(value: city, child: Text(city)),
                ],
                onChanged: (v) => setState(() => _city = v ?? _city),
              ),
              const SizedBox(height: 16),
              Text('Rayon : ${_radius.round()} km',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Slider(
                value: _radius.clamp(2, AppConfig.maxZoneKm),
                min: 2,
                max: AppConfig.maxZoneKm,
                divisions: 39,
                onChanged: (v) => setState(() => _radius = v),
              ),
              const SizedBox(height: 12),
              GdButton(
                label: 'Enregistrer la zone',
                loading: _saving,
                onPressed: () async {
                  setState(() => _saving = true);
                  try {
                    await context.read<TechnicianService>().updateZone(
                          uid: uid,
                          radiusKm: _radius,
                          lat: location.lat,
                          lng: location.lng,
                          city: _city,
                        );
                    if (context.mounted) {
                      showAppSnack(context, 'Zone enregistrée.');
                      Navigator.pop(context);
                    }
                  } catch (e) {
                    if (context.mounted) {
                      showAppSnack(context, '$e', error: true);
                    }
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
