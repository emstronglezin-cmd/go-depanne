import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Actions **non sensibles** pouvant attendre le retour du réseau.
///
/// Tout ce qui touche à l'argent, à l'identité, à la session ou à
/// l'administration en est exclu : ces opérations échouent franchement
/// (voir [PendingActionKind.isSensitive]).
enum PendingActionKind {
  missionMessage, // message dans le chat d'une mission
  technicianAvailability, // disponibilité d'un dépanneur
  technicianPreferences, // zone, tarif indicatif, bio
  locationPing, // mise à jour de la position approximative
  readMarker, // accusé de lecture
  other;

  bool get isSensitive => false;

  static PendingActionKind parse(String raw) =>
      PendingActionKind.values.firstWhere(
        (kind) => kind.name == raw,
        orElse: () => PendingActionKind.other,
      );
}

/// Opérations qui ne doivent **jamais** être mises en file ni rejouées depuis
/// le téléphone : elles exigent une réponse du serveur (ou sont interdites hors
/// ligne). Liste utilisée par les services et vérifiée par les tests.
abstract final class SensitiveOperations {
  static const blocked = <String>{
    'createPayment',
    'verifyPayment',
    'confirmPaymentOtp',
    'declareCashPayment',
    'deleteMyAccount',
    'submitKycDossier',
    'saveKycDraftSide',
    'clearKycSide',
    'reviewKycDossier',
    'startKycReview',
    'validateTechnician',
    'setUserBlocked',
    'claimAdmin',
    'resolveCommissionDispute',
    'openCommissionDispute',
    'saveSettings',
    'respondToMission',
    'updateMissionStatus',
    'rateMission',
    'acceptCgu',
  };

  static bool isBlocked(String operation) => blocked.contains(operation);
}

class PendingAction {
  const PendingAction({
    required this.id,
    required this.kind,
    required this.operation,
    required this.payload,
    required this.createdAt,
    this.attempts = 0,
    this.lastError,
  });

  final String id;
  final PendingActionKind kind;
  final String operation;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final int attempts;
  final String? lastError;

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'operation': operation,
        'payload': payload,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'attempts': attempts,
        if (lastError != null) 'lastError': lastError,
      };

  static PendingAction fromJson(Map<String, dynamic> json) => PendingAction(
        id: json['id'] as String,
        kind: PendingActionKind.parse(json['kind'] as String? ?? 'other'),
        operation: json['operation'] as String,
        payload: Map<String, dynamic>.from(json['payload'] as Map? ?? const {}),
        createdAt:
            DateTime.tryParse(json['createdAt'] as String? ?? '')?.toUtc() ??
                DateTime.now().toUtc(),
        attempts: (json['attempts'] as num?)?.toInt() ?? 0,
        lastError: json['lastError'] as String?,
      );

  PendingAction copyWith({int? attempts, String? lastError}) => PendingAction(
        id: id,
        kind: kind,
        operation: operation,
        payload: payload,
        createdAt: createdAt,
        attempts: attempts ?? this.attempts,
        lastError: lastError ?? this.lastError,
      );
}

/// File persistée des actions non sensibles.
///
/// Volontairement séparée des services : elle ne contient aucun montant, aucune
/// pièce d'identité, aucun jeton. Une action refusée par [enqueue] est rejetée
/// avec une exception, jamais ignorée en silence.
class PendingActionsQueue extends ChangeNotifier {
  PendingActionsQueue({SharedPreferences? prefs}) : _prefs = prefs;

  static const storageKey = 'godepanne.pending_actions.v1';
  static const maxEntries = 100;

  SharedPreferences? _prefs;
  final _items = <PendingAction>[];
  int _seq = 0;

  List<PendingAction> get items => List.unmodifiable(_items);
  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final raw = _prefs?.getString(storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _items
          ..clear()
          ..addAll(decoded.whereType<Map>().map((item) =>
              PendingAction.fromJson(Map<String, dynamic>.from(item))));
      }
    } catch (_) {
      _items.clear();
    }
    notifyListeners();
  }

  /// Ajoute une action. Lève [StateError] si l'opération est sensible ou si la
  /// file est saturée.
  PendingAction enqueue({
    required PendingActionKind kind,
    required String operation,
    Map<String, dynamic> payload = const {},
  }) {
    if (SensitiveOperations.isBlocked(operation)) {
      throw StateError(
        'L’opération « $operation » ne peut pas être mise en attente : elle exige '
        'une réponse du serveur.',
      );
    }
    if (_items.length >= maxEntries) {
      throw StateError(
          'Trop d’actions en attente. Reconnectez-vous pour les envoyer.');
    }
    final action = PendingAction(
      id: 'local-${DateTime.now().microsecondsSinceEpoch}-${_seq++}',
      kind: kind,
      operation: operation,
      payload: payload,
      createdAt: DateTime.now().toUtc(),
    );
    _items.add(action);
    _persist();
    notifyListeners();
    return action;
  }

  void remove(String id) {
    _items.removeWhere((item) => item.id == id);
    _persist();
    notifyListeners();
  }

  void markFailed(String id, String error) {
    final index = _items.indexWhere((item) => item.id == id);
    if (index < 0) return;
    _items[index] = _items[index].copyWith(
      attempts: _items[index].attempts + 1,
      lastError: error,
    );
    _persist();
    notifyListeners();
  }

  void clear() {
    _items.clear();
    _persist();
    notifyListeners();
  }

  void _persist() {
    final prefs = _prefs;
    if (prefs == null) return;
    final raw = jsonEncode(_items.map((item) => item.toJson()).toList());
    prefs.setString(storageKey, raw);
  }
}
