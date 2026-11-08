import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalog.dart';
import '../../core/geo.dart';
import '../../core/theme.dart';
import '../../providers/location_provider.dart';
import '../../services/technician_service.dart';
import '../../widgets/ui.dart';
import '../mission/create_request_screen.dart';

class TechnicianProfileScreen extends StatelessWidget {
  const TechnicianProfileScreen({super.key, required this.technicianId});

  final String technicianId;

  @override
  Widget build(BuildContext context) {
    final location = context.watch<LocationProvider>();
    return StreamBuilder(
      stream: context.read<TechnicianService>().watch(technicianId),
      builder: (context, snap) {
        final tech = snap.data;
        if (tech == null) {
          return const Scaffold(
              body: Center(
                  child: CircularProgressIndicator(color: AppColors.forest)));
        }
        final km = tech.hasLocation
            ? distanceKm(location.lat, location.lng, tech.lat!, tech.lng!)
            : null;
        return Scaffold(
          appBar: AppBar(title: const Text('Profil')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              Row(
                children: [
                  AvatarView(url: tech.photoUrl, name: tech.name, radius: 36),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tech.name,
                            style: const TextStyle(
                                fontSize: 22, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            RatingStars(value: tech.rating),
                            const SizedBox(width: 6),
                            Text('${tech.reviewCount} avis',
                                style: const TextStyle(color: AppColors.muted)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (tech.verified) const StatusChip(status: 'completed'),
                  if (tech.available) const Chip(label: Text('Disponible')),
                  if (!tech.available) const Chip(label: Text('Indisponible')),
                  Chip(label: Text(formatDistance(km))),
                  Chip(label: Text(tech.city)),
                ],
              ),
              const SizedBox(height: 16),
              GdCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Prix indicatif',
                        style: TextStyle(color: AppColors.muted)),
                    const SizedBox(height: 4),
                    PriceText(tech.indicativePrice, size: 26),
                    const SizedBox(height: 6),
                    const Text(
                      'Le prix final est confirmé quand le dépanneur accepte. La commission Go Dépanne est de 10 %.',
                      style: TextStyle(color: AppColors.muted, height: 1.35),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(tech.bio.isEmpty ? 'Pas encore de présentation.' : tech.bio,
                  style: const TextStyle(height: 1.4, fontSize: 16)),
              const SizedBox(height: 16),
              const SectionTitle('Métiers'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final id in tech.services)
                    Chip(
                      avatar: Icon(serviceById(id).icon, size: 18),
                      label: Text(serviceById(id).label),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                  'Zone d’intervention : ${tech.zoneRadiusKm.toStringAsFixed(0)} km',
                  style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 22),
              GdButton(
                label: 'Demander une intervention',
                icon: Icons.send_rounded,
                onPressed: tech.available
                    ? () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CreateRequestScreen(
                              serviceId: tech.services.isEmpty
                                  ? 'autres'
                                  : tech.services.first,
                              technicianId: tech.id,
                              technicianName: tech.name,
                              suggestedPrice: tech.indicativePrice,
                            ),
                          ),
                        )
                    : null,
              ),
              if (!tech.available)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Ce dépanneur n’est pas disponible. Choisissez-en un autre ou envoyez une demande ouverte.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
