#!/usr/bin/env python3
"""Serveur de prévisualisation et téléchargement Safari, avec requêtes HTTP Range."""
from __future__ import annotations

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent
VIDEO = ROOT / "go-depanne-pub-safari.mp4"


class Handler(BaseHTTPRequestHandler):
    server_version = "GoDepannePreview/1.0"

    def log_message(self, fmt, *args):
        print(f"{self.client_address[0]} — {fmt % args}", flush=True)

    def end_headers(self):
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cache-Control", "public, max-age=3600")
        super().end_headers()

    def do_HEAD(self):
        self.handle_request(body=False)

    def do_GET(self):
        self.handle_request(body=True)

    def handle_request(self, body: bool):
        path = self.path.split("?", 1)[0]
        if path in ("/video/go-depanne.mp4", "/download/go-depanne.mp4"):
            return self.send_file(VIDEO, "video/mp4", body, attachment=path.startswith("/download/"))
        if path == "/poster.jpg":
            return self.send_file(ROOT / "Go-Depanne-Affiche.jpg", "image/jpeg", body)
        if path == "/logo.png":
            return self.send_file(ROOT.parent / "assets/brand/logo.png", "image/png", body)
        if path in ("/", "/index.html"):
            return self.send_file(ROOT / "preview.html", "text/html; charset=utf-8", body)
        self.send_error(404, "Fichier introuvable")

    def send_file(self, path: Path, content_type: str, body: bool, attachment=False):
        if not path.is_file():
            self.send_error(404, "Fichier introuvable")
            return
        size = path.stat().st_size
        start, end = 0, size - 1
        status = 200
        range_header = self.headers.get("Range")
        if range_header:
            match = re.fullmatch(r"bytes=(\d*)-(\d*)", range_header.strip())
            if not match:
                self.send_error(400, "Plage invalide")
                return
            first, last = match.groups()
            if not first and last:
                length = min(int(last), size)
                start = size - length
            else:
                start = int(first or 0)
                end = int(last) if last else size - 1
            end = min(end, size - 1)
            if start > end or start >= size:
                self.send_response(416)
                self.send_header("Content-Range", f"bytes */{size}")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            status = 206
        length = end - start + 1
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(length))
        if status == 206:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        if attachment:
            self.send_header("Content-Disposition", 'attachment; filename="go-depanne.mp4"')
        self.end_headers()
        if not body:
            return
        with path.open("rb") as source:
            source.seek(start)
            remaining = length
            while remaining:
                chunk = source.read(min(256 * 1024, remaining))
                if not chunk:
                    break
                try:
                    self.wfile.write(chunk)
                except (BrokenPipeError, ConnectionResetError):
                    break
                remaining -= len(chunk)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8080)
    args = parser.parse_args()
    server = ThreadingHTTPServer(("0.0.0.0", args.port), Handler)
    print(f"Lecteur Go Dépanne disponible sur le port {args.port}", flush=True)
    print(f"Vidéo : {VIDEO.name} — {VIDEO.stat().st_size / 1_000_000:.1f} Mo", flush=True)
    server.serve_forever()
