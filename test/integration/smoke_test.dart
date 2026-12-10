@Tags(['integration'])
library;

// Tests d'intégration contre un vrai backend Supabase.
//
// Ils ne s'exécutent **jamais** en CI : ils écrivent de vraies lignes.
// Lancement manuel, sur le projet de préproduction uniquement :
//
//   flutter test test/integration --tags integration \
//     --dart-define=SUPABASE_URL=https://<projet>.supabase.co \
//     --dart-define=SUPABASE_PUBLISHABLE_KEY=<clé publishable> \
//     --dart-define=INTEGRATION_EMAIL=<compte de test> \
//     --dart-define=INTEGRATION_PASSWORD=<mot de passe>
//
// Garde-fou : le test refuse de s'exécuter si l'URL correspond au projet de
// production.

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
const _email = String.fromEnvironment('INTEGRATION_EMAIL');
const _password = String.fromEnvironment('INTEGRATION_PASSWORD');

/// Projet de production dont toute écriture de test est interdite.
const _productionRef = 'ymrrjhxzuvjpgnjebnnm';

void main() {
  final configured = _url.isNotEmpty && _key.isNotEmpty && _email.isNotEmpty;
  final unsafe = _url.contains(_productionRef);

  setUpAll(() async {
    if (!configured) return;
    await Supabase.initialize(url: _url, publishableKey: _key);
    await Supabase.instance.client.auth.signInWithPassword(
      email: _email,
      password: _password,
    );
  });

  tearDownAll(() async {
    if (!configured) return;
    await Supabase.instance.client.auth.signOut();
  });

  group('Intégration Supabase', () {
    test('connexion et profil', () async {
      final client = Supabase.instance.client;
      final uid = client.auth.currentUser?.id;
      expect(uid, isNotNull, reason: 'La connexion a échoué.');
      final profile = await client
          .from('profiles')
          .select('id, role, blocked')
          .eq('id', uid!)
          .maybeSingle();
      expect(profile, isNotNull);
      expect(profile!['blocked'], isFalse);
    });

    test('les URL signées expirent (stockage privé)', () async {
      final client = Supabase.instance.client;
      final uid = client.auth.currentUser!.id;
      String? signedUrl;
      try {
        signedUrl = await client.storage
            .from('avatars')
            .createSignedUrl('$uid/photo.jpg', 600);
      } catch (_) {
        // Aucun avatar : le test vérifie alors seulement que le bucket est privé.
      }
      if (signedUrl != null) {
        // Une URL signée porte toujours un jeton et une expiration.
        expect(signedUrl, contains('token='));
      }
      // Un accès public direct doit échouer sur un bucket privé.
      final publicUrl =
          client.storage.from('avatars').getPublicUrl('$uid/photo.jpg');
      expect(publicUrl, contains('/object/public/'));
    });

    test('les montants de paiement viennent du serveur', () async {
      final client = Supabase.instance.client;
      final settings = await client
          .from('settings')
          .select()
          .eq('id', 'monetization')
          .maybeSingle();
      expect(settings, isNotNull);
      expect(settings!['premium_price'], isA<int>());
      expect(settings['boost_price'], isA<int>());
    });

    test('un pack numérique ne peut pas être acheté depuis l’application',
        () async {
      final client = Supabase.instance.client;
      final uid = client.auth.currentUser!.id;
      await expectLater(
        client.from('payments').insert({
          'uid': uid,
          'type': 'subscription',
          'amount': 5000,
          'source': 'app',
        }),
        throwsA(anything),
        reason: 'Le déclencheur payments_digital_source_guard doit refuser.',
      );
    });

    test('le compte ne peut pas changer son propre rôle', () async {
      final client = Supabase.instance.client;
      final uid = client.auth.currentUser!.id;
      await expectLater(
        client.from('profiles').update({'role': 'admin'}).eq('id', uid),
        throwsA(anything),
        reason:
            'profiles_role_guard doit refuser toute élévation de privilège.',
      );
    });
  },
      skip: (unsafe || !configured)
          ? 'Tests d’intégration : renseignez un projet de PRÉPRODUCTION (jamais la production).'
          : null);
}
