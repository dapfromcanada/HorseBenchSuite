"""Shared helpers for tools that talk to the LOCAL Supabase stack (never a live one).

Used by tools/set_test_passwords.py, tools/set_local_directory.py and tools/check_seed.py.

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

# ------------------------------------------------------------------ the local directory (hosted mode)

DIRECTORY_STATUSES = {"active", "suspended", "closed", "moving"}


def directory_plan(api: str, anon: str, clients: list[dict], users: list[dict]) -> list[tuple[str, dict]]:
    """The backoffice_directory_write calls that make the local directory match the database.

    Phase 0 has one local database, so the default address and every business point at it, with
    its PUBLIC key. One login per users row. Nothing here is ever written to a file.
    """
    require_local(api)
    plan: list[tuple[str, dict]] = [("set_default", {"api_url": api, "public_key": anon})]
    for c in sorted(clients, key=lambda r: r["id"]):
        status = c.get("status") if c.get("status") in DIRECTORY_STATUSES else "active"
        plan.append(("add_client", {"client_id": c["id"], "name": c["name"], "api_url": api,
                                    "public_key": anon, "status": status}))
    for u in sorted(users, key=lambda r: (r["email"] or "").lower()):
        plan.append(("add_login", {"client_id": u["client_id"], "email": u["email"]}))
    return plan


def directory_write(api: str, service: str, action: str, args: dict) -> tuple[int, object]:
    """One call to backoffice_directory_write, as our side (service key), locally only."""
    return call("POST", f"{api}/rest/v1/rpc/backoffice_directory_write", service,
                {"action": action, "args": args})


def _already_there(code: int, body: object) -> bool:
    return code == 409 or (isinstance(body, dict) and body.get("code") == "23505")


def write_local_directory(api: str, anon: str, service: str) -> dict[str, int]:
    """Write the default address, both fake shops and all their logins. Safe to run again:
    an existing business gets its address and status set, an existing login is replaced."""
    require_local(api)
    code, clients = call("GET", f"{api}/rest/v1/clients?select=id,name,status", service)
    if code != 200 or not isinstance(clients, list):
        raise CannotRun(f"reading clients failed: HTTP {code} (did migrations run?)")
    code, users = call("GET", f"{api}/rest/v1/users?select=email,client_id", service)
    if code != 200 or not isinstance(users, list):
        raise CannotRun(f"reading users failed: HTTP {code}")
    if not clients or not users:
        raise CannotRun("no clients or users: run npx supabase db reset first")

    counts = {"default": 0, "clients": 0, "logins": 0}
    for action, args in directory_plan(api, anon, clients, users):
        code, body = directory_write(api, service, action, args)
        if code != 200 and _already_there(code, body):
            if action == "add_client":
                cid = args["client_id"]
                steps = [("set_address", {"client_id": cid, "api_url": api, "public_key": anon}),
                         ("set_status", {"client_id": cid, "status": args["status"]})]
            else:
                steps = [("remove_login", {"email": args["email"]}), (action, args)]
            for again, again_args in steps:
                code, body = directory_write(api, service, again, again_args)
                if code != 200:
                    break
        if code != 200:
            what = args.get("email") or args.get("client_id") or "default address"
            message = body.get("message") if isinstance(body, dict) else body
            raise CannotRun(f"directory {action} for {what} failed: HTTP {code} {message}")
        counts[{"set_default": "default", "add_client": "clients", "add_login": "logins"}[action]] += 1
    return counts


def project_id() -> str:
    """The local stack's project_id, from supabase/config.jsonc: the test slot's copy when
    SUPABASE_WORKDIR is set (tools/run_all.ps1 -Slot), else this folder's. Every `npx supabase`
    call follows SUPABASE_WORKDIR by itself; docker exec must follow it too, or a slot run's
    setup lands in the main database (found 2026-12-12)."""
    import re
    workdir = os.environ.get("SUPABASE_WORKDIR", "").strip()
    config = (Path(workdir) if workdir else ROOT) / "supabase" / "config.jsonc"
    if not config.is_file():
        raise CannotRun(f"{config} not found (SUPABASE_WORKDIR={workdir!r})")
    text = config.read_text(encoding="utf-8")
    m = re.search(r'"project_id"\s*:\s*"([^"]+)"', text)
    if not m:
        raise CannotRun("supabase/config.jsonc has no project_id")
    return m.group(1)


def local_sql(sql: str) -> list[list[str]]:
    """Run SQL as postgres inside the LOCAL database container (docker exec; never a remote
    database). Returns rows as lists of text. For checks that the app roles can't make, such as
    reading the locked `directory` schema."""
    docker = shutil.which("docker")
    if not docker:
        raise CannotRun("docker not found (the local Supabase stack runs in docker)")
    container = f"supabase_db_{project_id()}"
    try:
        done = subprocess.run([docker, "exec", "-i", container, "psql", "-U", "postgres", "-d",
                               "postgres", "-At", "-F", "\t", "-v", "ON_ERROR_STOP=1"],
                              input=sql, capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise CannotRun(f"psql in {container} failed: {exc}") from exc
    if done.returncode != 0:
        raise CannotRun(f"psql in {container} failed: {done.stderr.strip()[:300]}")
    return [line.split("\t") for line in done.stdout.splitlines() if line.strip()]
