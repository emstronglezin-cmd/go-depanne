# Go Dépanne

Application Flutter de mise en relation entre clients et dépanneurs au Burkina Faso. Électricité, plomberie, mécanique, climatisation, informatique et autres interventions.

Le téléphone parle à Supabase. La clé SasPay ne quitte jamais les fonctions Edge.

Sans réseau, l’application ouvre l’écran de branchement. Les comptes, la carte et le chat passent par Supabase. Le détail du paiement est dans `PAIEMENT.md`.

## Rôles

- Client : localisation, métiers, carte, profil, demande, chat, historique, avis, paiement.
- Dépanneur : dossier et pièce d’identité, zone, disponibilité, accepter ou refuser, chat, revenus.
- Administration : comptes, validation, blocage, missions, totaux.

## Paiement

L’intervention est un service physique.

- Mobile Money : Orange Money et Moov au Burkina, via [SasPay](https://docs.saspay.me). Le serveur crée la session, puis ne marque un paiement réussi qu’après `SUCCESS` renvoyé par `GET /payments/{id}/verify/`.
- Espèces : enregistrées hors application. La commission reste due par le dépanneur.
- Premium et mise en avant : **aucun achat dans l’application mobile**. Ce sont des avantages numériques ; ni prix, ni bouton, ni lien de paiement n’y figure. Ils se vendent uniquement depuis l’espace web professionnel (`create-portal-payment`), et un déclencheur serveur refuse toute écriture de pack numérique dont la source n’est pas `web_portal`. Les boutiques n’acceptent pas qu’un achat numérique contourne l’achat intégré : tant que Google Play Billing et StoreKit ne sont pas intégrés, l’application mobile ne vend rien de numérique.

Commission par défaut : 10 %. Premium : 7 %. Les montants sont recalculés dans `functions/`, jamais pris tels quels depuis l’application.

## Prérequis

- Flutter stable 3.24 ou plus récent. Le projet vise le SDK actuel.
- Un projet Supabase avec Auth (e-mail et téléphone), Firestore, Storage, Messaging, Functions.
- Un compte marchand SasPay, clé `sk_test_` puis `sk_live_`, scope payin, Burkina Faso / XOF.
- Une clé Google Maps Android et iOS.
- JDK 17 pour le bundle Android.

## Notifications

Les notifications passent par Firebase Cloud Messaging, sur Android et iOS.

- Android : `google-services.json` est **obligatoire** pour un APK de production ; le workflow APK refuse de construire s’il manque, et vérifie dans l’APK final la présence de `FirebaseInitProvider`, de `POST_NOTIFICATIONS` et du canal `missions`.
- iOS : `GoogleService-Info.plist` est obligatoire pour une archive signée. L’entitlement APNs vaut `development` en Debug et `production` en Release/Profile (`ios/Runner/RunnerDebug.entitlements` / `Runner.entitlements`).
- Côté serveur, la fonction `dispatch-push` envoie aux **identifiants d’installation** (FID) : `firebase_messaging` 17 a remplacé les jetons par `register()` / `onRegistered`.

Détail complet : `docs/SETUP.md` §5.

## Android et stores

Google Play exige, depuis le 31 août 2026, la cible Android 16 (API 36) pour une nouvelle application téléphone. Le projet cible donc l’API 36, pas 34 : un bundle en 34 serait refusé par la Play Console. L’embedding Android est V2, celui généré par Flutter.

iOS : descriptions de confidentialité, chiffrement non exempté déclaré, suppression de compte dans Profil.

## Installation

```bash
flutter pub get
dart run flutter_launcher_icons
```

Aucune adresse ni clé n’est écrite dans le code : elles arrivent par `--dart-define=SUPABASE_URL` et `--dart-define=SUPABASE_PUBLISHABLE_KEY` au moment du build (voir `docs/SETUP.md`). Un build `APP_ENV=production` sans ces valeurs s’arrête au démarrage. Aucun secret n’est compilé dans l’APK.

Secrets SasPay, dans le tableau Supabase, jamais dans Git :

- `SASPAY_API_KEY`
- `SASPAY_WEBHOOK_SECRET`

Le premier administrateur est promu **côté serveur** par la fonction SQL `promote_admin` (réservée à `service_role`), puis valide son second facteur TOTP : les actions d’administration exigent une session `aal2` (voir `docs/SETUP.md` §7 ter). Aucune auto-promotion n’est possible depuis l’application.

Webhook SasPay, à créer dans le tableau de bord SasPay, pas par l’API :

`https://<projet>.supabase.co/functions/v1/saspay-webhook`

Abonnez `transaction.success`, `transaction.failed`, `transaction.cancelled`. Le secret de signature est `SASPAY_WEBHOOK_SECRET`. La fonction rejette une signature invalide ou un horodatage de plus de 5 minutes, puis revérifie le paiement avant d’écrire `SUCCESS`.

Les retraits vers un dépanneur (`POST /payouts/initialize/`) exigent une IP autorisée et un scope payout. Ils ne sont pas lancés automatiquement.

## Google Maps

`android/local.properties` :

```
MAPS_API_KEY=votre_cle
```

`ios/Flutter/Maps.xcconfig` (non versionné) :

```
MAPS_API_KEY=votre_cle
```

En CI, la clé arrive par le secret `MAPS_API_KEY` et la définition de compilation `MAPS_API_KEY`.

Restreignez la clé Android au paquet `com.godepanne.app` et la clé iOS au bundle identique.

## APK automatique

Le workflow **APK** se lance **manuellement** (onglet Actions → APK → Run workflow), puis publie les fichiers sur [les releases](https://github.com/emstronglezin-cmd/go-depanne/releases). Téléchargez `Go-Depanne.apk`, pas le zip des artefacts.

Il exige `GOOGLE_SERVICES_JSON_BASE64`, `MAPS_API_KEY` et les secrets de signature : un APK de production sans Firebase ne recevrait aucune notification, il n’est donc plus produit.

Pour **tester sur un téléphone**, utilisez le workflow **APK de test** (`apk-test.yml`) : il produit **un seul fichier `Go-Depanne-test.apk`** (32 et 64 bits dans le même fichier), signé avec la même clé, publié comme unique pièce jointe d’une release `test-<numéro de run>` **et** comme artefact du run. Le fichier s’installe par-dessus l’application déjà présente.

- Téléchargement direct (sans zip) : onglet **Releases** → `test-<n>` → `Go-Depanne-test.apk`.
- Depuis le run : section **Artifacts** → `Go-Depanne-test-apk` (GitHub le sert alors dans un zip).

Si le téléphone dit que le package n’est pas à jour, désinstallez l’ancienne Go Dépanne une fois, puis installez cette version. Le `versionCode` vaut `1 000 000 + numéro de run` : toujours croissant. La signature ne change plus d’un build à l’autre.

Il n’y a pas de comptes de démonstration. Chaque utilisateur crée le sien.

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
flutter build appbundle --release --flavor production \
  --dart-define=APP_ENV=production \
  --dart-define=SUPABASE_URL=... \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=...
```

Le fichier est `build/app/outputs/bundle/productionRelease/app-production-release.aab`.

## App Store

Ouvrez `ios/Runner.xcworkspace`, réglez l’équipe de signature, les capacités Push Notifications et Background Modes / Remote notifications, puis archivez. La politique de confidentialité à héberger est dans `store/listing.md` et l’écran Informations légales. Procédure complète : `docs/RELEASE.md`.

## Structure

```
lib/features   espaces client, dépanneur, admin, paiement, profil
lib/services   Supabase, FCM, stockage
lib/providers  session, position, actions en attente
supabase/functions   fonctions Edge (SasPay, push, purge, santé)
supabase/migrations  schéma et règles RLS
supabase/tests       tests backend (préproduction uniquement)
```

## Sécurité

- Un client ne peut pas s’écrire `paid`, `admin` ou `verified`.
- La pièce d’identité n’est lisible que par son propriétaire et l’administration.
- Le numéro n’est copié sur la mission qu’à l’acceptation.
- Ne commitez aucune clé `sk_live_`, `sk_test_`, keystore ou jeton GitHub.
