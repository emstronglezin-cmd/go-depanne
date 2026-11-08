import 'package:cloud_firestore/cloud_firestore.dart';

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
  final DateTime? createdAt;
  final DateTime? lastSeen;

  bool get isClient => role == 'client';
  bool get isTechnician => role == 'technician';
  bool get isAdmin => role == 'admin';

  factory AppUser.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final geo = data['location'];
    return AppUser(
      id: doc.id,
      name: (data['name'] as String?)?.trim().isNotEmpty == true
          ? data['name'] as String
          : 'Utilisateur',
      role: data['role'] as String? ?? 'client',
      email: data['email'] as String?,
      phone: data['phone'] as String?,
      photoUrl: data['photoUrl'] as String?,
      city: data['city'] as String? ?? 'Ouagadougou',
      blocked: data['blocked'] == true,
      fcmToken: data['fcmToken'] as String?,
      lat: geo is GeoPoint ? geo.latitude : (data['lat'] as num?)?.toDouble(),
      lng: geo is GeoPoint ? geo.longitude : (data['lng'] as num?)?.toDouble(),
      createdAt: _date(data['createdAt']),
      lastSeen: _date(data['lastSeen']),
    );
  }

  Map<String, dynamic> toCreateMap() {
    return {
      'name': name,
      'role': role,
      'email': email,
      'phone': phone,
      'photoUrl': photoUrl,
      'city': city,
      'blocked': false,
      'createdAt': FieldValue.serverTimestamp(),
      'lastSeen': FieldValue.serverTimestamp(),
      if (lat != null && lng != null) 'location': GeoPoint(lat!, lng!),
    };
  }
}

DateTime? _date(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}
