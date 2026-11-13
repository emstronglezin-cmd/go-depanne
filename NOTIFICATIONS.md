# Notifications Go Dépanne

L'application ouverte reçoit les événements par Realtime, table `notifications`. Aucune notification de démonstration n'est envoyée.

L'application fermée ne peut pas recevoir Realtime. Il faut un envoi depuis le serveur.

## Déjà en place

- Table `device_tokens` : un utilisateur ne voit et n'écrit que ses jetons. Plusieurs appareils sont possibles.
- Android déclare `POST_NOTIFICATIONS`. iOS déclare les notifications à distance.
- Fonction `dispatch-push`. Sans secret, elle répond 412 et n'envoie rien.
- Un appel avec un jeton utilisateur est refusé. Seul le rôle `service_role` peut l'appeler.

## Secrets à créer dans Supabase, jamais dans l'APK

- `FCM_SERVICE_ACCOUNT_JSON` : JSON du compte de service Firebase Cloud Messaging. Android part dès que ce secret est présent.
- iOS reste en attente : la fonction n'envoie pas encore via APNs. Ne créez pas de secret APNs en pensant que l'envoi est actif.

Firebase Messaging n'est pas remis dans l'application. Le relier exige `google-services.json` et une reconstruction. Le faire seulement après le secret serveur.

## Webhook

Dans le tableau Supabase, Database, Webhooks, sur `INSERT` de `public.notifications`, appeler :

`https://ymrrjhxzuvjpgnjebnnm.supabase.co/functions/v1/dispatch-push`

En-tête `Authorization` : clé service role déjà détenue par Supabase. Ne la collez pas dans Git ni dans le chat.

Corps : `user_id`, `title`, `body`, `mission_id` de la ligne insérée.

Un jeton refusé par FCM est supprimé. Les données envoyées sont le titre, le texte et l'identifiant de mission, pas le téléphone ni la pièce d'identité.
