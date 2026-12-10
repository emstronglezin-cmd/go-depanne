# App Store Connect — Go Dépanne 1.4.0 (iOS)

Champ par champ, prêt à coller dans App Store Connect. La fiche FR est la langue
principale ; ajoutez l'anglais plus tard si vous visez d'autres marchés (non nécessaire
pour un lancement Burkina Faso).

---

## Informations sur l'app

| Champ ASC | Valeur |
|---|---|
| Nom | `Go Dépanne` |
| Sous-titre (30 car.) | `Dépanneur proche, Burkina Faso` |
| Bundle ID | `com.godepanne.app` |
| SKU | `godepanne-ios-001` |
| Langue principale | Français |
| Catégorie principale | **Style de vie** |
| Catégorie secondaire | **Utilitaires** |
| Prix | Gratuit |
| Disponibilité | Burkina Faso (extensible ensuite) |
| Âge minimum | 18 ans (voir classification) |

## Version 1.4.0

**Texte promotionnel** (170 car.) :

```
Trouvez un électricien, plombier ou mécanicien vérifié près de chez vous à Ouagadougou et dans tout le Burkina Faso.
```

**Description** :

```
Go Dépanne met en relation les habitants du Burkina Faso avec des dépanneurs vérifiés : électricité, plomberie, mécanique, climatisation, informatique et autres dépannages.

POUR LES CLIENTS
• choisissez votre métier et décrivez votre panne avec photo et adresse ;
• consultez les dépanneurs disponibles autour de vous et leur tarif indicatif ;
• discutez dans l'application après acceptation et suivez l'avancée de l'intervention ;
• réglez la prestation physique en Mobile Money via SasPay ou en espèces sur place ;
• évaluez l'intervention ou signalez un litige si nécessaire.

POUR LES DÉPANNEURS
• faites vérifier votre identité avec pièce officielle recto et verso ;
• définissez votre rayon d'intervention, vos tarifs indicatifs et votre disponibilité ;
• acceptez ou refusez les demandes compatibles avec vos métiers ;
• suivez vos revenus nets, vos commissions (5 % standard, 3 % avec offre pro) et réglez votre solde en toute transparence.

TRANSPARENCE
Le paiement d'une intervention physique peut se faire par Mobile Money (Orange Money, Moov Money, Telecel Money via SasPay) ou en espèces sur place. Go Dépanne ne stocke jamais votre code PIN Mobile Money. Les dépanneurs sont des professionnels indépendants : la plateforme ne les emploie pas et n'est pas partie au contrat technique exécuté sur place.

Les dépanneurs sont vérifiés sur présentation d'une pièce d'identité officielle. Les données personnelles peuvent être supprimées à tout moment depuis Profil → Supprimer le compte.
```

**Mots-clés** (100 car., séparés par des virgules, sans espaces superflus) :

```
dépanneur,plombier,électricien,mécanicien,dépannage,Burkina,Ouagadougou,artisan,réparation
```

**URL d'assistance** : `https://go-depanne-privacy.vercel.app/`
**URL de la politique de confidentialité** (obligatoire) : `https://go-depanne-privacy.vercel.app/`
**URL marketing** (facultatif) : laisser vide.

> Vérifiez que la page de confidentialité est en ligne et mentionne : compte, téléphone,
> ville, localisation, pièces d'identité des dépanneurs, missions, messages, références de
> paiement, et la suppression du compte. C'est exactement ce que déclare le manifeste
> `PrivacyInfo.xcprivacy` et le questionnaire ci-dessous.

## Notes de version 1.4.0

```
Première version iOS. Demandes de dépannage avec photo et position, dépanneurs vérifiés par pièce d'identité, suivi d'intervention, paiement Mobile Money ou espèces sur place.
```

## Classification par âge

Répondez au questionnaire ainsi (aucun contenu sensible) :

| Question | Réponse |
|---|---|
| Dessins animés / fantastique | Non |
| Violence réaliste ou imagée | Non |
| Contenu à caractère sexuel | Non |
| Langage grossier | Non |
| Drogue, alcool, tabac | Non |
| Jeux d'argent | Non |
| Horreur / peur | Non |
| Achats intégrés | Non (aucun achat dans l'app iOS) |
| Publicité | Non |
| Accès à Internet non restreint | Oui (chat entre utilisateurs) |
| Localisation partagée | Oui (position utilisée pour la mise en relation) |

Résultat attendu : **18+ / « Réservé aux adultes »** uniquement à cause de la mise en
relation entre adultes et du partage de position ; sinon **12+**. Indiquez dans la fiche
« Inscription réservée aux personnes majeures en âge de contracter ».

## Confidentialité de l'app (questionnaire « App Privacy »)

Réponse à « Collectez-vous des données ? » : **Oui**. Identifiant de suivi : **Non**,
aucune donnée utilisée pour suivre l'utilisateur sur d'autres apps/sites
(`NSPrivacyTracking = false` dans le manifeste).

| Type de données | Collectée | Liée à l'identité | Suivi | Finalité |
|---|---|---|---|---|
| Nom | Oui | Oui | Non | Fonctionnalité de l'app |
| Adresse e-mail | Oui | Oui | Non | Fonctionnalité de l'app |
| Numéro de téléphone | Oui | Oui | Non | Fonctionnalité de l'app |
| Localisation précise | Oui | Oui | Non | Fonctionnalité de l'app |
| Photos ou vidéos | Oui | Oui | Non | Fonctionnalité de l'app |
| Informations sensibles (pièce d'identité des dépanneurs) | Oui | Oui | Non | Fonctionnalité de l'app |
| Autre contenu utilisateur (messages, description de panne) | Oui | Oui | Non | Fonctionnalité de l'app |
| Informations de paiement (références de transaction) | Oui | Oui | Non | Fonctionnalité de l'app |

Ne cochez **pas** : données d'usage, diagnostics, publicité, historique de navigation.
L'app n'embarque aucun SDK publicitaire ni analytique.

## Exportation / chiffrement

`ITSAppUsesNonExemptEncryption = false` est déjà dans `Info.plist` : vous ne recevrez pas la
question « Does your app use encryption? » à chaque envoi. HTTPS standard uniquement.

## App Review Information

**Compte de démonstration** : remplissez les deux lignes ci-dessous avec les comptes réels
préparés (voir §2.5 du guide) — ne les inventez pas au moment de la soumission.

| | Identifiant | Mot de passe |
|---|---|---|
| Client | `review-client@godepanne.bf` (à créer) | (à définir) |
| Dépanneur | `review-tech@godepanne.bf` (à créer) | (à définir) |

**Notes au reviewer** (à coller tel quel) :

```
Bonjour,

Go Dépanne est une place de marché de services à la personne au Burkina Faso : des clients décrivent une panne, des dépanneurs indépendants et vérifiés (pièce d'identité contrôlée) acceptent l'intervention et se déplacent.

Deux comptes de démonstration sont fournis : un compte client et un compte dépanneur (voir identifiants ci-dessus). Le compte dépanneur est déjà validé, disponible, avec un rayon d'intervention et un tarif définis, pour que le parcours d'acceptation soit testable immédiatement.

Points utiles :
- Les paiements concernent exclusivement des prestations physiques réalisées hors de l'application (main-d'œuvre, déplacement), réglées par Mobile Money via notre prestataire SasPay ou en espèces sur place. Aucun contenu numérique n'est vendu dans l'application (règle 3.1.3(e)).
- Aucun achat intégré n'est proposé : les éventuels avantages de visibilité pour les professionnels ne sont ni affichés en prix, ni achetables depuis l'app iOS.
- La position est demandée pour afficher les dépanneurs proches ; l'app reste utilisable en refusant la localisation (une ville par défaut est utilisée).
- Les photos servent à décrire la panne et, pour les dépanneurs, à vérifier la pièce d'identité. Ces pièces sont stockées dans un espace privé, consulté uniquement par l'administration.
- Suppression du compte : Profil → Supprimer le compte (suppression effective côté serveur, pièces justificatives incluses).
- Assistance : support@godepanne.bf.

Merci de votre relecture.
```

## Captures d'écran à fournir

| Format | Taille | Nombre |
|---|---|---|
| iPhone 6,9" (obligatoire) | 1320 × 2868 px | 3 à 6 |
| iPad 13" (obligatoire car iPad supporté) | 2064 × 2752 px | 3 à 6 |

Suggestion de série iPhone : accueil client avec carte et métiers → demande de dépannage
(photo + adresse) → liste des dépanneurs disponibles avec prix indicatif → suivi
d'intervention et chat → profil / revenus côté dépanneur. Évitez toute capture montrant un
prix Premium ou Boost : sur iOS ces montants n'apparaissent plus.

## Après la soumission

- *Version Release* : **Manually release this version** pour le premier envoi (vous gardez
  la main sur la date de mise en ligne).
- Surveillez *Resolution Center* : la première review pose souvent une question sur les
  paiements. Répondez en rappelant la distinction prestation physique (3.1.3(e)) / aucun
  contenu numérique vendu dans l'app.
- Une fois acceptée : TestFlight interne pour l'équipe, puis publication.
