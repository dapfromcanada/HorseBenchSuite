"""A small HTTP front for the Add manual form: POST /convert.

    python -m hbs_manuals.server [--port 8788]          (run from modules/manuals/service)
    python -m hbs_manuals.server --pending              read every manual still processing, then stop

Request:  POST /convert, header `Authorization: Bearer <the person's own sign-in token>`,
          body {"manual_id": "<uuid>"}. Sent by the form after the file is uploaded.
Response: 200 {"status": "ready" | "failed" | "processing", "message": words to show, "pages": n}
          401 not signed in; 404 not their business's manual (the wall: "That manual isn't there.");
          400 a body that isn't JSON with a manual_id; 503 the database can't be reached.

The person's token only finds the manual (row rules: their own business only). Downloading the
file and saving the pages use the service key. A manual already read gives its current status.
Standard library only. Listens on 127.0.0.1 unless told otherwise. Only HBS_MANUALS_APP_URL (or
HBS_AI_APP_URL) may call it from a browser (CORS). Keys and tokens never reach a response or log.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from . import words
from .api import Api, ApiError
from .convert import convert
from .settings import SettingsError, load

MAX_BODY = 4096
UUID = re.compile(r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")
_one_at_a_time: dict[str, threading.Lock] = {}
_locks_guard = threading.Lock()


def read_manual(api: Api, manual_id: str, file_path: str) -> dict:
    """Download, read and save one processing manual (our side). Returns the response body."""
    with _locks_guard:
        lock = _one_at_a_time.setdefault(manual_id, threading.Lock())
    with lock:
        data = api.download(file_path)
        if data is None:
            api.rpc_as_service("manuals_mark_failed", {"manual_id": manual_id, "reason": words.NO_FILE})
            return {"status": "failed", "message": words.NO_FILE, "pages": 0}
        r = convert(data)
        if r.status == "ready" or r.reason == words.SCANNED:
            # The database applies the scanned rule itself when every page is blank.
            status = api.rpc_as_service("manuals_save_pages", {"manual_id": manual_id, "pages": r.pages})
        else:
            api.rpc_as_service("manuals_mark_failed", {"manual_id": manual_id, "reason": r.reason})
            status = "failed"
        if status == "ready":
            return {"status": "ready", "message": words.READY, "pages": len(r.pages)}
        return {"status": "failed", "message": r.reason or words.SCANNED, "pages": 0}


def handle_convert(api: Api, token: str, body: dict) -> tuple[int, dict]:
    manual_id = str(body.get("manual_id") or "")
    if not UUID.match(manual_id):
        return 400, {"status": "error", "message": words.MISSING, "pages": 0}
    if not token or api.person_id(token) is None:
        return 401, {"status": "error", "message": words.SIGN_IN, "pages": 0}
    m = api.manual_as_person(token, manual_id)
    if m is None:
        return 404, {"status": "error", "message": words.MISSING, "pages": 0}
    if m.get("status") != "processing":
        message = words.READY if m.get("status") == "ready" else (m.get("failed_reason") or "")
        return 200, {"status": m.get("status"), "message": message, "pages": m.get("pages") or 0}
    try:
        return 200, read_manual(api, manual_id, str(m.get("file_path")))
    except ApiError as e:
        if e.code == "23514":  # read by another call in the meantime
            m = api.manual_as_person(token, manual_id) or {}
            message = words.READY if m.get("status") == "ready" else (m.get("failed_reason") or "")
            return 200, {"status": m.get("status", "processing"), "message": message, "pages": m.get("pages") or 0}
        raise


def make_handler(api: Api, app_url: str = ""):
    class Handler(BaseHTTPRequestHandler):
        server_version = "hbs-manuals"
        sys_version = ""

        def log_message(self, fmt: str, *args) -> None:  # no tokens or ids in the log
            print(f"manuals service: {self.command} {self.path.split('?')[0]} -> {args[1] if len(args) > 1 else ''}",
                  file=sys.stderr)

        def _cors(self) -> None:
            if app_url and self.headers.get("Origin") == app_url:
                self.send_header("Access-Control-Allow-Origin", app_url)
                self.send_header("Vary", "Origin")
                self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type")
                self.send_header("Access-Control-Allow-Methods", "POST, OPTIONS")

        def _send(self, code: int, body: dict) -> None:
            data = json.dumps(body).encode("utf-8")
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
            if self.path.split("?")[0] != "/convert":
                self._send(404, {"status": "error", "message": "Not here.", "pages": 0})
                return
            # Missing, negative or not a number: refused, never read (audit E14: rfile.read(-1)
            # waited until the caller hung up).
            given = (self.headers.get("Content-Length") or "").strip()
            length = int(given) if given.isdigit() else -1
            if length < 1 or length > MAX_BODY:
                self.close_connection = True
                self._send(400, {"status": "error", "message": words.MISSING, "pages": 0})
                return
            try:
                body = json.loads(self.rfile.read(length) or b"{}")
            except ValueError:
                body = None
            if not isinstance(body, dict):
                self._send(400, {"status": "error", "message": words.MISSING, "pages": 0})
                return
            auth = self.headers.get("Authorization") or ""
            token = auth[7:].strip() if auth.lower().startswith("bearer ") else ""
            try:
                code, out = handle_convert(api, token, body)
            except ApiError:
                code, out = 503, {"status": "error", "message": words.NOT_WORKING, "pages": 0}
            except Exception:  # never a stack trace to the browser
                code, out = 500, {"status": "error", "message": words.NOT_WORKING, "pages": 0}
            self._send(code, out)

    return Handler


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="The manuals converter's HTTP front.")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8788)
    parser.add_argument("--pending", action="store_true", help="read every processing manual, then stop")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)
    try:
        settings = load()
    except SettingsError as exc:
        print(f"could not run: {exc}", file=sys.stderr)
        return 3
    api = Api(settings)
    if args.pending:
        done = {"ready": 0, "failed": 0}
        try:
            for m in api.processing_as_service():
                out = read_manual(api, m["id"], m["file_path"])
                done["ready" if out["status"] == "ready" else "failed"] += 1
        except ApiError as exc:
            print(f"could not run: {exc.code or exc.status}", file=sys.stderr)
            return 3
        summary = {"status": "pass" if not done["failed"] else "warn",
                   "summary": f"{done['ready']} ready, {done['failed']} failed", "counts": done, "problems": []}
        print(json.dumps(summary) if args.json else summary["summary"])
        return 0 if not done["failed"] else 1
    server = ThreadingHTTPServer((args.host, args.port), make_handler(api, settings.app_url))
    print(f"manuals service on http://{args.host}:{args.port}", file=sys.stderr)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except SystemExit:
        raise
    except BaseException as exc:
        print(f"could not run: {type(exc).__name__}", file=sys.stderr)
        sys.exit(3)
