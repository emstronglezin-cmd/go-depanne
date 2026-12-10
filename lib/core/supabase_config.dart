import 'app_env.dart';

/// Paramètres publics du projet Supabase, lus au build.
///
/// Aucune valeur de production n'est fournie par défaut : un build sans
/// `--dart-define=SUPABASE_URL=...` et `--dart-define=SUPABASE_PUBLISHABLE_KEY=...`
/// est refusé (voir [validate]). En développement seulement, on accepte un
/// `supabase/.env.local` documenté dans `docs/SETUP.md`.
///
/// La clé publishable peut vivre dans l'application : elle est protégée par les
/// politiques RLS. La clé `service_role` et le secret SasPay restent côté
/// serveur, jamais dans l'APK/IPA.
class SupabaseConfig {
  const SupabaseConfig({
    required this.url,
    required this.publishableKey,
    this.authRedirect = defaultAuthRedirect,
    this.env = AppEnv.development,
  });

  static const defaultAuthRedirect = 'godepanne://login-callback';

  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Schéma utilisé par Supabase pour les liens de confirmation et de
  /// réinitialisation : déclaré dans AndroidManifest et Info.plist.
  final String url;
  final String publishableKey;
  final String authRedirect;
  final AppEnv env;

  /// Configuration du build courant.
  static SupabaseConfig get current => SupabaseConfig(
        url: _url.trim(),
        publishableKey: _key.trim(),
        env: AppEnv.current,
      );

  bool get isConfigured =>
      url.startsWith('https://') &&
      !url.contains('REMPLACEZ') &&
      publishableKey.isNotEmpty &&
      !publishableKey.startsWith('REMPLACEZ');

  /// Contrôles bloquants appliqués avant `Supabase.initialize`.
  ///
  /// Renvoie la liste des problèmes ; vide = configuration utilisable.
  List<String> problems() {
    final issues = <String>[];
    if (url.isEmpty && publishableKey.isEmpty) {
      issues.add(
        'SUPABASE_URL et SUPABASE_PUBLISHABLE_KEY sont absents. '
        'Ajoutez --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_PUBLISHABLE_KEY=...',
      );
      return issues;
    }
    if (url.isEmpty) {
      issues.add(
          'SUPABASE_URL manque (--dart-define=SUPABASE_URL=https://<projet>.supabase.co).');
    } else if (!url.startsWith('https://')) {
      issues.add('SUPABASE_URL doit commencer par https:// (reçu : $url).');
    } else if (url.contains('REMPLACEZ')) {
      issues.add(
          'SUPABASE_URL contient encore une valeur d’exemple (REMPLACEZ).');
    }
    if (publishableKey.isEmpty) {
      issues.add(
          'SUPABASE_PUBLISHABLE_KEY manque (clé « publishable » du projet).');
    } else if (publishableKey.startsWith('REMPLACEZ')) {
      issues.add(
          'SUPABASE_PUBLISHABLE_KEY contient encore une valeur d’exemple.');
    } else if (publishableKey.startsWith('sb_secret') ||
        publishableKey.contains('service_role')) {
      issues.add(
        'La clé fournie est une clé secrète (service_role). Elle ne doit jamais '
        'être embarquée dans l’application.',
      );
    }
    return issues;
  }

  /// Lève [ConfigError] si la configuration est inutilisable.
  ///
  /// En production, tout problème est bloquant. En développement, un serveur
  /// injoignable reste toléré puisque le backend local peut prendre le relais.
  void validate() {
    final issues = problems();
    if (issues.isEmpty) return;
    if (!env.allowsLocalBackend) {
      throw ConfigError(
          '${issues.join('\n')}\n\nBuild ${env.name} interrompu.');
    }
  }

  /// Valeur lisible pour les journaux : jamais la clé complète.
  String get maskedKey => publishableKey.length <= 12
      ? '***'
      : '${publishableKey.substring(0, 8)}…${publishableKey.substring(publishableKey.length - 4)}';

  @override
  String toString() =>
      'SupabaseConfig($url, env: ${env.name}, key: $maskedKey)';
}
