import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../core/app_config.dart';

class LegalPage extends StatelessWidget {
  const LegalPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Informations légales')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: const [
          _Block(
            title: 'Ce que Go Dépanne fait',
            body:
                'Go Dépanne met en relation des clients et des dépanneurs pour des interventions physiques au Burkina Faso. L’application n’emploie pas les dépanneurs. Le prix indiqué est indicatif jusqu’à confirmation.',
          ),
          _Block(
            title: 'Données collectées',
            body:
                'Compte : nom, e-mail, téléphone, rôle, ville. Localisation : position lorsque vous l’autorisez. Dépanneurs : pièce d’identité, zone, métiers, disponibilités. Missions : description, adresse, photos facultatives, messages, avis. Paiements : référence, montant, statut. Le code Mobile Money n’est pas stocké dans l’application.',
          ),
          _Block(
            title: 'Qui y accède',
            body:
                'Supabase héberge l’authentification, la base et les fichiers. SasPay traite le Mobile Money lorsque vous lancez un paiement. L’administration voit les dossiers et peut bloquer un compte. Un client ne voit le numéro du dépanneur qu’après acceptation, et inversement.',
          ),
          _Block(
            title: 'Paiements',
            body:
                'L’intervention peut être payée en Mobile Money via SasPay, ou en espèces. Un retour dans l’application ne prouve pas le paiement : seul le statut confirmé par le serveur est accepté.',
          ),
          _Block(
            title: 'Suppression',
            body:
                'Vous pouvez supprimer votre compte dans Profil. Écrivez à support@godepanne.bf pour une demande d’accès ou de rectification.',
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
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(body, style: const TextStyle(height: 1.45)),
          const SizedBox(height: 4),
          const Text(AppConfig.supportEmail, style: TextStyle(color: AppColors.muted, fontSize: 12)),
        ],
      ),
    );
  }
}
