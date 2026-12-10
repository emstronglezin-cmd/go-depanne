import '../services/local_store.dart';
import 'app_env.dart';

/// Décide, **une fois au démarrage**, si l'application travaille avec un backend
/// local de démonstration.
///
/// Avant ce correctif, chaque service basculait sur [LocalStore] dès que
/// Supabase était injoignable : une panne réseau suffisait à simuler un
/// paiement ou une mission. Désormais :
///
/// * l'absence de backend local est l'état **par défaut** ;
/// * seul [install] peut l'activer, et il refuse toute installation lorsque
///   l'environnement est `production` ;
/// * les services consultent [isInstalled], ils ne détectent plus d'échec.
///
/// En cas de problème serveur en production, l'application affiche l'écran
/// « Serveur temporairement indisponible » (aucune donnée locale).
class LocalBackendScope {
  LocalBackendScope._();

  static LocalStore? _store;
  static bool _testing = false;

  /// Un backend local est-il le magasin de données de cette exécution ?
  static bool get isInstalled => _store != null;

  /// Magasin local, uniquement si installé. `null` en production.
  static LocalStore? get store => _store;

  /// Environnement effectif (surchargeable par les tests).
  static AppEnv env = AppEnv.development;

  /// Installe le backend local. Utilisé par `main()` en développement et par
  /// les tests. Ne rend jamais l'opération permise en production.
  static Future<LocalStore> install({bool reset = false}) async {
    if (env.isProduction) {
      throw ConfigError(
        'Backend local interdit en production : toute lecture ou écriture doit '
        'passer par Supabase.',
      );
    }
    final store = LocalStore.instance;
    if (reset) store.reset();
    await store.load();
    _store = store;
    return store;
  }

  /// Retire le backend local : l'application repasse en mode serveur.
  static void uninstall() {
    _store = null;
  }

  /// Bascule de test : force l'environnement et l'état du magasin local.
  ///
  /// Réservé aux tests (`@visibleForTesting`) : aucune UI ne l'appelle.
  static void debugConfigure(
      {required AppEnv environment, bool localBackend = false}) {
    env = environment;
    _testing = localBackend;
    _store = null;
  }

  /// Vrai uniquement pendant un test ayant installé un magasin en mémoire.
  static bool get isTestingWithLocal => _testing;
  static void debugEndTest() => _testing = false;
}
