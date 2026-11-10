import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_config.dart';
import '../core/app_exception.dart';
import '../core/formatters.dart';
import '../core/geo.dart';
import '../core/money.dart';
import '../models/app_user.dart';
import '../models/chat_message.dart';
import '../models/mission.dart';
import '../models/monetization_settings.dart';
import '../models/technician_profile.dart';

/// Comptes de démonstration, uniquement quand Firebase n’est pas branché.
class DemoAccess {
  static const password = 'Depanne2026';
  static const clientEmail = 'client@godepanne.app';
  static const technicianEmail = 'depanneur@godepanne.app';
  static const adminEmail = 'admin@godepanne.app';
}

/// Données sur le téléphone. L’APK reste utilisable sans Firebase ni Play Services.
class LocalStore {
  LocalStore._();

  static final LocalStore instance = LocalStore._();

  static const _dbKey = 'godepanne.local.v1';
  static const _sessionKey = 'godepanne.local.session';

  final _dataBus = StreamController<int>.broadcast();
  final _sessionBus = StreamController<String?>.broadcast();
  final _phoneCodes = <String, String>{};

  Map<String, dynamic> _root = {};
  SharedPreferences? _prefs;
  bool _ready = false;
  String? sessionUid;
  String? lastSmsHint;

  Future<void> load() async {
    if (_ready) return;
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = _prefs!.getString(_dbKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) _root = _asMap(decoded);
      }
      sessionUid = _prefs!.getString(_sessionKey);
    } catch (_) {
      _root = {};
    }
    if (_root['seeded'] != true) _seed();
    _ready = true;
  }

  Stream<String?> watchSession() async* {
    yield sessionUid;
    yield* _sessionBus.stream;
  }

  Stream<T> watch<T>(T Function() read) async* {
    yield read();
    await for (final _ in _dataBus.stream) {
      yield read();
    }
  }

  Future<void> signInEmail(String email, String password) async {
    await load();
    final account = _account(email);
    if (account == null || account['password'] != password) {
      throw AppException('E-mail ou mot de passe incorrect.');
    }
    final uid = account['uid'] as String;
    final user = _user(uid);
    if (user?['blocked'] == true) {
      throw AppException('Ce compte est désactivé.');
    }
    await _setSession(uid);
  }

  Future<void> registerEmail({
    required String name,
    required String email,
    required String password,
    required String phone,
    required String role,
    required String city,
    required List<String> services,
    required int indicativePrice,
    required String bio,
  }) async {
    await load();
    final normalized = email.trim().toLowerCase();
    if (!normalized.contains('@') || !normalized.contains('.')) {
      throw AppException('Adresse e-mail invalide.');
    }
    if (password.length < 8) {
      throw AppException('Mot de passe trop court. 8 caractères minimum.');
    }
    if (_account(normalized) != null) {
      throw AppException('Un compte existe déjà avec cet e-mail.');
    }
    if (!isBfPhone(phone)) {
      throw AppException(
        'Numéro invalide. Utilisez un numéro burkinabè, ex. 70 12 34 56.',
      );
    }
    final uid = _id('user');
    final safeRole = role == 'technician' ? 'technician' : 'client';
    _putAccount(normalized, uid, password);
    _writeUser(
      uid,
      name: name.trim(),
      email: normalized,
      phone: normalizeBfPhone(phone),
      role: safeRole,
      city: city,
    );
    if (safeRole == 'technician') {
      _writeTechnician(
        uid,
        name: name.trim(),
        services: services.isEmpty ? ['autres'] : services,
        bio: bio.trim(),
        city: city,
        indicativePrice: indicativePrice,
        verified: false,
        available: false,
      );
    }
    _emit();
    await _setSession(uid);
  }

  Future<void> completeProfile({
    required String name,
    required String phone,
    required String role,
    required String city,
    required List<String> services,
    required int indicativePrice,
    required String bio,
  }) async {
    await load();
    final uid = sessionUid;
    if (uid == null) throw AppException('Session expirée.');
    if (!isBfPhone(phone)) {
      throw AppException(
        'Numéro invalide. Utilisez un numéro burkinabè, ex. 70 12 34 56.',
      );
    }
    final safeRole = role == 'technician' ? 'technician' : 'client';
    final existing = _user(uid) ?? {};
    _writeUser(
      uid,
      name: name.trim(),
      email: existing['email'] as String?,
      phone: normalizeBfPhone(phone),
      role: safeRole,
      city: city,
      photoUrl: existing['photoUrl'] as String?,
    );
    if (safeRole == 'technician' && _tech(uid) == null) {
      _writeTechnician(
        uid,
        name: name.trim(),
        services: services.isEmpty ? ['autres'] : services,
        bio: bio.trim(),
        city: city,
        indicativePrice: indicativePrice,
        verified: false,
        available: false,
      );
    }
    _emit();
  }

  Future<void> sendReset(String email) async {
    await load();
    if (_account(email) == null) {
      throw AppException('Aucun compte avec cet e-mail sur ce téléphone.');
    }
  }

  Future<String> startPhone(String phone) async {
    await load();
    if (!isBfPhone(phone)) {
      throw AppException(
        'Numéro invalide. Utilisez un numéro burkinabè, ex. 70 12 34 56.',
      );
    }
    final id = _id('sms');
    final code = (100000 + Random().nextInt(900000)).toString();
    _phoneCodes[id] = '${normalizeBfPhone(phone)}|$code';
    lastSmsHint =
        'Mode téléphone : aucun SMS n’est envoyé. Code à saisir : $code';
    return id;
  }

  Future<void> confirmPhone(String verificationId, String sms) async {
    await load();
    final stored = _phoneCodes[verificationId];
    if (stored == null) throw AppException('Le code a expiré. Demandez-en un nouveau.');
    final parts = stored.split('|');
    if (parts.length != 2 || parts[1] != sms.trim()) {
      throw AppException('Code SMS incorrect.');
    }
    final phone = parts[0];
    var uid = _uidForPhone(phone);
    uid ??= _id('user');
    if (_user(uid) == null) {
      _writeUser(
        uid,
        name: 'Client',
        phone: phone,
        role: 'client',
        city: AppConfig.defaultCity,
      );
    }
    _phones()[phone] = {'uid': uid};
    _phoneCodes.remove(verificationId);
    _emit();
    await _setSession(uid);
  }

  Future<void> signOut() async {
    await load();
    sessionUid = null;
    await _prefs?.remove(_sessionKey);
    if (!_sessionBus.isClosed) _sessionBus.add(null);
  }

  AppUser? profile(String uid) {
    final data = _user(uid);
    if (data == null) return null;
    return _appUser(uid, data);
  }

  Stream<AppUser?> watchProfile(String uid) => watch(() => profile(uid));

  Future<void> touch(String uid) async {
    final data = _user(uid);
    if (data == null) return;
    data['lastSeen'] = DateTime.now().toIso8601String();
    _emit();
  }

  Future<void> updatePhoto(String uid, String url) async {
    final data = _user(uid);
    if (data == null) return;
    data['photoUrl'] = url;
    final tech = _tech(uid);
    if (tech != null) tech['photoUrl'] = url;
    _emit();
  }

  Future<void> updateLocation(
    String uid,
    double lat,
    double lng,
    String? city,
  ) async {
    final data = _user(uid);
    if (data == null) return;
    data['lat'] = lat;
    data['lng'] = lng;
    if (city != null && city.isNotEmpty) data['city'] = city;
    data['lastSeen'] = DateTime.now().toIso8601String();
    _emit();
  }

  List<AppUser> users() {
    final items = _users().entries.map((e) => _appUser(e.key, _asMap(e.value))).toList();
    items.sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));
    return items;
  }

  TechnicianProfile? technician(String uid) {
    final data = _tech(uid);
    if (data == null) return null;
    return _technician(uid, data);
  }

  Stream<TechnicianProfile?> watchTechnician(String uid) =>
      watch(() => technician(uid));

  List<TechnicianProfile> availableTechnicians() {
    return _techs()
        .entries
        .map((e) => _technician(e.key, _asMap(e.value)))
        .where((t) => t.verified && t.available)
        .toList();
  }

  List<TechnicianProfile> pendingTechnicians() {
    return _techs()
        .entries
        .map((e) => _technician(e.key, _asMap(e.value)))
        .where((t) => t.verificationStatus == 'pending')
        .toList();
  }

  Future<void> mergeTechnician(String uid, Map<String, dynamic> patch) async {
    final current = _tech(uid) ?? <String, dynamic>{};
    current.addAll(patch);
    current['updatedAt'] = DateTime.now().toIso8601String();
    _techs()[uid] = current;
    _emit();
  }

  List<Mission> missions({String? clientId, String? technicianId, String? status}) {
    final items = _missions().entries.map((e) => _mission(e.key, _asMap(e.value))).where((m) {
      if (clientId != null && m.clientId != clientId) return false;
      if (technicianId != null && m.technicianId != technicianId) return false;
      if (status != null && m.status != status) return false;
      return true;
    }).toList();
    items.sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));
    return items;
  }

  Mission? oneMission(String id) {
    final data = _missions()[id];
    if (data == null) return null;
    return _mission(id, _asMap(data));
  }

  Future<String> createMission({
    required String clientId,
    required String clientName,
    required String serviceType,
    required String description,
    required String address,
    required String city,
    required double lat,
    required double lng,
    required int indicativePrice,
    String? technicianId,
    String? photoUrl,
  }) async {
    if (description.trim().length < 8) {
      throw AppException('Décrivez le problème en quelques mots.');
    }
    final id = _id('mission');
    final client = _user(clientId);
    _missions()[id] = {
      'clientId': clientId,
      'clientName': clientName,
      'clientPhone': client?['phone'],
      'technicianId': technicianId,
      'serviceType': serviceType,
      'description': description.trim(),
      'address': address.trim(),
      'city': city,
      'lat': lat,
      'lng': lng,
      'indicativePrice': indicativePrice,
      'photoUrl': photoUrl,
      'status': 'pending',
      'paymentStatus': 'unpaid',
      'paymentMethod': 'none',
      'commissionAmount': 0,
      'commissionPaid': false,
      'payoutStatus': 'none',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    _emit();
    return id;
  }

  Future<void> attachPhoto(String missionId, String url) async {
    final data = _missions()[missionId];
    if (data is! Map) return;
    _asMap(data)['photoUrl'] = url;
    _emit();
  }

  List<ChatMessage> messages(String missionId) {
    final raw = _messages()[missionId];
    final list = raw is List ? raw : const [];
    return list.map((item) {
      final data = _asMap(item);
      return ChatMessage(
        id: data['id'] as String? ?? _id('msg'),
        senderId: data['senderId'] as String? ?? '',
        text: data['text'] as String? ?? '',
        type: data['type'] as String? ?? 'text',
        createdAt: DateTime.tryParse('${data['createdAt']}'),
      );
    }).toList();
  }

  Future<void> sendMessage({
    required String missionId,
    required String senderId,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final box = _messages();
    final list = box[missionId] is List ? List<dynamic>.from(box[missionId] as List) : <dynamic>[];
    list.add({
      'id': _id('msg'),
      'senderId': senderId,
      'text': trimmed,
      'type': 'text',
      'createdAt': DateTime.now().toIso8601String(),
    });
    box[missionId] = list;
    _emit();
  }

  MonetizationSettings settings() => MonetizationSettings.fromMap(_asMap(_root['settings']));

  Future<void> saveSettings(MonetizationSettings settings) async {
    _root['settings'] = {
      'commissionRate': settings.commissionRate,
      'premiumCommissionRate': settings.premiumCommissionRate,
      'premiumPrice': settings.premiumPrice,
      'boostPrice': settings.boostPrice,
      'boostDays': settings.boostDays,
      'premiumDays': settings.premiumDays,
      'debtLimit': settings.debtLimit,
      'allowInAppDigitalSaspay': settings.allowInAppDigitalSaspay,
    };
    _emit();
  }

  Map<String, dynamic> stats() {
    final missionList = missions();
    final paid = missionList.where((m) => m.paymentStatus == 'paid' || m.paymentStatus == 'cash');
    return {
      'missionsCount': missionList.length,
      'revenueXof': paid.fold<int>(0, (sum, m) => sum + m.billablePrice),
      'usersCount': _users().length,
      'activeTechnicians': availableTechnicians().length,
    };
  }

  Future<Map<String, dynamic>> call(String name, Map<String, dynamic> data) async {
    await load();
    final uid = sessionUid;
    if (uid == null) throw AppException('Session expirée.');
    final user = _user(uid);
    if (user == null) throw AppException('Profil introuvable.');
    if (user['blocked'] == true) throw AppException('Ce compte est désactivé.');
    switch (name) {
      case 'listPaymentNetworks':
        throw AppException(
          'SasPay n’est pas dans l’APK. Le paiement en espèces fonctionne. Le mobile money s’active seulement après la clé serveur.',
        );
      case 'createPayment':
      case 'verifyPayment':
        throw AppException(
          'Le paiement mobile passe par Cloud Functions et la clé SasPay, jamais par l’APK. Utilisez « Le client a payé en espèces ».',
        );
      case 'respondToMission':
        return _respond(uid, user, data);
      case 'updateMissionStatus':
        return _updateStatus(uid, user, data);
      case 'declareCashPayment':
        return _cash(uid, data);
      case 'rateMission':
        return _rate(uid, data);
      case 'validateTechnician':
        return _validate(uid, user, data);
      case 'setUserBlocked':
        return _block(uid, user, data);
      case 'deleteMyAccount':
        return _delete(uid);
      case 'claimAdmin':
        return _claimAdmin(uid, user);
      default:
        throw AppException('Opération indisponible sans Firebase : $name.');
    }
  }

  Map<String, dynamic> _respond(
    String uid,
    Map<String, dynamic> user,
    Map<String, dynamic> data,
  ) {
    if (user['role'] != 'technician') {
      throw AppException('Réservé aux dépanneurs.');
    }
    final tech = _tech(uid);
    if (tech == null || tech['verified'] != true) {
      throw AppException('Votre dossier doit être validé avant d’accepter une mission.');
    }
    if ((tech['commissionDue'] as num? ?? 0) > settings().debtLimit) {
      throw AppException('Réglez d’abord la commission due.');
    }
    final mission = _asMap(_missions()[data['missionId']]);
    if (mission.isEmpty) throw AppException('Mission introuvable.');
    if (mission['status'] != 'pending') {
      throw AppException('Cette demande n’est plus disponible.');
    }
    final assigned = mission['technicianId'] as String?;
    if (assigned != null && assigned.isNotEmpty && assigned != uid) {
      throw AppException('Cette demande est adressée à un autre dépanneur.');
    }
    if (data['accept'] != true) {
      if (assigned == uid) mission['status'] = 'refused';
      mission['updatedAt'] = DateTime.now().toIso8601String();
      _missions()[data['missionId']] = mission;
      _emit();
      return {'ok': true, 'status': 'refused'};
    }
    if (assigned == null || assigned.isEmpty) {
      final km = distanceKm(
        (tech['lat'] as num?)?.toDouble() ?? AppConfig.defaultLat,
        (tech['lng'] as num?)?.toDouble() ?? AppConfig.defaultLng,
        (mission['lat'] as num?)?.toDouble() ?? 0,
        (mission['lng'] as num?)?.toDouble() ?? 0,
      );
      if (km > ((tech['zoneRadiusKm'] as num?)?.toDouble() ?? 15)) {
        throw AppException('Cette demande est hors de votre zone.');
      }
    }
    final price = max(100, (data['agreedPrice'] as num?)?.toInt() ?? (mission['indicativePrice'] as num?)?.toInt() ?? 0);
    final client = _user(mission['clientId'] as String? ?? '');
    mission
      ..['status'] = 'accepted'
      ..['technicianId'] = uid
      ..['technicianName'] = tech['name'] ?? user['name']
      ..['technicianPhone'] = user['phone']
      ..['clientPhone'] = client?['phone']
      ..['agreedPrice'] = price
      ..['updatedAt'] = DateTime.now().toIso8601String();
    _missions()[data['missionId']] = mission;
    _addSystem(data['missionId'] as String, '${tech['name'] ?? 'Le dépanneur'} a accepté. Prix confirmé : $price F CFA.');
    _emit();
    return {'ok': true, 'status': 'accepted'};
  }

  Map<String, dynamic> _updateStatus(
    String uid,
    Map<String, dynamic> user,
    Map<String, dynamic> data,
  ) {
    final status = data['status'] as String?;
    final mission = _asMap(_missions()[data['missionId']]);
    if (mission.isEmpty || status == null) throw AppException('Mission introuvable.');
    final adminUser = user['role'] == 'admin';
    const next = {
      'accepted': ['en_route'],
      'en_route': ['in_progress'],
      'in_progress': ['completed'],
    };
    if (status == 'cancelled') {
      if (!adminUser && mission['clientId'] != uid) {
        throw AppException('Seul le client peut annuler.');
      }
      if (!adminUser && mission['status'] != 'pending' && mission['status'] != 'accepted') {
        throw AppException('Cette demande ne peut plus être annulée.');
      }
    } else if (!adminUser) {
      if (mission['technicianId'] != uid) throw AppException('Mission non assignée.');
      if (!(next[mission['status']] ?? const <String>[]).contains(status)) {
        throw AppException('Changement de statut impossible.');
      }
    }
    final price = (mission['agreedPrice'] as num?)?.toInt() ?? (mission['indicativePrice'] as num?)?.toInt() ?? 0;
    final tech = _tech(mission['technicianId'] as String? ?? '') ?? {};
    final rate = _isPremium(tech) ? settings().premiumCommissionRate : settings().commissionRate;
    mission
      ..['status'] = status
      ..['cancelReason'] = data['reason']
      ..['commissionAmount'] = status == 'completed' ? commissionOf(price, rate) : mission['commissionAmount'] ?? 0
      ..['updatedAt'] = DateTime.now().toIso8601String();
    _missions()[data['missionId']] = mission;
    _emit();
    return {'ok': true};
  }

  Map<String, dynamic> _cash(String uid, Map<String, dynamic> data) {
    final mission = _asMap(_missions()[data['missionId']]);
    if (mission.isEmpty) throw AppException('Mission introuvable.');
    if (mission['clientId'] != uid && mission['technicianId'] != uid) {
      throw AppException('Cette mission ne vous concerne pas.');
    }
    if (mission['status'] != 'completed') {
      throw AppException('Terminez d’abord l’intervention.');
    }
    if (mission['paymentStatus'] == 'paid' || mission['paymentStatus'] == 'cash') {
      throw AppException('Le paiement est déjà enregistré.');
    }
    final price = (mission['agreedPrice'] as num?)?.toInt() ?? (mission['indicativePrice'] as num?)?.toInt() ?? 0;
    final techId = mission['technicianId'] as String?;
    final tech = techId == null ? <String, dynamic>{} : (_tech(techId) ?? {});
    final rate = _isPremium(tech) ? settings().premiumCommissionRate : settings().commissionRate;
    final commission = commissionOf(price, rate);
    mission
      ..['paymentStatus'] = 'cash'
      ..['paymentMethod'] = 'cash'
      ..['commissionAmount'] = commission
      ..['commissionPaid'] = false
      ..['updatedAt'] = DateTime.now().toIso8601String();
    _missions()[data['missionId']] = mission;
    if (techId != null && tech.isNotEmpty) {
      tech['totalEarnings'] = (tech['totalEarnings'] as num? ?? 0).toInt() + price;
      tech['commissionDue'] = (tech['commissionDue'] as num? ?? 0).toInt() + commission;
      _techs()[techId] = tech;
    }
    _emit();
    return {'ok': true, 'commission': commission};
  }

  Map<String, dynamic> _rate(String uid, Map<String, dynamic> data) {
    final rating = (data['rating'] as num?)?.toInt() ?? 0;
    if (rating < 1 || rating > 5) throw AppException('Note entre 1 et 5.');
    final mission = _asMap(_missions()[data['missionId']]);
    if (mission.isEmpty) throw AppException('Mission introuvable.');
    if (mission['clientId'] != uid) throw AppException('Seul le client note.');
    if (mission['status'] != 'completed') throw AppException('Mission non terminée.');
    if (mission['rating'] != null) throw AppException('Avis déjà publié.');
    final techId = mission['technicianId'] as String?;
    if (techId == null) throw AppException('Dépanneur introuvable.');
    final tech = _tech(techId);
    if (tech == null) throw AppException('Dépanneur introuvable.');
    final count = (tech['reviewCount'] as num?)?.toInt() ?? 0;
    final current = (tech['rating'] as num?)?.toDouble() ?? 0;
    final next = ((current * count) + rating) / (count + 1);
    mission
      ..['rating'] = rating
      ..['review'] = '${data['review'] ?? ''}'.length > 500
          ? '${data['review']}'.substring(0, 500)
          : '${data['review'] ?? ''}'
      ..['updatedAt'] = DateTime.now().toIso8601String();
    tech['rating'] = (next * 10).round() / 10;
    tech['reviewCount'] = count + 1;
    _missions()[data['missionId']] = mission;
    _techs()[techId] = tech;
    _emit();
    return {'ok': true};
  }

  Map<String, dynamic> _validate(
    String uid,
    Map<String, dynamic> user,
    Map<String, dynamic> data,
  ) {
    if (user['role'] != 'admin') throw AppException('Réservé à l’administration.');
    final target = data['uid'] as String?;
    if (target == null || _tech(target) == null) throw AppException('Dépanneur manquant.');
    final approved = data['approved'] == true;
    final tech = _tech(target)!;
    tech
      ..['verified'] = approved
      ..['verificationStatus'] = approved ? 'approved' : 'rejected'
      ..['rejectionNote'] = approved ? null : '${data['note'] ?? ''}'
      ..['updatedAt'] = DateTime.now().toIso8601String();
    _techs()[target] = tech;
    _emit();
    return {'ok': true};
  }

  Map<String, dynamic> _block(
    String uid,
    Map<String, dynamic> user,
    Map<String, dynamic> data,
  ) {
    if (user['role'] != 'admin') throw AppException('Réservé à l’administration.');
    final target = data['uid'] as String?;
    if (target == null || target == uid || _user(target) == null) {
      throw AppException('Compte invalide.');
    }
    _user(target)!['blocked'] = data['blocked'] == true;
    _emit();
    return {'ok': true};
  }

  Map<String, dynamic> _delete(String uid) {
    final user = _user(uid);
    if (user != null) {
      user
        ..['name'] = 'Compte supprimé'
        ..['email'] = null
        ..['phone'] = null
        ..['photoUrl'] = null
        ..['blocked'] = true;
    }
    final tech = _tech(uid);
    if (tech != null) {
      tech
        ..['name'] = 'Compte supprimé'
        ..['bio'] = ''
        ..['photoUrl'] = null
        ..['available'] = false
        ..['payoutPhone'] = null
        ..['idDocumentPath'] = null;
    }
    _emit();
    return {'ok': true};
  }

  Map<String, dynamic> _claimAdmin(String uid, Map<String, dynamic> user) {
    final email = '${user['email'] ?? ''}'.toLowerCase();
    if (email != DemoAccess.adminEmail) {
      throw AppException('Cet e-mail n’est pas autorisé à devenir administrateur.');
    }
    user['role'] = 'admin';
    _emit();
    return {'ok': true};
  }

  void _seed() {
    final now = DateTime.now().toIso8601String();
    _root = {
      'seeded': true,
      'users': {},
      'technicians': {},
      'missions': {},
      'messages': {},
      'accounts': {},
      'phones': {},
      'settings': {
        'commissionRate': AppConfig.commissionRate,
        'premiumCommissionRate': AppConfig.premiumCommissionRate,
        'premiumPrice': AppConfig.premiumPrice,
        'boostPrice': AppConfig.boostPrice,
        'boostDays': AppConfig.boostDays,
        'premiumDays': AppConfig.premiumDays,
        'debtLimit': AppConfig.debtLimit,
        'allowInAppDigitalSaspay': false,
      },
    };
    _writeUser(
      'demo-client',
      name: 'Awa Sawadogo',
      email: DemoAccess.clientEmail,
      phone: '+22670112233',
      role: 'client',
      city: 'Ouagadougou',
      createdAt: now,
    );
    _putAccount(DemoAccess.clientEmail, 'demo-client', DemoAccess.password);
    _writeUser(
      'demo-tech',
      name: 'Issa Ouédraogo',
      email: DemoAccess.technicianEmail,
      phone: '+22676001122',
      role: 'technician',
      city: 'Ouagadougou',
      createdAt: now,
    );
    _putAccount(DemoAccess.technicianEmail, 'demo-tech', DemoAccess.password);
    _writeTechnician(
      'demo-tech',
      name: 'Issa Ouédraogo',
      services: const ['electricite'],
      bio: 'Tableaux, disjoncteurs et prises à Ouagadougou.',
      city: 'Ouagadougou',
      indicativePrice: 5000,
      verified: true,
      available: true,
      lat: 12.368,
      lng: -1.527,
      rating: 4.8,
      reviewCount: 26,
      zoneRadiusKm: 25,
    );
    _writeUser(
      'demo-admin',
      name: 'Équipe Go Dépanne',
      email: DemoAccess.adminEmail,
      phone: '+22670000001',
      role: 'admin',
      city: 'Ouagadougou',
      createdAt: now,
    );
    _putAccount(DemoAccess.adminEmail, 'demo-admin', DemoAccess.password);
    const extras = <Map<String, Object>>[
      {
        'id': 'tech-plomb',
        'name': 'Mariam Kaboré',
        'service': 'plomberie',
        'bio': 'Fuites et chauffe-eau, secteur Gounghin.',
        'price': 6000,
        'lat': 12.379,
        'lng': -1.512,
        'rating': 4.6,
      },
      {
        'id': 'tech-meca',
        'name': 'Salif Compaoré',
        'service': 'mecanique',
        'bio': 'Dépannage auto et moto, pièces courantes.',
        'price': 8000,
        'lat': 12.355,
        'lng': -1.505,
        'rating': 4.4,
      },
      {
        'id': 'tech-clim',
        'name': 'Fatou Traoré',
        'service': 'climatisation',
        'bio': 'Recharge et pannes de climatiseurs.',
        'price': 7500,
        'lat': 12.39,
        'lng': -1.54,
        'rating': 4.9,
      },
      {
        'id': 'tech-info',
        'name': 'Jean-Baptiste Zongo',
        'service': 'informatique',
        'bio': 'PC, téléphones et réseau domestique.',
        'price': 5000,
        'lat': 12.364,
        'lng': -1.498,
        'rating': 4.7,
      },
    ];
    for (final item in extras) {
      final id = item['id'] as String;
      _writeUser(
        id,
        name: item['name'] as String,
        phone: '+22670000000',
        role: 'technician',
        city: 'Ouagadougou',
        createdAt: now,
      );
      _writeTechnician(
        id,
        name: item['name'] as String,
        services: [item['service'] as String],
        bio: item['bio'] as String,
        city: 'Ouagadougou',
        indicativePrice: item['price'] as int,
        verified: true,
        available: true,
        lat: item['lat'] as double,
        lng: item['lng'] as double,
        rating: item['rating'] as double,
        reviewCount: 12,
        zoneRadiusKm: 20,
      );
    }
    _missions()['demo-mission'] = {
      'clientId': 'demo-client',
      'clientName': 'Awa Sawadogo',
      'clientPhone': '+22670112233',
      'serviceType': 'electricite',
      'description': 'Le disjoncteur saute dès qu’on allume le salon.',
      'address': 'Gounghin, Ouagadougou',
      'city': 'Ouagadougou',
      'lat': 12.3714,
      'lng': -1.5197,
      'indicativePrice': 5000,
      'status': 'pending',
      'paymentStatus': 'unpaid',
      'paymentMethod': 'none',
      'commissionAmount': 0,
      'commissionPaid': false,
      'payoutStatus': 'none',
      'createdAt': now,
      'updatedAt': now,
    };
    _emit();
  }

  void _writeUser(
    String uid, {
    required String name,
    required String role,
    required String city,
    String? email,
    String? phone,
    String? photoUrl,
    String? createdAt,
  }) {
    _users()[uid] = {
      'name': name,
      'role': role,
      'email': email,
      'phone': phone,
      'photoUrl': photoUrl,
      'city': city,
      'blocked': false,
      'createdAt': createdAt ?? DateTime.now().toIso8601String(),
      'lastSeen': DateTime.now().toIso8601String(),
    };
  }

  void _writeTechnician(
    String uid, {
    required String name,
    required List<String> services,
    required String bio,
    required String city,
    required int indicativePrice,
    required bool verified,
    required bool available,
    double? lat,
    double? lng,
    double rating = 0,
    int reviewCount = 0,
    double zoneRadiusKm = 15,
  }) {
    _techs()[uid] = {
      'name': name,
      'services': services,
      'bio': bio,
      'city': city,
      'rating': rating,
      'reviewCount': reviewCount,
      'indicativePrice': indicativePrice,
      'available': available,
      'verified': verified,
      'verificationStatus': verified ? 'approved' : 'pending',
      'zoneRadiusKm': zoneRadiusKm,
      'lat': lat ?? AppConfig.defaultLat,
      'lng': lng ?? AppConfig.defaultLng,
      'totalEarnings': 0,
      'commissionDue': 0,
      'commissionRate': 0.10,
      'createdAt': DateTime.now().toIso8601String(),
    };
  }

  void _addSystem(String missionId, String text) {
    final box = _messages();
    final list = box[missionId] is List ? List<dynamic>.from(box[missionId] as List) : <dynamic>[];
    list.add({
      'id': _id('msg'),
      'senderId': 'system',
      'text': text,
      'type': 'system',
      'createdAt': DateTime.now().toIso8601String(),
    });
    box[missionId] = list;
  }

  Future<void> _setSession(String uid) async {
    sessionUid = uid;
    await _prefs?.setString(_sessionKey, uid);
    if (!_sessionBus.isClosed) _sessionBus.add(uid);
  }

  void _emit() {
    if (!_dataBus.isClosed) _dataBus.add(0);
    unawaited(_save());
  }

  Future<void> _save() async {
    try {
      await _prefs?.setString(_dbKey, jsonEncode(_root));
    } catch (_) {
      // Écriture locale impossible : la session en mémoire reste utilisable.
    }
  }

  Map<String, dynamic>? _account(String email) {
    final raw = _accounts()[email.trim().toLowerCase()];
    if (raw is! Map) return null;
    return _asMap(raw);
  }

  void _putAccount(String email, String uid, String password) {
    _accounts()[email.trim().toLowerCase()] = {
      'uid': uid,
      'password': password,
    };
  }

  String? _uidForPhone(String phone) {
    final raw = _phones()[phone];
    if (raw is! Map) return null;
    return _asMap(raw)['uid'] as String?;
  }

  Map<String, dynamic> _users() => _bucket('users');
  Map<String, dynamic> _techs() => _bucket('technicians');
  Map<String, dynamic> _missions() => _bucket('missions');
  Map<String, dynamic> _messages() => _bucket('messages');
  Map<String, dynamic> _accounts() => _bucket('accounts');
  Map<String, dynamic> _phones() => _bucket('phones');

  Map<String, dynamic>? _user(String uid) {
    final raw = _users()[uid];
    if (raw is! Map) return null;
    return _asMap(raw);
  }

  Map<String, dynamic>? _tech(String uid) {
    final raw = _techs()[uid];
    if (raw is! Map) return null;
    return _asMap(raw);
  }

  Map<String, dynamic> _bucket(String name) {
    final raw = _root[name];
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      final converted = _asMap(raw);
      _root[name] = converted;
      return converted;
    }
    final created = <String, dynamic>{};
    _root[name] = created;
    return created;
  }

  bool _isPremium(Map<String, dynamic> tech) {
    final until = DateTime.tryParse('${tech['premiumUntil']}');
    return until != null && until.isAfter(DateTime.now());
  }

  AppUser _appUser(String id, Map<String, dynamic> data) {
    return AppUser(
      id: id,
      name: (data['name'] as String?)?.trim().isNotEmpty == true
          ? data['name'] as String
          : 'Utilisateur',
      role: data['role'] as String? ?? 'client',
      email: data['email'] as String?,
      phone: data['phone'] as String?,
      photoUrl: data['photoUrl'] as String?,
      city: data['city'] as String? ?? AppConfig.defaultCity,
      blocked: data['blocked'] == true,
      fcmToken: data['fcmToken'] as String?,
      lat: (data['lat'] as num?)?.toDouble(),
      lng: (data['lng'] as num?)?.toDouble(),
      createdAt: DateTime.tryParse('${data['createdAt']}'),
      lastSeen: DateTime.tryParse('${data['lastSeen']}'),
    );
  }

  TechnicianProfile _technician(String id, Map<String, dynamic> data) {
    return TechnicianProfile(
      id: id,
      name: data['name'] as String? ?? 'Dépanneur',
      services: ((data['services'] as List?) ?? const []).map((e) => e.toString()).toList(),
      bio: data['bio'] as String? ?? '',
      photoUrl: data['photoUrl'] as String?,
      city: data['city'] as String? ?? AppConfig.defaultCity,
      rating: (data['rating'] as num?)?.toDouble() ?? 0,
      reviewCount: (data['reviewCount'] as num?)?.toInt() ?? 0,
      indicativePrice: (data['indicativePrice'] as num?)?.toInt() ?? 5000,
      available: data['available'] == true,
      verified: data['verified'] == true,
      verificationStatus: data['verificationStatus'] as String? ?? 'pending',
      rejectionNote: data['rejectionNote'] as String?,
      zoneRadiusKm: (data['zoneRadiusKm'] as num?)?.toDouble() ?? 15,
      lat: (data['lat'] as num?)?.toDouble(),
      lng: (data['lng'] as num?)?.toDouble(),
      totalEarnings: (data['totalEarnings'] as num?)?.toInt() ?? 0,
      commissionDue: (data['commissionDue'] as num?)?.toInt() ?? 0,
      commissionRate: (data['commissionRate'] as num?)?.toDouble() ?? 0.10,
      payoutPhone: data['payoutPhone'] as String?,
      payoutNetwork: data['payoutNetwork'] as String?,
      idDocumentPath: data['idDocumentPath'] as String?,
      createdAt: DateTime.tryParse('${data['createdAt']}'),
    );
  }

  Mission _mission(String id, Map<String, dynamic> data) {
    return Mission(
      id: id,
      clientId: data['clientId'] as String? ?? '',
      clientName: data['clientName'] as String? ?? 'Client',
      technicianId: data['technicianId'] as String?,
      technicianName: data['technicianName'] as String?,
      serviceType: data['serviceType'] as String? ?? 'autres',
      description: data['description'] as String? ?? '',
      address: data['address'] as String? ?? '',
      city: data['city'] as String? ?? AppConfig.defaultCity,
      lat: (data['lat'] as num?)?.toDouble() ?? 0,
      lng: (data['lng'] as num?)?.toDouble() ?? 0,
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
      createdAt: DateTime.tryParse('${data['createdAt']}'),
      updatedAt: DateTime.tryParse('${data['updatedAt']}'),
    );
  }

  String _id(String prefix) => '$prefix-${DateTime.now().microsecondsSinceEpoch}';
}

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), _revive(item)));
  }
  return {};
}

dynamic _revive(dynamic value) {
  if (value is Map) return _asMap(value);
  if (value is List) return value.map(_revive).toList();
  return value;
}
