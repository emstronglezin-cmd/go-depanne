import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme/app_theme.dart';
import '../../core/app_config.dart';
import '../../core/money.dart';
import '../../models/app_user.dart';
import '../../models/monetization_settings.dart';
import '../../providers/auth_provider.dart';
import '../../services/functions_client.dart';
import '../../services/technician_service.dart';
import '../../shared/widgets/kit.dart';

class LegalPage extends StatelessWidget {
  const LegalPage({super.key});

  @override
  Widget build(BuildContext context) {
    final techService = context.read<TechnicianService>();
    final auth = context.watch<AuthProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Conditions & confidentialité')),
      body: StreamBuilder<MonetizationSettings>(
        stream: techService.watchSettings(),
        initialData: const MonetizationSettings(),
        builder: (context, snapshot) {
          final s = snapshot.data ?? const MonetizationSettings();
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CGU Go Dépanne · Version ${s.cguVersion}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      auth.user?.cguVersionAccepted == s.cguVersion
                          ? 'Vous avez accepté cette version des conditions.'
                          : 'Ces conditions encadrent l’utilisation de Go Dépanne au Burkina Faso.',
                      style:
                          const TextStyle(color: AppColors.muted, height: 1.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const _Block(
                title: '1. Rôle de Go Dépanne',
                body:
                    'Go Dépanne met en relation des clients et des dépanneurs indépendants pour des interventions physiques au Burkina Faso. La plateforme n’emploie pas les dépanneurs et n’est pas partie au contrat technique exécuté sur place.',
              ),
              const _Block(
                title: '2. Vérification d’identité (KYC recto/verso)',
                body:
                    'Tout dépanneur doit déposer les photos recto et verso de sa pièce d’identité officielle (CNIB, passeport, carte professionnelle ou permis) avant d’apparaître en ligne. Ces fichiers sont stockés dans un espace privé chiffré et consultés uniquement par l’administration pour la vérification.',
              ),
              _Block(
                title: '3. Tarifs, commissions et plafond de dette',
                body:
                    'Le tarif indicatif est confirmé d’un commun accord avant démarrage. Sur chaque mission physique terminée, Go Dépanne applique une commission de ${formatRate(s.commissionRate)} (réduite à ${formatRate(s.premiumCommissionRate)} avec le Pack Premium actif).\n\n'
                    '• Paiement Mobile Money via SasPay : la commission est automatiquement retenue.\n'
                    '• Paiement en espèces : le dépanneur encaisse la totalité et sa balance de commission due est débitée du montant correspondant. Au-delà de ${formatFcfa(s.debtLimit)}, la disponibilité est suspendue jusqu’à règlement via l’espace web sécurisé.',
              ),
              const _Block(
                title: '4. Paiements & preuve serveur',
                body:
                    'Aucun paiement n’est considéré comme réglé sur simple retour dans l’application : seule la validation côté serveur (vérification SasPay ou notification webhook signée) déclenche la quittance et l’écriture comptable horodatée.',
              ),
              const _Block(
                title: '5. Litiges et contestations',
                body:
                    'Client comme dépanneur peuvent ouvrir un litige sur une mission terminée. L’administration examine les pièces et trace toute régularisation dans un grand livre financier immuable.',
              ),
              const _Block(
                title: '6. Données personnelles & suppression',
                body:
                    'Données collectées : nom, e-mail, téléphone, ville, position (avec autorisation), pièces d’identité dépanneur (recto/verso), missions, avis et références de paiement. Aucun code PIN Mobile Money n’est stocké. Vous pouvez supprimer définitivement votre compte et vos pièces d’identité depuis Profil.',
              ),
            ],
          );
        },
      ),
    );
  }
}

class CguConsentGate extends StatefulWidget {
  const CguConsentGate({
    super.key,
    required this.user,
    required this.settings,
  });

  final AppUser user;
  final MonetizationSettings settings;

  @override
  State<CguConsentGate> createState() => _CguConsentGateState();
}

class _CguConsentGateState extends State<CguConsentGate> {
  bool _busy = false;
  bool _checked = true;

  Future<void> _accept() async {
    if (!_checked) {
      showNotice(context, 'Cochez la case pour confirmer votre accord.',
          error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await context.read<FunctionsClient>().call('acceptCgu', {
        'version': widget.settings.cguVersion,
      });
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Mise à jour des conditions')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
        children: [
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StatusPill(label: 'Version ${s.cguVersion}', tone: 'live'),
                const SizedBox(height: 10),
                const Text(
                  'Conditions générales actualisées',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  'Avant de continuer sur Go Dépanne, veuillez prendre connaissance de nos conditions (commission de ${formatRate(s.commissionRate)}, réduction Premium à ${formatRate(s.premiumCommissionRate)}, vérification d’identité recto/verso et gestion des litiges).',
                  style: const TextStyle(color: AppColors.muted, height: 1.45),
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const LegalPage()),
                  ),
                  icon: const Icon(Icons.article_outlined),
                  label: const Text('Lire le texte complet'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          CheckboxListTile(
            value: _checked,
            onChanged: (v) => setState(() => _checked = v ?? false),
            title: Text(
              'J’accepte les CGU (version ${s.cguVersion}) et la politique de confidentialité de Go Dépanne.',
            ),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: 'Accepter et continuer',
            loading: _busy,
            onPressed: _accept,
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => context.read<AuthProvider>().signOut(),
            child: const Text('Se déconnecter'),
          ),
        ],
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(body, style: const TextStyle(height: 1.45)),
          const SizedBox(height: 4),
          const Text(AppConfig.supportEmail,
              style: TextStyle(color: AppColors.muted, fontSize: 12)),
        ],
      ),
    );
  }
}
