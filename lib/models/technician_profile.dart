import 'package:cloud_firestore/cloud_firestore.dart';

class TechnicianProfile {
  const TechnicianProfile({
    required this.id,
    required this.name,
    required this.services,
    this.bio = '',
    this.photoUrl,
    this.city = 'Ouagadougou',
    this.rating = 0,
    this.reviewCount = 0,
    this.indicativePrice = 5000,
    this.available = false,
    this.verified = false,
    this.verificationStatus = 'pending',
    this.rejectionNote,
    this.zoneRadiusKm = 15,
    this.lat,
    this.lng,
    this.premiumUntil,
    this.featuredUntil,
    this.totalEarnings = 0,
    this.commissionDue = 0,
    this.commissionRate = 0.10,
    this.payoutPhone,
    this.payoutNetwork,
    this.idDocumentPath,
    this.createdAt,
  });

  final String id;
  final String name;
  final List<String> services;
  final String bio;
  final String? photoUrl;
  final String city;
  final double rating;
  final int reviewCount;
  final int indicativePrice;
  final bool available;
  final bool verified;
  final String verificationStatus;
  final String? rejectionNote;
  final double zoneRadiusKm;
  final double? lat;
  final double? lng;
  final DateTime? premiumUntil;
  final DateTime? featuredUntil;
  final int totalEarnings;
  final int commissionDue;
  final double commissionRate;
  final String? payoutPhone;
  final String? payoutNetwork;
  final String? idDocumentPath;
  final DateTime? createdAt;

  bool get isPremium =>
      premiumUntil != null && premiumUntil!.isAfter(DateTime.now());
  bool get isFeatured =>
      featuredUntil != null && featuredUntil!.isAfter(DateTime.now());
  bool get hasLocation => lat != null && lng != null;

  factory TechnicianProfile.fromDoc(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final geo = data['baseLocation'];
    return TechnicianProfile(
      id: doc.id,
      name: data['name'] as String? ?? 'Dépanneur',
      services: ((data['services'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      bio: data['bio'] as String? ?? '',
      photoUrl: data['photoUrl'] as String?,
      city: data['city'] as String? ?? 'Ouagadougou',
      rating: (data['rating'] as num?)?.toDouble() ?? 0,
      reviewCount: (data['reviewCount'] as num?)?.toInt() ?? 0,
      indicativePrice: (data['indicativePrice'] as num?)?.toInt() ?? 5000,
      available: data['available'] == true,
      verified: data['verified'] == true,
      verificationStatus: data['verificationStatus'] as String? ?? 'pending',
      rejectionNote: data['rejectionNote'] as String?,
      zoneRadiusKm: (data['zoneRadiusKm'] as num?)?.toDouble() ?? 15,
      lat: geo is GeoPoint ? geo.latitude : (data['lat'] as num?)?.toDouble(),
      lng: geo is GeoPoint ? geo.longitude : (data['lng'] as num?)?.toDouble(),
      premiumUntil: _date(data['premiumUntil']),
      featuredUntil: _date(data['featuredUntil']),
      totalEarnings: (data['totalEarnings'] as num?)?.toInt() ?? 0,
      commissionDue: (data['commissionDue'] as num?)?.toInt() ?? 0,
      commissionRate: (data['commissionRate'] as num?)?.toDouble() ?? 0.10,
      payoutPhone: data['payoutPhone'] as String?,
      payoutNetwork: data['payoutNetwork'] as String?,
      idDocumentPath: data['idDocumentPath'] as String?,
      createdAt: _date(data['createdAt']),
    );
  }
}

DateTime? _date(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}
