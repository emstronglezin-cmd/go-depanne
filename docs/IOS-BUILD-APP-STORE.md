# iOS — préparer, construire et soumettre Go Dépanne

Document de travail pour la version **1.4.0 (build 20261113)**, bundle `com.godepanne.app`.
Tout ce qui est coché « fait » dans ce fichier a déjà été appliqué au projet ; les points
« à faire côté Apple » ne peuvent pas être exécutés depuis ce dépôt et demandent votre
compte Apple Developer / App Store Connect.

Dernière vérification : 26 novembre 2026.

---

## 1. Ce qui a été corrigé dans le projet

| # | Point | Avant | Maintenant |
|---|---|---|---|
| 1 | Prix des avantages numériques | Premium 5 000 F et Boost 2 000 F affichés sur iOS + paragraphe renvoyant vers `go-depanne-espace.vercel.app` | Sur iOS : aucun montant, aucun renvoi vers un achat web, aucun bouton d'achat. Seuls la durée et le statut restent visibles (`hideDigitalOffers` dans `technician_space.dart`, `AppConfig.isIos`). La vente continue depuis l'espace web pro, hors application. |
| 2 | Mode d'arrière-plan push | `UIBackgroundModes → remote-notification` déclaré sans aucun APNs/FCM câblé | Retiré de `Info.plist`. À remettre le jour où `requestPermission()` et `token()` seront implémentés. |
| 3 | Clé non standard | `NSUserNotificationsUsageDescription` (n'existe pas sur iOS : sans effet, signale un copier-coller) | Supprimée. |
| 4 | Orientations iPhone | Portrait + paysage gauche/droite | Portrait uniquement. iPad : les 4 orientations conservées. |
| 5 | Manifeste de confidentialité | Aucun `PrivacyInfo.xcprivacy` | Ajouté (`ios/Runner/PrivacyInfo.xcprivacy`), câblé dans la phase **Resources** du target Runner : UserDefaults `CA92.1`, FileTimestamp `C617.1`, suivi désactivé, 8 types de données collectées déclarés. |
| 6 | Signature | `CODE_SIGN_STYLE` absent des 3 configurations du target Runner (seul le target de tests l'avait) | `CODE_SIGN_STYLE = Automatic` sur Debug/Release/Profile. |
| 7 | Schéma d'URL Supabase | `godepanne` seulement | `godepanne` + `com.godepanne.app` (schéma par défaut utilisé par `supabase_flutter`) : les retours de `signUp` / magic link ne se perdent plus. |
| 8 | Outillage de signature | Rien | `scripts/ios_configure_signing.sh` : renseigne `DEVELOPMENT_TEAM` et `MAPS_API_KEY`, `--check` pour l'état, refuse un Team ID invalide, ne fabrique jamais de valeur de remplacement. Testé (idempotent, 3 configurations touchées). |
| 9 | CI iOS | Aucun workflow | `.github/workflows/ios.yml` : job de vérification (analyse + tests + `flutter build ios --no-codesign` + contrôle du `PrivacyInfo.xcprivacy` dans le bundle) et job TestFlight conditionné à la présence des secrets. |
| 10 | Métadonnées App Store | `store/listing.md` seul | `store/app-store-connect.md` : nom, sous-titre, description, mots-clés, catégories, classification, questionnaire de confidentialité, données de review, notes au reviewer. |

Fichiers touchés : `ios/Runner/Info.plist`, `ios/Runner/PrivacyInfo.xcprivacy` (nouveau),
`ios/Runner.xcodeproj/project.pbxproj`, `lib/core/app_config.dart`,
`lib/features/technician/technician_space.dart`, `scripts/ios_configure_signing.sh` (nouveau),
`.github/workflows/ios.yml` (nouveau), `store/app-store-connect.md` (nouveau).

---

## 2. Bloquants qui restent à votre main (impossible depuis le dépôt)

### 2.1 Team ID Apple — obligatoire pour archiver

`DEVELOPMENT_TEAM` est absent : sans lui, aucune archive signée n'est possible.

1. `developer.apple.com` → **Membership** → relever le **Team ID** (10 caractères, ex. `A1B2C3D4E5`).
2. Soit dans Xcode : `ios/Runner.xcworkspace` → target **Runner** → *Signing & Capabilities* →
   cocher *Automatically manage signing* → choisir l'équipe.
3. Soit par script, sans ouvrir Xcode :

   ```bash
   ./scripts/ios_configure_signing.sh --team A1B2C3D4E5
   ./scripts/ios_configure_signing.sh --check     # doit afficher la team et l'état de la clé Maps
   ```

### 2.2 Clé Google Maps iOS

`MAPS_API_KEY` est vide dans `ios/Flutter/Maps.xcconfig`. Conséquence : `AppConfig.hasMapsKey`
est faux et l'écran client affiche la liste des dépanneurs au lieu de la carte. Rien ne
plante, mais la carte est une fonctionnalité annoncée dans la fiche App Store : ne soumettez
pas sans clé.

1. Google Cloud Console → projet déjà utilisé pour Android → **APIs & Services → Credentials**.
2. Clé iOS : **Application restrictions = iOS apps**, bundle `com.godepanne.app`.
   (La clé Android existante **ne marchera pas** : restriction différente.)
3. Renseigner :

   ```bash
   ./scripts/ios_configure_signing.sh --maps-key AIza...
   ```

   ou, sans écrire la clé dans le dépôt, passer `--dart-define=MAPS_API_KEY=...` au build
   (la carte Flutter fonctionne ; `GMSApiKey` du `Info.plist` reste vide, ce qui n'a
   d'impact que si un SDK natif Google Maps est ajouté plus tard).

### 2.3 Identifiants et capacités dans App Store Connect

- Créer l'app : **My Apps → + → New App**, plateforme iOS, nom *Go Dépanne*,
  langue principale **Français**, bundle `com.godepanne.app`, SKU (ex. `godepanne-ios-001`).
- **Users and Access → Integrations → App Store Connect API** : créer une clé (rôle
  *App Manager*), télécharger le `.p8` (une seule fois). Elle sert à `ios.yml` (envoi
  TestFlight) et à `xcrun altool` en local.
- Certificat **Apple Distribution** + profil **App Store** pour `com.godepanne.app` :
  le plus simple est Xcode (*Automatically manage signing*), l'archive génère le profil.
- Si vous voulez utiliser `ios.yml`, ajouter les secrets listés en §5.2.

### 2.4 Photos et captures d'écran

Obligatoire, et rien ne peut être généré ici (les captures doivent montrer l'app réelle) :

- Captures **iPhone 6,9"** (obligatoire) : 1320 × 2868 px environ, 3 à 10 images.
- Captures **iPad 13"** (obligatoire car l'app tourne sur iPad) : 2064 × 2752 px.
  À défaut, vous pouvez retirer iPad des périphériques cibles — voir §4.
- Icône App Store 1024 × 1024 : déjà présente dans
  `ios/Runner/Assets.xcassets/AppIcon.appiconset` (`remove_alpha_ios: true`).

### 2.5 Compte de démonstration pour la review

La review teste avec un vrai compte. Préparez **deux** comptes en production, avec des
données réalistes, et mettez-les dans *App Review Information* :

| Rôle | À préparer |
|---|---|
| Client | compte e-mail vérifié, une mission en cours ou terminée, historique visible |
| Dépanneur | identité validée (pièce recto/verso approuvée par l'admin), disponible, tarif défini |

Un compte admin n'est pas nécessaire (l'admin est dans l'app mais ne fait pas partie du
parcours vendu). Ne pas laisser d'identifiants de test dans la description publique.

---

## 3. Procédure de build (à exécuter sur macOS)

### 3.1 Une seule fois

```bash
cd go-depanne
flutter --version                 # stable récent (3.47.x utilisé par vos workflows Android)
flutter pub get
./scripts/ios_configure_signing.sh --team <TEAM_ID>     # si vous n'utilisez pas Xcode
cd ios && xcodebuild -version && cd ..
```

Le projet utilise **Swift Package Manager** (pas de `Podfile`) : `flutter build ipa`
régénère `ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage`. Si vous voyez
une erreur « no such module » après un changement de dépendance :
`flutter clean && flutter pub get`, puis relancer.

### 3.2 Archive + envoi TestFlight (recommandé en premier)

```bash
flutter build ipa --release \
  --export-method app-store \
  --dart-define=MAPS_API_KEY="$(sed -nE 's/^MAPS_API_KEY=(.*)$/\1/p' ios/Flutter/Maps.xcconfig)"
```

Puis **Transporter** (ou l'Organizer Xcode) pour envoyer l'IPA. La clé API App Store Connect
peut aussi envoyer en ligne de commande :

```bash
xcrun altool --upload-app --type ios \
  --file build/ios/ipa/*.ipa \
  --apiKey <KEY_ID> --apiIssuer <ISSUER_ID>
```

TestFlight est la répétition générale : c'est là que sortent les erreurs de manifeste
(`ITMS-91053`, `ITMS-91061`) **avant** de consommer un cycle de review.

### 3.3 Contrôles avant d'envoyer

```bash
# 1. Le manifeste est dans le bundle
unzip -l build/ios/ipa/*.ipa | grep PrivacyInfo.xcprivacy

# 2. Info.plist de l'archive
plutil -p build/ios/ipa/Payload/Runner.app/Info.plist | \
  grep -E "CFBundleIdentifier|CFBundleShortVersionString|CFBundleVersion|GMSApiKey|UIBackgroundModes|UISupportedInterfaceOrientations"

# 3. Aucune trace d'un prix en euros/FCFA sur iOS : le code est verrouillé par AppConfig.isIos
grep -n "hideDigitalOffers" lib/features/technician/technician_space.dart
```

Si un jour vous voyez `ITMS-91053 Missing API declaration` nommer un **framework**
(ex. `Frameworks/shared_preferences_foundation.framework`), ce n'est pas votre manifeste :
il faut mettre à jour le plugin concerné. Si le message nomme votre **app**, ajoutez la
catégorie citée dans `PrivacyInfo.xcprivacy`.

### 3.4 Numéro de build

`pubspec.yaml` : `version: 1.4.0+20261113`. Le build number doit être **strictement
croissant** à chaque envoi ASC. Convention actuelle = date `AAAAMMJJ`, elle reste bonne :
incrémentez-la à chaque upload (`1.4.0+20261126` pour la première soumission App Store).

---

## 4. Décisions produit déjà prises (et ce qu'elles impliquent)

**Ventes numériques : masquées sur iOS.** L'écran « Visibilité & avantages » n'affiche plus
ni prix ni lien vers l'espace web, et n'ouvre plus de checkout. C'est le seul montage qui
passe une review sans StoreKit. Conséquences à assumer :

- Un dépanneur **sur iPhone** ne peut pas acheter Premium/Boost depuis l'app : il passe par
  l'espace web pro (ou par l'app Android, où les boutons restent).
- La review ne verra pas de « paid digital content accessible by other means » : rien à
  acheter dans l'app, rien à cliquer vers l'extérieur.
- Le jour où vous voudrez vendre dans l'app, il faudra de vraies IAP (2 produits
  non-consommables ou abonnements dans ASC + `in_app_purchase` câblé côté app et validation
  serveur). La dépendance est déjà dans `pubspec.yaml`, elle n'est simplement pas utilisée.

**Solde de commission : laissé en place, avec un point de vigilance.** L'écran de revenus
propose « Régler ma commission via SasPay ». C'est le règlement de la commission due à la
plateforme sur une intervention réelle, pas l'achat d'un contenu numérique : c'est admis et
c'est même ce qu'Apple attend pour des services physiques (3.1.3(e)). Si un reviewer
tiquait malgré tout, la réponse est dans les notes au reviewer ; la variante prudente
consisterait à ne proposer ce règlement que sur le web, mais ce n'est pas nécessaire pour
un premier passage.

**Paiement des interventions physiques : inchangé.** SasPay / Mobile Money / espèces pour
une prestation réelle relève de la règle 3.1.3(e) (biens et services hors app) : c'est
autorisé, et Apple exige même de **ne pas** passer par l'IAP pour cela. Rien à changer.

**iPad conservé.** L'app s'affiche sur iPad : fournir des captures 13" et vérifier les
écrans sur grand format avant de soumettre (la mise en page est pensée mobile, elle se
étire correctement mais personne ne l'a validée sur iPad). Alternative : passer
`TARGETED_DEVICE_FAMILY` à `"1"` dans `project.pbxproj` (3 occurrences) **et** retirer
`UISupportedInterfaceOrientations~ipad`. Faites-le avant l'archive, pas après.

**Push retiré.** Les notifications in-app (les bandeaux `SnackBar` sur nouvelle demande ou
message) continuent de fonctionner : elles ne dépendent pas d'APNs. Un vrai push (app fermée)
demandera : `requestPermission()` + `token()` dans `notification_service.dart`, clé APNs
dans le projet Firebase/Supabase, puis remettre `UIBackgroundModes` dans `Info.plist`.

---

## 5. CI (optionnel mais recommandé)

### 5.1 Vérification automatique

`ios.yml` → job **verifier** : ne consomme aucun secret, compile pour iOS, vérifie la
présence du manifeste. C'est ce qui empêche de casser le build iOS sans s'en apercevoir.
Déclenchement : *Actions → iOS → Run workflow*, ou push sur la branche `ios-ci`.

### 5.2 Envoi TestFlight automatique

Une fois ces secrets ajoutés (*Settings → Secrets and variables → Actions*), le job
`testflight` construit l'IPA signée et l'envoie :

| Secret | Contenu |
|---|---|
| `IOS_TEAM_ID` | Team ID Apple (10 caractères) |
| `IOS_DISTRIBUTION_CERT_P12_BASE64` | certificat Apple Distribution `.p12` en base64 |
| `IOS_DISTRIBUTION_CERT_PASSWORD` | mot de passe du `.p12` |
| `IOS_PROVISIONING_PROFILE_BASE64` | profil App Store `.mobileprovision` en base64 |
| `IOS_KEYCHAIN_PASSWORD` | mot de passe arbitraire pour le trousseau temporaire de CI |
| `APPSTORE_CONNECT_KEY_ID` | Key ID de la clé API ASC |
| `APPSTORE_CONNECT_ISSUER_ID` | Issuer ID ASC |
| `APPSTORE_CONNECT_KEY_P8` | contenu du fichier `.p8` |
| `MAPS_API_KEY` | clé Google Maps iOS (déjà utilisée par `apk.yml`) |

Tant qu'un secret manque, le job s'arrête avec un avis explicite : aucun certificat ni clé
jetable n'est généré (même règle que pour l'APK).

---

## 6. Déroulé de soumission, dans l'ordre

1. `scripts/ios_configure_signing.sh --check` → team + clé Maps renseignées.
2. `flutter analyze` et `flutter test` verts.
3. `flutter build ipa` → envoi TestFlight (ou `ios.yml`).
4. Vérifier l'e-mail ASC : aucune erreur `ITMS-91xxx`.
5. Dans ASC : créer la version 1.4.0, coller les métadonnées de `store/app-store-connect.md`,
   uploader captures iPhone + iPad, renseigner confidentialité, classification, *App Review
   Information* (comptes de démo + notes), *Version Release* = manuel pour le premier envoi.
6. **Submit for Review**. Délai habituel 24–72 h. La première review d'une app est souvent
   plus longue et demande parfois un échange via *Resolution Center*.
7. En cas de rejet 3.1.1 (achat hors app) : vérifier qu'aucun montant n'apparaît sur iOS ;
   le texte de `store/app-store-connect.md` §Notes au reviewer est écrit pour ce cas.

## 7. Ce qui n'est pas fait, volontairement

- Pas d'authentification « Sign in with Apple » : l'app n'utilise que e-mail/mot de passe et
  téléphone (SMS), aucune inscription via un tiers. La règle 4.8 ne s'applique donc pas.
  Si vous ajoutez un jour Google/Facebook, Sign in with Apple devient obligatoire.
- Pas de `Podfile` : le projet est en SPM. Ne lancez pas `pod install`, cela créerait une
  configuration concurrente.
- La clé Supabase `publishable` est dans le code source : c'est voulu et sans danger
  (rôle `anon`, protégé par les policies serveur). Ce qui ne doit jamais entrer dans le
  dépôt, c'est la clé `service_role` et la clé SasPay.
