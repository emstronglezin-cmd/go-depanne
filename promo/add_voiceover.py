#!/usr/bin/env python3
"""Mixe la voix off Go Dépanne avec la musique et préserve la vidéo MP4."""
from pathlib import Path
import subprocess

import imageio_ffmpeg

ROOT = Path(__file__).resolve().parents[1]
CLIPS = ROOT / "promo/voiceover"
SOURCE = ROOT / "go-depanne.mp4"
OUTPUT = ROOT / "go-depanne-voix-off.mp4"
FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()

# Fichier, début dans la vidéo, accélération naturelle pour rester dans la scène.
CUES = [
    ("01-intro.mp3", 0.12, 1.45),
    ("02-metiers.mp3", 3.65, 1.30),
    ("03-demande.mp3", 8.65, 1.18),
    ("04-confiance.mp3", 13.25, 1.05),
    ("05-chat.mp3", 18.20, 1.22),
    ("06-paiement.mp3", 22.65, 1.35),
    ("07-fin.mp3", 26.55, 1.45),
]


def main():
    for name, _, _ in CUES:
        if not (CLIPS / name).is_file():
            raise FileNotFoundError(CLIPS / name)
    command = [FFMPEG, "-y", "-i", str(SOURCE)]
    for name, _, _ in CUES:
        command += ["-i", str(CLIPS / name)]

    filters = []
    voice_labels = []
    for index, (_, start, tempo) in enumerate(CUES, start=1):
        delay = round(start * 1000)
        label = f"v{index}"
        voice_labels.append(f"[{label}]")
        filters.append(
            f"[{index}:a]atempo={tempo},aresample=48000,"
            f"adelay={delay}|{delay}[{label}]"
        )
    filters.append(
        "".join(voice_labels)
        + f"amix=inputs={len(CUES)}:duration=longest:normalize=0,"
        + "apad,atrim=0:30,loudnorm=I=-16:TP=-1.5:LRA=7,"
        + "aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo,"
        + "asplit=2[voice_mix][voice_sidechain]"
    )
    # La musique reste présente entre les phrases et s'efface sous la narration.
    filters.append("[0:a]aresample=48000,volume=0.55[music]")
    filters.append(
        "[music][voice_sidechain]sidechaincompress="
        "threshold=0.025:ratio=6:attack=15:release=250:makeup=1[ducked]"
    )
    filters.append(
        "[ducked][voice_mix]amix=inputs=2:duration=first:normalize=0,"
        "alimiter=limit=0.95:level=false,atrim=0:30[aout]"
    )
    command += [
        "-filter_complex", ";".join(filters),
        "-map", "0:v:0", "-map", "[aout]",
        "-c:v", "copy", "-c:a", "aac", "-b:a", "192k",
        "-t", "30", "-movflags", "+faststart", "-brand", "mp42",
        str(OUTPUT),
    ]
    subprocess.run(command, check=True)
    print(f"Vidéo avec voix off : {OUTPUT}")


if __name__ == "__main__":
    main()
