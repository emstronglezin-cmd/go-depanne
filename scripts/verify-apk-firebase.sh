#!/usr/bin/env bash
# Vérifie qu'un APK contient réellement Firebase et le canal de notifications.
#
# Un build « qui compile » ne prouve rien : si le plugin Google Services n'a pas
# été appliqué, l'APK est produit sans FirebaseInitProvider ni chaîne Firebase,
# et aucune notification push n'arrivera jamais. Ce script lit le manifeste
# **fusionné** et la table des ressources de l'APK produit.
#
# Usage : verify-apk-firebase.sh <apk> <paquet-attendu> [<canal>]
# Sortie : 0 si tout est présent, 1 sinon. Aucun secret affiché.
set -euo pipefail

APK="${1:?usage: verify-apk-firebase.sh <apk> <paquet-attendu> [<canal>]}"
PACKAGE="${2:?paquet attendu manquant}"
CHANNEL="${3:-missions}"

fail() { echo "::error::$*" >&2; exit 1; }

[ -f "$APK" ] || fail "APK introuvable : $APK"

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [ -n "$SDK" ]; then
  AAPT2="$(find "$SDK/build-tools" -maxdepth 2 -type f -name aapt2 2>/dev/null | sort -V | tail -1 || true)"
  AAPT="$(find "$SDK/build-tools" -maxdepth 2 -type f -name aapt 2>/dev/null | sort -V | tail -1 || true)"
fi
AAPT2="${AAPT2:-$(command -v aapt2 || true)}"
AAPT="${AAPT:-$(command -v aapt || true)}"
[ -n "$AAPT2" ] || [ -n "$AAPT" ] || fail "aapt/aapt2 introuvable : installez les build-tools Android."

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# 1. Manifeste fusionné + table des ressources.
if [ -n "$AAPT2" ]; then
  "$AAPT2" dump badging "$APK" > "$work/badging.txt" 2>/dev/null || true
  "$AAPT2" dump resources "$APK" > "$work/resources.txt" 2>/dev/null || true
  "$AAPT2" dump xmltree --file AndroidManifest.xml "$APK" > "$work/manifest.xml" 2>/dev/null || true
else
  "$AAPT" dump badging "$APK" > "$work/badging.txt" 2>/dev/null || true
  "$AAPT" dump --values resources "$APK" > "$work/resources.txt" 2>/dev/null || true
  "$AAPT" dump xmltree "$APK" AndroidManifest.xml > "$work/manifest.xml" 2>/dev/null || true
fi
[ -s "$work/manifest.xml" ] || fail "Manifeste illisible dans $APK."

# 2. Paquet réellement compilé.
grep -q "package: name='$PACKAGE'" "$work/badging.txt" \
  || fail "L'APK ne porte pas le paquet attendu $PACKAGE."

manifest() { cat "$work/manifest.xml"; }

# 3. Firebase présent : fournisseur d'initialisation + ressources du plugin.
manifest | grep -q "com.google.firebase.provider.FirebaseInitProvider" \
  || fail "FirebaseInitProvider absent de l'APK : google-services.json n'a pas été appliqué au build."
manifest | grep -q "com.google.firebase.components.ComponentDiscoveryService" \
  || fail "ComponentDiscoveryService absent : l'APK ne contient pas Firebase."
grep -qi "google_app_id" "$work/resources.txt" \
  || fail "Ressource google_app_id absente : Firebase ne peut pas démarrer sur cet APK."
# Le service de messagerie doit être déclaré par le plugin firebase_messaging.
manifest | grep -q "com.google.firebase.MESSAGING_EVENT" \
  || fail "Aucun service MESSAGING_EVENT : firebase_messaging n'est pas embarqué."

# 4. Notifications : permission runtime + canal par défaut.
manifest | grep -q "android.permission.POST_NOTIFICATIONS" \
  || fail "POST_NOTIFICATIONS absente du manifeste final."
grep -q "$CHANNEL" "$work/manifest.xml" "$work/resources.txt" 2>/dev/null \
  || fail "Canal de notification « $CHANNEL » absent du manifeste final."

echo "APK vérifié : paquet $PACKAGE, Firebase initialisé, POST_NOTIFICATIONS et canal « $CHANNEL » présents."
