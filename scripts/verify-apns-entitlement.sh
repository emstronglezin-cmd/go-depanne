#!/usr/bin/env bash
# Vérifie l'entitlement APNs réellement signé dans une archive, une IPA ou une
# application construite (Debug, Release, TestFlight…).
#
# Pourquoi : un entitlements posé dans le dépôt ne prouve rien. Ce qui décide de
# la réception des notifications est la valeur **signée** dans le binaire :
#   * « development » → APNs sandbox (builds de test) ;
#   * « production »  → APNs production (App Store / TestFlight).
# Un build de production signé « development » n'envoie rien en production, et
# inversement un build de test signé « production » ne reçoit rien.
#
# Usage :
#   verify-apns-entitlement.sh <ipa|xcodearchive|app> <development|production>
#
# Sortie : 0 si la valeur correspond, 1 sinon. Ne signale jamais de secret.
set -euo pipefail

TARGET="${1:?usage: verify-apns-entitlement.sh <ipa|xcarchive|app> <development|production>}"
EXPECTED="${2:?valeur attendue manquante (development ou production)}"

case "$EXPECTED" in
  development|production) ;;
  *) echo "::error::Valeur attendue invalide : $EXPECTED (development ou production)." >&2; exit 1 ;;
esac

fail() { echo "::error::$*" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
APP=""

if [ -d "$TARGET" ] && [ "${TARGET##*.}" = "app" ]; then
  APP="$TARGET"
elif [ -d "$TARGET" ] && [ "${TARGET##*.}" = "xcarchive" ]; then
  APP="$(find "$TARGET/Products/Applications" -maxdepth 1 -name '*.app' | head -1)"
elif [ -f "$TARGET" ] && [ "${TARGET##*.}" = "ipa" ]; then
  ( cd "$work" && unzip -q "$TARGET" ) || fail "IPA illisible : $TARGET"
  APP="$(find "$work/Payload" -maxdepth 1 -name '*.app' | head -1)"
else
  fail "Cible non reconnue (attendu .app, .xcarchive ou .ipa) : $TARGET"
fi

[ -n "$APP" ] && [ -d "$APP" ] || fail "Application introuvable dans $TARGET."

ENTITLEMENTS="$work/signed.plist"
# codesign lit l'entitlements signé, pas le fichier du dépôt.
codesign -d --entitlements :- "$APP" > "$ENTITLEMENTS" 2>/dev/null \
  || fail "Aucun entitlements signé : le binaire n'est pas signé (ou signature illisible)."

VALUE="$(/usr/libexec/PlistBuddy -c 'Print :aps-environment' "$ENTITLEMENTS" 2>/dev/null || true)"
[ -n "$VALUE" ] || fail "Entitlement aps-environment absent de la signature : la capacité Push Notifications n'est pas active sur l'App ID ou le profil."

if [ "$VALUE" != "$EXPECTED" ]; then
  fail "aps-environment signé = « $VALUE », attendu « $EXPECTED » pour ce type de build."
fi

# Le mode d'arrière-plan reste indispensable pour recevoir une notification
# lorsque l'application est en arrière-plan.
BG="$(/usr/libexec/PlistBuddy -c 'Print :UIBackgroundModes' "$APP/Info.plist" 2>/dev/null || true)"
echo "$BG" | grep -q "remote-notification" \
  || fail "UIBackgroundModes ne contient pas remote-notification dans Info.plist."

echo "Entitlements vérifiés : aps-environment = $VALUE, UIBackgroundModes contient remote-notification."
