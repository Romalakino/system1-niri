#!/usr/bin/env python3
"""Принимает JSON от Spicetify-расширения и кладёт файлы для плагина.

/lyrics   — текст трека (color-lyrics) со слогами;
/playback — позиция из Spicetify.Player.getProgress() ~10 раз в секунду,
            чтобы остров шёл 1:1 с часами самого Spotify.
"""
import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer

CACHE = os.path.expanduser(
    "~/.local/state/noctalia/plugins/data/vlad-dev/spotify-island/cache"
)
OUT_LYRICS = os.path.join(CACHE, "spotify-lyrics.json")
OUT_PLAYBACK = os.path.join(CACHE, "spotify-playback.json")
PORT = 8770


def write_atomic(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False)
    os.replace(tmp, path)


class Handler(BaseHTTPRequestHandler):
    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Access-Control-Allow-Private-Network", "true")

    def do_OPTIONS(self):  # noqa: N802
        self.send_response(204)
        self._cors()
        self.end_headers()

    def do_POST(self):  # noqa: N802
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length)
        try:
            data = json.loads(body)
            if not isinstance(data, dict) or "id" not in data:
                raise ValueError("bad payload")
        except Exception:
            self.send_response(400)
            self._cors()
            self.end_headers()
            return

        if self.path.startswith("/playback"):
            if "position" in data:
                write_atomic(OUT_PLAYBACK, data)
        else:
            print("lyrics from bridge:", data.get("id"),
                  len(data.get("lines") or []), "lines", flush=True)
            write_atomic(OUT_LYRICS, data)

        self.send_response(204)
        self._cors()
        self.end_headers()

    def log_message(self, *args):  # тихий лог
        pass


if __name__ == "__main__":
    HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
