import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_config.dart';
import '../core/app_exception.dart';
import '../core/formatters.dart';
import '../core/money.dart';
import '../models/app_user.dart';
import '../models/chat_message.dart';
import '../models/financial_models.dart';
import '../models/mission.dart';
import '../models/monetization_settings.dart';
import '../models/technician_profile.dart';

class LocalStore {
  LocalStore._();
  static final LocalStore instance = LocalStore._();

  final _controller = StreamController<int>.broadcast();
  final _sessionBus = StreamController<String?>.broadcast();
  bool _loaded = false;
  int _tick = 0;
  String? sessionUid;
  MonetizationSettings _settings = const MonetizationSettings();
  final _users = <String, AppUser>{};
  final _passwords = <String, String>{};
  final _technicians = <String, TechnicianProfile>{};
  final _missions = <String, Mission>{};
  final _messages = <String, List<ChatMessage>>{};
  final _payments = <String, Map<String, dynamic>>{};
  final _ledger = <FinancialLedgerEntry>[];
  final _entitlements = <TechnicianEntitlement>[];
  final _disputes = <MissionDispute>[];
  final _kycReviews = <KycReviewEntry>[];
  final _adminAllowlist = <String>{'lezinemmanuel12@gmail.com'};
  int _seq = 0;

  Future<void> load() async {
    if (_loaded) return;
    try {
      await SharedPreferences.getInstance();
    } catch (_) {
      // Ignore in non-platform test harnesses without SharedPreferences
    }
    _loaded = true;
  }

  void _emit() {
    _tick++;
    if (!_controller.isClosed) _controller.add(_tick);
  }

  void reset() {
    _loaded = true;
    sessionUid = null;
    _settings = const MonetizationSettings();
    _users.clear();
    _passwords.clear();
    _technicians.clear();
    _missions.clear();
    _messages.clear();
    _payments.clear();
    _ledger.clear();
    _entitlements.clear();
    _disputes.clear();
    _kycReviews.clear();
    _seq = 0;
    _emit();
    if (!_sessionBus.isClosed) _sessionBus.add(null);
  }

  String _nextId(String prefix) {
    _seq++;
    return '$prefix-$_seq';
  }

  Stream<T> watch<T>(T Function() select) async* {
    yield select();
    await for (final _ in _controller.stream) {
      yield select();
    }
  }

  Stream<String?> watchSession() async* {
    yield sessionUid;
    yield* _sessionBus.stream;
  }

  AppUser? profile(String uid) => _users[uid];

  Stream<AppUser?> watchProfile(String uid) => watch(() => _users[uid]);

  TechnicianProfile? technician(String uid) => _technicians[uid];

  Stream<TechnicianProfile?> watchTechnician(String uid) =>
      watch(() => _technicians[uid]);

  List<AppUser> users() => _users.values.toList()
    ..sort((a, b) => (b.createdAt ?? DateTime(2000))
        .compareTo(a.createdAt ?? DateTime(2000)));

  List<TechnicianProfile> allTechnicians() => _technicians.values.toList()
    ..sort((a, b) => (b.createdAt ?? DateTime(2000))
        .compareTo(a.createdAt ?? DateTime(2000)));

  List<TechnicianProfile> availableTechnicians() =>
      _technicians.values.where((t) => t.verified && t.available).toList();

  List<TechnicianProfile> pendingTechnicians() => _technicians.values
      .where((t) =>
          t.verificationStatus == 'pending' ||
          t.verificationStatus == 'under_review')
      .toList();

  List<Mission> missions({
    String? clientId,
    String? technicianId,
    String? status,
  }) {
    final items = _missions.values.where((m) {
      if (clientId != null && m.clientId != clientId) return false;
      if (technicianId != null && m.technicianId != technicianId) return false;
      if (status != null && m.status != status) return false;
      return true;
    }).toList();
    items.sort((a, b) => (b.createdAt ?? DateTime(2000))
        .compareTo(a.createdAt ?? DateTime(2000)));
    return items;
  }

  Mission? oneMission(String id) => _missions[id];

  List<ChatMessage> messages(String missionId) =>
      List<ChatMessage>.from(_messages[missionId] ?? const []);

  MonetizationSettings settings() => _settings;

  List<KycReviewEntry> kycReviews(String uid) =>
      _kycReviews.where((r) => r.technicianId == uid).toList()
        ..sort((a, b) => (b.createdAt ?? DateTime(2000))
            .compareTo(a.createdAt ?? DateTime(2000)));

  List<TechnicianEntitlement> entitlements(String uid) =>
      _entitlements.where((e) => e.technicianId == uid).toList()
        ..sort((a, b) => (b.createdAt ?? DateTime(2000))
            .compareTo(a.createdAt ?? DateTime(2000)));

  List<FinancialLedgerEntry> ledger({String? technicianId}) => _ledger
      .where((e) => technicianId == null || e.technicianId == technicianId)
      .toList()
    ..sort((a, b) => (b.createdAt ?? DateTime(2000))
        .compareTo(a.createdAt ?? DateTime(2000)));

  List<MissionDispute> disputes({String? missionId}) => _disputes
      .where((d) => missionId == null || d.missionId == missionId)
      .toList()
    ..sort((a, b) => (b.createdAt ?? DateTime(2000))
        .compareTo(a.createdAt ?? DateTime(2000)));

  AdminKycDossier adminKycDossier(String uid) {
    final tech = _technicians[uid];
    if (tech == null) throw AppException('Dossier introuvable.');
    return AdminKycDossier(
      technician: tech,
      user: _users[uid],
      reviews: kycReviews(uid),
    );
  }

  Map<String, dynamic> stats() {
    var revenue = 0;
    for (final m in _missions.values) {
      if (m.commissionPaid) revenue += m.commissionAmount;
    }
    return {
      'missionsCount': _missions.length,
      'usersCount': _users.length,
      'revenueXof': revenue,
      'activeTechnicians':
          _technicians.values.where((t) => t.verified && t.available).length,
    };
  }

  Future<void> signInEmail(String email, String password) async {
    await load();
    final key = email.trim().toLowerCase();
    final user = _users.values.cast<AppUser?>().firstWhere(
          (u) => u?.email?.toLowerCase() == key,
          orElse: () => null,
        );
    if (user == null || _passwords[user.id] != password) {
      throw AppException('E-mail ou mot de passe incorrect.');
    }
    if (user.blocked) {
      throw AppException('Ce compte est désactivé.');
    }
    sessionUid = user.id;
    _emit();
    if (!_sessionBus.isClosed) _sessionBus.add(sessionUid);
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
    String cguVersion = AppConfig.cguVersion,
  }) async {
    await load();
    final key = email.trim().toLowerCase();
    if (!key.contains('@') || !key.contains('.')) {
      throw AppException('Adresse e-mail invalide.');
    }
    if (password.length < 8) {
      throw AppException('Mot de passe trop court. 8 caractères minimum.');
    }
    if (_users.values.any((u) => u.email?.toLowerCase() == key)) {
      throw AppException('Un compte existe déjà avec cet e-mail.');
    }
    if (!isBfPhone(phone)) {
      throw AppException('Numéro burkinabè invalide.');
    }
    final uid = _nextId('user');
    final now = DateTime.now();
    final safeRole = role == 'technician' ? 'technician' : 'client';
    _passwords[uid] = password;
    _users[uid] = AppUser(
      id: uid,
      name: name.trim(),
      role: safeRole,
      email: key,
      phone: normalizeBfPhone(phone),
      city: city,
      cguVersionAccepted: cguVersion,
      cguAcceptedAt: now,
      createdAt: now,
      lastSeen: now,
    );
    if (safeRole == 'technician') {
      _technicians[uid] = TechnicianProfile(
        id: uid,
        name: name.trim(),
        services: services.isEmpty ? ['autres'] : services,
        bio: bio.trim(),
        city: city,
        indicativePrice: indicativePrice,
        commissionRate: _settings.commissionRate,
        verificationStatus: 'not_submitted',
        lat: AppConfig.defaultLat,
        lng: AppConfig.defaultLng,
        createdAt: now,
      );
    }
    sessionUid = uid;
    _emit();
    if (!_sessionBus.isClosed) _sessionBus.add(sessionUid);
  }

  Future<void> completeProfile({
    required String name,
    required String phone,
    required String role,
    required String city,
    required List<String> services,
    required int indicativePrice,
    required String bio,
    String cguVersion = AppConfig.cguVersion,
  }) async {
    final uid = _requireUser();
    final existing = _users[uid];
    final now = DateTime.now();
    final safeRole = role == 'technician' ? 'technician' : 'client';
    _users[uid] = AppUser(
      id: uid,
      name: name.trim(),
      role: safeRole,
      email: existing?.email,
      phone: normalizeBfPhone(phone),
      city: city,
      cguVersionAccepted: cguVersion,
      cguAcceptedAt: now,
      createdAt: existing?.createdAt ?? now,
      lastSeen: now,
    );
    if (safeRole == 'technician' && !_technicians.containsKey(uid)) {
      _technicians[uid] = TechnicianProfile(
        id: uid,
        name: name.trim(),
        services: services.isEmpty ? ['autres'] : services,
        bio: bio.trim(),
        city: city,
        indicativePrice: indicativePrice,
        commissionRate: _settings.commissionRate,
        verificationStatus: 'not_submitted',
        lat: AppConfig.defaultLat,
        lng: AppConfig.defaultLng,
        createdAt: now,
      );
    }
    _emit();
  }

  Future<void> sendReset(String email) async {
    final key = email.trim().toLowerCase();
    if (!_users.values.any((u) => u.email?.toLowerCase() == key)) {
      throw AppException('Aucun compte trouvé pour cet e-mail.');
    }
  }

  Future<void> signOut() async {
    sessionUid = null;
    _emit();
    if (!_sessionBus.isClosed) _sessionBus.add(null);
  }

  Future<void> touch(String uid) async {
    final u = _users[uid];
    if (u == null) return;
    _users[uid] = AppUser(
      id: u.id,
      name: u.name,
      role: u.role,
      email: u.email,
      phone: u.phone,
      photoUrl: u.photoUrl,
      city: u.city,
      blocked: u.blocked,
      fcmToken: u.fcmToken,
      lat: u.lat,
      lng: u.lng,
      cguVersionAccepted: u.cguVersionAccepted,
      cguAcceptedAt: u.cguAcceptedAt,
      createdAt: u.createdAt,
      lastSeen: DateTime.now(),
    );
  }

  Future<void> updatePhoto(String uid, String url) async {
    final u = _users[uid];
    if (u == null) return;
    _users[uid] = AppUser(
      id: u.id,
      name: u.name,
      role: u.role,
      email: u.email,
      phone: u.phone,
      photoUrl: url.isEmpty ? null : url,
      city: u.city,
      blocked: u.blocked,
      fcmToken: u.fcmToken,
      lat: u.lat,
      lng: u.lng,
      cguVersionAccepted: u.cguVersionAccepted,
      cguAcceptedAt: u.cguAcceptedAt,
      createdAt: u.createdAt,
      lastSeen: u.lastSeen,
    );
    _emit();
  }

  Future<void> updateLocation(
      String uid, double lat, double lng, String? city) async {
    final u = _users[uid];
    if (u != null) {
      _users[uid] = AppUser(
        id: u.id,
        name: u.name,
        role: u.role,
        email: u.email,
        phone: u.phone,
        photoUrl: u.photoUrl,
        city: city ?? u.city,
        blocked: u.blocked,
        fcmToken: u.fcmToken,
        lat: lat,
        lng: lng,
        cguVersionAccepted: u.cguVersionAccepted,
        cguAcceptedAt: u.cguAcceptedAt,
        createdAt: u.createdAt,
        lastSeen: DateTime.now(),
      );
    }
    final t = _technicians[uid];
    if (t != null) {
      _technicians[uid] =
          _copyTech(t, lat: lat, lng: lng, city: city ?? t.city);
    }
    _emit();
  }

  Future<void> mergeTechnician(String uid, Map<String, dynamic> patch) async {
    final t = _technicians[uid];
    if (t == null) return;
    final nextVerified = patch['verified'] as bool? ?? t.verified;
    final nextAvailable = patch['available'] as bool? ?? t.available;
    if (nextAvailable) {
      if (!nextVerified) {
        throw AppException('Compte en attente de validation.');
      }
      if (t.commissionDue > _settings.debtLimit) {
        throw AppException(
          'Plafond de commission due dépassé (${formatFcfa(t.commissionDue)}). Réglez vos commissions pour redevenir disponible.',
        );
      }
    }
    _technicians[uid] = _copyTech(
      t,
      name: patch['name'] as String?,
      bio: patch['bio'] as String?,
      services: (patch['services'] as List?)?.cast<String>(),
      indicativePrice: patch['indicativePrice'] as int?,
      city: patch['city'] as String?,
      photoUrl: patch['photoUrl'] as String?,
      verified: nextVerified,
      verificationStatus:
          patch['verified'] == true && t.verificationStatus != 'approved'
              ? 'approved'
              : null,
      available: nextAvailable,
      zoneRadiusKm: (patch['zoneRadiusKm'] as num?)?.toDouble(),
      lat: (patch['lat'] as num?)?.toDouble(),
      lng: (patch['lng'] as num?)?.toDouble(),
      payoutPhone: patch['payoutPhone'] as String?,
      payoutNetwork: patch['payoutNetwork'] as String?,
    );
    _emit();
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
    final id = _nextId('mission');
    final now = DateTime.now();
    final client = _users[clientId];
    _missions[id] = Mission(
      id: id,
      clientId: clientId,
      clientName: clientName,
      clientPhone: client?.phone,
      technicianId: technicianId,
      serviceType: serviceType,
      description: description.trim(),
      address: address.trim(),
      city: city,
      lat: lat,
      lng: lng,
      photoUrl: photoUrl,
      indicativePrice: indicativePrice,
      createdAt: now,
      updatedAt: now,
    );
    _emit();
    return id;
  }

  Future<void> attachPhoto(String missionId, String url) async {
    final m = _missions[missionId];
    if (m == null) return;
    _missions[missionId] = _copyMission(m, photoUrl: url);
    _emit();
  }

  Future<void> sendMessage({
    required String missionId,
    required String senderId,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final list = _messages.putIfAbsent(missionId, () => []);
    list.add(ChatMessage(
      id: _nextId('msg'),
      senderId: senderId,
      text: trimmed,
      createdAt: DateTime.now(),
    ));
    _emit();
  }

  Future<void> saveSettings(MonetizationSettings settings) async {
    _settings = settings;
    _emit();
  }

  Future<Map<String, dynamic>> call(
      String name, Map<String, dynamic> payload) async {
    final uid = _requireUser();
    switch (name) {
      case 'respondToMission':
        return _respondToMission(uid, payload);
      case 'updateMissionStatus':
        return _updateMissionStatus(uid, payload);
      case 'declareCashPayment':
        return _declareCashPayment(uid, payload['missionId'] as String);
      case 'rateMission':
        return _rateMission(uid, payload);
      case 'saveKycDraftSide':
        return _saveKycDraftSide(uid, payload);
      case 'clearKycSide':
        return _clearKycSide(uid, payload);
      case 'submitKycDossier':
        return _submitKycDossier(uid, payload);
      case 'startKycReview':
        return _startKycReview(uid, payload);
      case 'reviewKycDossier':
        return _reviewKycDossier(uid, payload);
      case 'validateTechnician':
        return _reviewKycDossier(uid, {
          'uid': payload['uid'],
          'decision': payload['approved'] == true ? 'approved' : 'rejected',
          'note': payload['note'],
        });
      case 'openCommissionDispute':
        return _openDispute(uid, payload);
      case 'resolveCommissionDispute':
        return _resolveDispute(uid, payload);
      case 'acceptCgu':
        return _acceptCgu(uid, payload);
      case 'canClaimAdmin':
        final u = _users[uid];
        return {
          'eligible': u?.email != null &&
              _adminAllowlist.contains(u!.email!.toLowerCase()) &&
              !_users.values.any((x) => x.isAdmin),
        };
      case 'setUserBlocked':
        final target = _users[payload['uid'] as String];
        if (target != null) {
          _users[target.id] = AppUser(
            id: target.id,
            name: target.name,
            role: target.role,
            email: target.email,
            phone: target.phone,
            photoUrl: target.photoUrl,
            city: target.city,
            blocked: payload['blocked'] == true,
            cguVersionAccepted: target.cguVersionAccepted,
            cguAcceptedAt: target.cguAcceptedAt,
            createdAt: target.createdAt,
            lastSeen: target.lastSeen,
          );
          _emit();
        }
        return {'ok': true};
      case 'claimAdmin':
        final u = _users[uid]!;
        if (u.email == null ||
            !_adminAllowlist.contains(u.email!.toLowerCase())) {
          throw AppException('Accès refusé.');
        }
        if (_users.values.any((x) => x.isAdmin)) {
          throw AppException('Un administrateur existe déjà.');
        }
        _users[uid] = AppUser(
          id: u.id,
          name: u.name,
          role: 'admin',
          email: u.email,
          phone: u.phone,
          city: u.city,
          cguVersionAccepted: u.cguVersionAccepted,
          cguAcceptedAt: u.cguAcceptedAt,
          createdAt: u.createdAt,
          lastSeen: u.lastSeen,
        );
        _emit();
        return {'ok': true};
      case 'createPayment':
        return _createPayment(uid, payload);
      case 'verifyPayment':
        return _verifyPayment(uid, payload['paymentId'] as String);
      case 'listPaymentNetworks':
        return {
          'networks': [
            {'code': 'ORANGE_BF', 'name': 'Orange Money BF'},
            {'code': 'MOOV_BF', 'name': 'Moov Money BF'},
            {'code': 'TELECEL_BF', 'name': 'Telecel Money BF'},
          ],
        };
      case 'confirmPaymentOtp':
        return _verifyPayment(uid, payload['paymentId'] as String);
      case 'deleteMyAccount':
        _users.remove(uid);
        _technicians.remove(uid);
        sessionUid = null;
        _emit();
        if (!_sessionBus.isClosed) _sessionBus.add(null);
        return {'ok': true};
      case 'sendPush':
        return {'ok': true, 'sent': 1};
      default:
        throw AppException('Opération inconnue.');
    }
  }

  Map<String, dynamic> _respondToMission(
      String uid, Map<String, dynamic> payload) {
    final m = _missions[payload['missionId'] as String];
    final tech = _technicians[uid];
    if (m == null || tech == null) throw AppException('Mission introuvable.');
    if (m.status != 'pending') throw AppException('Mission déjà attribuée.');
    final accept = payload['accept'] == true;
    if (accept && !tech.verified) {
      throw AppException('Compte en attente de validation.');
    }
    if (accept && tech.commissionDue > _settings.debtLimit) {
      throw AppException('Plafond de commission due dépassé.');
    }
    if (!accept) {
      _missions[m.id] = _copyMission(m, status: 'refused');
    } else {
      final agreed = (payload['agreedPrice'] as int?) ?? m.indicativePrice;
      _missions[m.id] = _copyMission(
        m,
        technicianId: uid,
        technicianName: tech.name,
        technicianPhone: _users[uid]?.phone,
        agreedPrice: agreed,
        status: 'accepted',
      );
    }
    _emit();
    return {'ok': true, 'status': accept ? 'accepted' : 'refused'};
  }

  Map<String, dynamic> _updateMissionStatus(
      String uid, Map<String, dynamic> payload) {
    final m = _missions[payload['missionId'] as String];
    if (m == null) throw AppException('Mission introuvable.');
    final next = payload['status'] as String;
    if (next == 'cancelled') {
      if (m.clientId != uid && m.technicianId != uid) {
        throw AppException('Action non autorisée.');
      }
      _missions[m.id] = _copyMission(
        m,
        status: 'cancelled',
        cancelReason: payload['reason'] as String?,
      );
      _emit();
      return {'ok': true};
    }
    if (m.technicianId != uid) throw AppException('Action non autorisée.');
    const allowed = {
      'accepted': 'en_route',
      'en_route': 'in_progress',
      'in_progress': 'completed',
    };
    if (allowed[m.status] != next) {
      throw AppException('Transition de statut invalide.');
    }
    _missions[m.id] = _copyMission(m, status: next);
    _emit();
    return {'ok': true};
  }

  Map<String, dynamic> _declareCashPayment(String uid, String missionId) {
    final m = _missions[missionId];
    if (m == null) throw AppException('Mission introuvable.');
    if (m.clientId != uid && m.technicianId != uid) {
      throw AppException('Action non autorisée.');
    }
    if (m.status != 'completed') {
      throw AppException('La mission doit être terminée.');
    }
    if (m.paymentStatus == 'paid' || m.paymentStatus == 'cash') {
      return {'ok': true, 'alreadyRecorded': true};
    }
    final tech = m.technicianId == null ? null : _technicians[m.technicianId!];
    final rate = tech != null && tech.isPremium
        ? _settings.premiumCommissionRate
        : _settings.commissionRate;
    final commission = commissionOf(m.billablePrice, rate);
    _missions[m.id] = _copyMission(
      m,
      paymentStatus: 'cash',
      paymentMethod: 'cash',
      commissionAmount: commission,
      commissionPaid: false,
      payoutStatus: 'cash_direct',
    );
    if (tech != null) {
      final newDue = tech.commissionDue + commission;
      _technicians[tech.id] = _copyTech(
        tech,
        totalEarnings: tech.totalEarnings + m.billablePrice,
        commissionDue: newDue,
        available: newDue > _settings.debtLimit ? false : tech.available,
      );
      _ledger.add(FinancialLedgerEntry(
        id: _nextId('led'),
        eventType: 'cash_declared',
        technicianId: tech.id,
        clientId: m.clientId,
        missionId: m.id,
        grossAmount: m.billablePrice,
        commissionRate: rate,
        commissionDelta: commission,
        netAmount: m.billablePrice - commission,
        balanceAfter: newDue,
        note: 'Paiement espèces déclaré',
        createdAt: DateTime.now(),
      ));
    }
    _emit();
    return {'ok': true, 'commissionAmount': commission};
  }

  Map<String, dynamic> _rateMission(String uid, Map<String, dynamic> payload) {
    final m = _missions[payload['missionId'] as String];
    if (m == null || m.clientId != uid) {
      throw AppException('Action non autorisée.');
    }
    if (m.status != 'completed') {
      throw AppException('Note possible uniquement après intervention.');
    }
    if (m.rating != null) {
      throw AppException('Vous avez déjà noté cette intervention.');
    }
    final rating = payload['rating'] as int;
    _missions[m.id] = _copyMission(
      m,
      rating: rating,
      review: payload['review'] as String?,
    );
    if (m.technicianId != null) {
      final t = _technicians[m.technicianId!];
      if (t != null) {
        final nextCount = t.reviewCount + 1;
        final nextRating = ((t.rating * t.reviewCount) + rating) / nextCount;
        _technicians[t.id] =
            _copyTech(t, rating: nextRating, reviewCount: nextCount);
      }
    }
    _emit();
    return {'ok': true};
  }

  Map<String, dynamic> _saveKycDraftSide(
      String uid, Map<String, dynamic> payload) {
    final t = _technicians[uid];
    if (t == null) throw AppException('Profil dépanneur introuvable.');
    if (t.isKycLocked) {
      throw AppException(
          'Votre dossier est verrouillé pendant ou après validation.');
    }
    final side = payload['side'] as String;
    final path = payload['path'] as String;
    final docType = payload['docType'] as String? ?? t.kycDocumentType;
    final mime = payload['mime'] as String? ?? 'image/jpeg';
    final size = payload['size'] as int? ?? 0;
    final now = DateTime.now();

    final front = side == 'front' ? path : t.idDocumentFrontPath;
    final back = side == 'back' ? path : t.idDocumentBackPath;
    final nextStatus = t.verificationStatus == 'rejected' ||
            t.verificationStatus == 'resubmission_required'
        ? t.verificationStatus
        : 'incomplete';

    _technicians[uid] = _copyTech(
      t,
      kycDocumentType: docType,
      idDocumentPath: front ?? t.idDocumentPath,
      idDocumentFrontPath: front,
      idDocumentBackPath: back,
      kycFrontMime: side == 'front' ? mime : t.kycFrontMime,
      kycFrontSize: side == 'front' ? size : t.kycFrontSize,
      kycFrontUpdatedAt: side == 'front' ? now : t.kycFrontUpdatedAt,
      kycBackMime: side == 'back' ? mime : t.kycBackMime,
      kycBackSize: side == 'back' ? size : t.kycBackSize,
      kycBackUpdatedAt: side == 'back' ? now : t.kycBackUpdatedAt,
      verificationStatus: nextStatus,
      kycLastModifiedAt: now,
    );
    _emit();
    return {'ok': true, 'status': nextStatus};
  }

  Map<String, dynamic> _clearKycSide(String uid, Map<String, dynamic> payload) {
    final t = _technicians[uid];
    if (t == null) throw AppException('Profil dépanneur introuvable.');
    if (t.isKycLocked || t.verificationStatus == 'pending') {
      throw AppException(
          'Impossible de supprimer une pièce pendant la vérification.');
    }
    final side = payload['side'] as String;
    final front = side == 'front' ? null : t.idDocumentFrontPath;
    final back = side == 'back' ? null : t.idDocumentBackPath;
    final nextStatus =
        (front == null && back == null) ? 'not_submitted' : 'incomplete';
    _technicians[uid] = _copyTech(
      t,
      clearFront: side == 'front',
      clearBack: side == 'back',
      verificationStatus: nextStatus,
      kycLastModifiedAt: DateTime.now(),
    );
    _emit();
    return {'ok': true, 'status': nextStatus};
  }

  Map<String, dynamic> _submitKycDossier(
      String uid, Map<String, dynamic> payload) {
    final t = _technicians[uid];
    if (t == null) throw AppException('Profil dépanneur introuvable.');
    if (!t.hasBothSides) {
      throw AppException(
          'Veuillez téléverser le recto et le verso avant soumission.');
    }
    if (t.verificationStatus == 'approved') {
      throw AppException('Dossier déjà validé.');
    }
    final now = DateTime.now();
    _technicians[uid] = _copyTech(
      t,
      kycDocumentType: payload['docType'] as String? ?? t.kycDocumentType,
      verificationStatus: 'pending',
      clearRejectionNote: true,
      kycSubmittedAt: now,
      kycLastModifiedAt: now,
    );
    _emit();
    return {'ok': true, 'status': 'pending'};
  }

  Map<String, dynamic> _startKycReview(
      String adminId, Map<String, dynamic> payload) {
    final actor = _users[adminId];
    if (actor == null || !actor.isAdmin) {
      throw AppException('Réservé à l’administration.');
    }
    final uid = payload['uid'] as String;
    final t = _technicians[uid];
    if (t == null) throw AppException('Dossier introuvable.');
    if (t.verificationStatus != 'pending' &&
        t.verificationStatus != 'under_review') {
      throw AppException('Ce dossier n’est pas prêt pour analyse.');
    }
    _technicians[uid] = _copyTech(
      t,
      verificationStatus: 'under_review',
      kycReviewedBy: adminId,
    );
    _kycReviews.add(KycReviewEntry(
      id: _nextId('kycr'),
      technicianId: uid,
      adminId: adminId,
      action: 'under_review',
      documentType: t.kycDocumentType,
      frontPath: t.idDocumentFrontPath,
      backPath: t.idDocumentBackPath,
      createdAt: DateTime.now(),
    ));
    _emit();
    return {'ok': true};
  }

  Map<String, dynamic> _reviewKycDossier(
      String adminId, Map<String, dynamic> payload) {
    final actor = _users[adminId];
    if (actor == null || !actor.isAdmin) {
      throw AppException('Réservé à l’administration.');
    }
    final uid = payload['uid'] as String;
    final decision = payload['decision'] as String;
    final note = (payload['note'] as String?)?.trim();
    final t = _technicians[uid];
    if (t == null) throw AppException('Dossier introuvable.');
    if (decision == 'approved' && !t.hasBothSides) {
      throw AppException('Recto et verso requis pour valider ce dossier.');
    }
    if (decision != 'approved' && (note == null || note.isEmpty)) {
      throw AppException('Indiquez le motif de refus ou de resoumission.');
    }
    final now = DateTime.now();
    _technicians[uid] = _copyTech(
      t,
      verified: decision == 'approved',
      available: decision == 'approved' ? t.available : false,
      verificationStatus: decision,
      rejectionNote: decision == 'approved' ? null : note,
      clearRejectionNote: decision == 'approved',
      kycReviewedAt: now,
      kycReviewedBy: adminId,
    );
    _kycReviews.add(KycReviewEntry(
      id: _nextId('kycr'),
      technicianId: uid,
      adminId: adminId,
      action: decision,
      note: decision == 'approved' ? null : note,
      documentType: t.kycDocumentType,
      frontPath: t.idDocumentFrontPath,
      backPath: t.idDocumentBackPath,
      createdAt: now,
    ));
    _emit();
    return {'ok': true, 'status': decision};
  }

  Map<String, dynamic> _openDispute(String uid, Map<String, dynamic> payload) {
    final missionId = payload['missionId'] as String;
    final reason = (payload['reason'] as String? ?? '').trim();
    if (reason.length < 5) {
      throw AppException('Décrivez le motif du litige (5 caractères min).');
    }
    final d = MissionDispute(
      id: _nextId('disp'),
      missionId: missionId,
      openedBy: uid,
      reason: reason,
      claimedAmount: payload['claimedAmount'] as int?,
      status: 'open',
      createdAt: DateTime.now(),
    );
    _disputes.add(d);
    _ledger.add(FinancialLedgerEntry(
      id: _nextId('led'),
      eventType: 'dispute_opened',
      technicianId: _missions[missionId]?.technicianId,
      missionId: missionId,
      note: reason,
      createdAt: DateTime.now(),
    ));
    _emit();
    return {'ok': true, 'disputeId': d.id};
  }

  Map<String, dynamic> _resolveDispute(
      String adminId, Map<String, dynamic> payload) {
    final actor = _users[adminId];
    if (actor == null || !actor.isAdmin) {
      throw AppException('Réservé à l’administration.');
    }
    final id = payload['disputeId'] as String;
    final idx = _disputes.indexWhere((d) => d.id == id);
    if (idx < 0) throw AppException('Litige introuvable.');
    final old = _disputes[idx];
    final status = payload['status'] as String;
    final delta = payload['adjustmentDelta'] as int? ?? 0;
    final note = payload['note'] as String?;
    _disputes[idx] = MissionDispute(
      id: old.id,
      missionId: old.missionId,
      openedBy: old.openedBy,
      reason: old.reason,
      claimedAmount: old.claimedAmount,
      status: status,
      resolutionNote: note,
      resolvedBy: adminId,
      resolvedAt: DateTime.now(),
      createdAt: old.createdAt,
    );
    final m = _missions[old.missionId];
    if (m?.technicianId != null && delta != 0) {
      final tech = _technicians[m!.technicianId!]!;
      final nextDue = (tech.commissionDue + delta).clamp(0, 1 << 30);
      _technicians[tech.id] = _copyTech(tech, commissionDue: nextDue);
      _ledger.add(FinancialLedgerEntry(
        id: _nextId('led'),
        eventType: delta < 0 ? 'correction_credit' : 'correction_debit',
        technicianId: tech.id,
        missionId: m.id,
        commissionDelta: delta,
        balanceAfter: nextDue,
        note: note ?? 'Résolution de litige',
        createdAt: DateTime.now(),
      ));
    }
    _emit();
    return {'ok': true};
  }

  Map<String, dynamic> _acceptCgu(String uid, Map<String, dynamic> payload) {
    final u = _users[uid];
    if (u == null) throw AppException('Profil introuvable.');
    final version = payload['version'] as String? ?? _settings.cguVersion;
    _users[uid] = AppUser(
      id: u.id,
      name: u.name,
      role: u.role,
      email: u.email,
      phone: u.phone,
      photoUrl: u.photoUrl,
      city: u.city,
      blocked: u.blocked,
      fcmToken: u.fcmToken,
      lat: u.lat,
      lng: u.lng,
      cguVersionAccepted: version,
      cguAcceptedAt: DateTime.now(),
      createdAt: u.createdAt,
      lastSeen: u.lastSeen,
    );
    _emit();
    return {'ok': true, 'cguVersion': version};
  }

  Map<String, dynamic> _createPayment(
      String uid, Map<String, dynamic> payload) {
    final kind = payload['kind'] as String;
    if ((kind == 'subscription' || kind == 'boost') &&
        !_settings.allowInAppDigitalSaspay &&
        payload['source'] != 'web_portal') {
      throw AppException(
          'Activation disponible via votre espace web Go Dépanne.');
    }
    var amount = 0;
    if (kind == 'mission') {
      final m = _missions[payload['missionId'] as String];
      if (m == null) throw AppException('Mission introuvable.');
      amount = m.billablePrice;
    } else if (kind == 'commission_settlement') {
      final tech = _technicians[uid];
      final due = tech?.commissionDue ?? 0;
      if (due < AppConfig.minPayment) {
        throw AppException('Aucune commission à régler.');
      }
      amount = (payload['amount'] as int?) ?? due;
      if (amount > due) amount = due;
    } else if (kind == 'subscription') {
      amount = _settings.premiumPrice;
    } else if (kind == 'boost') {
      amount = _settings.boostPrice;
    }
    final id = _nextId('pay');
    _payments[id] = {
      'id': id,
      'userId': uid,
      'kind': kind,
      'missionId': payload['missionId'],
      'amount': amount,
      'status': 'pending',
    };
    return {
      'paymentId': id,
      'status': 'pending',
      'amount': amount,
      'mode': payload['channel'] == 'softpay' ? 'softpay' : 'checkout',
      'checkoutUrl': null,
      'requiresOtp': false,
    };
  }

  Map<String, dynamic> _verifyPayment(String uid, String paymentId) {
    final payment = _payments[paymentId];
    if (payment == null) throw AppException('Paiement introuvable.');
    if (payment['status'] == 'paid') return {'status': 'paid', 'paid': true};
    payment['status'] = 'paid';
    final kind = payment['kind'] as String;
    final amount = payment['amount'] as int;
    final now = DateTime.now();

    if (kind == 'mission') {
      final m = _missions[payment['missionId'] as String]!;
      final tech =
          m.technicianId == null ? null : _technicians[m.technicianId!];
      final rate = tech != null && tech.isPremium
          ? _settings.premiumCommissionRate
          : _settings.commissionRate;
      final commission = commissionOf(m.billablePrice, rate);
      _missions[m.id] = _copyMission(
        m,
        paymentStatus: 'paid',
        paymentMethod: 'saspay',
        commissionAmount: commission,
        commissionPaid: true,
        payoutStatus: 'credited',
      );
      if (tech != null) {
        _technicians[tech.id] = _copyTech(
          tech,
          totalEarnings: tech.totalEarnings + m.billablePrice - commission,
        );
        _ledger.add(FinancialLedgerEntry(
          id: _nextId('led'),
          eventType: 'mission_saspay_paid',
          technicianId: tech.id,
          clientId: m.clientId,
          missionId: m.id,
          paymentId: paymentId,
          grossAmount: m.billablePrice,
          commissionRate: rate,
          commissionDelta: 0,
          netAmount: m.billablePrice - commission,
          balanceAfter: tech.commissionDue,
          note: 'Paiement SasPay vérifié',
          createdAt: now,
        ));
      }
    } else if (kind == 'commission_settlement') {
      final t = _technicians[uid]!;
      final settled = amount > t.commissionDue ? t.commissionDue : amount;
      final nextDue = t.commissionDue - settled;
      _technicians[uid] = _copyTech(t, commissionDue: nextDue);
      _ledger.add(FinancialLedgerEntry(
        id: _nextId('led'),
        eventType: 'commission_settled',
        technicianId: uid,
        paymentId: paymentId,
        grossAmount: settled,
        commissionDelta: -settled,
        netAmount: settled,
        balanceAfter: nextDue,
        note: 'Règlement de commission via SasPay',
        createdAt: now,
      ));
    } else if (kind == 'subscription') {
      final t = _technicians[uid]!;
      final base = t.isPremium ? t.premiumUntil! : now;
      final until = base.add(Duration(days: _settings.premiumDays));
      _technicians[uid] = _copyTech(
        t,
        premiumUntil: until,
        commissionRate: _settings.premiumCommissionRate,
      );
      _entitlements.add(TechnicianEntitlement(
        id: _nextId('ent'),
        technicianId: uid,
        kind: 'subscription',
        source: 'saspay_web',
        amount: _settings.premiumPrice,
        days: _settings.premiumDays,
        startsAt: base,
        expiresAt: until,
        createdAt: now,
      ));
    } else if (kind == 'boost') {
      final t = _technicians[uid]!;
      final base = t.isFeatured ? t.featuredUntil! : now;
      final until = base.add(Duration(days: _settings.boostDays));
      _technicians[uid] = _copyTech(t, featuredUntil: until);
      _entitlements.add(TechnicianEntitlement(
        id: _nextId('ent'),
        technicianId: uid,
        kind: 'boost',
        source: 'saspay_web',
        amount: _settings.boostPrice,
        days: _settings.boostDays,
        startsAt: base,
        expiresAt: until,
        createdAt: now,
      ));
    }
    _emit();
    return {'status': 'paid', 'paid': true};
  }

  String _requireUser() {
    final uid = sessionUid;
    if (uid == null) throw AppException('Session expirée.');
    return uid;
  }

  TechnicianProfile _copyTech(
    TechnicianProfile t, {
    String? name,
    String? bio,
    List<String>? services,
    int? indicativePrice,
    String? city,
    String? photoUrl,
    double? rating,
    int? reviewCount,
    bool? available,
    bool? verified,
    String? verificationStatus,
    String? rejectionNote,
    bool clearRejectionNote = false,
    double? zoneRadiusKm,
    double? lat,
    double? lng,
    DateTime? premiumUntil,
    DateTime? featuredUntil,
    int? totalEarnings,
    int? commissionDue,
    double? commissionRate,
    String? payoutPhone,
    String? payoutNetwork,
    String? idDocumentPath,
    String? idDocumentFrontPath,
    String? idDocumentBackPath,
    bool clearFront = false,
    bool clearBack = false,
    String? kycDocumentType,
    String? kycFrontMime,
    int? kycFrontSize,
    DateTime? kycFrontUpdatedAt,
    String? kycBackMime,
    int? kycBackSize,
    DateTime? kycBackUpdatedAt,
    DateTime? kycSubmittedAt,
    DateTime? kycLastModifiedAt,
    DateTime? kycReviewedAt,
    String? kycReviewedBy,
  }) {
    return TechnicianProfile(
      id: t.id,
      name: name ?? t.name,
      services: services ?? t.services,
      bio: bio ?? t.bio,
      photoUrl: photoUrl ?? t.photoUrl,
      city: city ?? t.city,
      rating: rating ?? t.rating,
      reviewCount: reviewCount ?? t.reviewCount,
      indicativePrice: indicativePrice ?? t.indicativePrice,
      available: available ?? t.available,
      verified: verified ?? t.verified,
      verificationStatus: verificationStatus ?? t.verificationStatus,
      rejectionNote:
          clearRejectionNote ? null : (rejectionNote ?? t.rejectionNote),
      zoneRadiusKm: zoneRadiusKm ?? t.zoneRadiusKm,
      lat: lat ?? t.lat,
      lng: lng ?? t.lng,
      premiumUntil: premiumUntil ?? t.premiumUntil,
      featuredUntil: featuredUntil ?? t.featuredUntil,
      totalEarnings: totalEarnings ?? t.totalEarnings,
      commissionDue: commissionDue ?? t.commissionDue,
      commissionRate: commissionRate ?? t.commissionRate,
      payoutPhone: payoutPhone ?? t.payoutPhone,
      payoutNetwork: payoutNetwork ?? t.payoutNetwork,
      idDocumentPath: clearFront ? null : (idDocumentPath ?? t.idDocumentPath),
      idDocumentFrontPath:
          clearFront ? null : (idDocumentFrontPath ?? t.idDocumentFrontPath),
      idDocumentBackPath:
          clearBack ? null : (idDocumentBackPath ?? t.idDocumentBackPath),
      kycDocumentType: kycDocumentType ?? t.kycDocumentType,
      kycFrontMime: clearFront ? null : (kycFrontMime ?? t.kycFrontMime),
      kycFrontSize: clearFront ? null : (kycFrontSize ?? t.kycFrontSize),
      kycFrontUpdatedAt:
          clearFront ? null : (kycFrontUpdatedAt ?? t.kycFrontUpdatedAt),
      kycBackMime: clearBack ? null : (kycBackMime ?? t.kycBackMime),
      kycBackSize: clearBack ? null : (kycBackSize ?? t.kycBackSize),
      kycBackUpdatedAt:
          clearBack ? null : (kycBackUpdatedAt ?? t.kycBackUpdatedAt),
      kycSubmittedAt: kycSubmittedAt ?? t.kycSubmittedAt,
      kycLastModifiedAt: kycLastModifiedAt ?? t.kycLastModifiedAt,
      kycReviewedAt: kycReviewedAt ?? t.kycReviewedAt,
      kycReviewedBy: kycReviewedBy ?? t.kycReviewedBy,
      createdAt: t.createdAt,
    );
  }

  Mission _copyMission(
    Mission m, {
    String? photoUrl,
    String? technicianId,
    String? technicianName,
    String? technicianPhone,
    int? agreedPrice,
    String? status,
    String? paymentStatus,
    String? paymentMethod,
    int? commissionAmount,
    bool? commissionPaid,
    int? rating,
    String? review,
    String? cancelReason,
    String? payoutStatus,
  }) {
    return Mission(
      id: m.id,
      clientId: m.clientId,
      clientName: m.clientName,
      technicianId: technicianId ?? m.technicianId,
      technicianName: technicianName ?? m.technicianName,
      serviceType: m.serviceType,
      description: m.description,
      address: m.address,
      city: m.city,
      lat: m.lat,
      lng: m.lng,
      photoUrl: photoUrl ?? m.photoUrl,
      indicativePrice: m.indicativePrice,
      agreedPrice: agreedPrice ?? m.agreedPrice,
      status: status ?? m.status,
      paymentStatus: paymentStatus ?? m.paymentStatus,
      paymentMethod: paymentMethod ?? m.paymentMethod,
      commissionAmount: commissionAmount ?? m.commissionAmount,
      commissionPaid: commissionPaid ?? m.commissionPaid,
      clientPhone: m.clientPhone,
      technicianPhone: technicianPhone ?? m.technicianPhone,
      rating: rating ?? m.rating,
      review: review ?? m.review,
      cancelReason: cancelReason ?? m.cancelReason,
      payoutStatus: payoutStatus ?? m.payoutStatus,
      createdAt: m.createdAt,
      updatedAt: DateTime.now(),
    );
  }
}
