# Audit Go Dépanne — 13 novembre 2026

Projet Supabase `ymrrjhxzuvjpgnjebnnm`, région `eu-west-1`, état sain. Les tests ci-dessous ont été faits sur l’API Supabase, pas sur un téléphone. Les comptes d’audit ont été supprimés. La base est vide.

## Tableau

| Élément | Statut | Résultat |
| --- | --- | --- |
| Authentification | TERMINÉ ET TESTÉ | Inscription e-mail, session immédiate, connexion, mauvais mot de passe, rafraîchissement et profil testés sur Supabase. La déconnexion API répond 204, mais le jeton d’accès reste valable jusqu’à son expiration (1 h). Réinitialisation et SMS : non livrés. |
| Profils | TERMINÉ ET TESTÉ | Création, modification du nom, isolation : un compte ne lit pas le profil de l’autre. |
| Demandes | TERMINÉ ET TESTÉ | Création, refus d’acceptation sans validation, acceptation après validation, statuts jusqu’à terminé, historique, espèces et note. Pas de test sur téléphone. |
| Messagerie | TERMINÉ ET TESTÉ | Envoi, lecture après acceptation, refus avant acceptation et pour un tiers. |
| Realtime | TERMINÉ ET TESTÉ | Abonnement WebSocket accepté. L’insertion d’un message a été reçue en direct. Pas de test application fermée. |
| Storage | TERMINÉ ET TESTÉ | Avatar, photo de panne et KYC téléversés via l’API. Le KYC d’un autre compte est refusé. Une nouvelle photo de panne n’est plus publique. La caméra du téléphone n’a pas été utilisée. |
| Géolocalisation | CONFIGURÉ MAIS NON TESTÉ | Permissions Android et iOS présentes. L’écriture d’une position serveur est acceptée pour le dépanneur et refusée pour un client sur la position d’un autre. GPS et carte non lancés ici. |
| RLS | TERMINÉ ET TESTÉ | Auto-admin, auto-validation, paiement direct, KYC, chat et revenus privés refusés. Un trou `notify_user` a été corrigé et retesté. |
| SasPay | CONFIGURÉ MAIS NON TESTÉ | Les secrets sont présents. Une session de checkout a été créée pendant l’audit, non payée, puis la ligne locale a été effacée. Vérification : `paid: false`. Webhook sans signature : 401. Aucun débit réel. |
| Notifications push | EN ATTENTE | Realtime couvre l’application ouverte. L’envoi application fermée attend `FCM_SERVICE_ACCOUNT_JSON`. Aucune fausse notification n’a été envoyée. |
| Flutter Analyze | CONFIGURÉ MAIS NON TESTÉ | Le binaire Flutter n’est pas sur ce poste. Le workflow n’a pas été lancé : il publierait une release. |
| Flutter Test | CONFIGURÉ MAIS NON TESTÉ | Même raison. Les tests du dépôt n’ont pas été exécutés ici. |
| APK | EN ATTENTE | Version prévue `1.4.0+20261113`, package `com.godepanne.app`. Aucun APK 1.4.0 n’a été construit. L’ancienne clé de signature n’a pas été remplacée. |
| AAB | EN ATTENTE | Le workflow construit maintenant aussi l’AAB. Il n’a pas tourné. |

## Corrections faites

- `notify_user` n’est plus appelable par un client. Un essai réel insérait une notification chez un autre compte. Après révocation, l’appel est refusé.
- Les demandes ouvertes ne sont visibles que par un dépanneur validé. La première version de cette règle bouclait avec la politique des techniciens. Corrigé par une fonction `is_verified_technician`, puis retesté.
- Les photos de panne ne sont plus dans un bucket public. Un fichier créé après le changement n’est pas lisible sans session. L’ancienne URL de test peut rester en cache CDN ; le fichier ne contient aucune donnée personnelle et n’est plus listé.
- Un second paiement numérique est refusé si la mission est déjà réglée en espèces ou payée. Retesté : la fonction répond que l’intervention est déjà réglée, sans créer de nouvelle session.
- L’écran téléphone n’affiche plus le formulaire SMS. Le serveur indique `phone_auth_enabled = false`.
- Table `device_tokens` et fonction `dispatch-push` préparées. Un utilisateur ne peut pas déclencher l’envoi.

## SasPay

Variables lues par le code :

- `SASPAY_API_KEY` : présente dans les secrets. Seul secret marchand exigé par l’API, en-tête `Authorization: Bearer`.
- `SASPAY_WEBHOOK_SECRET` : présent. Signature HMAC de `horodatage.corps`, en-têtes `X-Webhook-Signature` et `X-Webhook-Timestamp`.
- `SASPAY_BASE_URL` : absente, donc le défaut documenté `https://api.saspay.me/api/v1` est utilisé.

Aucune autre variable SasPay n’est lue. Le montant vient de la mission ou des réglages, en XOF. Le réseau vient de SasPay, pas d’une liste inventée. Une URL de retour n’est pas une preuve. `verify-saspay-payment` n’a pas marqué la session non payée comme réussie.

Pour un vrai paiement : terminer une mission, payer depuis l’application, puis vérifier. Ne pas payer une éventuelle session d’audit encore ouverte dans le tableau SasPay.

## Avant de distribuer 1.4.0

1. Lancer le workflow GitHub APK seulement quand vous voulez publier la release. Il fait `flutter analyze`, `flutter test`, l’APK signé et l’AAB. Il échoue si les secrets de signature sont vides. Il n’a pas été lancé ici.
2. Faire un paiement réel sur un téléphone, avec un petit montant, puis contrôler que la mission passe à payé seulement après `SUCCESS`.
3. Brancher un SMTP Supabase si le lien de mot de passe oublié doit partir. Sans SMTP, l’inscription marche parce que la confirmation e-mail est automatique, mais le courriel de réinitialisation ne part pas.
4. Pour le SMS : activer un fournisseur téléphone dans Supabase, puis mettre `phone_auth_enabled` à vrai dans `settings`. Aucune reconstruction n’est nécessaire pour ce drapeau.
5. Pour les notifications application fermée : ajouter `FCM_SERVICE_ACCOUNT_JSON`, remettre le plugin dans une prochaine version avec `google-services.json`, puis créer le webhook Database sur `notifications` vers `dispatch-push`. iOS n’est pas encore envoyé.
6. Vérifier sur un téléphone le GPS, la carte et l’appareil photo. `MAPS_API_KEY` doit être dans les secrets GitHub du workflow.

Aucun code Firebase ne reste dans `lib/`. Le projet Firebase distant n’a pas été supprimé.
