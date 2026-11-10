# Go Dépanne

Application Flutter de mise en relation entre clients et dépanneurs au Burkina Faso. Électricité, plomberie, mécanique, climatisation, informatique et autres interventions.

Le téléphone parle à Firebase. La clé SasPay ne quitte jamais Cloud Functions.

Si l’APK affiche l’écran rouge `No Firebase App [DEFAULT]`, reconstruisez-le depuis cette version. Les services Firebase ne sont plus créés avant `Firebase.initializeApp()`. Sans configuration, l’application ouvre l’écran de branchement et le guide SasPay. Le détail du paiement est dans `PAIEMENT.md`.

## Rôles

- Client : localisation, métiers, carte, profil, demande, chat, historique, avis, paiement.
- Dépanneur : dossier et pièce d’identité, zone, disponibilité, accepter ou refuser, chat, revenus.
- Administration : comptes, validation, blocage, missions, totaux.

## Paiement

L’intervention est un service physique.

- Mobile Money : Orange Money et Moov au Burkina, via [SasPay](https://docs.saspay.me). Le serveur crée la session, puis ne marque un paiement réussi qu’après `SUCCESS` renvoyé par `GET /payments/{id}/verify/`.
- Espèces : enregistrées hors application. La commission reste due par le dépanneur.
- Premium et mise en avant : avantages numériques. Par défaut ils passent par Google Play, pas par un lien externe. SasPay n’est proposé pour ces packs que si `settings/monetization.allowInAppDigitalSaspay` vaut `true`.

Commission par défaut : 10 %. Premium : 7 %. Les montants sont recalculés dans `functions/`, jamais pris tels quels depuis l’application.

## Prérequis

- Flutter stable 3.24 ou plus récent. Le projet vise le SDK actuel.
- Un projet Firebase avec Auth (e-mail et téléphone), Firestore, Storage, Messaging, Functions.
- Un compte marchand SasPay, clé `sk_test_` puis `sk_live_`, scope payin, Burkina Faso / XOF.
- Une clé Google Maps Android et iOS.
- JDK 17 pour le bundle Android.

## Android et stores

Google Play exige, depuis le 31 août 2026, la cible Android 16 (API 36) pour une nouvelle application téléphone. Le projet cible donc l’API 36, pas 34 : un bundle en 34 serait refusé par la Play Console. L’embedding Android est V2, celui généré par Flutter.

iOS : descriptions de confidentialité, chiffrement non exempté déclaré, suppression de compte dans Profil.

## Installation

```bash
flutter pub get
dart run flutter_launcher_icons
flutterfire configure
```

`flutterfire configure` remplace `lib/firebase_options.dart`, `android/app/google-services.json` et `ios/Runner/GoogleService-Info.plist`. Tant que la clé commence par `REPLACE`, l’application ouvre l’écran de configuration et n’appelle pas Firebase.

Copiez `.firebaserc.example` vers `.firebaserc` et mettez l’identifiant du projet.

```bash
firebase deploy --only firestore,storage,functions
```

Secrets, jamais dans Git :

```bash
firebase functions:secrets:set SASPAY_API_KEY
firebase functions:secrets:set SASPAY_WEBHOOK_SECRET
```

Dans `functions/.env`, non versionné :

```
ADMIN_EMAILS=vous@exemple.com
```

Le premier administrateur se connecte, puis appelle la fonction `claimAdmin`. Son e-mail doit être dans `ADMIN_EMAILS`.

Webhook SasPay, à créer dans le tableau de bord, pas par l’API :

`https://europe-west1-VOTRE_PROJET.cloudfunctions.net/saspayWebhook`

Abonnez `transaction.success`. Le secret de signature est `SASPAY_WEBHOOK_SECRET`. La fonction rejette une signature invalide ou un horodatage de plus de 5 minutes, puis revérifie le paiement avant d’écrire `SUCCESS`.

Les retraits vers un dépanneur (`POST /payouts/initialize/`) exigent une IP autorisée et un scope payout. Ils ne sont pas lancés automatiquement.

## Google Maps

`android/local.properties` :

```
MAPS_API_KEY=votre_cle
```

`ios/Flutter/Maps.xcconfig` :

```
MAPS_API_KEY=votre_cle
```

Restreignez la clé Android au paquet `com.godepanne.app` et la clé iOS au bundle identique.

## APK automatique

Chaque push sur `main` lance le workflow **APK**, puis publie les fichiers sur [les releases](https://github.com/emstronglezin-cmd/go-depanne/releases). Téléchargez `Go-Depanne.apk`, pas le zip des artefacts.

Si le téléphone dit que le package n’est pas à jour, désinstallez l’ancienne Go Dépanne une fois, puis installez cette version. Le code de version est 20261110 et la signature ne change plus d’un build à l’autre.

Sans Firebase, l’application s’ouvre quand même. Comptes de démonstration, mot de passe `Depanne2026` : `client@godepanne.app`, `depanneur@godepanne.app`, `admin@godepanne.app`.

## Lancer

```bash
flutter run
```

## Bundle Play Store

```bash
keytool -genkey -v -keystore android/app/upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

`android/key.properties`, non versionné :

```
storePassword=...
keyPassword=...
keyAlias=upload
storeFile=upload-keystore.jks
```

```bash
flutter build appbundle --release
```

Le fichier est `build/app/outputs/bundle/release/app-release.aab`.

## App Store

Ouvrez `ios/Runner.xcworkspace`, réglez l’équipe de signature, les capacités Push Notifications et Background Modes / Remote notifications, puis archivez. La politique de confidentialité à héberger est dans `store/listing.md` et l’écran Informations légales.

## Structure

```
lib/screens    écrans client, dépanneur, admin
lib/services   Firebase et appel des fonctions
lib/providers  session et position
functions/     SasPay, missions, notifications
firebase/      règles et index
```

## Sécurité

- Un client ne peut pas s’écrire `paid`, `admin` ou `verified`.
- La pièce d’identité n’est lisible que par son propriétaire et l’administration.
- Le numéro n’est copié sur la mission qu’à l’acceptation.
- Ne commitez aucune clé `sk_live_`, `sk_test_`, keystore ou jeton GitHub.
