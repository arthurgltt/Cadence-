#!/usr/bin/env python3
"""Restaure l'icône Cadence depuis sa forme texte versionnée.

L'icône PNG binaire est stockée en base64 dans
`Resources/AppIcon.png.b64` pour garder le dépôt 100 % UTF-8
(compatible avec un export texte). Ce script la décode vers
`Resources/AppIcon.png`, chemin attendu par `xtool.yml` et
utilisable dans un catalogue d'assets Xcode. Le PNG restauré
est un artefact local, ignoré par Git.

Usage :
    python3 Tools/restore-app-icon.py
"""

import base64
import binascii
import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "Resources", "AppIcon.png.b64")
DESTINATION = os.path.join(ROOT, "Resources", "AppIcon.png")
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def main() -> int:
    if not os.path.exists(SOURCE):
        print(f"Introuvable : {SOURCE}", file=sys.stderr)
        return 1
    with open(SOURCE, "r", encoding="utf-8") as handle:
        encoded = "".join(handle.read().split())
    try:
        payload = base64.b64decode(encoded, validate=True)
    except (binascii.Error, ValueError) as error:
        print(f"Base64 invalide dans {SOURCE} : {error}", file=sys.stderr)
        return 1
    if not payload.startswith(PNG_SIGNATURE):
        print("Le contenu décodé n'est pas un PNG.", file=sys.stderr)
        return 1
    with open(DESTINATION, "wb") as handle:
        handle.write(payload)
    digest = hashlib.sha256(payload).hexdigest()
    print(f"Icône restaurée : {DESTINATION}")
    print(f"  {len(payload)} octets, SHA-256 {digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
