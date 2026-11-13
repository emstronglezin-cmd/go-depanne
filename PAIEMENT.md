# Paiement SasPay — Go Dépanne

L’application ne parle jamais directement à SasPay. Elle appelle les fonctions Supabase. Le montant est calculé sur le serveur à partir de la mission ou des réglages. Un retour de page n’est pas une preuve de paiement.

## Secrets

Dans le tableau Supabase du projet `ymrrjhxzuvjpgnjebnnm`, Edge Functions, Secrets :

- `SASPAY_API_KEY` : clé secrète du marchand, `sk_live_...` ou `sk_test_...`. C’est le seul secret marchand exigé par l’API, en-tête `Authorization: Bearer`. Jamais dans l’APK.
- `SASPAY_WEBHOOK_SECRET` : secret HMAC. La fonction vérifie `X-Webhook-Signature` sur `horodatage.corps`, en-tête `X-Webhook-Timestamp`.
- `SASPAY_BASE_URL` : optionnel. Défaut documenté `https://api.saspay.me/api/v1`.

Aucune autre variable SasPay n’est lue. `Idempotency-Key` est généré par le serveur pour Softpay. Ce n’est pas un secret. Le checkout hébergé ne le prend pas en charge : un second appel crée une autre session, donc le serveur refuse un second paiement ouvert pour la même mission.

Sans `SASPAY_API_KEY`, les fonctions répondent 412. Elles ne marquent jamais un paiement réussi.

## Webhook

URL : `https://ymrrjhxzuvjpgnjebnnm.supabase.co/functions/v1/saspay-webhook`

La vérification JWT Supabase est désactivée sur cette fonction, parce que SasPay n’envoie pas de jeton Supabase. Une signature absente, fausse ou plus vieille que 5 minutes est refusée. Un événement `transaction.success` est ensuite revérifié par `GET /payments/{id}/verify/` avant d’être enregistré. Le montant confirmé doit être au moins égal au montant calculé par le serveur.

## Test réel

1. Ajoutez `SASPAY_API_KEY` et `SASPAY_WEBHOOK_SECRET`. Aucune modification de l’application n’est nécessaire.
2. Terminez une mission réelle.
3. Lancez le paiement dans l’application. Le réseau vient de SasPay, pas d’une liste inventée.
4. Payez sur ce réseau.
5. L’application appelle `verify-saspay-payment`. Le statut payé n’apparaît qu’après `SUCCESS` et un montant suffisant.
6. Si Orange Money Burkina Faso demande un OTP, l’application appelle `confirm-saspay-otp`. Ce n’est pas encore une preuve : il faut ensuite vérifier le statut.
