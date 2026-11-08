import 'package:cloud_firestore/cloud_firestore.dart';

class Mission {
  const Mission({
    required this.id,
    required this.clientId,
    required this.clientName,
    required this.serviceType,
    required this.description,
    required this.address,
    required this.city,
    required this.lat,
    required this.lng,
    required this.indicativePrice,
    this.technicianId,
    this.technicianName,
    this.photoUrl,
    this.agreedPrice,
    this.status = 'pending',
    this.paymentStatus = 'unpaid',
    this.paymentMethod = 'none',
    this.commissionAmount = 0,
    this.commissionPaid = false,
    this.clientPhone,
    this.technicianPhone,
    this.rating,
    this.review,
    this.cancelReason,
    this.payoutStatus = 'none',
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String clientId;
  final String clientName;
  final String? technicianId;
  final String? technicianName;
  final String serviceType;
  final String description;
  final String address;
  final String city;
  final double lat;
  final double lng;
  final String? photoUrl;
  final int indicativePrice;
  final int? agreedPrice;
  final String status;
  final String paymentStatus;
  final String paymentMethod;
  final int commissionAmount;
  final bool commissionPaid;
  final String? clientPhone;
  final String? technicianPhone;
  final int? rating;
  final String? review;
  final String? cancelReason;
  final String payoutStatus;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  int get billablePrice => agreedPrice ?? indicativePrice;
  bool get isOpen => status == 'pending';
  bool get isActive =>
      status == 'accepted' || status == 'en_route' || status == 'in_progress';
  bool get isClosed =>
      status == 'completed' || status == 'cancelled' || status == 'refused';

  factory Mission.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final geo = data['location'];
    return Mission(
      id: doc.id,
      clientId: data['clientId'] as String? ?? '',
      clientName: data['clientName'] as String? ?? 'Client',
      technicianId: data['technicianId'] as String?,
      technicianName: data['technicianName'] as String?,
      serviceType: data['serviceType'] as String? ?? 'autres',
      description: data['description'] as String? ?? '',
      address: data['address'] as String? ?? '',
      city: data['city'] as String? ?? 'Ouagadougou',
      lat: geo is GeoPoint
          ? geo.latitude
          : (data['lat'] as num?)?.toDouble() ?? 0,
      lng: geo is GeoPoint
          ? geo.longitude
          : (data['lng'] as num?)?.toDouble() ?? 0,
      photoUrl: data['photoUrl'] as String?,
      indicativePrice: (data['indicativePrice'] as num?)?.toInt() ?? 0,
      agreedPrice: (data['agreedPrice'] as num?)?.toInt(),
      status: data['status'] as String? ?? 'pending',
      paymentStatus: data['paymentStatus'] as String? ?? 'unpaid',
      paymentMethod: data['paymentMethod'] as String? ?? 'none',
      commissionAmount: (data['commissionAmount'] as num?)?.toInt() ?? 0,
      commissionPaid: data['commissionPaid'] == true,
      clientPhone: data['clientPhone'] as String?,
      technicianPhone: data['technicianPhone'] as String?,
      rating: (data['rating'] as num?)?.toInt(),
      review: data['review'] as String?,
      cancelReason: data['cancelReason'] as String?,
      payoutStatus: data['payoutStatus'] as String? ?? 'none',
      createdAt: _date(data['createdAt']),
      updatedAt: _date(data['updatedAt']),
    );
  }
}

DateTime? _date(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}

String missionStatusLabel(String status) {
  switch (status) {
    case 'pending':
      return 'En attente';
    case 'accepted':
      return 'Acceptée';
    case 'en_route':
      return 'En route';
    case 'in_progress':
      return 'En cours';
    case 'completed':
      return 'Terminée';
    case 'cancelled':
      return 'Annulée';
    case 'refused':
      return 'Refusée';
    default:
      return status;
  }
}

String paymentStatusLabel(String status) {
  switch (status) {
    case 'unpaid':
      return 'Non payée';
    case 'pending':
      return 'Paiement en cours';
    case 'paid':
      return 'Payée';
    case 'cash':
      return 'Espèces';
    case 'failed':
      return 'Échec';
    default:
      return status;
  }
}
