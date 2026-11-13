import '../core/rows.dart';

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

  factory TechnicianProfile.fromRow(Map<String, dynamic> data, {String? id}) {
    final services = data['services'];
    return TechnicianProfile(
      id: id ?? data['id'] as String? ?? '',
      name: data['name'] as String? ?? 'Dépanneur',
      services: services is List
          ? services.map((e) => e.toString()).toList()
          : const <String>[],
      bio: data['bio'] as String? ?? '',
      photoUrl: (data['photo_url'] ?? data['photoUrl']) as String?,
      city: data['city'] as String? ?? 'Ouagadougou',
      rating: doubleOf(data['rating']) ?? 0,
      reviewCount: intOf(data['review_count'] ?? data['reviewCount']),
      indicativePrice: intOf(data['indicative_price'] ?? data['indicativePrice'], 5000),
      available: boolOf(data['available']),
      verified: boolOf(data['verified']),
      verificationStatus:
          (data['verification_status'] ?? data['verificationStatus']) as String? ??
              'pending',
      rejectionNote: (data['rejection_note'] ?? data['rejectionNote']) as String?,
      zoneRadiusKm: doubleOf(data['zone_radius_km'] ?? data['zoneRadiusKm']) ?? 15,
      lat: doubleOf(data['lat']),
      lng: doubleOf(data['lng']),
      premiumUntil: dateOf(data['premium_until'] ?? data['premiumUntil']),
      featuredUntil: dateOf(data['featured_until'] ?? data['featuredUntil']),
      totalEarnings: intOf(data['total_earnings'] ?? data['totalEarnings']),
      commissionDue: intOf(data['commission_due'] ?? data['commissionDue']),
      commissionRate: doubleOf(data['commission_rate'] ?? data['commissionRate']) ?? 0.10,
      payoutPhone: (data['payout_phone'] ?? data['payoutPhone']) as String?,
      payoutNetwork: (data['payout_network'] ?? data['payoutNetwork']) as String?,
      idDocumentPath: (data['id_document_path'] ?? data['idDocumentPath']) as String?,
      createdAt: dateOf(data['created_at'] ?? data['createdAt']),
    );
  }

  TechnicianProfile mergePrivate(Map<String, dynamic>? data) {
    if (data == null || data.isEmpty) return this;
    return TechnicianProfile(
      id: id,
      name: name,
      services: services,
      bio: bio,
      photoUrl: photoUrl,
      city: city,
      rating: rating,
      reviewCount: reviewCount,
      indicativePrice: indicativePrice,
      available: available,
      verified: verified,
      verificationStatus: verificationStatus,
      rejectionNote: rejectionNote,
      zoneRadiusKm: zoneRadiusKm,
      lat: lat,
      lng: lng,
      premiumUntil: premiumUntil,
      featuredUntil: featuredUntil,
      totalEarnings: intOf(data['total_earnings'] ?? data['totalEarnings'], totalEarnings),
      commissionDue: intOf(data['commission_due'] ?? data['commissionDue'], commissionDue),
      commissionRate:
          doubleOf(data['commission_rate'] ?? data['commissionRate']) ?? commissionRate,
      payoutPhone: (data['payout_phone'] ?? data['payoutPhone'] ?? payoutPhone) as String?,
      payoutNetwork:
          (data['payout_network'] ?? data['payoutNetwork'] ?? payoutNetwork) as String?,
      idDocumentPath:
          (data['id_document_path'] ?? data['idDocumentPath'] ?? idDocumentPath) as String?,
      createdAt: createdAt,
    );
  }
}
