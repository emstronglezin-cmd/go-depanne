# Migration Firebase vers Supabase — état vérifié le 13 novembre 2026

Projet : `ymrrjhxzuvjpgnjebnnm`, région `eu-west-1`, état `ACTIVE_HEALTHY`.
API : `https://ymrrjhxzuvjpgnjebnnm.supabase.co`.
Le projet Firebase distant n’a pas été supprimé. Aucune donnée Firebase n’a été copiée : il n’y avait pas de configuration réelle à exporter. `scripts/import_firestore_export.mjs` est prêt si un export apparaît plus tard.

## TERMINÉ ET VÉRIFIÉ

- Auth e-mail : inscription, session, profil, suppression de compte. Le compte de sonde a été créé puis supprimé ; la reconnexion a été refusée.
- Postgres : 11 tables, PostGIS, fonctions `respond_to_mission`, `update_mission_status`, `declare_cash_payment`, `rate_mission`, `apply_payment_success`, `validate_technician`, `set_user_blocked`, `claim_admin`.
- RLS : isolation des profils, refus d’auto-administration, refus d’auto-validation, chat interdit avant acceptation, note réservée au client, revenus privés invisibles à l’autre compte. Les comptes de test ont ensuite été effacés. La base de production est vide.
- Storage : buckets `avatars`, `issues` (publics) et `kyc` (privé), avec politiques de chemin.
- Realtime : publication active sur messages, missions, notifications, profils, réglages, stats et positions.
- Edge Functions déployées et appelées : `create-saspay-payment`, `verify-saspay-payment`, `confirm-saspay-otp`, `list-payment-networks`, `delete-account`, `saspay-webhook`.
- Webhook : un POST sans signature reçoit 401. Un GET reçoit 405.
- Fonctions paiement : sans `SASPAY_API_KEY`, la réponse est 412. Aucun faux succès.

## CONFIGURÉ MAIS NON TESTÉ

- Téléversement réel d’un avatar, d’une photo de panne ou d’une pièce KYC depuis l’application.
- Abonnement Realtime ouvert par l’application Flutter. La publication serveur est active, le client n’a pas été lancé ici.
- `flutter analyze` et `flutter test` : le SDK Flutter de ce poste n’a pas son binaire. Le dépôt GitHub Actions reste le contrôle de compilation.
- APK 1.4.0 : le code est prêt, le workflow n’a pas encore tourné sur ce commit.

## EN ATTENTE

- Clés SasPay. Tant qu’elles ne sont pas dans les secrets Supabase, aucun paiement réel ne peut réussir.
- SMS. Le fournisseur téléphone Supabase est vide. L’écran téléphone l’indique et ne simule pas de code.
- Notifications push. Firebase Messaging a été retiré. Le jeton n’est plus enregistré. Le chat et les statuts passent par Realtime, pas par une notification système.
- Données Firebase historiques. Rien à importer tant qu’un export n’est pas fourni.

## Ajouter les clés SasPay

1. Ouvrez le tableau Supabase du projet `go-depanne`.
2. Edge Functions, puis Secrets.
3. Créez `SASPAY_API_KEY` avec la clé secrète du marchand.
4. Créez `SASPAY_WEBHOOK_SECRET` avec le secret de signature SasPay.
5. Dans SasPay, pointez le webhook vers `https://ymrrjhxzuvjpgnjebnnm.supabase.co/functions/v1/saspay-webhook`.
6. Ne collez aucune de ces valeurs dans Git, dans l’APK, ni dans le chat.

## Tester un vrai paiement

1. Terminez une mission réelle.
2. Lancez le paiement depuis l’application.
3. Payez sur le réseau que SasPay renvoie. N’inventez pas de code réseau.
4. L’application appelle `verify-saspay-payment`. Le statut payé n’est écrit qu’après `SUCCESS` et un montant supérieur ou égal au montant calculé par le serveur.
5. Si Orange Money Burkina Faso demande un OTP, l’application appelle `confirm-saspay-otp`.

## APK et AAB

Le workflow `.github/workflows/apk.yml` construit l’APK signé et l’AAB. Il échoue si les secrets de signature GitHub sont vides. La version de travail est `1.4.0+20261113`. L’APK `1.3.0` déjà publié n’inclut pas cette migration.

Révoquez le jeton GitHub collé dans le chat. Il a servi aux opérations du dépôt et ne doit plus être utilisé.
