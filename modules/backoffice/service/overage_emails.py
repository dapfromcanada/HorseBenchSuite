"""Email our side about each shop that went over its plan (slice 5.10, backoffice SPEC.md).

Foundation writes one `public.foundation_plan_overages` row each time a save leaves a shop over
its plan's people limit (an invite, or Turn back on). This sends one email to us for every row
whose `emailed_at` is still empty, oldest first, then sets `emailed_at`. It runs on our side on a
schedule; it is never part of an invite, so an invite never waits for it or fails because of it.

    python modules/backoffice/service/overage_emails.py [--json] [--tries 2]

- Rows are CLAIMED first, in one atomic call (foundation_claim_overages: FOR UPDATE SKIP
  LOCKED, stamps email_claimed_at). Two runs at once never get the same row, so it is emailed
  once. A claim older than 10 minutes (a run that died) may be taken again.
- A row is marked emailed only AFTER its email went out. An email that fails is tried again
  (`--tries` times in this run) and, if it still fails, stays unsent and its claim is given
  back at the end of the run, so the next run tries it at once.
- If the mark itself fails after a good send, the row stays unsent and claimed; a run after
  10 minutes sends it again: a second email is better than a missed one.
- Never sends twice in one run, and never re-sends a row that is already marked.

Settings, environment only (never in code or Git):
  SUPABASE_URL               the database's API address (https unless 127.0.0.1 / localhost)
  SUPABASE_SERVICE_ROLE_KEY  the service key (claims the rows, sets emailed_at)
  HBS_OVERAGE_EMAIL_TO       our address that gets the emails
  HBS_SMTP_HOST, HBS_SMTP_PORT (587), HBS_SMTP_USER, HBS_SMTP_PASSWORD, HBS_SMTP_FROM,
  HBS_SMTP_TLS ("starttls" default, "ssl", or "none" for 127.0.0.1 / localhost only)
The mail server is only contacted when there is something to send.

Exit codes (docs/CONTRACTS.md section 6): 0 every unsent row is now emailed (or there were
none); 2 at least one row is still unsent (named in `problems`, tried again next run);
3 could not run (settings, database). --json prints one result object. Raw server messages go
to stderr only; keys and passwords are never printed.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import smtplib
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from email.message import EmailMessage
from typing import Callable, Protocol

LOCAL_HOSTS = {"127.0.0.1", "localhost"}
EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
UUID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")


class CannotRun(Exception):
    """Exit 3: settings missing or wrong, or the database can't be read."""


class SendFailed(Exception):
    """The mailer couldn't send one email. Its text is ours; raw detail goes to stderr."""


class Mailer(Protocol):
    def send(self, message: EmailMessage) -> None: ...


def log(text: str) -> None:
    print(f"overage_emails: {text}", file=sys.stderr)


# ------------------------------------------------------------------ settings

def _http_address(value: str, name: str) -> str:
    value = value.strip().rstrip("/")
    parts = urllib.parse.urlsplit(value)
    if parts.scheme not in ("http", "https") or not parts.hostname:
        raise CannotRun(f"{name} must be an http(s) address.")
    if parts.scheme != "https" and parts.hostname not in LOCAL_HOSTS:
        raise CannotRun(f"{name} must use https (http only for 127.0.0.1 or localhost).")
    return value


def read_settings(env=os.environ, need_smtp: bool = True) -> dict[str, str]:  # noqa: ANN001
    api = _http_address(env.get("SUPABASE_URL") or "", "SUPABASE_URL")
    service = (env.get("SUPABASE_SERVICE_ROLE_KEY") or "").strip()
    if not service:
        raise CannotRun("SUPABASE_SERVICE_ROLE_KEY is not set (environment only).")
    to = (env.get("HBS_OVERAGE_EMAIL_TO") or "").strip()
    if not EMAIL.match(to):
        raise CannotRun("HBS_OVERAGE_EMAIL_TO must be our email address (environment only).")
    s = {"api": api, "service": service, "to": to}
    if need_smtp:
        host = (env.get("HBS_SMTP_HOST") or "").strip()
        sender = (env.get("HBS_SMTP_FROM") or "").strip()
        tls = (env.get("HBS_SMTP_TLS") or "starttls").strip().lower()
        port = (env.get("HBS_SMTP_PORT") or "587").strip()
        if not host:
            raise CannotRun("HBS_SMTP_HOST is not set.")
        if not EMAIL.match(sender):
            raise CannotRun("HBS_SMTP_FROM must be the email address we send from.")
        if tls not in ("starttls", "ssl", "none"):
            raise CannotRun('HBS_SMTP_TLS must be "starttls", "ssl" or "none".')
        if tls == "none" and host not in LOCAL_HOSTS:
            raise CannotRun('HBS_SMTP_TLS "none" is only for 127.0.0.1 or localhost.')
        if not port.isdigit() or not 0 < int(port) < 65536:
            raise CannotRun("HBS_SMTP_PORT must be a port number.")
        s.update(smtp_host=host, smtp_port=port, smtp_tls=tls, smtp_from=sender,
                 smtp_user=(env.get("HBS_SMTP_USER") or "").strip(),
                 smtp_password=env.get("HBS_SMTP_PASSWORD") or "")
    return s


class SmtpMailer:
    """The real mailer. Connects once, on the first email, and stays connected for the run."""

    def __init__(self, s: dict[str, str]) -> None:
        self.s = s
        self.conn: smtplib.SMTP | None = None

    def _connect(self) -> smtplib.SMTP:
        s = self.s
        if s["smtp_tls"] == "ssl":
            conn: smtplib.SMTP = smtplib.SMTP_SSL(s["smtp_host"], int(s["smtp_port"]), timeout=30,
                                                  context=ssl.create_default_context())
        else:
            conn = smtplib.SMTP(s["smtp_host"], int(s["smtp_port"]), timeout=30)
            if s["smtp_tls"] == "starttls":
                conn.starttls(context=ssl.create_default_context())
        if s["smtp_user"]:
            conn.login(s["smtp_user"], s["smtp_password"])
        return conn

    def send(self, message: EmailMessage) -> None:
        try:
            if self.conn is None:
                self.conn = self._connect()
            self.conn.send_message(message)
        except (smtplib.SMTPException, OSError) as exc:
            log(f"mail server: {exc!r}")
            self.close()
            raise SendFailed("The mail server didn't take the email.") from exc

    def close(self) -> None:
        if self.conn is not None:
            try:
                self.conn.quit()
            except (smtplib.SMTPException, OSError):
                pass
            self.conn = None


# ------------------------------------------------------------------ the database

def call(s: dict[str, str], method: str, path: str, body: object = None,
         prefer: str = "") -> tuple[int, object]:
    headers = {"apikey": s["service"], "Authorization": f"Bearer {s['service']}",
               "Content-Type": "application/json"}
    if prefer:
        headers["Prefer"] = prefer
    req = urllib.request.Request(f"{s['api']}{path}", method=method, headers=headers,
                                 data=json.dumps(body).encode() if body is not None else None)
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


def read_list(s: dict[str, str], path: str, what: str) -> list[dict]:
    code, body = call(s, "GET", path)
    if code != 200 or not isinstance(body, list):
        log(f"reading {what}: HTTP {code} {str(body)[:300]}")
        raise CannotRun(f"Can't read {what} from the database.")
    return body


def in_list(ids: set[str]) -> str:
    good = sorted(i for i in ids if isinstance(i, str) and UUID.match(i))
    return "in.(" + ",".join(good) + ")"


CLAIM_BATCH = 500  # foundation_claim_overages takes 1 to 500


def claim(s: dict[str, str], limit: int = CLAIM_BATCH) -> list[dict]:
    """Claim up to `limit` unsent rows in one atomic call (foundation_claim_overages, FOR UPDATE
    SKIP LOCKED): rows another run holds (claimed under 10 minutes ago) are never returned."""
    code, body = call(s, "POST", "/rest/v1/rpc/foundation_claim_overages", {"p_limit": limit})
    if code != 200 or not isinstance(body, list):
        log(f"claiming overage rows: HTTP {code} {str(body)[:300]}")
        raise CannotRun("Can't claim the overage rows from the database.")
    return body


def add_names(s: dict[str, str], rows: list[dict]) -> list[dict]:
    """The shop and the people each row names."""
    if not rows:
        return []
    shops = {c["id"]: c for c in read_list(
        s, f"/rest/v1/clients?select=id,name,plan_code,time_zone"
           f"&id={in_list({r['client_id'] for r in rows})}", "the shops")}
    people_ids = {r.get("person_id") for r in rows} | {r.get("by_user_id") for r in rows}
    people_ids.discard(None)
    people = {}
    if people_ids:
        people = {u["id"]: u for u in read_list(
            s, f"/rest/v1/users?select=id,full_name,email,role,status&id={in_list(people_ids)}",
            "the people")}
    for r in rows:
        r["shop"] = shops.get(r["client_id"])
        r["person"] = people.get(r.get("person_id"))
        r["by"] = people.get(r.get("by_user_id"))
    return rows


def mark_emailed(s: dict[str, str], row_id: str) -> bool:
    """Set emailed_at on one row that is still unsent. True if this run marked it."""
    code, body = call(s, "PATCH",
                      f"/rest/v1/foundation_plan_overages?id=eq.{row_id}&emailed_at=is.null",
                      {"emailed_at": datetime.now(timezone.utc).isoformat()},
                      prefer="return=representation")
    if code != 200 or not isinstance(body, list):
        log(f"marking {row_id} emailed: HTTP {code} {str(body)[:300]}")
        return False
    return len(body) == 1


def release(s: dict[str, str], row: dict) -> None:
    """Give back the claim on a row whose email failed, so the next run tries it at once.
    Only our own claim on a still-unsent row: a newer claim by another run is left alone.
    If this fails, the claim simply runs out after 10 minutes."""
    stamp = urllib.parse.quote(str(row.get("email_claimed_at") or ""), safe="")
    code, body = call(s, "PATCH",
                      f"/rest/v1/foundation_plan_overages?id=eq.{row['id']}&emailed_at=is.null"
                      f"&email_claimed_at=eq.{stamp}", {"email_claimed_at": None})
    if code not in (200, 204):
        log(f"releasing the claim on {row['id']}: HTTP {code} {str(body)[:300]}")


# ------------------------------------------------------------------ the email

def when(at: str, zone: str | None) -> str:
    moment = datetime.fromisoformat(at.replace("Z", "+00:00"))
    utc = moment.astimezone(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    try:
        from zoneinfo import ZoneInfo
        local = moment.astimezone(ZoneInfo(zone or "UTC")).strftime("%Y-%m-%d %H:%M")
        return f"{local} {zone} ({utc})"
    except Exception:  # noqa: BLE001 - no time zone data: UTC is still right
        return utc


def describe(person: dict | None, missing: str) -> str:
    if not person:
        return missing
    return f"{person.get('full_name') or '(no name)'} <{person.get('email') or '?'}>"


def build_email(s: dict[str, str], row: dict) -> EmailMessage:
    shop = row.get("shop") or {}
    name = shop.get("name") or "(shop not found)"
    over = row["people_count"] - row["plan_max_people"]
    msg = EmailMessage()
    msg["To"] = s["to"]
    msg["From"] = s.get("smtp_from") or s["to"]
    msg["Subject"] = (f"Over plan: {name} has {row['people_count']} people, "
                      f"plan allows {row['plan_max_people']}")
    msg["X-HBS-Overage-Id"] = row["id"]
    msg.set_content("\n".join([
        f"{name} went over its plan's people limit.",
        "",
        f"Shop:          {name} ({row['client_id']})",
        f"Plan limit:    {row['plan_max_people']} people at the time (plan now: {shop.get('plan_code') or '?'})",
        f"People now:    {row['people_count']} (active or invited), {over} over",
        f"Person added:  {describe(row.get('person'), 'no longer in the shop (invite cancelled)')}",
        f"Done by:       {describe(row.get('by'), 'HorseBenchSuite (our own tool)' if not row.get('by_user_id') else 'no longer in the shop')}",
        f"When:          {when(row['at'], shop.get('time_zone'))}",
        f"Overage id:    {row['id']}",
        "",
        "The save went through and the shop's Admin was told we'll contact them.",
        "Contact the shop about a bigger plan.",
    ]) + "\n")
    return msg


# ------------------------------------------------------------------ main

def send_all(s: dict[str, str], mailer: Mailer, tries: int = 2) -> dict[str, object]:
    rows: list[dict] = []
    sent, failed, unmarked = [], [], []
    to_release: list[dict] = []
    try:
        while True:
            batch = add_names(s, claim(s, CLAIM_BATCH))
            rows += batch
            for row in batch:
                message = build_email(s, row)
                for attempt in range(1, tries + 1):
                    try:
                        mailer.send(message)
                        break
                    except SendFailed as exc:
                        log(f"row {row['id']}: try {attempt} of {tries}: {exc}")
                else:
                    failed.append(row["id"])
                    to_release.append(row)
                    continue
                if mark_emailed(s, row["id"]):
                    sent.append(row["id"])
                else:
                    unmarked.append(row["id"])
            if len(batch) < CLAIM_BATCH:
                break
    finally:
        # Released only at the end, so this run never claims its own failures again.
        for row in to_release:
            release(s, row)
    problems = [f"Email for overage {i} failed; it stays unsent and is tried next run." for i in failed]
    problems += [f"Overage {i} was emailed but couldn't be marked; the next run may email it again."
                 for i in unmarked]
    return {"found": len(rows), "sent": sent, "failed": failed, "unmarked": unmarked,
            "problems": problems}


def run(argv: list[str] | None, env=os.environ,  # noqa: ANN001
        make_mailer: Callable[[dict[str, str]], Mailer] = SmtpMailer) -> tuple[int, dict]:
    ap = argparse.ArgumentParser(description="Email our side about each shop over its plan.")
    ap.add_argument("--json", action="store_true", help="print one JSON result object only")
    ap.add_argument("--tries", type=int, default=2, help="tries per email in this run (1-5)")
    try:
        args = ap.parse_args(argv)
    except SystemExit as exc:
        if exc.code in (0, None):
            return 0, {}
        return 3, {"status": "could_not_run", "summary": "Unknown arguments (run with --help).",
                   "counts": {}, "problems": ["Unknown arguments (run with --help)."]}
    mailer: Mailer | None = None
    try:
        if not 1 <= args.tries <= 5:
            raise CannotRun("--tries must be 1 to 5.")
        s = read_settings(env)
        mailer = make_mailer(s)
        r = send_all(s, mailer, args.tries)
    except CannotRun as exc:
        result = {"status": "could_not_run", "summary": str(exc), "counts": {}, "problems": [str(exc)]}
        return 3, _json(args, result)
    except Exception as exc:  # an unhandled error is 3, never 0 (CONTRACTS.md section 6)
        log(f"unexpected error: {exc!r}")
        words = "Unexpected error (see stderr). Rows not marked stay unsent for the next run."
        return 3, _json(args, {"status": "could_not_run", "summary": words, "counts": {},
                               "problems": [words]})
    finally:
        if mailer is not None and hasattr(mailer, "close"):
            mailer.close()
    counts = {"found": r["found"], "sent": len(r["sent"]), "failed": len(r["failed"]),
              "unmarked": len(r["unmarked"])}
    ok = not r["failed"] and not r["unmarked"]
    summary = (f"{counts['sent']} of {counts['found']} overage emails sent to our side"
               + ("" if ok else f"; {counts['failed'] + counts['unmarked']} still to do next run"))
    result = {"status": "pass" if ok else "fail", "summary": summary, "counts": counts,
              "problems": r["problems"], "sent": r["sent"], "failed": r["failed"],
              "unmarked": r["unmarked"]}
    return (0 if ok else 2), _json(args, result)


def _json(args: argparse.Namespace, result: dict) -> dict:
    result["_print_json"] = bool(args.json)
    return result


def main(argv: list[str] | None = None) -> int:
    code, result = run(argv)
    if not result:
        return code
    as_json = result.pop("_print_json", True)
    if as_json:
        print(json.dumps(result))
    else:
        print(f"overage_emails: {result['status']}: {result['summary']}")
        for p in result["problems"]:
            print(f"  - {p}")
    return code


if __name__ == "__main__":
    sys.exit(main())
