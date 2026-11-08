import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../widgets/ui.dart';

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
          children: const [
            BrandMark(size: 84),
            SizedBox(height: 20),
            Text(
              'Firebase n’est pas encore branché',
              style: TextStyle(
                  fontSize: 28, fontWeight: FontWeight.w700, height: 1.15),
            ),
            SizedBox(height: 12),
            Text(
              'Le code de Go Dépanne est prêt. Remplacez les clés factices avant de publier. Aucun paiement ni compte n’est simulé tant que Firebase n’est pas configuré.',
              style:
                  TextStyle(color: AppColors.muted, height: 1.45, fontSize: 16),
            ),
            SizedBox(height: 22),
            _Step('1',
                'Créez un projet Firebase et activez Auth, Firestore, Storage, Messaging et Functions.'),
            _Step('2',
                'Lancez flutterfire configure. Il remplace lib/firebase_options.dart, google-services.json et GoogleService-Info.plist.'),
            _Step('3',
                'Déployez les règles et les fonctions, puis placez la clé SasPay dans le secret SASPAY_API_KEY. Jamais dans l’application.'),
            _Step('4',
                'Ajoutez la clé Google Maps dans android/local.properties et ios/Flutter/Maps.xcconfig.'),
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
              child: Text(index,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
          ],
        ),
      ),
    );
  }
}
