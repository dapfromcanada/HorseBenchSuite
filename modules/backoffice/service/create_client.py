"""Create a business and invite its first Admin (modules/foundation/SPEC.md, "Creating a business").

Our side only: it needs the database's service key, which is read from the environment and is
never an argument, never printed and never written anywhere.

    python modules/backoffice/service/create_client.py --name "Grand River Farriers" \
        --admin-email dana@example.com --admin-name "Dana Whitfield" --plan solo [--json]

Steps, all or nothing:
  1. Supabase Auth admin: CREATE the Admin's sign-in (POST /auth/v1/admin/users). Auth's unique
     email is the check: if the email has ANY sign-in already (another business's pending
     invitee, someone signed up, anyone), it stops here, before any email goes out, and touches
     nothing. Then it sends the invite for THAT new id only
     (link -> <HBS_APP_URL>/set-password?kind=invite). Plain "invite" is never used on its own:
     it re-sends to an existing unconfirmed person (finding #40).
  2. foundation_create_client_rows(...): the business and its Admin's row (code `owner`, invited).
  3. Hosted mode only: backoffice_directory_write add_client, then add_login for the Admin.
If a step fails, what's done is undone (directory login, directory client,
foundation_undo_create_client, then the Auth user this run created; never any other), and it
exits 2 naming the step.

Settings, from the environment only (or the arguments named, which are not secrets):
  HBS_MODE                   "hosted" (writes the directory) or "self-hosted" (no directory at
                             all: a self-hoster's first business). --mode overrides it.
  HBS_APP_URL                the app's http(s) address, no path. --app-url overrides it.
  SUPABASE_URL               the database's API address. https unless 127.0.0.1 / localhost.
  SUPABASE_SERVICE_ROLE_KEY  the service key. Environment only.
  SUPABASE_ANON_KEY          hosted mode only: the database's PUBLIC key, saved in the directory.
Missing or wrong settings: exit 3 before anything is done.

Exit codes (docs/CONTRACTS.md section 6): 0 made; 1 bad input (nothing done); 2 refused or
failed at a step (everything undone, or "left_behind" lists what couldn't be); 3 could not run.
--json prints one result object. Raw Auth or database messages go to stderr only, never into
the result.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

CANT_INVITE = "This email can't be invited. Contact HorseBenchSuite if this is wrong."
EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
LOCAL_HOSTS = {"127.0.0.1", "localhost"}
STEP_WORDS = {
    "auth_invite": "step 1: create the Admin's sign-in and send the invite",
    "create_rows": "step 2: create the business and its Admin",
    "directory": "step 3: add the business and the Admin's sign-in to the directory",
}


class CannotRun(Exception):
    """Exit 3: the settings are missing or wrong, or the database can't be reached."""


class BadInput(Exception):
    """Exit 1: what was asked for isn't valid. Nothing was done."""


class StepFailed(Exception):
    """Exit 2: a step failed or was refused. `message` is ours (safe to show); `detail` is the
    raw message, for stderr only."""

    def __init__(self, step: str, message: str, detail: str = "") -> None:
        super().__init__(message)
        self.step, self.message, self.detail = step, message, detail


def log(text: str) -> None:
    """Raw messages and progress: stderr only."""
    print(f"create_client: {text}", file=sys.stderr)


# ------------------------------------------------------------------ settings

def read_settings(mode_arg: str | None, app_arg: str | None,
                  env: dict[str, str] | os._Environ = os.environ) -> dict[str, str]:
    mode = (mode_arg or env.get("HBS_MODE") or "").strip()
    if mode not in ("hosted", "self-hosted"):
        raise CannotRun('Set the mode: --mode hosted|self-hosted (or HBS_MODE).')
    app = (app_arg or env.get("HBS_APP_URL") or "").strip().rstrip("/")
    parts = urllib.parse.urlsplit(app)
    if parts.scheme not in ("http", "https") or not parts.hostname or parts.path or \
            parts.query or parts.fragment:
        raise CannotRun("Set the app's address: --app-url (or HBS_APP_URL), http(s), no path.")
    api = (env.get("SUPABASE_URL") or "").strip().rstrip("/")
    api_parts = urllib.parse.urlsplit(api)
    if api_parts.scheme not in ("http", "https") or not api_parts.hostname:
        raise CannotRun("SUPABASE_URL must be the database's http(s) API address.")
    if api_parts.scheme != "https" and api_parts.hostname not in LOCAL_HOSTS:
        raise CannotRun("SUPABASE_URL must use https (http only for 127.0.0.1 or localhost).")
    service = (env.get("SUPABASE_SERVICE_ROLE_KEY") or "").strip()
    if not service:
        raise CannotRun("SUPABASE_SERVICE_ROLE_KEY is not set (environment only).")
    settings = {"mode": mode, "app_url": f"{parts.scheme}://{parts.netloc}", "api": api,
                "service": service, "anon": ""}
    if mode == "hosted":
        anon = (env.get("SUPABASE_ANON_KEY") or "").strip()
        if not anon:
            raise CannotRun("Hosted mode needs SUPABASE_ANON_KEY (the public key) for the directory.")
        if anon == service:
            raise CannotRun("SUPABASE_ANON_KEY must be the public key, not the service key.")
        settings["anon"] = anon
    return settings


# ------------------------------------------------------------------ the API

def call(s: dict[str, str], method: str, path: str, body: object = None) -> tuple[int, object]:
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(f"{s['api']}{path}", data=data, method=method, headers={
        "apikey": s["service"], "Authorization": f"Bearer {s['service']}",
        "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            code, raw = resp.status, resp.read()
    except urllib.error.HTTPError as exc:
        code, raw = exc.code, exc.read()
        exc.close()
    except (urllib.error.URLError, OSError) as exc:
        raise CannotRun(f"Can't reach the database at {s['api']}.") from exc
    text = raw.decode("utf-8", "replace")
    try:
        return code, (json.loads(text) if text else None)
    except ValueError:
        return code, text


def rpc(s: dict[str, str], name: str, args: dict) -> tuple[int, object]:
    return call(s, "POST", f"/rest/v1/rpc/{name}", args)


def raw_message(code: int, body: object) -> str:
    if isinstance(body, dict):
        for key in ("message", "msg", "error_description", "error"):
            if body.get(key):
                return f"HTTP {code} {body[key]}"
    return f"HTTP {code} {body!s:.300}"


def has_sign_in(s: dict[str, str], email: str) -> bool:
    """Does this email have an Auth user? If the check itself fails, say yes (refusing is safer)."""
    code, body = call(s, "GET", f"/auth/v1/admin/users?filter={urllib.parse.quote(email)}&per_page=50")
    if code != 200 or not isinstance(body, dict) or not isinstance(body.get("users"), list):
        return True
    return any(str(u.get("email") or "").lower() == email for u in body["users"])


# ------------------------------------------------------------------ input

def check_input(s: dict[str, str], name: str, email: str, admin_name: str, plan: str,
                time_zone: str) -> dict[str, str]:
    name, admin_name, plan, time_zone = (v.strip() for v in (name, admin_name, plan, time_zone))
    email = email.strip().lower()
    if not name or len(name) > 200:
        raise BadInput("Enter the business's name.")
    if not EMAIL.match(email) or len(email) > 254:
        raise BadInput("Enter a valid email address for the Admin.")
    if not admin_name or len(admin_name) > 200:
        raise BadInput("Enter the Admin's full name.")
    code, plans = call(s, "GET", "/rest/v1/plans?select=code")
    if code != 200 or not isinstance(plans, list):
        log(f"reading plans: {raw_message(code, plans)}")
        raise CannotRun("Can't read the plans from the database.")
    codes = sorted(str(p.get("code")) for p in plans)
    if plan not in codes:
        raise BadInput(f"Choose a plan: {', '.join(codes)}.")
    code, ok = rpc(s, "foundation_is_time_zone", {"zone": time_zone})
    if code != 200:
        log(f"checking the time zone: {raw_message(code, ok)}")
        raise CannotRun("Can't check the time zone with the database.")
    if ok is not True:
        raise BadInput("Enter a time zone such as America/Toronto.")
    return {"name": name, "email": email, "admin_name": admin_name, "plan": plan,
            "time_zone": time_zone}


# ------------------------------------------------------------------ the steps

def undo(s: dict[str, str], done: dict[str, object]) -> list[str]:
    """Undo in reverse order. Only what this run made. Returns what could NOT be undone."""
    left: list[str] = []
    if done.get("login"):
        code, body = rpc(s, "backoffice_directory_write",
                         {"action": "remove_login", "args": {"email": done["email"]}})
        if code >= 300:
            log(f"undo directory login: {raw_message(code, body)}")
            left.append("directory login")
    if done.get("directory_client") and "directory login" not in left:
        code, body = rpc(s, "backoffice_directory_write",
                         {"action": "remove_client", "args": {"client_id": done["client_id"]}})
        if code >= 300:
            log(f"undo directory client: {raw_message(code, body)}")
            left.append("directory client")
    elif done.get("directory_client"):
        left.append("directory client")
    rows_ok = True
    if done.get("client_id"):
        code, body = rpc(s, "foundation_undo_create_client", {"client_id": done["client_id"]})
        if code >= 300:
            log(f"undo business: {raw_message(code, body)}")
            left.append("business and Admin rows")
            rows_ok = False
    if done.get("auth_id"):
        # users.id points at the Auth user, so it can go only once the rows are gone.
        if rows_ok:
            code, body = call(s, "DELETE", f"/auth/v1/admin/users/{done['auth_id']}")
            if code >= 300:
                log(f"undo Auth user {done['auth_id']}: {raw_message(code, body)}")
                left.append("Auth user")
        else:
            left.append("Auth user")
    return left


def create(s: dict[str, str], ask: dict[str, str], done: dict[str, object]) -> dict[str, object]:
    email = ask["email"]
    done["email"] = email

    # ---- step 1a: create the sign-in. Fails if the email has any Auth user: stop, touch nothing.
    code, body = call(s, "POST", "/auth/v1/admin/users",
                      {"email": email, "user_metadata": {"full_name": ask["admin_name"]}})
    if code != 200 or not isinstance(body, dict) or not isinstance(body.get("id"), str):
        if code == 422 or has_sign_in(s, email):
            log(f"refused, the email has a sign-in. Auth said: {raw_message(code, body)}")
            raise StepFailed("auth_invite", CANT_INVITE)
        raise StepFailed("auth_invite", "The invite couldn't be sent.", raw_message(code, body))
    done["auth_id"] = auth_id = body["id"]  # ours: the only Auth user this run may undo

    # ---- step 1b: the invite, for the user just made
    redirect = f"{s['app_url']}/set-password?kind=invite"
    code, body = call(s, "POST", f"/auth/v1/invite?redirect_to={urllib.parse.quote(redirect, safe='')}",
                      {"email": email, "data": {"full_name": ask["admin_name"]}})
    if code != 200 or not isinstance(body, dict) or body.get("id") != auth_id:
        raise StepFailed("auth_invite", "The invite couldn't be sent.", raw_message(code, body))

    # ---- step 2: the business and its Admin's row
    code, body = rpc(s, "foundation_create_client_rows", {
        "client_name": ask["name"], "time_zone": ask["time_zone"], "plan_code": ask["plan"],
        "owner_auth_id": auth_id, "owner_email": email, "owner_full_name": ask["admin_name"]})
    if code != 200 or not isinstance(body, str):
        raise StepFailed("create_rows", "The business couldn't be created.", raw_message(code, body))
    done["client_id"] = client_id = body

    # ---- step 3: the directory (hosted only)
    if s["mode"] == "hosted":
        code, body = rpc(s, "backoffice_directory_write", {"action": "add_client", "args": {
            "client_id": client_id, "name": ask["name"], "api_url": s["api"],
            "public_key": s["anon"], "plan_code": ask["plan"], "placement": "own",
            "status": "active"}})
        if code != 200:
            raise StepFailed("directory", "The business couldn't be added to the directory.",
                             raw_message(code, body))
        done["directory_client"] = True
        code, body = rpc(s, "backoffice_directory_write",
                         {"action": "add_login", "args": {"client_id": client_id, "email": email}})
        if code != 200:
            raise StepFailed("directory", "The Admin's sign-in couldn't be added to the directory.",
                             raw_message(code, body))
        done["login"] = True

    return {"client_id": client_id, "admin_user_id": auth_id, "admin_email": email,
            "mode": s["mode"]}


# ------------------------------------------------------------------ main

def run(args: argparse.Namespace) -> dict[str, object]:
    result: dict[str, object] = {"status": "could_not_run", "summary": "", "counts": {},
                                 "problems": [], "step": None}
    done: dict[str, object] = {}
    s: dict[str, str] | None = None
    try:
        s = read_settings(args.mode, args.app_url)
        result["mode"] = s["mode"]
        ask = check_input(s, args.name, args.admin_email, args.admin_name, args.plan,
                          args.time_zone)
        made = create(s, ask, done)
        result.update(made)
        result.update(status="pass", exit=0, counts={"businesses": 1, "admins": 1,
                      "directory_rows": 2 if s["mode"] == "hosted" else 0},
                      summary=f"Created \"{ask['name']}\" ({made['client_id']}); invite sent to "
                              f"its Admin {ask['email']} ({s['mode']}).")
    except BadInput as exc:
        result.update(status="warn", exit=1, step="input", summary=str(exc), problems=[str(exc)])
    except StepFailed as exc:
        if exc.detail:
            log(f"{exc.step} failed: {exc.detail}")
        left = undo(s, done) if s and done.get("auth_id") else []
        words = f"{exc.message} ({STEP_WORDS[exc.step]})"
        if exc.message == CANT_INVITE:
            words = exc.message
        result.update(status="fail", exit=2, step=exc.step, summary=words, problems=[words])
        if left:
            result["left_behind"] = left
            result["problems"] = [words, f"Undo incomplete: {', '.join(left)}."]
            log(f"{exc.step} failed and the undo was incomplete: {', '.join(left)}")
    except CannotRun as exc:
        left = undo(s, done) if s and done.get("auth_id") else []
        result.update(status="could_not_run", exit=3, summary=str(exc), problems=[str(exc)])
        if left:
            result["left_behind"] = left
    except Exception as exc:  # an unhandled error is 3, never 0 (CONTRACTS.md section 6)
        log(f"unexpected error: {exc!r}")
        left = []
        if s and done.get("auth_id"):
            try:
                left = undo(s, done)
            except Exception as again:  # noqa: BLE001
                log(f"undo after an unexpected error failed: {again!r}")
                left = ["unknown: check the Auth user, business and directory"]
        result.update(status="could_not_run", exit=3, summary="Unexpected error (see stderr).",
                      problems=["Unexpected error (see stderr)."])
        if left:
            result["left_behind"] = left
    return result


def parse(argv: list[str] | None) -> argparse.Namespace:
    ap = argparse.ArgumentParser(description="Create a business and invite its first Admin.")
    ap.add_argument("--name", required=True, help="the business's name")
    ap.add_argument("--admin-email", required=True, help="the first Admin's email")
    ap.add_argument("--admin-name", required=True, help="the first Admin's full name")
    ap.add_argument("--plan", required=True, help="plan code, e.g. solo")
    ap.add_argument("--time-zone", default="America/Toronto", help="default America/Toronto")
    ap.add_argument("--mode", choices=("hosted", "self-hosted"), help="default: HBS_MODE")
    ap.add_argument("--app-url", help="the app's address; default: HBS_APP_URL")
    ap.add_argument("--json", action="store_true", help="print one JSON result object only")
    return ap.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    try:
        args = parse(argv)
    except SystemExit as exc:  # argparse: missing or unknown arguments are bad input
        if exc.code in (0, None):
            return 0  # --help
        if "--json" in (sys.argv[1:] if argv is None else argv):
            words = "Missing or unknown arguments (run with --help)."
            print(json.dumps({"status": "warn", "summary": words, "counts": {},
                              "problems": [words], "step": "input"}))
        return 1
    result = run(args)
    code = int(result.pop("exit", 3))
    if args.json:
        print(json.dumps(result))
    else:
        print(f"create_client: {result['status']}: {result['summary']}")
        for p in result["problems"][1:]:
            print(f"  - {p}")
    return code


if __name__ == "__main__":
    sys.exit(main())
