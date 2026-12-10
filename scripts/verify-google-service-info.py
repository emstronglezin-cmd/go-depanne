#!/usr/bin/env python3
"""Valide un fichier GoogleService-Info.plist sans en afficher le contenu.

Contrôle minimal mais suffisant pour éviter une archive iOS « muette » :
présence des clés indispensables à Firebase Messaging et bundle identique à
celui de l'application.

Usage :
    verify-google-service-info.py <fichier.plist> --bundle-id com.godepanne.app
"""

from __future__ import annotations

import argparse
import plistlib
import sys

REQUIRED_KEYS = ("GOOGLE_APP_ID", "GCM_SENDER_ID", "API_KEY", "PROJECT_ID", "BUNDLE_ID")


def fail(message: str) -> None:
    print(f"::error::{message}", file=sys.stderr)
    sys.exit(1)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("path")
    parser.add_argument("--bundle-id", required=True)
    args = parser.parse_args()

    try:
        with open(args.path, "rb") as handle:
            data = plistlib.load(handle)
    except FileNotFoundError:
        fail(f"{args.path} introuvable.")
    except Exception as error:  # plistlib lève des erreurs variées
        fail(f"{args.path} illisible : {error}.")

    if not isinstance(data, dict):
        fail(f"{args.path} : dictionnaire attendu.")

    missing = [key for key in REQUIRED_KEYS if not data.get(key)]
    if missing:
        fail(f"{args.path} : clés manquantes {', '.join(missing)}.")

    if data.get("BUNDLE_ID") != args.bundle_id:
        fail(
            f"GoogleService-Info.plist est lié au bundle « {data.get('BUNDLE_ID')} », "
            f"attendu « {args.bundle_id} »."
        )

    if data.get("IS_GCM_ENABLED") is False:
        fail("GoogleService-Info.plist : IS_GCM_ENABLED vaut false, les notifications sont désactivées.")

    print(
        f"GoogleService-Info.plist validé : projet « {data.get('PROJECT_ID')} », "
        f"bundle {args.bundle_id}."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
