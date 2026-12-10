import 'package:flutter_test/flutter_test.dart';
import 'package:go_depanne/core/app_env.dart';
import 'package:go_depanne/core/supabase_config.dart';

void main() {
  group('AppEnv', () {
    test('lit les trois environnements', () {
      expect(AppEnv.parse('development'), AppEnv.development);
      expect(AppEnv.parse('staging'), AppEnv.staging);
      expect(AppEnv.parse('production'), AppEnv.production);
    });

    test('accepte les alias et la casse', () {
      expect(AppEnv.parse('prod'), AppEnv.production);
      expect(AppEnv.parse('PRODUCTION'), AppEnv.production);
      expect(AppEnv.parse('dev'), AppEnv.development);
      expect(AppEnv.parse(' Stage '), AppEnv.staging);
      expect(AppEnv.parse(''), AppEnv.development);
    });

    test('refuse une valeur inconnue au lieu de deviner', () {
      expect(() => AppEnv.parse('preview'), throwsA(isA<ConfigError>()));
    });

    test('seule la production interdit le backend local', () {
      expect(AppEnv.production.allowsLocalBackend, isFalse);
      expect(AppEnv.staging.allowsLocalBackend, isTrue);
      expect(AppEnv.development.allowsLocalBackend, isTrue);
    });
  });

  group('SupabaseConfig', () {
    const env = AppEnv.production;

    test('signale les deux variables absentes', () {
      const config = SupabaseConfig(url: '', publishableKey: '', env: env);
      expect(config.isConfigured, isFalse);
      final problems = config.problems();
      expect(problems, hasLength(1));
      expect(
          problems.first, contains('SUPABASE_URL et SUPABASE_PUBLISHABLE_KEY'));
    });

    test('refuse une URL non https', () {
      const config = SupabaseConfig(
        url: 'http://exemple.bf',
        publishableKey: 'sb_publishable_abcdefghijkl',
        env: env,
      );
      expect(config.problems().join(' '), contains('https://'));
    });

    test('refuse une clé secrète embarquée', () {
      const config = SupabaseConfig(
        url: 'https://exemple.supabase.co',
        publishableKey: 'sb_secret_abcdefghijklmnop',
        env: env,
      );
      expect(config.problems().join(' '), contains('clé secrète'));
    });

    test('accepte une configuration complète', () {
      const config = SupabaseConfig(
        url: 'https://exemple.supabase.co',
        publishableKey: 'sb_publishable_abcdefghijkl',
        env: env,
      );
      expect(config.problems(), isEmpty);
      expect(() => config.validate(), returnsNormally);
    });

    test('en production, validate() lève sur configuration incomplète', () {
      const config = SupabaseConfig(url: '', publishableKey: '', env: env);
      expect(() => config.validate(), throwsA(isA<ConfigError>()));
    });

    test('en développement, validate() tolère une configuration incomplète',
        () {
      const config = SupabaseConfig(
        url: '',
        publishableKey: '',
        env: AppEnv.development,
      );
      expect(() => config.validate(), returnsNormally);
    });

    test('masque la clé dans les journaux', () {
      const config = SupabaseConfig(
        url: 'https://exemple.supabase.co',
        publishableKey: 'sb_publishable_z-oUKWZinJghdmdKPaYdiw_Ex9ckroi',
      );
      expect(config.maskedKey, contains('…'));
      expect(config.maskedKey, isNot(contains('KPaYdiw')));
    });
  });
}
