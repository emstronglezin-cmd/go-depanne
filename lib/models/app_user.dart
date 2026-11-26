import '../core/rows.dart';

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.role,
    this.email,
    this.phone,
    this.photoUrl,
    this.city = 'Ouagadougou',
    this.blocked = false,
    this.fcmToken,
    this.lat,
    this.lng,
    this.cguVersionAccepted,
    this.cguAcceptedAt,
    this.createdAt,
    this.lastSeen,
  });

  final String id;
  final String name;
  final String role;
  final String? email;
  final String? phone;
  final String? photoUrl;
  final String city;
  final bool blocked;
  final String? fcmToken;
  final double? lat;
  final double? lng;
  final String? cguVersionAccepted;
  final DateTime? cguAcceptedAt;
  final DateTime? createdAt;
  final DateTime? lastSeen;

  bool get isClient => role == 'client';
  bool get isTechnician => role == 'technician';
  bool get isAdmin => role == 'admin';

  factory AppUser.fromRow(Map<String, dynamic> data, {String? id}) {
    return AppUser(
      id: id ?? data['id'] as String? ?? '',
      name: (data['name'] as String?)?.trim().isNotEmpty == true
          ? data['name'] as String
          : 'Utilisateur',
      role: data['role'] as String? ?? 'client',
      email: data['email'] as String?,
      phone: data['phone'] as String?,
      photoUrl: (data['photo_url'] ?? data['photoUrl']) as String?,
      city: data['city'] as String? ?? 'Ouagadougou',
      blocked: boolOf(data['blocked']),
      fcmToken: (data['push_token'] ?? data['fcmToken']) as String?,
      lat: doubleOf(data['lat']),
      lng: doubleOf(data['lng']),
      cguVersionAccepted:
          (data['cgu_version_accepted'] ?? data['cguVersionAccepted']) as String?,
      cguAcceptedAt: dateOf(data['cgu_accepted_at'] ?? data['cguAcceptedAt']),
      createdAt: dateOf(data['created_at'] ?? data['createdAt']),
      lastSeen: dateOf(data['last_seen'] ?? data['lastSeen']),
    );
  }
}
