import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../widgets/ui.dart';
import 'payment_guide_screen.dart';
import 'preview_screen.dart';

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key, this.failure});

  final String? failure;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
          children: [
            const BrandMark(size: 84),
            const SizedBox(height: 20),
            const Text(
              'L’application s’ouvre.\nFirebase n’est pas encore branché.',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, height: 1.12),
            ),
            const SizedBox(height: 12),
            const Text(
              'L’écran rouge « No Firebase App [DEFAULT] » venait d’un appel à Firebase avant initializeApp(). Ce démarrage est corrigé. Les comptes et les paiements réels demandent encore votre projet Firebase et votre clé SasPay, côté serveur uniquement.',
              style: TextStyle(color: AppColors.muted, height: 1.45, fontSize: 16),
            ),
            if (failure != null) ...[
              const SizedBox(height: 16),
              GdCard(
                child: Text(failure!, style: const TextStyle(height: 1.4)),
              ),
            ],
            const SizedBox(height: 18),
            GdButton(
              label: 'Intégrer SasPay',
              icon: Icons.payments_outlined,
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PaymentGuideScreen()),
              ),
            ),
            const SizedBox(height: 10),
            GdButton(
              label: 'Voir l’application',
              secondary: true,
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PreviewScreen()),
              ),
            ),
            const SizedBox(height: 22),
            const _Step('1', 'Créez un projet Firebase. Activez Auth e-mail et téléphone, Firestore, Storage, Messaging et Functions.'),
            const _Step('2', 'Sur votre machine : dart pub global activate flutterfire_cli puis flutterfire configure. Cela remplace lib/firebase_options.dart et ajoute google-services.json.'),
            const _Step('3', 'Placez la clé SasPay dans le secret SASPAY_API_KEY, déployez les fonctions, puis reconstruisez l’APK. Le détail est dans « Intégrer SasPay ».'),
            const _Step('4', 'Ajoutez MAPS_API_KEY dans android/local.properties pour la carte.'),
          ],
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.index, this.text);

  final String index;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GdCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              backgroundColor: AppColors.forest,
              radius: 14,
              child: Text(
                index,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
          ],
        ),
      ),
    );
  }
}
