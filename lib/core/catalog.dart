import 'package:flutter/material.dart';

class ServiceType {
  const ServiceType({
    required this.id,
    required this.label,
    required this.short,
    required this.icon,
    required this.price,
    required this.color,
    required this.blurb,
  });

  final String id;
  final String label;
  final String short;
  final IconData icon;
  final int price;
  final Color color;
  final String blurb;
}

const serviceCatalog = <ServiceType>[
  ServiceType(
    id: 'electricite',
    label: 'Électricité',
    short: 'Courant, tableau, prises',
    icon: Icons.electrical_services_rounded,
    price: 5000,
    color: Color(0xFF0F6E56),
    blurb: 'Pannes, disjoncteurs, installations.',
  ),
  ServiceType(
    id: 'plomberie',
    label: 'Plomberie',
    short: 'Fuites, robinets, canalisations',
    icon: Icons.plumbing_rounded,
    price: 5000,
    color: Color(0xFF1B6E86),
    blurb: 'Fuites, débouchage, chauffe-eau.',
  ),
  ServiceType(
    id: 'mecanique',
    label: 'Mécanique',
    short: 'Auto, moto, dépannage route',
    icon: Icons.car_repair_rounded,
    price: 7500,
    color: Color(0xFF8A5A12),
    blurb: 'Batterie, pneu, panne sur place.',
  ),
  ServiceType(
    id: 'climatisation',
    label: 'Climatisation',
    short: 'Split, entretien, gaz',
    icon: Icons.ac_unit_rounded,
    price: 10000,
    color: Color(0xFF2F6D86),
    blurb: 'Clim qui ne refroidit plus, entretien.',
  ),
  ServiceType(
    id: 'informatique',
    label: 'Informatique',
    short: 'PC, réseau, téléphones',
    icon: Icons.devices_rounded,
    price: 7500,
    color: Color(0xFF3E4C86),
    blurb: 'PC, Wi-Fi, téléphone, imprimante.',
  ),
  ServiceType(
    id: 'autres',
    label: 'Autres',
    short: 'Serrure, menuiserie, divers',
    icon: Icons.handyman_rounded,
    price: 5000,
    color: Color(0xFF6B4A3E),
    blurb: 'Un autre dépannage urgent.',
  ),
];

ServiceType serviceById(String id) {
  return serviceCatalog.firstWhere(
    (s) => s.id == id,
    orElse: () => serviceCatalog.last,
  );
}

const burkinaCities = <String>[
  'Ouagadougou',
  'Bobo-Dioulasso',
  'Koudougou',
  'Ouahigouya',
  'Banfora',
  'Kaya',
  'Tenkodogo',
  "Fada N'Gourma",
  'Dédougou',
  'Manga',
  'Gaoua',
  'Ziniaré',
];
