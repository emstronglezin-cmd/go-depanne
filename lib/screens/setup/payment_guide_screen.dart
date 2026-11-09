import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../widgets/ui.dart';

class PaymentGuideScreen extends StatelessWidget {
  const PaymentGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Paiement SasPay')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          const Text(
            'La clé ne va jamais dans l’APK.',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, height: 1.15),
          ),
          const SizedBox(height: 8),
          const Text(
            'SasPay encaisse Orange Money et Moov au Burkina (XOF). L’application demande un paiement. Cloud Functions parle à SasPay. Un retour dans l’application ne prouve rien : seul le statut SUCCESS de l’API est accepté.',
            style: TextStyle(color: AppColors.muted, height: 1.45),
          ),
          const SizedBox(height: 18),
          const _Flow(),
          const SizedBox(height: 22),
          const Text('À faire une fois', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          const _GuideStep(
            n: '1',
            title: 'Compte marchand',
            body: 'Sur app.saspay.me, terminez le KYC. Dans Développeur, copiez une clé sk_test_… avec le scope payin, le pays BF et la devise XOF. sk_live_… seulement après les tests.',
          ),
          const _GuideStep(
            n: '2',
            title: 'Secret Firebase, pas l’application',
            body: 'Dans le dossier du projet, après firebase login :',
            code: 'firebase functions:secrets:set SASPAY_API_KEY\nfirebase functions:secrets:set SASPAY_WEBHOOK_SECRET',
          ),
          const _GuideStep(
            n: '3',
            title: 'Administrateur',
            body: 'Créez functions/.env (non versionné) :',
            code: 'ADMIN_EMAILS=vous@exemple.com',
          ),
          const _GuideStep(
            n: '4',
            title: 'Déployer',
            body: 'Les fonctions sont en europe-west1. Le fichier firebase.json pointe déjà vers functions/.',
            code: 'firebase deploy --only functions,firestore,storage',
          ),
          const _GuideStep(
            n: '5',
            title: 'Webhook dans le tableau de bord SasPay',
            body: 'SasPay ne permet pas de créer le webhook par l’API. Collez cette URL, abonnez transaction.success, et mettez le même secret que SASPAY_WEBHOOK_SECRET.',
            code: 'https://europe-west1-VOTRE_PROJET.cloudfunctions.net/saspayWebhook',
          ),
          const _GuideStep(
            n: '6',
            title: 'Relier l’application',
            body: 'flutterfire configure, puis reconstruisez l’APK. Sans google-services.json et sans firebase_options.dart réel, le téléphone ne peut pas appeler les fonctions.',
            code: 'flutterfire configure\nflutter build apk --release',
          ),
          const SizedBox(height: 8),
          const Text('Ce que fait le téléphone', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text(
            'Après une intervention terminée, l’écran Paiement appelle la fonction createPayment. Il n’envoie pas le montant : le serveur le calcule. Deux méthodes :',
            style: TextStyle(height: 1.4),
          ),
          const SizedBox(height: 10),
          const _CodeBlock(
            'checkout  →  POST /api/v1/checkout-sessions/\n'
            '             ouvre https://pay.saspay.me/...\n\n'
            'softpay   →  POST /api/v1/payments/softpay/\n'
            '             pousse la demande sur le numéro\n'
            '             Orange BF peut exiger un OTP avant',
          ),
          const SizedBox(height: 12),
          const Text(
            'Le client confirme sur son téléphone, revient, et appuie sur « Vérifier le paiement ». La fonction verifyPayment interroge GET /payments/{id}/verify/. Le webhook signé fait la même vérification si l’application est fermée. Le document n’est marqué payé que si le statut est SUCCESS et que le montant correspond.',
            style: TextStyle(height: 1.45),
          ),
          const SizedBox(height: 16),
          const Text('Essai sans argent réel', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text(
            'Gardez sk_test_ jusqu’à ce qu’une mission de test passe de PENDING à SUCCESS. Ensuite seulement, remplacez le secret par sk_live_ et redéployez les fonctions. Ne mettez jamais cette clé dans lib/, dans l’APK, ni dans Git.',
            style: TextStyle(height: 1.45),
          ),
          const SizedBox(height: 16),
          GdButton(
            label: 'Copier les commandes des secrets',
            secondary: true,
            onPressed: () async {
              await Clipboard.setData(const ClipboardData(
                text: 'firebase functions:secrets:set SASPAY_API_KEY\n'
                    'firebase functions:secrets:set SASPAY_WEBHOOK_SECRET',
              ));
              if (context.mounted) {
                showAppSnack(context, 'Commandes copiées.');
              }
            },
          ),
        ],
      ),
    );
  }
}

class _Flow extends StatelessWidget {
  const _Flow();

  @override
  Widget build(BuildContext context) {
    return const GdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Parcours', style: TextStyle(fontWeight: FontWeight.w700)),
          SizedBox(height: 8),
          Text('1. Téléphone → createPayment'),
          Text('2. Cloud Functions → api.saspay.me'),
          Text('3. Client confirme Orange ou Moov'),
          Text('4. Téléphone → verifyPayment'),
          Text('5. Webhook signé, en secours'),
          Text('6. Mission marquée payée'),
        ],
      ),
    );
  }
}

class _GuideStep extends StatelessWidget {
  const _GuideStep({
    required this.n,
    required this.title,
    required this.body,
    this.code,
  });

  final String n;
  final String title;
  final String body;
  final String? code;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GdCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: AppColors.forest,
                  child: Text(n, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              ],
            ),
            const SizedBox(height: 8),
            Text(body, style: const TextStyle(height: 1.4)),
            if (code != null) ...[
              const SizedBox(height: 8),
              _CodeBlock(code!),
            ],
          ],
        ),
      ),
    );
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.forestDeep,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Color(0xFFF6E7B2), fontSize: 13, height: 1.45),
      ),
    );
  }
}
