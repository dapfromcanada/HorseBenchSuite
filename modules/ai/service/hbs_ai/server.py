"""A small HTTP front for the Ask page (slice o): POST /ask.

    python -m hbs_ai.server [--port 8787]      (run from modules/ai/service)
    python -m hbs_ai.server --fake             (tests only: fixed questions, local database only)

Request:  POST /ask, header `Authorization: Bearer <the person's own sign-in token>`,
          body {"question": "..."}.
Response: 200 with {"status", "message", "sql", "rows", "log_id"}; the message is always words
          a person can read. 400 for a body that isn't JSON with a question.

Standard library only, not FastAPI (overseer, 2026-12-17: no new installs). Listens on 127.0.0.1 unless told
otherwise. Only HBS_AI_APP_URL may call it from a browser (CORS). The key is never in a response.
"""

from __future__ import annotations

import argparse
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from urllib.parse import urlparse

from .ask import Asker, Result, result_json
from .fake_questions import DEMO_QUERIES
from .models import ClaudeModel, FakeModel, Model, ModelFailed
from .settings import LOCAL_HOSTS, Settings, SettingsError, load

MAX_BODY = 8192


def make_handler(asker: Asker, app_url: str = ""):
    class Handler(BaseHTTPRequestHandler):
        server_version = "hbs-ai"
        sys_version = ""

        def log_message(self, fmt: str, *args) -> None:  # no tokens or questions in the log
            print(f"ai service: {self.command} {self.path.split('?')[0]} -> {args[1] if len(args) > 1 else ''}",
                  file=sys.stderr)

        def _cors(self) -> None:
            if app_url and self.headers.get("Origin") == app_url:
                self.send_header("Access-Control-Allow-Origin", app_url)
                self.send_header("Vary", "Origin")
                self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type")
                self.send_header("Access-Control-Allow-Methods", "POST, OPTIONS")

        def _send(self, code: int, body: str) -> None:
            data = body.encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self._cors()
            self.end_headers()
            self.wfile.write(data)

        def do_OPTIONS(self) -> None:
            self.send_response(204)
            self._cors()
            self.end_headers()

        def do_POST(self) -> None:
            if self.path.split("?")[0] != "/ask":
                self._send(404, json.dumps({"message": "Not found."}))
                return
            length = int(self.headers.get("Content-Length") or 0)
            if length <= 0 or length > MAX_BODY:
                self._send(400, result_json(Result("not_asked", "Type a question.")))
                return
            try:
                body = json.loads(self.rfile.read(length).decode("utf-8"))
                question = body.get("question") if isinstance(body, dict) else None
            except (ValueError, UnicodeDecodeError):
                question = None
            if not isinstance(question, str):
                self._send(400, result_json(Result("not_asked", "Type a question.")))
                return
            auth = self.headers.get("Authorization") or ""
            token = auth[7:].strip() if auth.lower().startswith("bearer ") else ""
            self._send(200, result_json(asker.ask(token, question)))

    return Handler


def serve(settings: Settings, model: Model, host: str = "127.0.0.1", port: int = 8787) -> ThreadingHTTPServer:
    return ThreadingHTTPServer((host, port), make_handler(Asker(settings, model), settings.app_url))


def fake_model(settings: Settings) -> Model:
    """The fake model (tests only), and only against a database on this computer: a fake answer
    must never reach a real shop."""
    host = (urlparse(settings.supabase_url).hostname or "").lower()
    if host not in LOCAL_HOSTS:
        raise SettingsError("--fake runs only against a local database (127.0.0.1 or localhost)")
    print("ai service: FAKE MODEL (tests only): fixed questions, no AI", file=sys.stderr)
    return FakeModel(settings.model, DEMO_QUERIES)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="The ai service's HTTP front (POST /ask).")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8787)
    ap.add_argument("--fake", action="store_true",
                    help="tests only: the fake model's fixed questions; refused unless the database is local")
    args = ap.parse_args(argv)
    try:
        settings = load()
        if args.fake:
            model = fake_model(settings)
        else:
            model = ClaudeModel(settings.model, settings.api_key)
    except (SettingsError, ModelFailed) as exc:
        print(f"ai service: can't start: {exc}", file=sys.stderr)
        return 3
    httpd = serve(settings, model, args.host, args.port)
    print(f"ai service: listening on http://{args.host}:{args.port}/ask (model {settings.model})",
          file=sys.stderr)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
