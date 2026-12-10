#!/usr/bin/env python3
"""Valide un fichier google-services.json sans jamais en afficher le contenu.

Le fichier ne contient pas de clé privée, mais il identifie le projet Firebase
(identifiants d'application, clé API publique). Rien ne doit être journalisé à
part l'identifiant de projet et les paquets déclarés.

Usage :
    verify-google-services.py <fichier> --package com.godepanne.app
    verify-google-services.py <fichier> --package com.godepanne.app.staging \
        --forbid-project <project_id_de_production>

Sortie : code 0 si le fichier est exploitable, 1 sinon (message sur stderr).
"""

from __future__ import annotations

import argparse
import json
import sys


def fail(message: str) -> None:
    print(f"::error::{message}", file=sys.stderr)
    sys.exit(1)


def main() -> int:
    parser = argparse.ArgumentParser(add_help=True)
    parser.add_argument("path")
    parser.add_argument("--package", required=True, help="paquet Android attendu")
    parser.add_argument(
        "--forbid-project",
        action="append",
        default=[],
        help="identifiant de projet Firebase interdit (ex. celui de production)",
    )
    parser.add_argument(
        "--emit-env",
        metavar="FICHIER",
        help="ajoute FIREBASE_PROJECT_ID=<projet> au fichier (ex. $GITHUB_ENV)",
    )
    args = parser.parse_args()

    try:
        with open(args.path, encoding="utf-8") as handle:
            data = json.load(handle)
    except FileNotFoundError:
        fail(f"{args.path} introuvable.")
    except json.JSONDecodeError as error:
        fail(f"{args.path} n'est pas un JSON valide : {error}.")

    if not isinstance(data, dict):
        fail(f"{args.path} : objet JSON attendu.")

    project = data.get("project_info", {}).get("project_id")
    if not project or not isinstance(project, str):
        fail("google-services.json sans project_info.project_id.")

    clients = data.get("client", [])
    if not isinstance(clients, list) or not clients:
        fail("google-services.json sans entrée client[].")

    packages = [
        client.get("client_info", {}).get("android_client_info", {}).get("package_name")
        for client in clients
        if isinstance(client, dict)
    ]
    packages = [name for name in packages if name]

    if args.package not in packages:
        fail(
            f"google-services.json ne déclare pas le paquet {args.package} "
            f"(paquets trouvés : {', '.join(packages) or 'aucun'})."
        )

    for forbidden in args.forbid_project:
        if project == forbidden:
            fail(
                f"google-services.json pointe sur le projet de production « {project} » : "
                f"un build {args.package} ne doit jamais l'utiliser."
            )

    # Chaque client doit porter une clé d'API : sinon Firebase démarre puis
    # échoue à l'enregistrement FCM, et l'échec n'apparaît qu'à l'exécution.
    for client in clients:
        info = client.get("client_info", {}) if isinstance(client, dict) else {}
        package = info.get("android_client_info", {}).get("package_name")
        if package != args.package:
            continue
        keys = client.get("api_key", [])
        if not keys or not keys[0].get("current_key"):
            fail(f"google-services.json : aucune clé API pour {package}.")

    if args.emit_env:
        with open(args.emit_env, "a", encoding="utf-8") as handle:
            handle.write(f"FIREBASE_PROJECT_ID={project}\n")

    print(
        f"google-services.json validé : projet « {project} », "
        f"paquet {args.package} déclaré."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
