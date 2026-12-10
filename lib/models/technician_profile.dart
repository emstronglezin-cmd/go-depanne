import '../core/app_config.dart';
import '../core/rows.dart';

const kycDocumentTypes = <(String, String)>[
  ('cnib', 'CNIB'),
  ('passport', 'Passeport'),
  ('carte_professionnelle', 'Carte professionnelle'),
  ('permis', 'Permis de conduire'),
];

String kycDocumentTypeLabel(String type) {
  for (final item in kycDocumentTypes) {
    if (item.$1 == type) return item.$2;
  }
  return 'CNIB';
}

String kycStatusLabel(String status) {
  return switch (status) {
    'not_submitted' => 'Non soumis',
    'incomplete' => 'Incomplet',
    'pending' => 'Soumis · En attente',
    'under_review' => 'En cours d’analyse',
    'approved' => 'Validé',
    'rejected' => 'Refusé',
    'resubmission_required' => 'Resoumission requise',
    _ => status,
  };
}

String kycStatusTone(String status) {
  return switch (status) {
    'approved' => 'good',
    'under_review' => 'live',
    'rejected' || 'resubmission_required' => 'bad',
    'incomplete' || 'pending' => 'warn',
    _ => 'neutral',
  };
}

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
    this.verificationStatus = 'not_submitted',
    this.rejectionNote,
    this.zoneRadiusKm = 15,
    this.lat,
    this.lng,
    this.premiumUntil,
    this.featuredUntil,
    this.totalEarnings = 0,
    this.commissionDue = 0,
    this.commissionRate = AppConfig.commissionRate,
    this.payoutPhone,
    this.payoutNetwork,
    this.idDocumentPath,
    this.idDocumentFrontPath,
    this.idDocumentBackPath,
    this.kycDocumentType = 'cnib',
    this.kycFrontMime,
    this.kycFrontSize,
    this.kycFrontUpdatedAt,
    this.kycBackMime,
    this.kycBackSize,
    this.kycBackUpdatedAt,
    this.kycSubmittedAt,
    this.kycLastModifiedAt,
    this.kycReviewedAt,
    this.kycReviewedBy,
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
  final String? idDocumentFrontPath;
  final String? idDocumentBackPath;
  final String kycDocumentType;
  final String? kycFrontMime;
  final int? kycFrontSize;
  final DateTime? kycFrontUpdatedAt;
  final String? kycBackMime;
  final int? kycBackSize;
  final DateTime? kycBackUpdatedAt;
  final DateTime? kycSubmittedAt;
  final DateTime? kycLastModifiedAt;
  final DateTime? kycReviewedAt;
  final String? kycReviewedBy;
  final DateTime? createdAt;

  bool get isPremium =>
      premiumUntil != null && premiumUntil!.isAfter(DateTime.now());
  bool get isFeatured =>
      featuredUntil != null && featuredUntil!.isAfter(DateTime.now());
  bool get hasLocation => lat != null && lng != null;

  String? get effectiveFrontPath => idDocumentFrontPath ?? idDocumentPath;
  bool get hasFront => (effectiveFrontPath ?? '').isNotEmpty;
  bool get hasBack => (idDocumentBackPath ?? '').isNotEmpty;
  bool get hasBothSides => (idDocumentFrontPath ?? '').isNotEmpty && hasBack;
  bool get isKycLocked =>
      verificationStatus == 'approved' || verificationStatus == 'under_review';
  bool get isKycSubmitted =>
      verificationStatus == 'pending' || verificationStatus == 'under_review';
  bool get canSubmitKyc =>
      hasBothSides &&
      verificationStatus != 'approved' &&
      verificationStatus != 'pending' &&
      verificationStatus != 'under_review';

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
      indicativePrice:
          intOf(data['indicative_price'] ?? data['indicativePrice'], 5000),
      available: boolOf(data['available']),
      verified: boolOf(data['verified']),
      verificationStatus: (data['verification_status'] ??
              data['verificationStatus']) as String? ??
          'not_submitted',
      rejectionNote:
          (data['rejection_note'] ?? data['rejectionNote']) as String?,
      zoneRadiusKm:
          doubleOf(data['zone_radius_km'] ?? data['zoneRadiusKm']) ?? 15,
      lat: doubleOf(data['lat']),
      lng: doubleOf(data['lng']),
      premiumUntil: dateOf(data['premium_until'] ?? data['premiumUntil']),
      featuredUntil: dateOf(data['featured_until'] ?? data['featuredUntil']),
      totalEarnings: intOf(data['total_earnings'] ?? data['totalEarnings']),
      commissionDue: intOf(data['commission_due'] ?? data['commissionDue']),
      commissionRate:
          doubleOf(data['commission_rate'] ?? data['commissionRate']) ??
              AppConfig.commissionRate,
      payoutPhone: (data['payout_phone'] ?? data['payoutPhone']) as String?,
      payoutNetwork:
          (data['payout_network'] ?? data['payoutNetwork']) as String?,
      idDocumentPath:
          (data['id_document_path'] ?? data['idDocumentPath']) as String?,
      idDocumentFrontPath: (data['id_document_front_path'] ??
          data['idDocumentFrontPath']) as String?,
      idDocumentBackPath: (data['id_document_back_path'] ??
          data['idDocumentBackPath']) as String?,
      kycDocumentType:
          (data['kyc_document_type'] ?? data['kycDocumentType']) as String? ??
              'cnib',
      kycFrontMime: (data['kyc_front_mime'] ?? data['kycFrontMime']) as String?,
      kycFrontSize:
          data['kyc_front_size'] != null || data['kycFrontSize'] != null
              ? intOf(data['kyc_front_size'] ?? data['kycFrontSize'])
              : null,
      kycFrontUpdatedAt:
          dateOf(data['kyc_front_updated_at'] ?? data['kycFrontUpdatedAt']),
      kycBackMime: (data['kyc_back_mime'] ?? data['kycBackMime']) as String?,
      kycBackSize: data['kyc_back_size'] != null || data['kycBackSize'] != null
          ? intOf(data['kyc_back_size'] ?? data['kycBackSize'])
          : null,
      kycBackUpdatedAt:
          dateOf(data['kyc_back_updated_at'] ?? data['kycBackUpdatedAt']),
      kycSubmittedAt:
          dateOf(data['kyc_submitted_at'] ?? data['kycSubmittedAt']),
      kycLastModifiedAt:
          dateOf(data['kyc_last_modified_at'] ?? data['kycLastModifiedAt']),
      kycReviewedAt: dateOf(data['kyc_reviewed_at'] ?? data['kycReviewedAt']),
      kycReviewedBy:
          (data['kyc_reviewed_by'] ?? data['kycReviewedBy']) as String?,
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
      totalEarnings:
          intOf(data['total_earnings'] ?? data['totalEarnings'], totalEarnings),
      commissionDue:
          intOf(data['commission_due'] ?? data['commissionDue'], commissionDue),
      commissionRate:
          doubleOf(data['commission_rate'] ?? data['commissionRate']) ??
              commissionRate,
      payoutPhone: (data['payout_phone'] ?? data['payoutPhone'] ?? payoutPhone)
          as String?,
      payoutNetwork: (data['payout_network'] ??
          data['payoutNetwork'] ??
          payoutNetwork) as String?,
      idDocumentPath: (data['id_document_path'] ??
          data['idDocumentPath'] ??
          idDocumentPath) as String?,
      idDocumentFrontPath: (data['id_document_front_path'] ??
          data['idDocumentFrontPath'] ??
          idDocumentFrontPath) as String?,
      idDocumentBackPath: (data['id_document_back_path'] ??
          data['idDocumentBackPath'] ??
          idDocumentBackPath) as String?,
      kycDocumentType: (data['kyc_document_type'] ??
          data['kycDocumentType'] ??
          kycDocumentType) as String,
      kycFrontMime: (data['kyc_front_mime'] ??
          data['kycFrontMime'] ??
          kycFrontMime) as String?,
      kycFrontSize: (data['kyc_front_size'] ?? data['kycFrontSize']) == null
          ? kycFrontSize
          : intOf(data['kyc_front_size'] ?? data['kycFrontSize']),
      kycFrontUpdatedAt:
          dateOf(data['kyc_front_updated_at'] ?? data['kycFrontUpdatedAt']) ??
              kycFrontUpdatedAt,
      kycBackMime: (data['kyc_back_mime'] ?? data['kycBackMime'] ?? kycBackMime)
          as String?,
      kycBackSize: (data['kyc_back_size'] ?? data['kycBackSize']) == null
          ? kycBackSize
          : intOf(data['kyc_back_size'] ?? data['kycBackSize']),
      kycBackUpdatedAt:
          dateOf(data['kyc_back_updated_at'] ?? data['kycBackUpdatedAt']) ??
              kycBackUpdatedAt,
      kycSubmittedAt:
          dateOf(data['kyc_submitted_at'] ?? data['kycSubmittedAt']) ??
              kycSubmittedAt,
      kycLastModifiedAt:
          dateOf(data['kyc_last_modified_at'] ?? data['kycLastModifiedAt']) ??
              kycLastModifiedAt,
      kycReviewedAt: kycReviewedAt,
      kycReviewedBy: kycReviewedBy,
      createdAt: createdAt,
    );
  }
}
