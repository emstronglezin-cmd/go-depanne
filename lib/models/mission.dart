import '../core/rows.dart';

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

  factory Mission.fromRow(Map<String, dynamic> data, {String? id}) {
    return Mission(
      id: id ?? data['id'] as String? ?? '',
      clientId: (data['client_id'] ?? data['clientId']) as String? ?? '',
      clientName: (data['client_name'] ?? data['clientName']) as String? ?? 'Client',
      technicianId: (data['technician_id'] ?? data['technicianId']) as String?,
      technicianName: (data['technician_name'] ?? data['technicianName']) as String?,
      serviceType: (data['service_type'] ?? data['serviceType']) as String? ?? 'autres',
      description: data['description'] as String? ?? '',
      address: data['address'] as String? ?? '',
      city: data['city'] as String? ?? 'Ouagadougou',
      lat: doubleOf(data['lat']) ?? 0,
      lng: doubleOf(data['lng']) ?? 0,
      photoUrl: (data['photo_url'] ?? data['photoUrl']) as String?,
      indicativePrice: intOf(data['indicative_price'] ?? data['indicativePrice']),
      agreedPrice: (data['agreed_price'] ?? data['agreedPrice']) == null
          ? null
          : intOf(data['agreed_price'] ?? data['agreedPrice']),
      status: data['status'] as String? ?? 'pending',
      paymentStatus: (data['payment_status'] ?? data['paymentStatus']) as String? ?? 'unpaid',
      paymentMethod: (data['payment_method'] ?? data['paymentMethod']) as String? ?? 'none',
      commissionAmount: intOf(data['commission_amount'] ?? data['commissionAmount']),
      commissionPaid: boolOf(data['commission_paid'] ?? data['commissionPaid']),
      clientPhone: (data['client_phone'] ?? data['clientPhone']) as String?,
      technicianPhone: (data['technician_phone'] ?? data['technicianPhone']) as String?,
      rating: (data['rating'] == null) ? null : intOf(data['rating']),
      review: data['review'] as String?,
      cancelReason: (data['cancel_reason'] ?? data['cancelReason']) as String?,
      payoutStatus: (data['payout_status'] ?? data['payoutStatus']) as String? ?? 'none',
      createdAt: dateOf(data['created_at'] ?? data['createdAt']),
      updatedAt: dateOf(data['updated_at'] ?? data['updatedAt']),
    );
  }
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
