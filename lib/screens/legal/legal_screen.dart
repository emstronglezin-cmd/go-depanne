import 'package:flutter/material.dart';

import '../../core/app_config.dart';
import '../../core/theme.dart';

class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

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
                'Compte : nom, e-mail, téléphone, rôle, ville. Localisation : position approximative pour proposer des dépanneurs proches, uniquement lorsque vous l’autorisez. Dépanneurs : pièce d’identité, zone, métiers, disponibilités. Missions : description, adresse, photos facultatives, messages, avis. Paiements : référence SasPay, montant, statut. Nous ne stockons pas votre code Mobile Money.',
          ),
          _Block(
            title: 'Pourquoi',
            body:
                'Créer votre compte, trouver un professionnel proche, transmettre une demande, discuter, encaisser une commission, prévenir la fraude et respecter nos obligations comptables. La pièce d’identité sert uniquement à valider un dépanneur.',
          ),
          _Block(
            title: 'Qui y accède',
            body:
                'Firebase (Google) héberge l’authentification, la base et les fichiers. SasPay traite le Mobile Money lorsque vous lancez un paiement. L’administration Go Dépanne voit les dossiers et peut bloquer un compte frauduleux. Un client ne voit le numéro du dépanneur qu’après acceptation, et inversement.',
          ),
          _Block(
            title: 'Durée et suppression',
            body:
                'Vous pouvez supprimer votre compte dans Profil. Le profil est anonymisé. Les missions déjà payées sont conservées sans numéro, le temps nécessaire à la comptabilité. Écrivez à support@godepanne.bf pour une demande d’accès ou de rectification.',
          ),
          _Block(
            title: 'Paiements',
            body:
                'L’intervention est un service réel. Elle peut être payée en Mobile Money via SasPay, ou directement en espèces. Un retour dans l’application ne prouve pas le paiement : seul le statut confirmé par SasPay est accepté. Les options numériques (premium, mise en avant) suivent les règles du store sur lequel l’application est distribuée.',
          ),
          _Block(
            title: 'Conditions',
            body:
                'Vous devez avoir l’âge légal pour contracter au Burkina Faso. Un dépanneur s’engage à n’accepter que des missions qu’il peut réaliser, à respecter le prix confirmé et à ne pas demander de paiement en dehors des options proposées. Go Dépanne peut refuser ou retirer un compte en cas de fraude, d’usurpation ou de comportement dangereux. La commission par défaut est de 10 % du montant confirmé.',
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
          Text(body,
              style: const TextStyle(height: 1.45, color: AppColors.ink)),
          const SizedBox(height: 4),
          const Text(AppConfig.supportEmail,
              style: TextStyle(color: AppColors.muted, fontSize: 12)),
        ],
      ),
    );
  }
}
