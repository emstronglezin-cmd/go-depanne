# Intégrer SasPay dans Go Dépanne

L’écran rouge `No Firebase App [DEFAULT]` n’est pas un refus de SasPay. L’APK appelait Firebase avant `Firebase.initializeApp()`. Ce démarrage est corrigé : sans configuration, l’application ouvre l’écran de branchement au lieu de planter.

Le paiement réel ne peut pas vivre dans l’APK. La clé `sk_test_` ou `sk_live_` reste dans Cloud Functions.

## Parcours

1. Le téléphone appelle la fonction `createPayment`. Il n’envoie pas le prix.
2. La fonction lit la mission dans Firestore et calcule le montant.
3. Elle appelle SasPay :
   - page hébergée : `POST https://api.saspay.me/api/v1/checkout-sessions/`
   - poussé sur le numéro : `POST https://api.saspay.me/api/v1/payments/softpay/`
4. Le client confirme Orange Money ou Moov.
5. Le téléphone appelle `verifyPayment`, qui interroge `GET /payments/{id}/verify/`.
6. Le webhook `saspayWebhook` fait la même vérification si l’application est fermée.
7. La mission n’est marquée payée que si le statut est `SUCCESS` et que le montant correspond.

Orange Money Burkina peut exiger un code OTP avant le push. La page SasPay le gère. En softpay, l’écran Paiement envoie le champ `otp` si le réseau le demande (`GET /pricing/my-rates/`).

## Commandes

```bash
firebase login
firebase use VOTRE_PROJET
firebase functions:secrets:set SASPAY_API_KEY
firebase functions:secrets:set SASPAY_WEBHOOK_SECRET
```

`functions/.env`, non versionné :

```
ADMIN_EMAILS=vous@exemple.com
```

```bash
firebase deploy --only functions,firestore,storage
flutterfire configure
flutter build apk --release
```

Webhook à créer dans le tableau de bord SasPay, pas par l’API :

`https://europe-west1-VOTRE_PROJET.cloudfunctions.net/saspayWebhook`

Événement : `transaction.success`. Secret : la même valeur que `SASPAY_WEBHOOK_SECRET`.

La clé doit avoir le scope payin, le pays BF et la devise XOF. Testez avec `sk_test_` avant `sk_live_`.

## Ce qu’il ne faut pas faire

- Ne pas coller la clé SasPay dans `lib/`, `android/`, ou un fichier suivi par Git.
- Ne pas considérer l’ouverture de `checkout_url` comme une preuve de paiement.
- Ne pas laisser le téléphone écrire `paymentStatus: paid` dans Firestore. Les règles l’interdisent. Seules les fonctions le font, après vérification.
