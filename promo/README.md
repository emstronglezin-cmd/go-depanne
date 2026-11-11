# Publicité motion design — Go Dépanne

## Livrables

- `Go-Depanne-Motion-Design.mp4` — publicité verticale de 30 secondes, 1080 × 1920, 30 im/s, H.264 + AAC.
- `Go-Depanne-Affiche.jpg` — visuel de couverture au même format.
- `go-depanne-pub-safari.mp4` — version allégée 720 × 1280, H.264 Main + AAC, optimisée pour Safari.
- `go-depanne-pub.zip` — archive contenant la version Safari et l’affiche, pour faciliter le téléchargement sur iPhone et Mac.
- `go-depanne-voix-off.mp4` — à la racine du dépôt : version légère avec narration française, musique stéréo et ducking automatique.
- `VOIX-OFF.md` — script et minutage de la narration.
- `PROMPT-MOTION-DESIGN.md` — prompt réutilisable pour produire d’autres publicités sans les problèmes de livraison rencontrés.
- `render_video.py` — source reproductible des pages, animations et de la bande-son originale.
- `add_voiceover.py` — mixage de la narration avec les séquences conservées dans `voiceover/`.

## Contenu

La publicité suit ce parcours :

1. Promesse de marque : « Une panne ? Respirez. »
2. Page **Accueil** et choix d’un métier.
3. Page **Nouvelle demande** avec description, adresse et budget.
4. Page **Profil** du dépanneur validé Issa Ouédraogo.
5. Pages **Électricité / Détail de la mission** et **Discussion**.
6. Page **Paiement** avec Mobile Money.
7. Appel à télécharger l’application Android.

Les interfaces sont des reproductions fidèles, générées à partir des vraies structures, textes et données de démonstration du projet Flutter. Elles utilisent la palette de `lib/core/theme.dart`, la typographie Outfit et le logo fournis dans `assets/`. Aucune modification n’est apportée au code de l’application.

## Régénérer

Python 3.11 ou plus récent :

```bash
python -m venv .venv
.venv/bin/pip install -r promo/requirements.txt
.venv/bin/python promo/render_video.py --stills
.venv/bin/python promo/render_video.py --video
```

Le binaire FFmpeg est fourni par le paquet Python `imageio-ffmpeg`. Les fichiers intermédiaires sont écrits dans `promo/build/`, ignoré par Git.

## Lecture et téléchargement sur Safari

```bash
python promo/serve_preview.py --port 8080
```

Cette page permet de regarder la vidéo avant de la télécharger. Le serveur prend en charge les requêtes HTTP `Range`, nécessaires à la lecture progressive dans Safari, et fournit un lien MP4 direct avec le nom simple `go-depanne.mp4`.

La musique est synthétisée localement par le script : rythme Afro-pop à 112 BPM, kalimba synthétique, basse, percussions et carillons de marque. Elle ne dépend d’aucune ressource externe.
