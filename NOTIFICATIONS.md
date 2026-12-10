# Notifications Go Dépanne

Deux canaux, un seul contrat : **le serveur décide, l'appareil affiche**.

1. **Application ouverte** — Realtime sur `notifications` (`NotificationService.incoming()`),
   plus les messages FCM reçus au premier plan.
2. **Application fermée ou en arrière-plan** — notification push Firebase Cloud Messaging
   (Android + iOS), qui ouvre la mission concernée au tap.

## Ce qui est en place

### Application

- `lib/services/notification_service.dart` : Firebase, permission demandée **après la
  connexion**, enregistrement du jeton dans `device_tokens` (avec plateforme, modèle,
  version), rafraîchissement du jeton, écoute des taps (application fermée, arrière-plan,
  premier plan), suppression du jeton à la déconnexion **et avant la suppression de compte**.
- Sans `google-services.json` / `GoogleService-Info.plist`, Firebase échoue proprement :
  l'application démarre, le push est simplement inactif. Aucun secret de substitution.
- `main.dart` initialise Firebase avant `runApp` (nécessaire pour traiter un tap reçu
  application fermée).
- Android : canal `missions` (importance haute, son), `POST_NOTIFICATIONS`, canal par défaut
  déclaré dans le manifeste. iOS : `aps-environment` (`ios/Runner/Runner.entitlements`),
  `UIBackgroundModes = remote-notification`, jeton APNs transmis à Messaging.

### Serveur

- Table `device_tokens` : un utilisateur ne voit et n'écrit que ses propres jetons,
  plusieurs appareils possibles. Un jeton refusé par FCM est **invalidé** (`invalid_at`)
  et non plus supprimé : on garde la trace, et un ré-enregistrement le remet en service.
- Trigger `notifications_enqueue_push` : **toute** ligne insérée dans `notifications` entre
  dans la file `push_outbox`. Aucun webhook à configurer à la main, aucun oubli possible.
- `claim_push_batch()` / `close_push_batch()` : réservation d'un lot avec
  `FOR UPDATE SKIP LOCKED`, 5 tentatives maximum espacées de 5 minutes. Deux exécutions
  simultanées ne peuvent pas envoyer deux fois la même notification.
- Fonction Edge `dispatch-push` : dépile la file (**mode cron**) ou envoie directement à un
  utilisateur (**mode direct**, réservé au service_role et aux administrateurs).
  Android **et** iOS sont envoyés.
- Journal `push_attempts` (une ligne par appareil et par envoi, jamais le jeton complet :
  seulement ses 6 derniers caractères) et `ops_alerts` au-delà de 50 % d'échecs.

## Secrets (Supabase → Edge Functions → Secrets)

- `FCM_SERVICE_ACCOUNT_JSON` : JSON du compte de service Firebase (Cloud Messaging).
  **Sans ce secret, `dispatch-push` répond 412 et n'envoie rien.**
- `PUSH_WEBHOOK_SECRET` *(facultatif)* : si défini, un appel avec l'en-tête `x-push-secret`
  correspondant est accepté sans jeton. Utile pour un ordonnanceur externe.
- `ALERT_WEBHOOK_URL` *(facultatif)* : réception des alertes d'exploitation (Slack, Discord…).

Aucun de ces secrets ne va dans l'APK, dans Git, ni dans un chat.

## Déclenchement de la file (cron)

La fonction se déclenche **sans corps de requête**. Options :

```sql
-- pg_cron + pg_net, à exécuter une fois dans le SQL Editor (adapter le secret)
select cron.schedule(
  'dispatch-push',
  '* * * * *',
  $$
  select net.http_post(
    url := 'https://ymrrjhxzuvjpgnjebnnm.supabase.co/functions/v1/dispatch-push',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-push-secret', '<PUSH_WEBHOOK_SECRET>'
    ),
    body := '{}'::jsonb
  );
  $$
);
```

Sans `pg_cron`, un ordonnanceur externe peut appeler la même URL toutes les minutes avec
`x-push-secret`. Un webhook Supabase sur `INSERT` de `notifications` **n'est plus
nécessaire** : la file s'en charge. Si vous en gardez un, il doit envoyer le corps
`{ "record": { … } }` et l'envoi direct marquera la notification comme traitée deux fois
sans effet de bord (le journal garde les deux traces).

## Vérifications

```sql
-- Appareils actifs
select platform, device_model, app_version, created_at
from device_tokens where invalid_at is null order by created_at desc;

-- Santé des envois sur 24 h
select outcome, count(*) from push_attempts
where created_at > now() - interval '24 hours' group by outcome;

-- File bloquée ?
select count(*) from push_outbox where processed_at is null and attempt_count >= 5;

-- Alertes non acquittées
select created_at, source, message from ops_alerts
where acknowledged_at is null order by created_at desc;
```

### Test de bout en bout

1. Installer l'application, se connecter, **accepter** les notifications.
2. Vérifier une ligne dans `device_tokens` (`invalid_at` nul).
3. Fermer complètement l'application.
4. Depuis un autre compte, provoquer une notification (acceptation ou message de mission).
5. L'attente maximale est d'une minute (période du cron). Le tap doit ouvrir la mission.

Un **appareil physique** est nécessaire côté iOS : le simulateur ne reçoit pas de push.

## Données transportées

Titre, texte et identifiant de mission (`data.missionId`, UUID vérifié). Jamais le
téléphone, l'adresse exacte ni une pièce d'identité : la notification ne doit rien
révéler à qui regarde un écran verrouillé.
