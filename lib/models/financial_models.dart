import '../core/rows.dart';
import 'app_user.dart';
import 'technician_profile.dart';

class FinancialLedgerEntry {
  const FinancialLedgerEntry({
    required this.id,
    required this.eventType,
    this.technicianId,
    this.clientId,
    this.missionId,
    this.paymentId,
    this.grossAmount = 0,
    this.commissionRate,
    this.commissionDelta = 0,
    this.netAmount = 0,
    this.currency = 'XOF',
    this.balanceAfter,
    this.note,
    this.createdAt,
  });

  final String id;
  final String eventType;
  final String? technicianId;
  final String? clientId;
  final String? missionId;
  final String? paymentId;
  final int grossAmount;
  final double? commissionRate;
  final int commissionDelta;
  final int netAmount;
  final String currency;
  final int? balanceAfter;
  final String? note;
  final DateTime? createdAt;

  String get label => switch (eventType) {
        'mission_saspay_paid' => 'Paiement SasPay confirmé',
        'cash_declared' => 'Paiement espèces enregistré',
        'commission_accrued' => 'Commission enregistrée',
        'commission_settled' => 'Commission réglée',
        'premium_purchased' => 'Pack Premium activé',
        'boost_purchased' => 'Mise en avant activée',
        'correction_credit' => 'Régularisation crédit',
        'correction_debit' => 'Régularisation débit',
        'dispute_opened' => 'Litige ouvert',
        'dispute_resolved' => 'Litige résolu',
        _ => eventType,
      };

  factory FinancialLedgerEntry.fromRow(Map<String, dynamic> data) {
    return FinancialLedgerEntry(
      id: data['id'] as String? ?? '',
      eventType: (data['event_type'] ?? data['eventType']) as String? ?? '',
      technicianId: (data['technician_id'] ?? data['technicianId']) as String?,
      clientId: (data['client_id'] ?? data['clientId']) as String?,
      missionId: (data['mission_id'] ?? data['missionId']) as String?,
      paymentId: (data['payment_id'] ?? data['paymentId']) as String?,
      grossAmount: intOf(data['gross_amount'] ?? data['grossAmount']),
      commissionRate:
          doubleOf(data['commission_rate'] ?? data['commissionRate']),
      commissionDelta:
          intOf(data['commission_delta'] ?? data['commissionDelta']),
      netAmount: intOf(data['net_amount'] ?? data['netAmount']),
      currency: data['currency'] as String? ?? 'XOF',
      balanceAfter: (data['balance_after'] ?? data['balanceAfter']) == null
          ? null
          : intOf(data['balance_after'] ?? data['balanceAfter']),
      note: data['note'] as String?,
      createdAt: dateOf(data['created_at'] ?? data['createdAt']),
    );
  }
}

class TechnicianEntitlement {
  const TechnicianEntitlement({
    required this.id,
    required this.technicianId,
    required this.kind,
    required this.source,
    this.amount = 0,
    this.days = 0,
    this.startsAt,
    this.expiresAt,
    this.status = 'active',
    this.createdAt,
  });

  final String id;
  final String technicianId;
  final String kind;
  final String source;
  final int amount;
  final int days;
  final DateTime? startsAt;
  final DateTime? expiresAt;
  final String status;
  final DateTime? createdAt;

  bool get isCurrentlyActive =>
      status == 'active' &&
      expiresAt != null &&
      expiresAt!.isAfter(DateTime.now());

  String get kindLabel =>
      kind == 'subscription' ? 'Pack Premium' : 'Mise en avant';

  String get sourceLabel => switch (source) {
        'saspay_web' => 'Espace Web (SasPay)',
        'saspay_direct' => 'SasPay',
        'play_iap' => 'Google Play',
        'apple_iap' => 'App Store',
        'admin_grant' => 'Attribution admin',
        _ => source,
      };

  factory TechnicianEntitlement.fromRow(Map<String, dynamic> data) {
    return TechnicianEntitlement(
      id: data['id'] as String? ?? '',
      technicianId:
          (data['technician_id'] ?? data['technicianId']) as String? ?? '',
      kind: data['kind'] as String? ?? 'boost',
      source: data['source'] as String? ?? 'saspay_web',
      amount: intOf(data['amount']),
      days: intOf(data['days']),
      startsAt: dateOf(data['starts_at'] ?? data['startsAt']),
      expiresAt: dateOf(data['expires_at'] ?? data['expiresAt']),
      status: data['status'] as String? ?? 'active',
      createdAt: dateOf(data['created_at'] ?? data['createdAt']),
    );
  }
}

class MissionDispute {
  const MissionDispute({
    required this.id,
    required this.missionId,
    required this.openedBy,
    required this.reason,
    this.claimedAmount,
    this.status = 'open',
    this.resolutionNote,
    this.resolvedBy,
    this.resolvedAt,
    this.createdAt,
  });

  final String id;
  final String missionId;
  final String openedBy;
  final String reason;
  final int? claimedAmount;
  final String status;
  final String? resolutionNote;
  final String? resolvedBy;
  final DateTime? resolvedAt;
  final DateTime? createdAt;

  bool get isOpen => status == 'open' || status == 'under_review';

  String get statusLabel => switch (status) {
        'open' => 'Ouvert',
        'under_review' => 'En examen',
        'resolved_upheld' => 'Confirmé',
        'resolved_adjusted' => 'Ajusté',
        'rejected' => 'Rejeté',
        _ => status,
      };

  factory MissionDispute.fromRow(Map<String, dynamic> data) {
    return MissionDispute(
      id: data['id'] as String? ?? '',
      missionId: (data['mission_id'] ?? data['missionId']) as String? ?? '',
      openedBy: (data['opened_by'] ?? data['openedBy']) as String? ?? '',
      reason: data['reason'] as String? ?? '',
      claimedAmount: (data['claimed_amount'] ?? data['claimedAmount']) == null
          ? null
          : intOf(data['claimed_amount'] ?? data['claimedAmount']),
      status: data['status'] as String? ?? 'open',
      resolutionNote:
          (data['resolution_note'] ?? data['resolutionNote']) as String?,
      resolvedBy: (data['resolved_by'] ?? data['resolvedBy']) as String?,
      resolvedAt: dateOf(data['resolved_at'] ?? data['resolvedAt']),
      createdAt: dateOf(data['created_at'] ?? data['createdAt']),
    );
  }
}

class KycReviewEntry {
  const KycReviewEntry({
    required this.id,
    required this.technicianId,
    required this.adminId,
    required this.action,
    this.note,
    this.documentType,
    this.frontPath,
    this.backPath,
    this.createdAt,
  });

  final String id;
  final String technicianId;
  final String adminId;
  final String action;
  final String? note;
  final String? documentType;
  final String? frontPath;
  final String? backPath;
  final DateTime? createdAt;

  String get actionLabel => switch (action) {
        'under_review' => 'Ouvert en analyse',
        'approved' => 'Validé',
        'rejected' => 'Refusé',
        'resubmission_required' => 'Resoumission demandée',
        _ => action,
      };

  factory KycReviewEntry.fromRow(Map<String, dynamic> data) {
    return KycReviewEntry(
      id: data['id'] as String? ?? '',
      technicianId:
          (data['technician_id'] ?? data['technicianId']) as String? ?? '',
      adminId: (data['admin_id'] ?? data['adminId']) as String? ?? '',
      action: data['action'] as String? ?? '',
      note: data['note'] as String?,
      documentType: (data['document_type'] ?? data['documentType']) as String?,
      frontPath: (data['front_path'] ?? data['frontPath']) as String?,
      backPath: (data['back_path'] ?? data['backPath']) as String?,
      createdAt: dateOf(data['created_at'] ?? data['createdAt']),
    );
  }
}

class AdminKycDossier {
  const AdminKycDossier({
    required this.technician,
    this.user,
    this.reviews = const [],
  });

  final TechnicianProfile technician;
  final AppUser? user;
  final List<KycReviewEntry> reviews;
}
