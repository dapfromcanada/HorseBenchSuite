"""Shared helpers for tools that talk to the LOCAL Supabase stack (never a live one).

Used by tools/set_test_passwords.py and tools/check_seed.py.

- `api_url_and_keys()` asks `npx supabase status -o json` for the address and keys at run time.
  Keys are only held in memory; nothing here writes them anywhere.
- `require_local(url)` refuses any address that isn't 127.0.0.1 or localhost.
- `test_password()` reads HBS_TEST_PASSWORD from the environment or the repo's `.env`.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent.parent
LOCAL_HOSTS = {"127.0.0.1", "localhost"}


class CannotRun(Exception):
    """The tool can't run (exit 3): no local stack, no .env, or a non-local address."""


def require_local(url: str) -> None:
    host = (urlparse(url).hostname or "").lower()
    if host not in LOCAL_HOSTS:
        raise CannotRun(f"refusing a non-local address ({url!r}): only 127.0.0.1 or localhost")


def supabase_status() -> dict:
    npx = shutil.which("npx")
    if not npx:
        raise CannotRun("npx not found; install Node.js")
    try:
        done = subprocess.run([npx, "--yes", "supabase", "status", "-o", "json"], cwd=ROOT,
                              capture_output=True, text=True, timeout=120)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise CannotRun(f"`npx supabase status` failed: {exc}") from exc
    out = done.stdout.strip()
    start = out.find("{")
    if done.returncode != 0 or start < 0:
        raise CannotRun("the local Supabase stack isn't running (run: npx supabase start)")
    try:
        return json.loads(out[start:])
    except ValueError as exc:
        raise CannotRun(f"can't read `npx supabase status` output: {exc}") from exc


def api_url_and_keys(api_url: str | None = None) -> tuple[str, str, str]:
    """(api_url, anon_key, service_key). A given api_url is checked BEFORE anything else runs."""
    if api_url is not None:
        require_local(api_url)
    status = supabase_status()
    url = api_url or status.get("API_URL", "")
    require_local(url)
    anon, service = status.get("ANON_KEY"), status.get("SERVICE_ROLE_KEY")
    if not anon or not service:
        raise CannotRun("`npx supabase status` gave no ANON_KEY / SERVICE_ROLE_KEY")
    return url.rstrip("/"), anon, service


def read_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    if not path.exists():
        return values
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        name, value = line.split("=", 1)
        values[name.strip()] = value.strip().strip('"').strip("'")
    return values


def test_password() -> str:
    pw = os.environ.get("HBS_TEST_PASSWORD") or read_env_file(ROOT / ".env").get("HBS_TEST_PASSWORD")
    if not pw:
        raise CannotRun("HBS_TEST_PASSWORD is not set: copy .env.example to .env and fill it in")
    if len(pw) < 10:
        raise CannotRun("HBS_TEST_PASSWORD must be 10 characters or more")
    return pw


def call(method: str, url: str, key: str, body: dict | None = None,
         bearer: str | None = None) -> tuple[int, object]:
    """One HTTP call to the local API. Returns (status code, parsed JSON or text)."""
    require_local(url)
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers={
        "apikey": key,
        "Authorization": f"Bearer {bearer or key}",
        "Content-Type": "application/json",
    })
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            code, raw = resp.status, resp.read()
    except urllib.error.HTTPError as exc:
        code, raw = exc.code, exc.read()
    except (urllib.error.URLError, OSError) as exc:
        raise CannotRun(f"can't reach {url}: {exc}") from exc
    text = raw.decode("utf-8", "replace")
    try:
        return code, json.loads(text) if text else None
    except ValueError:
        return code, text


def list_auth_users(api: str, service: str) -> list[dict]:
    users: list[dict] = []
    page = 1
    while True:
        code, body = call("GET", f"{api}/auth/v1/admin/users?page={page}&per_page=200",
                          service)
        if code != 200 or not isinstance(body, dict):
            raise CannotRun(f"listing auth users failed: HTTP {code}")
        batch = body.get("users", [])
        users.extend(batch)
        if len(batch) < 200:
            return users
        page += 1
