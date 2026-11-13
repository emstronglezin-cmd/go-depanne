/// Valeurs publiques du projet Supabase Go Dépanne.
/// La clé publishable peut vivre dans l'application. La clé secrète, non.
class SupabaseConfig {
  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://ymrrjhxzuvjpgnjebnnm.supabase.co',
  );
  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_z-oUKWzinJghdmdKPaYdiw_Ex9ckroi',
  );
  static const authRedirect = 'godepanne://login-callback';

  static bool get isConfigured =>
      url.startsWith('https://') &&
      !url.contains('REMPLACEZ') &&
      publishableKey.isNotEmpty &&
      !publishableKey.startsWith('REMPLACEZ');
}
