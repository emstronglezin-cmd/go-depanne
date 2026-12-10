import 'app_exception.dart';

/// Environnements de compilation.
///
/// Sélectionnés au build par `--dart-define=APP_ENV=production` (valeur par
/// défaut : [development]). Toute valeur inconnue arrête le build au démarrage
/// au lieu de retomber silencieusement sur un environnement permissif.
enum AppEnv {
  development,
  staging,
  production;

  static const _compileTime =
      String.fromEnvironment('APP_ENV', defaultValue: '');

  /// Lit `APP_ENV` tel que fourni par `--dart-define`.
  ///
  /// Accepte aussi `dev`, `prod` et les variantes en majuscules.
  static AppEnv parse(String raw) {
    switch (raw.trim().toLowerCase()) {
      case '':
      case 'development':
      case 'dev':
      case 'local':
        return AppEnv.development;
      case 'staging':
      case 'stage':
      case 'preprod':
        return AppEnv.staging;
      case 'production':
      case 'prod':
        return AppEnv.production;
      default:
        throw ConfigError(
          'APP_ENV inconnu : « $raw ». Valeurs acceptées : development, staging, production.',
        );
    }
  }

  /// Environnement effectif du build courant.
  static AppEnv get current => parse(_compileTime);

  bool get isProduction => this == AppEnv.production;
  bool get isDevelopment => this == AppEnv.development;
  bool get isStaging => this == AppEnv.staging;

  /// En production, aucune donnée locale ne peut remplacer le serveur.
  bool get allowsLocalBackend => !isProduction;

  /// Journalisation verbeuse (erreurs détaillées affichées à l'écran).
  bool get verboseErrors => !isProduction;

  String get label => switch (this) {
        AppEnv.development => 'développement',
        AppEnv.staging => 'préproduction',
        AppEnv.production => 'production',
      };
}

/// Configuration incohérente : le build ou le démarrage doit s'arrêter.
class ConfigError extends AppException {
  ConfigError(super.message);

  @override
  String toString() => 'ConfigurationError: $message';
}
