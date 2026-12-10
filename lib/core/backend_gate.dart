import 'local_backend_scope.dart';

/// État de santé du backend Supabase pour l'exécution courante.
///
/// Ce n'est **pas** un commutateur de stockage : sa valeur ne décide jamais
/// d'utiliser des données locales. Elle sert uniquement à savoir si l'on peut
/// appeler le serveur, et sinon à afficher l'écran d'indisponibilité.
///
/// La disponibilité d'un magasin local est décidée une fois, au démarrage, par
/// [LocalBackendScope].
class BackendGate {
  BackendGate._();

  static bool _ready = false;
  static String? _failure;
  static bool _local = false;

  /// Vrai si les appels Supabase sont possibles (ou si un backend local
  /// explicite a été injecté en développement).
  static bool get ready => _local || _ready;

  static String? get failure => _failure;

  /// Vrai quand [ready] est vrai grâce au magasin local de développement.
  static bool get usingLocalBackend => _local;

  /// Le backend est-il réellement joignable ?
  static bool get serverReady => _ready;

  static void markReady() {
    _ready = true;
    _failure = null;
  }

  static void markUnavailable(String reason) {
    _ready = false;
    _failure = reason;
  }

  /// Marque l'utilisation du magasin local de développement (jamais en
  /// production, [LocalBackendScope.install] le garantit).
  static void markLocal() {
    _local = true;
    _failure = null;
  }

  static void reset() {
    _ready = false;
    _failure = null;
    _local = false;
  }

  /// Explication affichée à l'utilisateur, sans détail technique en production.
  static String get userMessage =>
      'Le serveur Go Dépanne ne répond pas pour le moment. Vérifiez votre connexion '
      'puis réessayez.';
}
