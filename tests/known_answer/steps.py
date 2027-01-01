"""The known-answer steps (tests/known_answer/SPEC.md, "The steps").

Each step has a STUB (passes data along in memory, from the fake shop's data files) and, when its
module has shipped the function, a REAL version (calls the owning module through the API the way
the app does). `USE` below says which one runs. Switching a step to real never changes its
expected answer (`expected/<step>.json`).

Every step returns only BUSINESS VALUES: names, statuses, amounts, counts and relative dates
("today+2"). Never ids or clock times; the runner refuses a result that has one.

Real steps sign in the app's way: `directory_lookup(email)` first, then the Supabase API at the
address it returns, with the public key it returns. The service key is used by our side's code
only, as on the real system: step 1 runs backoffice's create-client script with it, and step 10
hands it to ai's service code (the AI service holds it to read its catalog and write its log). It
is never printed or written anywhere.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path
from typing import Callable

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

from local_stack import CannotRun, call, local_sql, require_local  # noqa: E402

DATA = ROOT / "supabase" / "seed" / "data"
CREATE_CLIENT = ROOT / "modules" / "backoffice" / "service" / "create_client.py"

# ---------------------------------------------------------------------------------------------
# Which version of each step runs. A step switches to "real" when its module ships the function.
# ---------------------------------------------------------------------------------------------
USE: dict[str, str] = {
    "1": "real",    # foundation, Phase 0
    "2": "real",    # foundation, Phase 0
    "3": "real",    # jobs, Phase 1 (slice g; real with 4a-4c from slice h)
    "4a": "real",   # scheduling, Phase 1 (slice h)
    "4b": "real",   # scheduling, Phase 1 (slice h)
    "4c": "real",   # scheduling, Phase 1 (slice h)
    "5": "real",    # jobs, Phase 2 (slice j)
    "5p": "real",   # inventory, Phase 3 slice (k) (the office allocates before step 5 takes it out)
    "6": "real",    # jobs, Phase 2 (slice j)
    "6p": "real",   # inventory, Phase 3 slice (k) (parts_used held on the device)
    "7": "real",    # jobs, Phase 2 (slice j)
    "7p": "real",   # inventory and jobs, Phase 3 slice (k)
    "8": "real",    # money, Phase 3 slice (k) (number next for Grand River: 2326 after the seed's 325)
    "9": "real",    # foundation, Phase 0; the job, schedule and invoice from Phase 4 (T1)
    "10": "real",   # ai, Phase 4 slice (o): the fake model (no AI key, no network)
    "8s": "real",   # ai and scheduling, Phase 4 (T2): Suggest techs with the fake model
    "7s": "real",   # foundation and inventory, Phase 5 slice 5.1 step 4: Mei's stock switch
    "11": "real",   # jobs and scheduling, Phase 5 slice 5.2: Acme's lathe move, five work orders
    "11a": "real",  # scheduling, slice 5.2: WO 4, a crew member holds Rigging: no warning
    "11b": "real",  # scheduling, slice 5.2: WO 5, nobody holds Rigging: the warning
    "12": "real",   # jobs, slice 5.3: work orders 1 to 3 finished by the office
    "12a": "real",  # jobs and inventory, slice 5.3: WO 4 and WO 5 out at once, WO 4 back done
    "12b": "real",  # jobs, inventory and money, slice 5.3: WO 5 back done, the job done, labour summed
    "13": "real",   # customers, jobs and scheduling, slice 5.4: the grinder move planned, refusals, warnings
    "13a": "real",  # jobs, slice 5.4: WO 4 out before what it waits for is done: warned
    "13b": "real",  # jobs, slice 5.4: the permit approved, WO 1 to 3 done: no warnings left
    "13c": "real",  # jobs and money, slice 5.4: the job done, labour unchanged by the vendor cost
    "14": "real",   # money, slice 5.5: Q-2031 written, approved by Dana (not Priya), accepted
    "14a": "real",  # money and jobs, slice 5.5: Make job, 5 work orders in order
    "14b": "real",  # money and jobs, slice 5.5: CO-1 accepted, its work orders join, agreed $21,150
    "14c": "real",  # money, slice 5.5: no invoice number moved; Other Shop sees none
    "14d": "real",  # money, slice 5.6: deposit $5,385.00 + 13%, approved
    "14e": "real",  # money, slice 5.6: progress 1, 40% of $21,150.00; past the agreed total refused
    "14f": "real",  # money and jobs, slice 5.6: final $7,305.00 + 13%; together $23,899.50; Other Shop sees none
    "14g": "real",  # inventory and jobs, slice 5.7: to-buy lines, the warning, receive holds 8 anchors
    "15": "real",   # inventory, slice 5.8: Move stock to Truck 2, held past the shelf and flagged, counted
    "16": "real",   # foundation, jobs and scheduling, slice 5.9: a tech sees names; the overlap warning
    "17": "real",   # foundation, people and backoffice, slice 5.10: past the plan, Cancel invite, turn-off count
    "18": "real",   # manufacturing and inventory, slice 6.3: order 5001 for 2 Pump carts made from stock
    "19": "real",   # manuals and ai, slice 6.1: the sample manual answers the torque question, cited
}

# The fake shop and the known-answer business (SPEC.md and supabase/seed/seed.sql).
GRAND_RIVER = "d1000000-0000-4000-8000-000000000000"
KA_NAME = "Known Answer Co."
KA_OWNER_EMAIL = "kat-owner@kat.test"
KA_OWNER_NAME = "Kat Owner"
KA_DETAILS = {  # what the owner saves on Business details (SPEC step 1)
    "legal_name": "Known Answer Co.", "street": "1 Test St", "city": "Guelph", "province": "ON",
    "postal_code": "N1H 0A1", "phone": "519-555-0100", "tax_registered": False, "tax_number": None,
}
GR_OWNER = "dana.whitfield@grandriver.test"
PRIYA = "priya.raman@grandriver.test"
OLIVE = "olive.other@othershop.test"
APP_URL = "http://127.0.0.1:3000"  # the hosted app copy; in supabase/config.jsonc redirect URLs

# The details foundation_setup_status() can say are missing, by a word each message names
# (modules/foundation/SPEC.md, business details table). Order is the screen's.
DETAILS = [("legal name", "legal"), ("street", "street"), ("city", "city"),
           ("province", "province"), ("postal code", "postal code"), ("phone", "phone"),
           ("GST/HST", "gst/hst")]


@dataclass
class Context:
    """What the steps share. `api`, `anon`, `service`, `mailpit`, `password` are only set for a
    run against the local stack; stubs never need them. `data` carries results along."""
    api: str = ""
    anon: str = ""
    service: str = ""
    mailpit: str = ""
    password: str = ""
    data: dict = field(default_factory=dict)


class StepFailed(Exception):
    """A real step met something its expected answer can't describe (e.g. a sign-in refused)."""


# ---------------------------------------------------------------------------------------------
# The fake shop's data files (stubs read these; they are what the modules will load)
# ---------------------------------------------------------------------------------------------

def rows(name: str) -> list[dict]:
    return json.loads((DATA / f"{name}.json").read_text(encoding="utf-8"))["rows"]


def gr(rows_: list[dict]) -> list[dict]:
    return [r for r in rows_ if r["client_id"] == GRAND_RIVER]


def person(name: str) -> str:
    for r in rows("certifications"):
        if r["person"] == name:
            return r["user_id"]
    raise StepFailed(f"{name} isn't in certifications.json")


def certs_on(user_name: str, day: int) -> set[str]:
    """Certifications a person holds that are still valid on `day` (offset from today)."""
    return {r["certification"] for r in rows("certifications")
            if r["person"] == user_name and r["issued_day"] <= day
            and (r["expires_day"] is None or r["expires_day"] >= day)}


def expiry(user_name: str, cert: str) -> int | None:
    for r in rows("certifications"):
        if r["person"] == user_name and r["certification"] == cert:
            return r["expires_day"]
    return None


def day(offset: int) -> str:
    return f"today{offset:+d}" if offset else "today"


def cents(amount: Decimal) -> int:
    return int(amount.quantize(Decimal("1"), rounding=ROUND_HALF_UP))


# ---------------------------------------------------------------------------------------------
# Stubs: steps 3 to 8 (data passed along in memory)
# ---------------------------------------------------------------------------------------------

JOB_INPUT = {"customer": "Paris Plains Dairy", "site": "Main barn", "equipment": "Milk pump #2",
             "job_type": "Hydraulic pump rebuild"}
PARTS_OUT = {"SK-220": 1, "HYD-OIL-46": 4}
LABOUR_H = Decimal("3.5")
NOTE = "Replaced shaft seal, pressure tested OK"


def stub_create_job(ctx: Context) -> dict:
    cust = next(c for c in gr(rows("customers")) if c["name"] == JOB_INPUT["customer"])
    site = next(s for s in cust["sites"] if s["name"] == JOB_INPUT["site"])
    equip = next(e for e in site["equipment"] if e["name"] == JOB_INPUT["equipment"])
    jtype = next(t for t in gr(rows("job_types")) if t["name"] == JOB_INPUT["job_type"])
    number = max(j["number"] for j in gr(rows("jobs"))) + 1
    job = {"customer": cust["name"], "site": site["name"], "equipment": equip["name"],
           "job_type": jtype["name"], "needs": sorted(jtype["requires"]), "status": "open",
           "job_number": number}
    ctx.data["job"] = dict(job)
    return job


def _try_schedule(ctx: Context, who: str, offset: int) -> dict:
    job = ctx.data["job"]
    missing = sorted(set(job["needs"]) - certs_on(who, offset))
    if missing:
        out: dict = {"blocked": True, "tech": who, "day": day(offset), "missing": missing}
        expired = {m: expiry(who, m) for m in missing if expiry(who, m) is not None}
        if expired:
            out["expires"] = {m: day(d) for m, d in expired.items()}
        return out
    job.update(status="scheduled", assigned_to=who, scheduled=day(offset))
    return {"blocked": False, "status": "scheduled", "assigned_to": who, "day": day(offset)}


def stub_schedule_no_certs(ctx: Context) -> dict:
    return _try_schedule(ctx, "Jordan Price", 2)


def stub_schedule_expired(ctx: Context) -> dict:
    return _try_schedule(ctx, "Tom Kowalczyk", 10)


def stub_schedule_certified(ctx: Context) -> dict:
    return _try_schedule(ctx, "Tom Kowalczyk", 2)


# Steps 5 to 7 are jobs' (Phase 2); their parts halves 5p, 6p, 7p are inventory's (Phase 3).
# Split 2026-12-07 (SPEC.md, Derek's Q3); no expected answer changed, only which step checks it.

def stub_check_out(ctx: Context) -> dict:
    job = ctx.data.setdefault("job", {})  # set by step 3 (real or stub); empty when run alone
    job.update(status="checked_out")
    return {"status": "checked_out"}


def stub_check_out_parts(ctx: Context) -> dict:
    job = ctx.data.setdefault("job", {})
    stock = {p["part_number"]: p["stock"] for p in gr(rows("parts"))}
    after = {n: stock[n] - q for n, q in PARTS_OUT.items()}
    job.update(parts=dict(PARTS_OUT))
    ctx.data["stock_after"] = after
    return {"parts_allocated": dict(PARTS_OUT),
            "stock_change": {n: after[n] - stock[n] for n in PARTS_OUT}}


def stub_work_offline(ctx: Context) -> dict:
    device = ctx.data.setdefault("device", {})
    device.update(labour_h=str(LABOUR_H), photos=1, notes=[NOTE], synced=False)
    return {"saved_on_device": True, "labour_h": device["labour_h"], "photos": device["photos"],
            "notes": list(device["notes"]), "synced": device["synced"]}


def stub_work_offline_parts(ctx: Context) -> dict:
    device = ctx.data.setdefault("device", {"synced": False})
    device["parts_used"] = dict(PARTS_OUT)
    return {"saved_on_device": True, "parts_used": dict(device["parts_used"]),
            "synced": device["synced"]}


def stub_check_in(ctx: Context) -> dict:
    job = ctx.data.setdefault("job", {})
    device = ctx.data["device"]
    job.update(status="done", labour_h=device["labour_h"], photos=device["photos"],
               notes=list(device["notes"]))
    device["synced"] = True
    return {"status": "done", "labour_h": job["labour_h"], "photos": job["photos"],
            "notes": job["notes"]}


def stub_check_in_parts(ctx: Context) -> dict:
    job = ctx.data.setdefault("job", {})
    job["parts_used"] = dict(ctx.data["device"]["parts_used"])
    return {"parts_used": dict(job["parts_used"])}


def stub_invoice(ctx: Context) -> dict:
    # What step 7 left on the job (real from slice j: the hours read back from the database), and
    # 7p's parts; run alone, the work step 6 put in.
    job = {"labour_h": str(LABOUR_H), "parts_used": dict(PARTS_OUT), **ctx.data.get("job", {})}
    shop = next(c for c in rows("clients") if c["client_id"] == GRAND_RIVER)
    price = {p["part_number"]: p["price_cents"] for p in gr(rows("parts"))}
    lines = {"labour": cents(Decimal(job["labour_h"]) * shop["labour_rate_cents_per_h"])}
    for part, qty in job["parts_used"].items():
        lines[part] = cents(Decimal(qty) * price[part])
    subtotal = sum(lines.values())
    tax = cents(Decimal(subtotal) * Decimal(shop["tax"]["rate_percent"]) / 100)
    return {"lines": lines, "subtotal": subtotal, "tax_name": shop["tax"]["name"],
            "tax": tax, "total": subtotal + tax, "currency": shop["currency"],
            "invoice_number": "next for Grand River"}


# ---------------------------------------------------------------------------------------------
# Real steps: 1, 2 and 9 (the local stack, signed in the app's way)
# ---------------------------------------------------------------------------------------------

@dataclass
class Session:
    api: str
    key: str
    token: str
    email: str

    def get(self, path: str) -> list[dict]:
        code, body = call("GET", f"{self.api}/rest/v1/{path}", self.key, bearer=self.token)
        if code != 200 or not isinstance(body, list):
            raise StepFailed(f"{self.email}: GET {path.split('?')[0]} gave HTTP {code}")
        return body

    def rpc(self, name: str, body: dict | None = None) -> tuple[int, object]:
        return call("POST", f"{self.api}/rest/v1/rpc/{name}", self.key, body or {},
                    bearer=self.token)

    def patch(self, path: str, body: dict) -> tuple[int, object]:
        """A PATCH that returns the changed rows (as supabase-js .update().select() does)."""
        return self.write("PATCH", path, body)

    def insert(self, path: str, body: dict) -> tuple[int, object]:
        """A POST that returns the new rows (as supabase-js .insert().select() does)."""
        return self.write("POST", path, body)

    def upload(self, bucket: str, path: str, data: bytes, content_type: str) -> tuple[int, object]:
        """A file into storage, as supabase-js storage.from(bucket).upload(path, blob) does."""
        require_local(self.api)
        req = urllib.request.Request(
            f"{self.api}/storage/v1/object/{bucket}/{path}", data=data, method="POST",
            headers={"apikey": self.key, "Authorization": f"Bearer {self.token}",
                     "Content-Type": content_type, "x-upsert": "false"})
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                return resp.status, json.loads(resp.read() or b"null")
        except urllib.error.HTTPError as exc:
            raw = exc.read()
            try:
                return exc.code, json.loads(raw)
            except ValueError:
                return exc.code, raw.decode("utf-8", "replace")

    def insert_only(self, path: str, body: dict) -> tuple[int, object]:
        """A POST that asks nothing back (supabase-js .insert() with no .select()), as the Part
        page's Receive does: a tech may add a stock move without reading the moves table."""
        return self.write("POST", path, body, prefer="return=minimal")

    def write(self, method: str, path: str, body: dict, prefer: str = "return=representation") -> tuple[int, object]:
        require_local(self.api)
        req = urllib.request.Request(
            f"{self.api}/rest/v1/{path}", data=json.dumps(body).encode(), method=method,
            headers={"apikey": self.key, "Authorization": f"Bearer {self.token}",
                     "Content-Type": "application/json", "Prefer": prefer})
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                return resp.status, json.loads(resp.read() or b"null")
        except urllib.error.HTTPError as exc:
            raw = exc.read()
            try:
                return exc.code, json.loads(raw)
            except ValueError:
                return exc.code, raw.decode("utf-8", "replace")


def lookup(ctx: Context, email: str) -> tuple[str, str, str]:
    """directory_lookup(email), as the app does before signing in: (address, public key, status)."""
    code, body = call("POST", f"{ctx.api}/rest/v1/rpc/directory_lookup", ctx.anon, {"email": email})
    if code != 200 or not isinstance(body, list) or len(body) != 1:
        raise StepFailed(f"directory_lookup({email}) gave HTTP {code}")
    row = body[0]
    return row["api_url"].rstrip("/"), row["public_key"], row["status"]


def sign_in(ctx: Context, email: str, password: str) -> Session:
    """The app's way: look the email up, then sign in at the address the directory gives."""
    api, key, status = lookup(ctx, email)
    require_local(api)  # the directory can only send us to the local stack
    if status != "active":
        raise StepFailed(f"{email}: the directory says the business is {status}")
    code, body = call("POST", f"{api}/auth/v1/token?grant_type=password", key,
                      {"email": email, "password": password})
    if code != 200 or not isinstance(body, dict) or "access_token" not in body:
        raise StepFailed(f"{email} couldn't sign in (HTTP {code})")
    return Session(api, key, body["access_token"], email)


def where_lookup_sends(ctx: Context, address: str) -> str:
    return "the local address" if address == ctx.api else address


def missing_details(messages: list[str]) -> list[str]:
    """Which business details foundation_setup_status() says are missing, by name."""
    named: list[str] = []
    for msg in messages:
        hit = [name for name, word in DETAILS if word in msg.lower()]
        named.append(hit[0] if len(hit) == 1 else f"unrecognized: {msg}")
    return named


def clear_mail(ctx: Context, email: str) -> None:
    """Delete earlier runs' emails to this address from the LOCAL mail catcher (a db reset
    doesn't empty it), so the one invite found later is this run's."""
    require_local(ctx.mailpit)
    q = urllib.parse.quote(f"to:{email}")
    req = urllib.request.Request(f"{ctx.mailpit}/api/v1/search?query={q}", method="DELETE")
    try:
        with urllib.request.urlopen(req, timeout=30):
            pass
    except (urllib.error.URLError, OSError) as exc:
        raise CannotRun(f"can't reach the local mail catcher: {exc}") from exc


def mail_link(ctx: Context, email: str, wait_s: int = 30) -> str:
    """The one invite link in the local mail catcher for this email."""
    require_local(ctx.mailpit)
    for _ in range(wait_s):
        q = urllib.parse.quote(f"to:{email}")
        with urllib.request.urlopen(f"{ctx.mailpit}/api/v1/search?query={q}", timeout=30) as r:
            found = json.loads(r.read())
        links: list[str] = []
        for msg in found.get("messages", []):
            with urllib.request.urlopen(f"{ctx.mailpit}/api/v1/message/{msg['ID']}", timeout=30) as r:
                links += re.findall(r"http\S+/verify\S+", json.loads(r.read()).get("Text", ""))
        if len(links) > 1:
            raise StepFailed(f"{len(links)} invite emails for {email}; expected one")
        if links:
            return links[0]
        time.sleep(1)
    raise StepFailed(f"no invite email for {email} in the mail catcher")


def accept_invite(ctx: Context, link: str, password: str) -> None:
    """Follow the invite link (as a browser would, stopping at the app), then set a password with
    the session the link gives, the way the Set password screen does."""
    require_local(link)

    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, *args, **kwargs):  # noqa: ANN002, ANN003
            return None

    try:
        with urllib.request.build_opener(NoRedirect).open(link, timeout=30) as resp:
            location = resp.headers.get("Location", "")
    except urllib.error.HTTPError as exc:
        location = exc.headers.get("Location", "")
        exc.close()
    if not location.startswith(f"{APP_URL}/set-password"):
        raise StepFailed("the invite link doesn't lead to the app's Set password screen")
    fragment = urllib.parse.parse_qs(urllib.parse.urlparse(location).fragment)
    token = (fragment.get("access_token") or [""])[0]
    if not token:
        raise StepFailed("the invite link gave no session")
    code, _ = call("PUT", f"{ctx.api}/auth/v1/user", ctx.anon, {"password": password}, bearer=token)
    if code != 200:
        raise StepFailed(f"setting the owner's password failed (HTTP {code})")


def sql_text(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


def run_create_client(ctx: Context) -> dict:
    """backoffice's create-client script, hosted mode, on the LOCAL stack. The service key goes
    to the script's environment only."""
    env = {k: v for k, v in os.environ.items() if not k.startswith(("HBS_", "SUPABASE_"))}
    env.update({"HBS_MODE": "hosted", "HBS_APP_URL": APP_URL, "SUPABASE_URL": ctx.api,
                "SUPABASE_SERVICE_ROLE_KEY": ctx.service, "SUPABASE_ANON_KEY": ctx.anon})
    done = subprocess.run(
        [sys.executable, str(CREATE_CLIENT), "--name", KA_NAME, "--admin-email", KA_OWNER_EMAIL,
         "--admin-name", KA_OWNER_NAME, "--plan", "solo", "--json"],
        cwd=ROOT, env=env, capture_output=True, text=True, timeout=180)
    lines = [ln for ln in done.stdout.splitlines() if ln.strip()]
    try:
        result = json.loads(lines[-1]) if lines else {}
    except ValueError:
        result = {}
    if done.returncode != 0:
        raise StepFailed(f"create_client.py exited {done.returncode}: {result.get('summary', '?')}")
    return result


def real_new_business(ctx: Context) -> dict:
    out: dict = {}

    # The app can't make a business: the same directory write, signed in as Grand River's owner.
    dana = sign_in(ctx, GR_OWNER, ctx.password)
    code, body = dana.rpc("backoffice_directory_write", {"action": "add_client", "args": {
        "client_id": str(uuid.uuid4()), "name": KA_NAME, "api_url": ctx.api, "public_key": ctx.anon}})
    out["app_side_refusal"] = (body.get("message") if isinstance(body, dict) and code >= 400
                               else f"not refused (HTTP {code})")
    code, _ = dana.rpc("foundation_create_client_rows", {
        "client_name": KA_NAME, "time_zone": None, "plan_code": "solo",
        "owner_auth_id": str(uuid.uuid4()), "owner_email": KA_OWNER_EMAIL,
        "owner_full_name": KA_OWNER_NAME})
    out["app_side_business_rows_refused"] = code >= 400
    out["businesses_named_known_answer_before"] = int(local_sql(
        f"select count(*) from public.clients where name = {sql_text(KA_NAME)}")[0][0])

    # Our side makes it.
    clear_mail(ctx, KA_OWNER_EMAIL)
    made = run_create_client(ctx)
    client_id = made.get("client_id", "")
    ctx.data["ka_client_id"] = client_id
    rows_ = local_sql(f"select name, status from public.clients where id = {sql_text(client_id)}")
    out["client"] = {"name": rows_[0][0], "status": rows_[0][1]} if rows_ else None
    d = local_sql("select placement, status, api_url from directory.clients "
                  f"where client_id = {sql_text(client_id)}")
    out["directory"] = ({"placement": d[0][0], "status": d[0][1],
                         "address": where_lookup_sends(ctx, d[0][2])} if d else None)
    out["directory_login_for_owner"] = bool(local_sql(
        "select 1 from directory.logins where client_id = " + sql_text(client_id) +
        " and email_hash = directory.email_hash(" + sql_text(KA_OWNER_EMAIL) + ")"))
    address, _, status = lookup(ctx, KA_OWNER_EMAIL)
    out["lookup"] = {"address": where_lookup_sends(ctx, address), "status": status}
    u = local_sql(f"select role, status from public.users where client_id = {sql_text(client_id)} "
                  f"and lower(email) = {sql_text(KA_OWNER_EMAIL)}")
    out["owner_before_password"] = {"role": u[0][0], "status": u[0][1]} if u else None

    # The owner opens the invite email, sets a password and signs in.
    accept_invite(ctx, mail_link(ctx, KA_OWNER_EMAIL), ctx.password)
    kat = sign_in(ctx, KA_OWNER_EMAIL, ctx.password)
    clients = kat.get("clients?select=id,name")
    users = kat.get("users?select=client_id,email,role,status")
    me = [r for r in users if r["email"].lower() == KA_OWNER_EMAIL]
    out["owner"] = {"role": me[0]["role"], "status": me[0]["status"]} if me else None
    out["owner_sees"] = {"clients": [c["name"] for c in clients], "users": len(users)}

    status_rows = kat.rpc("foundation_setup_status")[1]
    before = status_rows[0] if isinstance(status_rows, list) and status_rows else {}
    out["setup_before"] = {"done": before.get("done"),
                           "missing": missing_details(before.get("missing") or [])}

    # Business details, saved through the same call the screen makes (clients update, return row).
    code, saved = kat.patch(f"clients?id=eq.{client_id}&select=legal_name,street,city,province,"
                            "postal_code,phone,tax_registered,tax_number", KA_DETAILS)
    out["details_saved"] = saved[0] if code == 200 and isinstance(saved, list) and saved else None
    status_rows = kat.rpc("foundation_setup_status")[1]
    after = status_rows[0] if isinstance(status_rows, list) and status_rows else {}
    out["setup_after"] = {"done": after.get("done"), "missing": missing_details(after.get("missing") or [])}

    # Nothing of the other businesses, in any table it can read.
    seen = 0
    for table in ("clients?select=id", "users?select=client_id", "client_modules?select=client_id"):
        for r in kat.get(table):
            seen += (r.get("id") or r.get("client_id")) != client_id
    out["other_business_rows_seen"] = seen
    return out


def real_sign_in_at_the_shop(ctx: Context) -> dict:
    priya = sign_in(ctx, PRIYA, ctx.password)
    clients = priya.get("clients?select=name")
    me = [r for r in priya.get("users?select=email,role") if r["email"].lower() == PRIYA]
    return {"signed_in": True, "client": [c["name"] for c in clients],
            "role": me[0]["role"] if me else None}


def real_isolation(ctx: Context) -> dict:
    """Olive (Other Shop) can't see or change Known Answer Co., nor Grand River's new job from step 3,
    its schedule from step 4c or its invoice from step 8. Each of those must really be in the
    database first: a row that isn't there is never counted as seen-nothing."""
    ka = ctx.data.get("ka_client_id")
    if not ka:
        raise StepFailed("step 1 made no business to check against")
    job_id, invoice_id = ctx.data.get("job_id"), ctx.data.get("invoice_id")
    if not job_id:
        raise StepFailed("step 3 made no job to check against")
    if not invoice_id:
        raise StepFailed("step 8 made no invoice to check against")
    there = local_sql(f"select count(*) from public.jobs where id = {sql_text(job_id)};"
                      f"select count(*) from public.assignments where job_id = {sql_text(job_id)};"
                      f"select count(*) from public.money_invoices where id = {sql_text(invoice_id)}")
    for (count,), what in zip(there, ("the new job", "its schedule", "the invoice")):
        if int(count) < 1:
            raise StepFailed(f"{what} isn't in the database: nothing to check Olive can't see")
    snapshot = (f"select phone from public.clients where id = {sql_text(ka)};"
                f"select full_name from public.users where client_id = {sql_text(ka)};"
                f"select description from public.jobs where id = {sql_text(job_id)};"
                f"select work_on from public.assignments where job_id = {sql_text(job_id)};"
                f"select tax_name from public.money_invoices where id = {sql_text(invoice_id)}")
    before = local_sql(snapshot)
    olive = sign_in(ctx, OLIVE, ctx.password)
    names = [c["name"] for c in olive.get("clients?select=name")]
    sees = {
        "Known Answer Co.": names.count(KA_NAME),
        "its people": sum(r["email"].lower() == KA_OWNER_EMAIL for r in olive.get("users?select=email")),
        "its modules": len(olive.get(f"client_modules?select=module&client_id=eq.{ka}")),
        "the new job": len(olive.get(f"jobs?select=id&id=eq.{job_id}"))
        + len(olive.get(f"jobs_job_v1?select=id&id=eq.{job_id}")),
        "its schedule": len(olive.get(f"assignments?select=id&job_id=eq.{job_id}"))
        + len(olive.get(f"scheduling_assignment_v1?select=job_id&job_id=eq.{job_id}")),
        "the invoice": len(olive.get(f"money_invoices?select=id&id=eq.{invoice_id}"))
        + len(olive.get(f"money_invoice_v1?select=id&id=eq.{invoice_id}"))
        + len(olive.get(f"money_invoice_lines?select=id&invoice_id=eq.{invoice_id}")),
    }
    changed = 0
    for path, body in ((f"clients?id=eq.{ka}", {"phone": "519-555-0199"}),
                       (f"users?client_id=eq.{ka}", {"full_name": "Changed By Olive"}),
                       (f"jobs?id=eq.{job_id}", {"description": "Changed by Olive"}),
                       (f"assignments?job_id=eq.{job_id}", {"work_on": "2000-01-01"}),
                       (f"money_invoices?id=eq.{invoice_id}", {"tax_name": "Olive"})):
        code, rows_ = olive.patch(path, body)
        changed += len(rows_) if code == 200 and isinstance(rows_, list) else 0
    after = local_sql(snapshot)
    return {"sees": sees, "rows_changed": changed, "database_unchanged": before == after}


# ---------------------------------------------------------------------------------------------
# Real steps 3, 4a, 4b, 4c: Priya (office) makes the job and schedules it, as the screens do
# ---------------------------------------------------------------------------------------------

def eq(value: str) -> str:
    """A PostgREST `eq.` filter value, URL-quoted (names have spaces, '#' and '/')."""
    return "eq." + urllib.parse.quote(value, safe="")


def one(rows_: list[dict], what: str) -> dict:
    if len(rows_) != 1:
        raise StepFailed(f"{what}: expected one row, found {len(rows_)}")
    return rows_[0]


def office(ctx: Context) -> Session:
    if "priya" not in ctx.data:
        ctx.data["priya"] = sign_in(ctx, PRIYA, ctx.password)
    return ctx.data["priya"]


def shop_today() -> date:
    """Grand River's own date, in its time zone: the day the seed and the screens count from."""
    got = local_sql("select (now() at time zone time_zone)::date from public.clients "
                    f"where id = {sql_text(GRAND_RIVER)}")
    return date.fromisoformat(got[0][0])


def real_create_job(ctx: Context) -> dict:
    """The Add job screen's insert (jobs' JobForm: customer, site, machine, job type, description)."""
    priya = office(ctx)
    cust = one(priya.get(f"customers?select=id,name&name={eq(JOB_INPUT['customer'])}"), "customer")
    site = one(priya.get(f"customer_sites?select=id,name&customer_id=eq.{cust['id']}"
                         f"&name={eq(JOB_INPUT['site'])}"), "site")
    equip = one(priya.get(f"customer_equipment?select=id,name&site_id=eq.{site['id']}"
                          f"&name={eq(JOB_INPUT['equipment'])}"), "machine")
    jtype = one(priya.get(f"job_types?select=id,name&name={eq(JOB_INPUT['job_type'])}"), "job type")
    kinds = [r["kind_id"] for r in priya.get(
        f"job_type_certifications?select=kind_id&job_type_id=eq.{jtype['id']}")]
    needs = sorted(k["name"] for k in priya.get("certification_kinds?select=id,name")
                   if k["id"] in kinds)
    code, made = priya.insert("jobs?select=id,number,status", {
        "customer_id": cust["id"], "site_id": site["id"], "equipment_id": equip["id"],
        "job_type_id": jtype["id"], "description": f"{jtype['name']}: {equip['name']}"})
    if code != 201 or not isinstance(made, list) or len(made) != 1:
        raise StepFailed(f"adding the job gave HTTP {code}: {made}")
    ctx.data["job_id"] = made[0]["id"]
    return {"customer": cust["name"], "site": site["name"], "equipment": equip["name"],
            "job_type": jtype["name"], "needs": needs, "status": made[0]["status"],
            "job_number": made[0]["number"]}


# A date in a message, as GUI_Standards.md writes it ("Dec 12, 2026"), and "<cert> expired on <date>".
MESSAGE_DATE = r"[A-Z][a-z]{2} \d{1,2}, \d{4}"


def relative(text: str, today: date) -> str:
    return day((datetime.strptime(text, "%b %d, %Y").date() - today).days)


def real_try_schedule(ctx: Context, who: str, offset: int) -> dict:
    """The Schedule form's save: scheduling_assign for the job, the person and today + offset.
    Slice 5.2 (certifications warn, never block; Derek 2026-12-19, 5.2 approved 2026-12-20): a
    certification problem saves, and work order 1 carries the warning. A warning (as a refusal
    did) must name every missing certification and an expiry date for one that expired: the
    answer lists what the WARNING names, so a vague one fails the step. No warning, no key."""
    priya = office(ctx)
    job_id = ctx.data.get("job_id")
    if not job_id:
        raise StepFailed("step 3 made no job to schedule")
    today = shop_today()
    person_ = one(priya.get(f"users?select=id,full_name&full_name={eq(who)}"), who)
    code, body = priya.rpc("scheduling_assign", {
        "job_id": job_id, "user_id": person_["id"],
        "work_on": (today + timedelta(days=offset)).isoformat(),
        "start_time": None, "expected_minutes": None})
    job = one(priya.get(f"jobs_job_v1?select=status&id=eq.{job_id}"), "the job")
    if code < 300:
        placed = priya.get(f"scheduling_assignment_v1?select=person_name,work_on&job_id=eq.{job_id}")
        row = one(placed, "the job's assignment")
        out_ok: dict = {"blocked": False, "status": job["status"], "assigned_to": row["person_name"],
                        "day": day((date.fromisoformat(row["work_on"]) - today).days)}
        wo = one(priya.get(f"scheduling_work_order_v1?select=warnings&job_id=eq.{job_id}&number=eq.1"),
                 "the job's work order 1")
        warnings = wo.get("warnings") or []
        if warnings:
            out_ok["warning"] = cert_message_facts(ctx, who, " ".join(warnings), today)
            if not all(w.startswith("Warning: ") for w in warnings):
                out_ok["warning"]["starts"] = f"not with 'Warning: ': {warnings}"
        return out_ok
    message = body.get("message", "") if isinstance(body, dict) else str(body)
    if code == 404 or (isinstance(body, dict) and body.get("code") in ("PGRST202", "42883")):
        # A missing function is not a refusal: never let it pass as "blocked".
        raise StepFailed(f"scheduling_assign isn't there (HTTP {code}): {message}")
    if job["status"] != "open":
        raise StepFailed(f"refused ({message!r}) but the job is now {job['status']}")
    return {"blocked": True, **cert_message_facts(ctx, who, message, today)}


def cert_message_facts(ctx: Context, who: str, message: str, today: date) -> dict:
    """What a certification message names: the tech, the day, each missing certification, and
    the expiry date of one that expired (all relative to the shop's today)."""
    needs = ctx.data.get("needs", [])
    out: dict = {"tech": who if who in message else f"not named: {message}",
                 "day": relative(re.search(MESSAGE_DATE, message).group(0), today)
                 if re.search(MESSAGE_DATE, message) else f"no day in: {message}",
                 "missing": sorted(n for n in needs if n in message)}
    expired = {m.group(1): relative(m.group(2), today) for m in re.finditer(
        rf"({'|'.join(map(re.escape, needs)) or 'x^'}) expired on ({MESSAGE_DATE})", message)}
    if expired:
        out["expires"] = expired
    return out


def real_create_job_step(ctx: Context) -> dict:
    out = real_create_job(ctx)
    ctx.data["needs"] = out["needs"]
    ctx.data["job"] = dict(out)  # what the stubs of 4a-4c read while they are still stubs
    return out


def real_schedule_no_certs(ctx: Context) -> dict:
    return real_try_schedule(ctx, "Jordan Price", 2)


def real_schedule_expired(ctx: Context) -> dict:
    return real_try_schedule(ctx, "Tom Kowalczyk", 10)


def real_schedule_certified(ctx: Context) -> dict:
    return real_try_schedule(ctx, "Tom Kowalczyk", 2)


# Steps 5 to 7, real (jobs Phase 2, slice j): the tablet's calls, made the way the offline app
# (apps/web/src/lib/offline) makes them, as Tom. The device itself (IndexedDB, no signal, the
# service worker) is proved by apps/web/tests/offline.spec.ts; here step 6 holds the work as the
# device does (every id made on the device, nothing sent) and checks the server has none of it.

TOM = "tom.kowalczyk@grandriver.test"
DEVICE_ID = "known-answer-tablet"
TIME_MINUTES = (120, 90)  # 3.5 h, in two entries, so "summed once" is checked too
# The smallest JPEG a camera could hand over: what matters here is that it lands in storage.
PHOTO_JPEG = bytes.fromhex(
    "ffd8ffe000104a46494600010100000100010000ffdb004300080606070605080707070909080a0c140d0c0b0b0c19"
    "12130f141d1a1f1e1d1a1c1c20242e2720222c231c1c2837292c30313434341f27393d38323c2e333432ffc0000b08"
    "0001000101011100ffc4001f0000010501010101010100000000000000000102030405060708090a0bffc400b51000"
    "02010303020403050504040000017d01020300041105122131410613516107227114328191a1082342b1c11552d1f0"
    "2433627282090a161718191a25262728292a3435363738393a434445464748494a535455565758595a636465666768"
    "696a737475767778797a838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3"
    "c4c5c6c7c8c9cad2d3d4d5d6d7d8d9dae1e2e3e4e5e6e7e8e9eaf1f2f3f4f5f6f7f8f9faffda0008010100003f00fb"
    "d3ffd9")


def tech(ctx: Context) -> Session:
    if "tom" not in ctx.data:
        ctx.data["tom"] = sign_in(ctx, TOM, ctx.password)
    return ctx.data["tom"]


def job_now(ctx: Context) -> dict:
    """The job as the office's Job page reads it (jobs_job_v1)."""
    job_id = ctx.data.get("job_id")
    if not job_id:
        raise StepFailed("step 3 made no job")
    return one(office(ctx).get(f"jobs_job_v1?select=status,labour_minutes&id=eq.{job_id}"), "the job")


def field_work(ctx: Context) -> list[dict]:
    """The job's field work as the office reads it (jobs_field_work_v1)."""
    return office(ctx).get(f"jobs_field_work_v1?select=kind,item_id,needs_review,minutes,body"
                           f"&job_id=eq.{ctx.data['job_id']}")


def plain(d: Decimal) -> str:
    """A number as people write it: 3.5, 38, 10 (normalize() alone writes 10 as 1E+1)."""
    return format(d.normalize(), "f")


def hours(minutes: int) -> str:
    return plain(Decimal(minutes) / 60)


def real_check_out(ctx: Context) -> dict:
    """Take out: jobs_check_out(job_id, device_id) as Tom, the person step 4c scheduled. When
    step 5p is real, the office first puts its parts on the job (inventory_allocate): a job that is
    out can't take parts ("Out means frozen"), so they must be on it before it goes out. Step 5p
    checks them."""
    job_id = ctx.data.get("job_id")
    if not job_id:
        raise StepFailed("step 3 made no job to take out")
    if USE["5p"] == "real":
        allocate_parts(ctx, job_id)
    code, packet = tech(ctx).rpc("jobs_check_out", {"job_id": job_id, "device_id": DEVICE_ID})
    if code != 200 or not isinstance(packet, dict):
        raise StepFailed(f"jobs_check_out gave HTTP {code}: {packet}")
    if packet.get("job_id") != job_id or packet.get("device_id") != DEVICE_ID:
        raise StepFailed(f"the packet is for another job or device: {packet}")
    ctx.data["packet"] = packet
    return {"status": job_now(ctx)["status"]}


def real_work_offline(ctx: Context) -> dict:
    """The work, held as the tablet holds it: every id made on the device, nothing sent yet."""
    packet = ctx.data.get("packet")
    if not packet:
        raise StepFailed("step 5 took no job out")
    today = shop_today().isoformat()
    now = datetime.now().astimezone().isoformat()
    body = {
        "id": str(uuid.uuid4()), "client_id": packet["client_id"], "user_id": packet["user_id"],
        "checkout_id": packet["checkout_id"], "done_on": today,
        "time_entries": [{"id": str(uuid.uuid4()), "work_on": today, "minutes": m} for m in TIME_MINUTES],
        "notes": [{"id": str(uuid.uuid4()), "body": NOTE, "written_at": now}],
        "photos": [{"id": str(uuid.uuid4()), "taken_at": now, "caption": None}],
    }
    ctx.data["device_checkin"] = body
    sent = field_work(ctx)
    synced = bool(sent) or job_now(ctx)["status"] != "checked_out"
    return {"saved_on_device": True, "labour_h": hours(sum(t["minutes"] for t in body["time_entries"])),
            "photos": len(body["photos"]), "notes": [n["body"] for n in body["notes"]], "synced": synced}


def real_check_in(ctx: Context) -> dict:
    """Back online: photos first, then jobs_check_in; then the same check-in again (a tablet that
    lost its signal half-way sends again). Everything must be on the job exactly once."""
    body = ctx.data.get("device_checkin")
    if not body:
        raise StepFailed("step 6 held no work")
    tom = tech(ctx)
    for photo in body["photos"]:
        path = f"{body['client_id']}/{ctx.data['job_id']}/{photo['id']}.jpg"
        code, answer = tom.upload("job-photos", path, PHOTO_JPEG, "image/jpeg")
        if code >= 300:
            raise StepFailed(f"uploading the photo gave HTTP {code}: {answer}")
    answers = []
    for _ in range(2):
        code, answer = tom.rpc("jobs_check_in", {"checkin": body})
        if code != 200 or not isinstance(answer, dict):
            raise StepFailed(f"jobs_check_in gave HTTP {code}: {answer}")
        answers.append(answer)
    if answers[0] != answers[1] or answers[0].get("outcome") != "applied":
        raise StepFailed(f"the check-in wasn't applied once: {answers}")
    job = job_now(ctx)
    items = [i for i in field_work(ctx) if not i["needs_review"]]
    minutes = sum(i["minutes"] for i in items if i["kind"] == "time")
    if job["labour_minutes"] != minutes:
        raise StepFailed(f"the job says {job['labour_minutes']} minutes, its time entries {minutes}")
    out = {"status": job["status"], "labour_h": hours(minutes),
           "photos": sum(i["kind"] == "photo" for i in items),
           "notes": [i["body"] for i in items if i["kind"] == "note"]}
    ctx.data.setdefault("job", {}).update(out)  # what step 8's stub reads while it is a stub
    return out


# Phase 3 slice (k): the parts halves (inventory) and the invoice (money), through their functions.

def whole(qty: object) -> int | float:
    """A quantity as the expected files write it: 4, not 4.0."""
    q = Decimal(str(qty))
    return int(q) if q == q.to_integral_value() else float(q)


def on_hand(ctx: Context) -> dict[str, int | float]:
    """Shop's on hand of the known-answer parts, as the office reads inventory_item_v1."""
    names = ",".join(PARTS_OUT)
    rows_ = office(ctx).get(f"inventory_item_v1?select=part_number,on_hand,location_name&part_number=in.({names})")
    held: dict[str, Decimal] = {n: Decimal(0) for n in PARTS_OUT}
    for r in rows_:
        if r["location_name"] == "Shop":
            held[r["part_number"]] += Decimal(str(r["on_hand"]))
    return {n: whole(q) for n, q in held.items()}


def job_parts(ctx: Context, kind: str) -> list[dict]:
    return office(ctx).get(f"inventory_job_parts_v1?select=kind,item_id,part_number,qty,price_cents,needs_review"
                           f"&job_id=eq.{ctx.data['job_id']}&kind=eq.{kind}")


def allocate_parts(ctx: Context, job_id: str) -> None:
    """The office puts SK-220 x 1 and HYD-OIL-46 x 4 on the job from Shop (before step 5's take-out)."""
    names = ",".join(PARTS_OUT)
    items = office(ctx).get(f"inventory_item_v1?select=id,part_number,location_id,location_name"
                            f"&part_number=in.({names})&location_name=eq.Shop")
    by_part = {r["part_number"]: r for r in items}
    missing = [n for n in PARTS_OUT if n not in by_part]
    if missing:
        raise StepFailed(f"no {', '.join(missing)} in Shop (the seed's parts.json)")
    ctx.data["stock_before"] = on_hand(ctx)
    for part, qty in PARTS_OUT.items():
        item = by_part[part]
        code, answer = office(ctx).rpc("inventory_allocate", {"job_id": job_id, "item_id": item["id"],
                                                              "qty": qty, "location_id": item["location_id"]})
        if code >= 300:
            raise StepFailed(f"inventory_allocate {part} x {qty} gave HTTP {code}: {answer}")
    ctx.data["parts_allocated_by_5"] = True


def real_check_out_parts(ctx: Context) -> dict:
    """The parts went out with the job: allocated (inventory_job_parts_v1), Shop's on hand down by
    them, and the packet carries them."""
    if not ctx.data.get("parts_allocated_by_5"):
        raise StepFailed("step 5 put no parts on the job before taking it out")
    allocated: dict[str, Decimal] = {}
    for r in job_parts(ctx, "allocate"):
        allocated[r["part_number"]] = allocated.get(r["part_number"], Decimal(0)) + Decimal(str(r["qty"]))
    packet = ctx.data.get("packet") or {}
    in_packet = {a["part_number"]: whole(a["qty"]) for a in (packet.get("parts") or {}).get("allocated", [])}
    got = {n: whole(q) for n, q in allocated.items()}
    if in_packet != got:
        raise StepFailed(f"the packet carries {in_packet}, the job has {got}")
    before, after = ctx.data["stock_before"], on_hand(ctx)
    return {"parts_allocated": got, "stock_change": {n: whole(Decimal(str(after[n])) - Decimal(str(before[n])))
                                                     for n in PARTS_OUT}}


def real_work_offline_parts(ctx: Context) -> dict:
    """Both parts marked used on the tablet (ids made on the device), held with the rest of the
    check-in; nothing sent yet."""
    body = ctx.data.get("device_checkin")
    packet = ctx.data.get("packet") or {}
    if not body:
        raise StepFailed("step 6 held no work")
    allocated = (packet.get("parts") or {}).get("allocated", [])
    if not allocated:
        raise StepFailed("the packet carries no parts (step 5p)")
    body["parts_used"] = [{"id": str(uuid.uuid4()), "item_id": a["item_id"], "qty": a["qty"]} for a in allocated]
    used = job_parts(ctx, "use")
    return {"saved_on_device": True,
            "parts_used": {a["part_number"]: whole(a["qty"]) for a in allocated},
            "synced": bool(used)}


def real_check_in_parts(ctx: Context) -> dict:
    """After step 7's two sends: each part used on the job exactly once at its price that day
    (SK-220 6450, HYD-OIL-46 925 a litre), nothing left allocated, nothing needing review."""
    if not (ctx.data.get("device_checkin") or {}).get("parts_used"):
        raise StepFailed("step 6p marked no parts used")
    used = job_parts(ctx, "use")
    if any(r["needs_review"] for r in used):
        raise StepFailed(f"a part line needs review: {used}")
    counts: dict[str, int] = {}
    for r in used:
        counts[r["part_number"]] = counts.get(r["part_number"], 0) + 1
    if any(n != 1 for n in counts.values()):
        raise StepFailed(f"a part is on the job more than once: {counts}")
    price = {p["part_number"]: p["price_cents"] for p in gr(rows("parts"))}
    wrong = [r for r in used if r["price_cents"] != price[r["part_number"]]]
    if wrong:
        raise StepFailed(f"a part was used at the wrong price: {wrong}")
    left = sum(Decimal(str(r["qty"])) for r in job_parts(ctx, "allocate")) - \
        sum(Decimal(str(r["qty"])) for r in job_parts(ctx, "return")) - sum(Decimal(str(r["qty"])) for r in used)
    if left != 0:
        raise StepFailed(f"{left} still allocated to the job after its check-in")
    parts = {r["part_number"]: whole(r["qty"]) for r in used}
    ctx.data.setdefault("job", {})["parts_used"] = parts
    return {"parts_used": parts}


# Phase 5 slice 5.1 step 4 (approved spec, Derek 2026-12-19, "Seed one switch"; Derek chose Mei
# 2026-12-20): the seed gives Mei Chen (tech) the 'stock' switch. She receives a delivery herself;
# Jordan (tech, no switch) is refused.

MEI = "mei.chen@grandriver.test"
JORDAN = "jordan.price@grandriver.test"
RECEIVED = ("SK-220", 2)


def real_receive_with_switch(ctx: Context) -> dict:
    """Mei, signed in as herself, receives SK-220 x 2 into Shop the way the Part page does (an
    inventory_moves receive row); Shop's on hand goes up by 2. Jordan, a tech without the switch,
    tries 1 and is refused with inventory's words; on hand doesn't move for it."""
    part, qty = RECEIVED
    items = office(ctx).get(f"inventory_item_v1?select=id,location_id&part_number=eq.{part}&location_name=eq.Shop")
    if len(items) != 1:
        raise StepFailed(f"expected one {part} in Shop, found {len(items)}")
    row = {"item_id": items[0]["id"], "kind": "receive", "qty": qty, "location_id": items[0]["location_id"]}
    before = on_hand(ctx)[part]
    mei = sign_in(ctx, MEI, ctx.password)
    code, answer = mei.insert_only("inventory_moves", row)
    if code >= 300:
        raise StepFailed(f"Mei's receive of {part} x {qty} gave HTTP {code}: {answer}")
    after_mei = on_hand(ctx)[part]

    jordan = sign_in(ctx, JORDAN, ctx.password)
    code, answer = jordan.insert_only("inventory_moves", dict(row, qty=1))
    refused = code >= 300
    words = answer.get("message") if isinstance(answer, dict) else str(answer)
    after_jordan = on_hand(ctx)[part]
    return {
        "received_by": "Mei Chen",
        "received": {part: qty},
        "stock_change": {part: whole(Decimal(str(after_mei)) - Decimal(str(before)))},
        "without_switch": {
            "tech": "Jordan Price",
            "blocked": refused,
            "message": words if refused else None,
            "stock_change": {part: whole(Decimal(str(after_jordan)) - Decimal(str(after_mei)))},
        },
    }


def real_invoice(ctx: Context) -> dict:
    """The office makes the invoice from the finished job (money_draft_from_job) and approves it
    (money_approve, a person): its lines, totals and number as money worked them out."""
    job_id = ctx.data.get("job_id")
    if not job_id:
        raise StepFailed("step 3 made no job")
    priya = office(ctx)
    settings = one(priya.get("money_settings?select=next_invoice_number"), "Grand River's money settings")
    code, invoice_id = priya.rpc("money_draft_from_job", {"job_id": job_id})
    if code != 200 or not isinstance(invoice_id, str):
        raise StepFailed(f"money_draft_from_job gave HTTP {code}: {invoice_id}")
    code, number = priya.rpc("money_approve", {"invoice_id": invoice_id})
    if code != 200:
        raise StepFailed(f"money_approve gave HTTP {code}: {number}")
    inv = one(priya.get(f"money_invoice_v1?select=number,status,subtotal_cents,tax_name,tax_cents,total_cents,"
                        f"currency,job_id&id=eq.{invoice_id}"), "the invoice")
    if inv["status"] != "approved" or inv["job_id"] != job_id:
        raise StepFailed(f"the invoice isn't approved for this job: {inv}")
    lines: dict[str, int] = {}
    for line in priya.get(f"money_invoice_lines?select=kind,part_number,amount_cents,position"
                          f"&invoice_id=eq.{invoice_id}&order=position"):
        key = "labour" if line["kind"] == "labour" else line["part_number"] or line["kind"]
        lines[key] = lines.get(key, 0) + line["amount_cents"]
    want = settings["next_invoice_number"]
    ctx.data["invoice_id"] = invoice_id  # step 9 checks Other Shop can't see it
    return {"lines": lines, "subtotal": inv["subtotal_cents"], "tax_name": inv["tax_name"],
            "tax": inv["tax_cents"], "total": inv["total_cents"], "currency": inv["currency"],
            "invoice_number": "next for Grand River" if inv["number"] == want == number
            else f"{inv['number']} (the next number was {want})"}


def real_ask(ctx: Context) -> dict:
    """Priya asks "How many open jobs are there?" through ai's own service code (modules/ai/service,
    the Asker the HTTP service runs) with the fake model: no AI key, no network. The question runs
    as her, with her sign-in token, so the answer must match what her own Jobs list counts as open
    (not done, not cancelled). It is logged once, with its cost, in her past questions."""
    service_dir = ROOT / "modules" / "ai" / "service"
    if str(service_dir) not in sys.path:
        sys.path.insert(0, str(service_dir))
    from hbs_ai.ask import Asker  # noqa: E402
    from hbs_ai.fake_questions import DEMO_QUERIES, OPEN_JOBS  # noqa: E402
    from hbs_ai.models import FakeModel  # noqa: E402
    from hbs_ai.settings import DEFAULT_MODEL, Settings  # noqa: E402

    priya = office(ctx)
    require_local(priya.api)
    if not ctx.service:
        raise StepFailed("no local service key: the AI service's code needs it")
    settings = Settings(supabase_url=priya.api, anon_key=priya.key, service_key=ctx.service,
                        model=DEFAULT_MODEL)
    asked_before = len(priya.get("ai_question_v1?select=id&question=eq." + urllib.parse.quote(OPEN_JOBS)))
    result = Asker(settings, FakeModel(DEFAULT_MODEL, DEMO_QUERIES)).ask(priya.token, OPEN_JOBS)
    listed = len(priya.get("jobs_job_v1?select=id&status=not.in.(done,cancelled)"))
    asked_after = len(priya.get("ai_question_v1?select=id&question=eq." + urllib.parse.quote(OPEN_JOBS)))
    value = (result.rows or [{}])[0].get("open_jobs") if result.status == "answered" else None
    return {"status": result.status, "answer": result.message,
            "same as the open jobs on her Jobs list": value == listed,
            "logged in her past questions": asked_after - asked_before}


COUNT_LINE = re.compile(r"^(\d+) suggestions? for (\d+) open jobs?\.")


def seen_by(who: Session, path: str) -> int:
    """How many rows `who` gets back; a refusal (401/403) is none seen. Anything else fails."""
    code, body = call("GET", f"{who.api}/rest/v1/{path}", who.key, bearer=who.token)
    if code in (401, 403):
        return 0
    if code != 200 or not isinstance(body, list):
        raise StepFailed(f"{who.email}: GET {path.split('?')[0]} gave HTTP {code}")
    return len(body)


def real_suggest_techs(ctx: Context) -> dict:
    """Priya (office) presses Suggest techs through ai's own service code (modules/ai/service, the
    Suggester the HTTP service runs) with the fake model, as the Playwright run does: no AI key, no
    network. Every pick must be on scheduling's own list (scheduling_who_can_do) for an open job
    on that day. She approves the first; the job is then on that person's schedule that day,
    decided and assigned by her. Olive (Other Shop) sees none of it and can't approve another."""
    service_dir = ROOT / "modules" / "ai" / "service"
    if str(service_dir) not in sys.path:
        sys.path.insert(0, str(service_dir))
    from hbs_ai.models import FakeModel  # noqa: E402
    from hbs_ai.settings import DEFAULT_MODEL, Settings  # noqa: E402
    from hbs_ai.suggest import Suggester  # noqa: E402

    priya = office(ctx)
    require_local(priya.api)
    if not ctx.service:
        raise StepFailed("no local service key: the AI service's code needs it")
    settings = Settings(supabase_url=priya.api, anon_key=priya.key, service_key=ctx.service,
                        model=DEFAULT_MODEL)
    result = Suggester(settings, FakeModel(DEFAULT_MODEL, {})).suggest(priya.token)
    if result.status != "suggested" or not result.agent_log_id:
        raise StepFailed(f"the press gave {result.status}: {result.message}")
    # A fixed order: suggestions often share a day and start time, and a tie broken by the random id
    # approved a different person from run to run (step 17's count for Marcus moved; 2026-12-23).
    rows_ = priya.get("ai_suggestion_v1?select=id,job_id,job_number,user_id,person_name,work_on,status"
                      f"&agent_log_id=eq.{result.agent_log_id}&order=work_on,start_time,job_number,person_name")
    counted = COUNT_LINE.match(result.message)

    open_jobs = {r["id"] for r in priya.get("jobs_job_v1?select=id&status=eq.open")}
    can_do = True
    for r in rows_:
        code, people = priya.rpc("scheduling_who_can_do", {"job_id": r["job_id"], "on_day": r["work_on"]})
        if code != 200 or not isinstance(people, list):
            raise StepFailed(f"scheduling_who_can_do gave HTTP {code}: {people}")
        if r["job_id"] not in open_jobs or r["user_id"] not in {p["user_id"] for p in people}:
            can_do = False

    if not rows_:
        raise StepFailed("no suggestion came back: nothing to approve")
    first = rows_[0]
    code, body = priya.rpc("ai_approve_suggestion", {"id": first["id"]})
    decided = one(priya.get(f"ai_suggestion_v1?select=status,decided_by_name&id=eq.{first['id']}"),
                  "the approved suggestion")
    job = one(priya.get(f"jobs_job_v1?select=status&id=eq.{first['job_id']}"), "the approved job")
    placed = priya.get(f"scheduling_assignment_v1?select=user_id,work_on&job_id=eq.{first['job_id']}")
    assigned_by = local_sql(f"select assigned_by from public.assignments where job_id = {sql_text(first['job_id'])}")
    me = one(priya.get(f"users?select=id&email={eq(PRIYA)}"), "Priya")

    # Olive: none of it, and she can't approve one still proposed.
    still = [r for r in rows_[1:] if r["status"] == "proposed"]
    olive = sign_in(ctx, OLIVE, ctx.password)
    ids = ",".join(r["id"] for r in rows_)
    sees = {
        "the suggestions": seen_by(olive, f"ai_suggestion_v1?select=id&id=in.({ids})")
        + seen_by(olive, f"ai_suggestions?select=id&id=in.({ids})"),
        "the press": seen_by(olive, f"agent_log?select=id&id=eq.{result.agent_log_id}"),
        "the approved job's schedule": seen_by(olive, f"assignments?select=id&job_id=eq.{first['job_id']}")
        + seen_by(olive, f"scheduling_assignment_v1?select=job_id&job_id=eq.{first['job_id']}"),
    }
    olive_approved = 0
    if still:
        before = local_sql(f"select status from public.ai_suggestions where id = {sql_text(still[0]['id'])}")
        o_code, _ = olive.rpc("ai_approve_suggestion", {"id": still[0]["id"]})
        after = local_sql(f"select status from public.ai_suggestions where id = {sql_text(still[0]['id'])}")
        olive_approved = int(o_code < 300 or before != after)

    return {
        "status": result.status,
        "count line": bool(counted) and int(counted.group(1)) == len(rows_) == result.saved,
        "at least one suggestion": len(rows_) >= 1,
        "all proposed": all(r["status"] == "proposed" for r in rows_),
        "each pick can do that job on that day": can_do,
        "approved one": {
            "job": first["job_number"],
            "person": first["person_name"],
            "answer": body[0]["status"] if code == 200 and isinstance(body, list) and body else f"HTTP {code}",
            "suggestion": decided["status"],
            "job status": job["status"],
            "on that person's schedule that day": [(p["user_id"], p["work_on"]) for p in placed]
            == [(first["user_id"], first["work_on"])],
            "decided by": decided["decided_by_name"],
            "assigned by her": [row[0] for row in assigned_by] == [me["id"]],
        },
        "Other Shop sees": sees,
        "Other Shop approved": olive_approved,
    }


# ---------------------------------------------------------------------------------------------
# Steps 11, 11a, 11b (Phase 5 slice 5.2, work orders): Acme's lathe move, the worked example of
# oversight/PHASE5_PROPOSAL_2026-12-19.md, built in the run itself through the app's own calls
# (the overseer, 2026-12-20: not in the seed, so no seed count, image or earlier answer changes).
# Dana (admin) adds the Rigging certification kind and records Tom's; Priya (office) adds the
# customer, site, lathe, job type and job, its five work orders and their people. All five are
# "ours" in 5.2. WO 4 needs Rigging: supervisor Aaron (none), crew Tom (holds it): no warning.
# WO 5 needs Rigging: supervisor Aaron, crew Jordan (neither holds it): the warning. Every work
# order is on a day more than a week out, so the week's schedule is as before.
# ---------------------------------------------------------------------------------------------

LATHE_DAY = 14  # today + 14: more than a week out
LATHE = {
    "customer": "Acme Fixtures Ltd.", "site": "Bay 4 plant", "street": "75 Dunbar Rd",
    "city": "Cambridge", "province": "ON", "postal_code": "N1R 5S6",
    "equipment": "CNC lathe L-3", "job_type": "Machine move", "kind": "Rigging",
}
# (title, needs Rigging, supervisor, crew). Work order 1 is the job's own: retitled, and its day
# and supervisor come from the job's schedule (scheduling_assign), as the Work order form does.
LATHE_WORK_ORDERS = [
    ("Cut, dig out, pour slab", False, "Marcus Bell", []),
    ("Inspect slab", False, "Mei Chen", []),
    ("Disconnect power", False, "Jordan Price", []),
    ("Rig and move", True, "Aaron Little", ["Tom Kowalczyk"]),
    ("Set, level, anchor", True, "Aaron Little", ["Jordan Price"]),
]


def must(code: int, body: object, what: str) -> object:
    if code >= 300:
        message = body.get("message", body) if isinstance(body, dict) else body
        raise StepFailed(f"{what} gave HTTP {code}: {message}")
    return body


def person_id(s: Session, name: str) -> str:
    return one(s.get(f"users?select=id,full_name&full_name={eq(name)}"), name)["id"]


def real_lathe_move(ctx: Context) -> dict:
    today = shop_today()
    work_on = (today + timedelta(days=LATHE_DAY)).isoformat()
    dana = sign_in(ctx, GR_OWNER, ctx.password)
    priya = office(ctx)

    # Dana: the Rigging kind (people's Certifications screen) and Tom's (Add certification).
    kind = must(*dana.insert("certification_kinds?select=id,name", {"name": LATHE["kind"], "notes": None}),
                "adding the Rigging certification")[0]
    tom_id = person_id(dana, "Tom Kowalczyk")
    must(*dana.insert("person_certifications?select=id", {
        "user_id": tom_id, "kind_id": kind["id"], "issued_on": (today - timedelta(days=30)).isoformat(),
        "expires_on": (today + timedelta(days=365)).isoformat(), "note": None}), "Tom's Rigging")

    # Priya: customer and site (customers_add_customer, as Add customer does), the lathe, the job type.
    cust_id = must(*priya.rpc("customers_add_customer", {
        "name": LATHE["customer"], "contact_name": None, "phone": None, "email": None, "notes": None,
        "site_name": LATHE["site"], "street": LATHE["street"], "city": LATHE["city"],
        "province": LATHE["province"], "postal_code": LATHE["postal_code"], "site_notes": None}),
        "adding Acme")
    site = one(priya.get(f"customer_sites?select=id&customer_id=eq.{cust_id}"), "Acme's site")
    equip = must(*priya.insert("customer_equipment?select=id", {
        "site_id": site["id"], "name": LATHE["equipment"]}), "adding the lathe")[0]
    must(*priya.rpc("jobs_save_job_type", {"job_type_id": None, "name": LATHE["job_type"],
                                           "usual_labour_minutes": 480, "kind_ids": []}),
         "adding the job type")
    jtype = one(priya.get(f"job_types?select=id&name={eq(LATHE['job_type'])}"), "the job type")
    made = must(*priya.insert("jobs?select=id,number", {
        "customer_id": cust_id, "site_id": site["id"], "equipment_id": equip["id"],
        "job_type_id": jtype["id"], "description": f"{LATHE['job_type']}: {LATHE['equipment']}"}),
        "adding the job")[0]
    job_id = made["id"]
    ctx.data["lathe_job"] = job_id

    # Work order 1 came with the job; 2 to 5 are added. Each saved as the Work order form does.
    first = one(priya.get(f"work_order_v1?select=id&job_id=eq.{job_id}&number=eq.1"), "work order 1")
    ids: list[str] = []
    for n, (title, rigging, _sup, _crew) in enumerate(LATHE_WORK_ORDERS, start=1):
        wo_id = must(*priya.rpc("jobs_save_work_order", {
            "work_order_id": first["id"] if n == 1 else None, "job_id": job_id, "title": title,
            "work_on": None if n == 1 else work_on, "start_time": None if n == 1 else "08:00",
            "expected_minutes": None if n == 1 else 240, "notes": None,
            "kind_ids": [kind["id"]] if rigging else []}), f"saving work order {n}")
        ids.append(str(wo_id))
    # People: work order 1 through the job's schedule; the others by their own writers.
    for n, (title, _rigging, sup, crew) in enumerate(LATHE_WORK_ORDERS, start=1):
        if n == 1:
            must(*priya.rpc("scheduling_assign", {"job_id": job_id, "user_id": person_id(priya, sup),
                                                  "work_on": work_on, "start_time": None,
                                                  "expected_minutes": None}), "scheduling work order 1")
        else:
            must(*priya.rpc("scheduling_set_supervisor", {"work_order_id": ids[n - 1],
                                                          "user_id": person_id(priya, sup)}),
                 f"work order {n}'s supervisor")
        for name in crew:
            must(*priya.rpc("scheduling_add_crew", {"work_order_id": ids[n - 1],
                                                    "user_id": person_id(priya, name)}),
                 f"work order {n}'s crew")

    rows = priya.get(f"scheduling_work_order_v1?select=number,title,status,work_on,supervisor_name,"
                     f"crew_names,required_kind_ids&job_id=eq.{job_id}&order=number")
    job_no = one(priya.get(f"jobs_job_v1?select=number,status&id=eq.{job_id}"), "the job")
    return {
        "customer": LATHE["customer"], "job_type": LATHE["job_type"], "job status": job_no["status"],
        # Read back, never hard-coded: the next number after step 3's job.
        "job number is the next one": job_no["number"] == ctx.data.get("job", {}).get("job_number", -1) + 1,
        "work orders": [
            {"number": r["number"], "title": r["title"], "status": r["status"],
             "day": day((date.fromisoformat(r["work_on"]) - today).days) if r["work_on"] else None,
             "supervisor": r["supervisor_name"], "crew": r["crew_names"],
             "needs": ["Rigging"] if kind["id"] in (r["required_kind_ids"] or []) else []}
            for r in rows],
    }


def lathe_work_order(ctx: Context, number: int) -> dict:
    job_id = ctx.data.get("lathe_job")
    if not job_id:
        raise StepFailed("step 11 made no lathe move job")
    today = shop_today()
    priya = office(ctx)
    r = one(priya.get(f"scheduling_work_order_v1?select=title,supervisor_name,crew_names,warnings"
                      f"&job_id=eq.{job_id}&number=eq.{number}"), f"work order {number}")
    out: dict = {"title": r["title"], "saved": True, "supervisor": r["supervisor_name"],
                 "crew": r["crew_names"], "warnings": len(r["warnings"] or [])}
    for w in r["warnings"] or []:
        m = re.fullmatch(rf"Warning: Nobody on this work order holds (.+) on ({MESSAGE_DATE})\.", w)
        out["warning"] = ({"nobody holds": m.group(1), "day": relative(m.group(2), today)} if m
                          else f"not as expected: {w}")
    return out


def real_lathe_wo4(ctx: Context) -> dict:
    return lathe_work_order(ctx, 4)


def real_lathe_wo5(ctx: Context) -> dict:
    return lathe_work_order(ctx, 5)


# ---------------------------------------------------------------------------------------------
# Phase 5 slice 5.3 (Derek approved 2026-12-20, oversight/SPEC_DRAFT_5_3_field_work.md "Fake
# shop"): the lathe move's field work, per work order. Steps 12 to 12b continue steps 11 to 11b.
# The tablet's calls are made the way the offline app makes them (apps/web/src/lib/offline:
# jobs_check_out_work_order, then one jobs_check_in per work order); the device itself is proved
# by apps/web/tests/offline-work-orders.spec.ts.
#   12  The office finishes work orders 1 to 3 (jobs_mark_work_order_done), as jobs says to: the
#       check-in that finishes the last work order then turns the job done.
#   12a Priya adds two more riggers to WO 4, a new part (machine skates, received into Shop) and
#       puts 2 skates on WO 4. Aaron, the supervisor of WO 4 and WO 5, takes both out on two
#       tablets at once. WO 4 comes back done: time for him and his three riggers, 1 skate used,
#       the other back on the shelf. The job isn't done yet (WO 5 is out).
#   12b WO 5 comes back done: time for Aaron and Jordan, one box of anchors used. The job turns
#       done, its labour is the sum of every time line, and the draft invoice's labour says the same.
# Nothing in the seed changes: the skate part is added here, like the lathe move itself.
# ---------------------------------------------------------------------------------------------

AARON = "aaron.little@grandriver.test"
LATHE_RIGGERS = ["Mei Chen", "Marcus Bell"]  # added to WO 4's crew in 12a (Tom is on it from 11)
SKATE = {"part_number": "SKT-10T", "name": "Machine skate, 10 t", "category": "rigging", "unit": "each",
         "cost_cents": 18500, "price_cents": 29500, "barcode": None, "reorder_level": 0}
SKATES_IN = 2   # received into Shop, then put on WO 4
SKATES_USED = 1
ANCHORS = ("FST-ANCH-12", 1)  # a seed part (Wedge anchor 1/2 in, box of 25): used on WO 5
# Minutes per person, per work order: 1800 on WO 4, 480 on WO 5, 2280 (38 h) in all.
LATHE_TIME = {
    4: {"Aaron Little": 480, "Tom Kowalczyk": 480, "Mei Chen": 420, "Marcus Bell": 420},
    5: {"Aaron Little": 240, "Jordan Price": 240},
}


def lathe_job(ctx: Context) -> str:
    job_id = ctx.data.get("lathe_job")
    if not job_id:
        raise StepFailed("step 11 made no lathe move job")
    return job_id


def lathe_wo_id(ctx: Context, number: int) -> str:
    return one(office(ctx).get(f"work_order_v1?select=id&job_id=eq.{lathe_job(ctx)}&number=eq.{number}"),
               f"work order {number}")["id"]


def lathe_statuses(ctx: Context) -> dict:
    rows = office(ctx).get(f"work_order_v1?select=number,status&job_id=eq.{lathe_job(ctx)}&order=number")
    return {str(r["number"]): r["status"] for r in rows}


def names_by_id(ctx: Context) -> dict[str, str]:
    return {r["id"]: r["full_name"] for r in office(ctx).get("users?select=id,full_name")}


def real_lathe_finish_1_to_3(ctx: Context) -> dict:
    priya = office(ctx)
    for n in (1, 2, 3):
        must(*priya.rpc("jobs_mark_work_order_done", {"work_order_id": lathe_wo_id(ctx, n)}),
             f"marking work order {n} done")
    job = one(priya.get(f"jobs_job_v1?select=status&id=eq.{lathe_job(ctx)}"), "the lathe job")
    return {"work orders": lathe_statuses(ctx), "job status": job["status"]}


def lathe_check_in(ctx: Context, number: int, parts_used: list[dict]) -> dict:
    """Aaron's tablet sends work order `number` back: one time line per person (user_id = the person),
    parts used, done today; sent twice, as a tablet that lost its signal does. Applied exactly once."""
    packet = ctx.data.get(f"lathe_packet_{number}")
    if not packet:
        raise StepFailed(f"work order {number} wasn't taken out")
    ids = {v: k for k, v in names_by_id(ctx).items()}
    body = {
        "id": str(uuid.uuid4()), "client_id": packet["client_id"], "user_id": packet["user_id"],
        "checkout_id": packet["checkout_id"], "done_on": shop_today().isoformat(),
        "time_entries": [{"id": str(uuid.uuid4()), "minutes": m, "user_id": ids[name]}
                         for name, m in LATHE_TIME[number].items()],
        "notes": [], "photos": [], "parts_used": parts_used,
    }
    aaron = sign_in(ctx, AARON, ctx.password)
    answers = [must(*aaron.rpc("jobs_check_in", {"checkin": body}), f"checking in work order {number}")
               for _ in range(2)]
    if answers[0] != answers[1]:
        raise StepFailed(f"the two sends of work order {number} got different answers: {answers}")
    answer = answers[0] if isinstance(answers[0], dict) else {}
    wo = lathe_wo_id(ctx, number)
    names = names_by_id(ctx)
    lines = office(ctx).get(f"jobs_field_work_v1?select=user_id,minutes,entered_by,needs_review"
                            f"&kind=eq.time&work_order_id=eq.{wo}")
    time: dict[str, int] = {}
    for t in lines:
        time[names.get(t["user_id"], "someone else")] = time.get(names.get(t["user_id"], "someone else"), 0) + t["minutes"]
    return {"outcome": answer.get("outcome"), "problems": answer.get("problems") or [],
            "time": dict(sorted(time.items())),
            "entered by the supervisor": all(t["entered_by"] == packet["user_id"] for t in lines),
            "lines": len(lines)}


def wo_parts(ctx: Context, number: int) -> dict[str, dict[str, int | float]]:
    """Each part's allocate, use and return totals on one work order (inventory_job_parts_v1)."""
    wo = lathe_wo_id(ctx, number)
    out: dict[str, dict[str, Decimal]] = {}
    for r in office(ctx).get(f"inventory_job_parts_v1?select=kind,part_number,qty&work_order_id=eq.{wo}"):
        part = out.setdefault(r["part_number"], {})
        part[r["kind"]] = part.get(r["kind"], Decimal(0)) + Decimal(str(r["qty"]))
    return {p: {k: whole(q) for k, q in sorted(kinds.items())} for p, kinds in sorted(out.items())}


def real_lathe_wo4_field(ctx: Context) -> dict:
    priya = office(ctx)
    wo4, wo5 = lathe_wo_id(ctx, 4), lathe_wo_id(ctx, 5)
    for name in LATHE_RIGGERS:
        must(*priya.rpc("scheduling_add_crew", {"work_order_id": wo4, "user_id": person_id(priya, name)}),
             f"adding {name} to work order 4")

    # The skates: a new part (as the Part form saves it), 2 received into Shop, both put on WO 4.
    item = must(*priya.insert("inventory_items?select=id", SKATE), "adding the skate part")[0]
    shop = one(priya.get("inventory_item_v1?select=location_id&part_number=eq.SK-220&location_name=eq.Shop"),
               "Shop")["location_id"]
    code, answer = priya.insert_only("inventory_moves", {"item_id": item["id"], "kind": "receive",
                                                         "qty": SKATES_IN, "location_id": shop})
    if code >= 300:
        raise StepFailed(f"receiving the skates gave HTTP {code}: {answer}")
    must(*priya.rpc("inventory_allocate_work_order", {"work_order_id": wo4, "item_id": item["id"],
                                                      "qty": SKATES_IN, "location_id": shop}),
         "putting the skates on work order 4")

    # Aaron takes WO 4 and WO 5 out, on two tablets.
    aaron = sign_in(ctx, AARON, ctx.password)
    names = names_by_id(ctx)
    for number, wo in ((4, wo4), (5, wo5)):
        packet = must(*aaron.rpc("jobs_check_out_work_order",
                                 {"work_order_id": wo, "device_id": f"known-answer-tablet-wo{number}"}),
                      f"taking out work order {number}")
        if not isinstance(packet, dict) or packet.get("work_order_id") != wo:
            raise StepFailed(f"work order {number}'s packet is for something else: {packet}")
        ctx.data[f"lathe_packet_{number}"] = packet
    out_now = priya.get(f"jobs_work_order_checkout_v1?select=number,person_name,device_id&job_id=eq.{lathe_job(ctx)}"
                        f"&order=number")
    p4 = ctx.data["lathe_packet_4"]
    skate_line = next((a for a in (p4.get("parts") or {}).get("allocated", []) if a["item_id"] == item["id"]), None)

    done = lathe_check_in(ctx, 4, [{"id": str(uuid.uuid4()), "item_id": item["id"], "qty": SKATES_USED}])
    job = one(priya.get(f"jobs_job_v1?select=status&id=eq.{lathe_job(ctx)}"), "the lathe job")
    return {
        "out at once": [{"work order": r["number"], "tablet of": r["person_name"], "device": r["device_id"]}
                        for r in out_now],
        "packet": {"work order": p4.get("work_order_number"), "title": p4.get("work_order_title"),
                   "supervisor": names.get(p4.get("user_id", ""), "someone else"),
                   "crew": sorted(c["name"] for c in p4.get("crew") or []),
                   "time per person": p4.get("time_per_person"), "warnings": len(p4.get("warnings") or []),
                   "skates": whole(skate_line["qty"]) if skate_line else 0},
        "check-in": done,
        "parts": wo_parts(ctx, 4),
        "work orders": lathe_statuses(ctx),
        "job status": job["status"],
    }


def real_lathe_wo5_field(ctx: Context) -> dict:
    priya = office(ctx)
    part, qty = ANCHORS
    anchor = one(priya.get(f"inventory_item_v1?select=id&part_number=eq.{part}&location_name=eq.Shop"), part)
    done = lathe_check_in(ctx, 5, [{"id": str(uuid.uuid4()), "item_id": anchor["id"], "qty": qty}])
    job_id = lathe_job(ctx)
    job = one(priya.get(f"jobs_job_v1?select=status,labour_minutes&id=eq.{job_id}"), "the lathe job")
    entered = sum(t["minutes"] for t in priya.get(f"jobs_field_work_v1?select=minutes&kind=eq.time&job_id=eq.{job_id}"
                                                   f"&needs_review=is.false"))
    invoice_id = must(*priya.rpc("money_draft_from_job", {"job_id": job_id}), "the draft invoice")
    labour = sum(Decimal(str(r["qty"])) for r in priya.get(f"money_invoice_lines?select=qty&kind=eq.labour"
                                                          f"&invoice_id=eq.{invoice_id}"))
    return {
        "check-in": done,
        "parts": wo_parts(ctx, 5),
        "work orders": lathe_statuses(ctx),
        "job status": job["status"],
        "labour_h": hours(job["labour_minutes"] or 0),
        "labour is the sum of every time line": job["labour_minutes"] == entered,
        "invoice labour_h": str(labour.normalize()),
    }


# ---------------------------------------------------------------------------------------------
# Phase 5 slice 5.4 (Derek approved 2026-12-21, oversight/SPEC_DRAFT_5_4_planning.md "Fake shop"):
# outside and client work, vendors, a permit, waits-for and warnings, on a new Acme job, "Move the
# grinder to Bay 5", so steps 11 to 12b keep their answers. Built in the run itself through the
# app's own calls (jobs_save_work_order_plan as the Work order form saves, jobs_save_permit as the
# Permits tab does); the seed's vendors are picked by name. Nothing in the seed changes.
#   13  Priya plans the five work orders of the worked example and the building permit (needed).
#       Refused, as they must be: a person on the job's schedule while WO 1 is outside (scheduling,
#       by design), crew on the client's WO 3, WO 1 waiting for itself, and a waits-for loop.
#       Warned, not refused: WO 1's permit isn't approved. The vendor cost: Priya sees it, Tom doesn't.
#   13a Aaron takes WO 4 out while WO 2 and WO 3 aren't done: allowed, and the packet warns. WO 1
#       (outside) can't be taken out at all.
#   13b The permit approved, WO 1 to 3 marked done by the office: every warning is gone by itself.
#   13c WO 4 back done, WO 5 out and back done: the job is done, and its invoice's labour is the
#       time lines' alone (the vendor cost isn't billed in 5.4).
# ---------------------------------------------------------------------------------------------

GRINDER_DAY = LATHE_DAY + 7  # today + 21: after the lathe move, more than a week out
GRINDER = {"equipment": "Surface grinder SG-2", "description": "Move the grinder to Bay 5"}
GRINDER_QUOTE_DAYS = 14  # WO 1's quote is good until 14 days after its day: in the future, no warning
GRINDER_COST = 480000    # $4,800
# (title, kind, vendor, waits for, supervisor, crew)
GRINDER_WORK_ORDERS = [
    ("Cut, dig out, pour slab", "outside", "Bayview Concrete", [], None, []),
    ("Inspect slab", "outside", "Northline Engineering", [1], None, []),
    ("Disconnect power", "client", None, [], None, []),
    ("Rig and move", "ours", None, [2, 3], "Aaron Little", ["Tom Kowalczyk"]),
    ("Set, level, anchor", "ours", None, [4], "Aaron Little", []),
]
GRINDER_PERMIT = {"kind": "Building permit", "issued_by": "City of Cambridge", "number": "BP-2027-0031",
                  "cost_cents": 32000}
# Minutes per person when WO 4 and WO 5 come back: 480 + 120 = 600 (10 h) in all.
GRINDER_TIME = {4: {"Aaron Little": 240, "Tom Kowalczyk": 240}, 5: {"Aaron Little": 120}}


def refused(code: int, body: object, what: str) -> str:
    """The database's sentence for something that must be refused; a step failure if it went through."""
    if code < 300:
        raise StepFailed(f"{what} went through; it must be refused")
    return str(body.get("message", body)) if isinstance(body, dict) else str(body)


def grinder_job(ctx: Context) -> str:
    job_id = ctx.data.get("grinder_job")
    if not job_id:
        raise StepFailed("step 13 made no grinder move job")
    return job_id


def grinder_wo_id(ctx: Context, number: int) -> str:
    return one(office(ctx).get(f"work_order_v1?select=id&job_id=eq.{grinder_job(ctx)}&number=eq.{number}"),
               f"grinder work order {number}")["id"]


def dated_words(message: str, today: date) -> str:
    """A warning with each date in it ("Jan 20, 2027") written as a relative day ("today+21"), so
    the answer reads the same on any day (explore #16's "..., which is booked until 12:00 PM on
    Jan 20, 2027." names the grinder move's day, today + 21)."""
    return re.sub(MESSAGE_DATE, lambda m: relative(m.group(0), today), message)


def grinder_warnings(ctx: Context) -> dict[str, list[str]]:
    """jobs_work_order_warnings_v1 for every work order of the grinder job, in its order ([] = none);
    dates in the words as relative days (dated_words)."""
    today = shop_today()
    out: dict[str, list[str]] = {}
    for n in range(1, len(GRINDER_WORK_ORDERS) + 1):
        out[str(n)] = []
    for r in office(ctx).get(f"jobs_work_order_warnings_v1?select=number,message,position"
                             f"&job_id=eq.{grinder_job(ctx)}&order=number,position"):
        out[str(r["number"])].append(dated_words(r["message"], today))
    return out


def grinder_statuses(ctx: Context) -> dict:
    rows = office(ctx).get(f"work_order_v1?select=number,status&job_id=eq.{grinder_job(ctx)}&order=number")
    return {str(r["number"]): r["status"] for r in rows}


def real_grinder_move(ctx: Context) -> dict:
    today = shop_today()
    work_on = today + timedelta(days=GRINDER_DAY)
    priya = office(ctx)

    # The lathe move's customer, site and job type (step 11); a new machine and job.
    cust = one(priya.get(f"customers?select=id&name={eq(LATHE['customer'])}"), "Acme")
    site = one(priya.get(f"customer_sites?select=id&customer_id=eq.{cust['id']}"), "Acme's site")
    equip = must(*priya.insert("customer_equipment?select=id", {"site_id": site["id"], "name": GRINDER["equipment"]}),
                 "adding the grinder")[0]
    jtype = one(priya.get(f"job_types?select=id&name={eq(LATHE['job_type'])}"), "the job type")
    job_id = must(*priya.insert("jobs?select=id", {
        "customer_id": cust["id"], "site_id": site["id"], "equipment_id": equip["id"],
        "job_type_id": jtype["id"], "description": GRINDER["description"]}), "adding the job")[0]["id"]
    ctx.data["grinder_job"] = job_id

    vendors = {r["name"]: r["id"] for r in priya.get("customers_vendor_v1?select=id,name")}
    first = one(priya.get(f"work_order_v1?select=id&job_id=eq.{job_id}&number=eq.1"), "work order 1")
    ids: list[str] = []
    for n, (title, kind, vendor, waits, _sup, _crew) in enumerate(GRINDER_WORK_ORDERS, start=1):
        if vendor and vendor not in vendors:
            raise StepFailed(f"the seed has no vendor {vendor}")
        wo_id = must(*priya.rpc("jobs_save_work_order_plan", {
            "work_order_id": first["id"] if n == 1 else None, "job_id": job_id, "title": title,
            "work_on": work_on.isoformat(), "start_time": "08:00", "expected_minutes": 240, "notes": None,
            "kind_ids": [], "kind": kind, "waits_for_ids": [ids[w - 1] for w in waits],
            "vendor_id": vendors[vendor] if vendor else None,
            "vendor_cost_cents": GRINDER_COST if n == 1 else None,
            "vendor_quote_good_until": (work_on + timedelta(days=GRINDER_QUOTE_DAYS)).isoformat() if n == 1 else None,
        }), f"saving work order {n}")
        ids.append(str(wo_id))
    for n, (_t, _k, _v, _w, sup, crew) in enumerate(GRINDER_WORK_ORDERS, start=1):
        if sup:
            must(*priya.rpc("scheduling_set_supervisor", {"work_order_id": ids[n - 1], "user_id": person_id(priya, sup)}),
                 f"work order {n}'s supervisor")
        for name in crew:
            must(*priya.rpc("scheduling_add_crew", {"work_order_id": ids[n - 1], "user_id": person_id(priya, name)}),
                 f"work order {n}'s crew")
    permit = must(*priya.rpc("jobs_save_permit", {
        "permit_id": None, "job_id": job_id, **GRINDER_PERMIT, "status": "needed", "valid_from": None,
        "valid_to": None, "notes": None, "work_order_ids": [ids[0]]}), "adding the building permit")
    ctx.data["grinder_permit"] = str(permit)

    # What must be refused, with the database's own sentence.
    marcus = person_id(priya, "Marcus Bell")
    refusals = {
        "a person on the job while WO 1 is outside": refused(*priya.rpc("scheduling_assign", {
            "job_id": job_id, "user_id": marcus, "work_on": work_on.isoformat(), "start_time": None,
            "expected_minutes": None}), "scheduling the job to a person"),
        "crew on the client's WO 3": refused(*priya.rpc("scheduling_add_crew", {
            "work_order_id": ids[2], "user_id": marcus}), "crew on work order 3"),
        "WO 1 waits for itself": refused(*priya.rpc("jobs_set_waits_for", {
            "work_order_id": ids[0], "waits_for_ids": [ids[0]]}), "work order 1 waiting for itself"),
        "WO 2 waits for WO 4": refused(*priya.rpc("jobs_set_waits_for", {
            "work_order_id": ids[1], "waits_for_ids": [ids[0], ids[3]]}), "a waits-for loop"),
    }

    names = {v: k for k, v in vendors.items()}
    rows = priya.get(f"work_order_v1?select=id,number,title,kind,status,work_on,vendor_id,vendor_quote_good_until"
                     f"&job_id=eq.{job_id}&order=number")
    sched = {r["number"]: r for r in priya.get(f"scheduling_work_order_v1?select=number,supervisor_name,crew_names"
                                                f"&job_id=eq.{job_id}")}
    waits_rows = priya.get(f"work_order_waits_for?select=work_order_id,waits_for_id&work_order_id=in.({','.join(ids)})")
    number_of = {r["id"]: r["number"] for r in rows}
    tom = sign_in(ctx, TOM, ctx.password)
    cost_for = {
        "Priya": [r["cost_cents"] for r in priya.get(f"work_order_vendor_costs?select=cost_cents&work_order_id=eq.{ids[0]}")],
        "Tom": [r["cost_cents"] for r in tom.get(f"work_order_vendor_costs?select=cost_cents&work_order_id=eq.{ids[0]}")],
    }
    p = one(priya.get(f"job_permits?select=kind,status&id=eq.{permit}"), "the permit")
    job = one(priya.get(f"jobs_job_v1?select=status&id=eq.{job_id}"), "the grinder job")
    return {
        "job status": job["status"],
        "work orders": [
            {"number": r["number"], "title": r["title"], "kind": r["kind"], "status": r["status"],
             "day": day((date.fromisoformat(r["work_on"]) - today).days) if r["work_on"] else None,
             "vendor": names.get(r["vendor_id"]) if r["vendor_id"] else ("Client" if r["kind"] == "client" else None),
             "quote good until": (day((date.fromisoformat(r["vendor_quote_good_until"]) - today).days)
                                  if r["vendor_quote_good_until"] else None),
             "supervisor": sched.get(r["number"], {}).get("supervisor_name"),
             "crew": sched.get(r["number"], {}).get("crew_names"),
             "waits for": sorted(number_of[w["waits_for_id"]] for w in waits_rows if w["work_order_id"] == r["id"])}
            for r in rows],
        "permit": {"kind": p["kind"], "status": p["status"]},
        "vendor cost seen by": cost_for,
        "refused": refusals,
        "warnings": grinder_warnings(ctx),
    }


def real_grinder_wo4_early(ctx: Context) -> dict:
    aaron = sign_in(ctx, AARON, ctx.password)
    wo4 = grinder_wo_id(ctx, 4)
    packet = must(*aaron.rpc("jobs_check_out_work_order", {"work_order_id": wo4, "device_id": "known-answer-tablet-grinder-wo4"}),
                  "taking out work order 4")
    if not isinstance(packet, dict) or packet.get("work_order_id") != wo4:
        raise StepFailed(f"work order 4's packet is for something else: {packet}")
    ctx.data["grinder_packet_4"] = packet
    wo1_out = refused(*aaron.rpc("jobs_check_out_work_order", {"work_order_id": grinder_wo_id(ctx, 1),
                                                               "device_id": "known-answer-tablet-grinder-wo1"}),
                      "taking out the outside work order 1")
    return {
        "packet": {"work order": packet.get("work_order_number"), "title": packet.get("work_order_title"),
                   "warnings": [dated_words(w, shop_today()) for w in packet.get("warnings") or []],
                   "documents": len(packet.get("documents") or [])},
        "work orders": grinder_statuses(ctx),
        "taking out WO 1": wo1_out,
        "warnings": grinder_warnings(ctx),
    }


def real_grinder_clear(ctx: Context) -> dict:
    today = shop_today()
    priya = office(ctx)
    permit = ctx.data.get("grinder_permit")
    if not permit:
        raise StepFailed("step 13 made no permit")
    must(*priya.rpc("jobs_save_permit", {
        "permit_id": permit, "job_id": grinder_job(ctx), **GRINDER_PERMIT, "status": "approved",
        "valid_from": today.isoformat(), "valid_to": (today + timedelta(days=GRINDER_DAY + 30)).isoformat(),
        "notes": None, "work_order_ids": [grinder_wo_id(ctx, 1)]}), "approving the permit")
    for n in (1, 2, 3):
        must(*priya.rpc("jobs_mark_work_order_done", {"work_order_id": grinder_wo_id(ctx, n)}),
             f"marking work order {n} done")
    p = one(priya.get(f"job_permits?select=status&id=eq.{permit}"), "the permit")
    job = one(priya.get(f"jobs_job_v1?select=status&id=eq.{grinder_job(ctx)}"), "the grinder job")
    return {"permit": p["status"], "work orders": grinder_statuses(ctx), "job status": job["status"],
            "warnings": grinder_warnings(ctx)}


def grinder_check_in(ctx: Context, number: int) -> dict:
    """Aaron's tablet sends work order `number` back done today, one time line per person, sent twice."""
    packet = ctx.data.get(f"grinder_packet_{number}")
    if not packet:
        raise StepFailed(f"grinder work order {number} wasn't taken out")
    ids = {v: k for k, v in names_by_id(ctx).items()}
    body = {
        "id": str(uuid.uuid4()), "client_id": packet["client_id"], "user_id": packet["user_id"],
        "checkout_id": packet["checkout_id"], "done_on": shop_today().isoformat(),
        "time_entries": [{"id": str(uuid.uuid4()), "minutes": m, "user_id": ids[name]}
                         for name, m in GRINDER_TIME[number].items()],
        "notes": [], "photos": [], "parts_used": [],
    }
    aaron = sign_in(ctx, AARON, ctx.password)
    answers = [must(*aaron.rpc("jobs_check_in", {"checkin": body}), f"checking in grinder work order {number}")
               for _ in range(2)]
    if answers[0] != answers[1]:
        raise StepFailed(f"the two sends of grinder work order {number} got different answers: {answers}")
    answer = answers[0] if isinstance(answers[0], dict) else {}
    return {"outcome": answer.get("outcome"), "problems": answer.get("problems") or []}


def real_grinder_finish(ctx: Context) -> dict:
    priya = office(ctx)
    wo4_back = grinder_check_in(ctx, 4)
    aaron = sign_in(ctx, AARON, ctx.password)
    wo5 = grinder_wo_id(ctx, 5)
    packet = must(*aaron.rpc("jobs_check_out_work_order", {"work_order_id": wo5, "device_id": "known-answer-tablet-grinder-wo5"}),
                  "taking out work order 5")
    ctx.data["grinder_packet_5"] = packet
    wo5_back = grinder_check_in(ctx, 5)
    job_id = grinder_job(ctx)
    job = one(priya.get(f"jobs_job_v1?select=status,labour_minutes&id=eq.{job_id}"), "the grinder job")
    entered = sum(t["minutes"] for t in priya.get(f"jobs_field_work_v1?select=minutes&kind=eq.time&job_id=eq.{job_id}"
                                                   f"&needs_review=is.false"))
    invoice_id = must(*priya.rpc("money_draft_from_job", {"job_id": job_id}), "the draft invoice")
    lines = priya.get(f"money_invoice_lines?select=kind,qty&invoice_id=eq.{invoice_id}")
    labour = sum(Decimal(str(r["qty"])) for r in lines if r["kind"] == "labour")
    return {
        "WO 4 back": wo4_back,
        "WO 5 packet warnings": (packet.get("warnings") or []) if isinstance(packet, dict) else None,
        "WO 5 back": wo5_back,
        "work orders": grinder_statuses(ctx),
        "job status": job["status"],
        "labour_h": hours(job["labour_minutes"] or 0),
        "labour is the sum of every time line": job["labour_minutes"] == entered,
        "invoice labour_h": plain(labour),
        "invoice line kinds": sorted({r["kind"] for r in lines}),
        "warnings": grinder_warnings(ctx),
    }


# ---------------------------------------------------------------------------------------------
# Steps 14 to 14c: Acme's quote Q-2031, its job and change order CO-1 (slice 5.5, Derek
# 2026-12-21; oversight/SPEC_DRAFT_5_5_quotes.md "Fake shop"). Built in the run through the calls
# money's screens make, on step 11's customer, site, machine and job type, with the seed's vendors.
# Nothing before step 14 changes; the seed's quotes stay as they are.
#   14  Dana sets the next quote number to 2031 (Money settings). Priya writes Q-2031, full style,
#       its 5 expected work orders and 7 lines ($17,950). Priya can't approve it (no
#       `approve_quotes`); Dana approves it; Tom sees no quote at all; Priya records it accepted,
#       signed.
#   14a Priya makes the job: one job, 5 open work orders with no day, in order, with their kinds
#       and vendors; the quote shows the job; a second Make job is refused.
#   14b Priya adds change order CO-1 "Mold found" ($3,200: Mold removal, outside; Rebuild wall,
#       ours); Dana approves it; Priya records it accepted. Its 2 work orders join the job (open,
#       "From CO-1"), and the job's agreed total is $21,150.
#   14c No invoice number moved; Other Shop's Olive sees none of it (and can't make a job from it).
# ---------------------------------------------------------------------------------------------

QUOTE_NUMBER = 2031
QUOTE = {"title": "Move a CNC lathe to Bay 4 and pour a new slab", "style": "full"}
# (title, kind, vendor): the worked example's five work orders.
QUOTE_WORK_ORDERS = [
    ("Cut, dig out, pour slab", "outside", "Bayview Concrete"),
    ("Inspect slab", "outside", "Northline Engineering"),
    ("Disconnect power", "client", None),
    ("Rig and move", "ours", None),
    ("Set, level, anchor", "ours", None),
]
# (kind, description, qty, unit price in cents, vendor, expected work order 1-5 or None): $17,950.
QUOTE_LINES = [
    ("outside", "Cut, dig out, pour slab", 1, 908000, "Bayview Concrete", 1),
    ("outside", "Inspect slab", 1, 45000, "Northline Engineering", 2),
    ("labour", "Rig and move", 32, 11000, None, 4),
    ("outside", "Crane, one day", 1, 250000, "Lift-Rite Cranes", 4),
    ("labour", "Set, level, anchor", 16, 11000, None, 5),
    ("material", "Anchor bolts and grout", 1, 32000, None, 5),
    ("permit", "Building permit", 1, 32000, None, None),
]
CHANGE_ORDER = {"title": "Mold found", "reason": "Walls torn out: mold found, mold removers called in."}
CHANGE_ORDER_WORK_ORDERS = [("Mold removal", "outside", None), ("Rebuild wall", "ours", None)]
CHANGE_ORDER_LINES = [
    ("outside", "Mold removal", 1, 232000, None, 1),
    ("labour", "Rebuild wall", 8, 11000, None, 2),
]
OLIVE_TABLES = ["money_quotes", "money_quote_v1", "money_quote_lines", "money_planned_work_orders",
                "money_change_orders", "money_change_order_v1", "money_job_agreed_v1", "money_quote_documents"]


def quote_id(ctx: Context) -> str:
    qid = ctx.data.get("quote")
    if not qid:
        raise StepFailed("step 14 wrote no quote")
    return qid


def quote_job(ctx: Context) -> str:
    job_id = ctx.data.get("quote_job")
    if not job_id:
        raise StepFailed("step 14a made no job from the quote")
    return job_id


def add_quote_items(priya: Session, parent: str, parent_id: str, work_orders: list, lines: list,
                    vendors: dict[str, str]) -> None:
    """The expected work orders, then the lines tied to them, as the Quote page adds them."""
    planned: list[str] = []
    for n, (title, kind, vendor) in enumerate(work_orders, start=1):
        if vendor and vendor not in vendors:
            raise StepFailed(f"the seed has no vendor {vendor}")
        planned.append(must(*priya.insert("money_planned_work_orders?select=id", {
            parent: parent_id, "title": title, "kind": kind, "vendor_id": vendors.get(vendor) if vendor else None,
            "position": n}), f"expected work order {n}")[0]["id"])
    for n, (kind, desc, qty, price, vendor, wo) in enumerate(lines, start=1):
        must(*priya.insert("money_quote_lines?select=id", {
            parent: parent_id, "kind": kind, "description": desc, "qty": qty, "unit_price_cents": price,
            "vendor_id": vendors.get(vendor) if vendor else None,
            "planned_work_order_id": planned[wo - 1] if wo else None, "position": n}), f"line {n}")


def quote_view(s: Session, ctx: Context) -> dict:
    return one(s.get(f"money_quote_v1?select=label,status,style,total_cents,answer_by_name,answer_how,warning,"
                     f"job_number&id=eq.{quote_id(ctx)}"), "the quote")


def quote_job_work_orders(ctx: Context) -> list[dict]:
    priya = office(ctx)
    vendors = {r["id"]: r["name"] for r in priya.get("customers_vendor_v1?select=id,name")}
    cos = {r["id"]: r["label"] for r in priya.get(f"money_change_order_v1?select=id,label&job_id=eq.{quote_job(ctx)}")}
    rows = priya.get(f"work_order_v1?select=number,title,kind,status,work_on,vendor_id,change_order_id"
                     f"&job_id=eq.{quote_job(ctx)}&order=number")
    return [{"number": r["number"], "title": r["title"], "kind": r["kind"], "status": r["status"],
             "day": r["work_on"], "vendor": vendors.get(r["vendor_id"]) if r["vendor_id"] else None,
             "from": cos.get(r["change_order_id"]) if r["change_order_id"] else None} for r in rows]


def real_quote(ctx: Context) -> dict:
    dana = sign_in(ctx, GR_OWNER, ctx.password)
    priya = office(ctx)
    tom = sign_in(ctx, TOM, ctx.password)
    settings = one(dana.get("money_settings?select=id,next_invoice_number"), "Grand River's money settings")
    ctx.data["next_invoice_before"] = settings["next_invoice_number"]
    must(*dana.patch(f"money_settings?id=eq.{settings['id']}", {"next_quote_number": QUOTE_NUMBER}),
         "setting the next quote number")

    cust = one(priya.get(f"customers?select=id&name={eq(LATHE['customer'])}"), "Acme")
    site = one(priya.get(f"customer_sites?select=id&customer_id=eq.{cust['id']}&name={eq(LATHE['site'])}"), "Acme's site")
    equip = one(priya.get(f"customer_equipment?select=id&site_id=eq.{site['id']}&name={eq(LATHE['equipment'])}"),
                "the lathe")
    jtype = one(priya.get(f"job_types?select=id&name={eq(LATHE['job_type'])}"), "the job type")
    qid = must(*priya.insert("money_quotes?select=id", {
        "customer_id": cust["id"], "site_id": site["id"], "equipment_id": equip["id"], "job_type_id": jtype["id"],
        **QUOTE}), "writing the quote")[0]["id"]
    ctx.data["quote"] = qid
    vendors = {r["name"]: r["id"] for r in priya.get("customers_vendor_v1?select=id,name")}
    add_quote_items(priya, "quote_id", qid, QUOTE_WORK_ORDERS, QUOTE_LINES, vendors)
    draft = quote_view(priya, ctx)

    priya_approves = refused(*priya.rpc("money_approve_quote", {"quote_id": qid}), "Priya approving the quote")
    must(*dana.rpc("money_approve_quote", {"quote_id": qid}), "Dana approving the quote")
    tom_sees = len(tom.get(f"money_quote_v1?select=id&id=eq.{qid}")) + len(tom.get(f"money_quote_lines?select=id&quote_id=eq.{qid}"))
    must(*priya.rpc("money_record_quote_answer", {
        "quote_id": qid, "accepted": True, "by_name": "Alex Moreau", "answered_on": shop_today().isoformat(),
        "how": "signed"}), "recording the customer's answer")
    q = quote_view(priya, ctx)
    lines = priya.get(f"money_quote_lines?select=kind,amount_cents&quote_id=eq.{qid}&order=position")
    return {
        "draft": {"label": draft["label"], "status": draft["status"], "total_cents": draft["total_cents"]},
        "line amounts": [r["amount_cents"] for r in lines],
        "Priya approving": priya_approves,
        "rows Tom sees": tom_sees,
        "quote": {"label": q["label"], "status": q["status"], "style": q["style"], "total_cents": q["total_cents"],
                  "answer": [q["answer_by_name"], q["answer_how"]], "warning": q["warning"], "job": q["job_number"]},
    }


def real_quote_make_job(ctx: Context) -> dict:
    priya = office(ctx)
    job_id = must(*priya.rpc("money_make_job", {"quote_id": quote_id(ctx)}), "making the job")
    ctx.data["quote_job"] = str(job_id)
    job = one(priya.get(f"jobs?select=number,status,quote_id,description&id=eq.{job_id}"), "the new job")
    again = refused(*priya.rpc("money_make_job", {"quote_id": quote_id(ctx)}), "making a second job")
    q = quote_view(priya, ctx)
    return {
        "job status": job["status"],
        "job description": job["description"],
        "job is tied to the quote": job["quote_id"] == quote_id(ctx),
        "quote shows the job": q["job_number"] == job["number"],
        "work orders": quote_job_work_orders(ctx),
        "second Make job": again.replace(str(job["number"]), "<job>"),
    }


def real_quote_change_order(ctx: Context) -> dict:
    dana = sign_in(ctx, GR_OWNER, ctx.password)
    priya = office(ctx)
    job_id = quote_job(ctx)
    cid = must(*priya.insert("money_change_orders?select=id", {"job_id": job_id, **CHANGE_ORDER}),
               "adding the change order")[0]["id"]
    ctx.data["change_order"] = cid
    add_quote_items(priya, "change_order_id", cid, CHANGE_ORDER_WORK_ORDERS, CHANGE_ORDER_LINES, {})
    must(*dana.rpc("money_approve_change_order", {"change_order_id": cid}), "Dana approving the change order")
    must(*priya.rpc("money_record_change_order_answer", {
        "change_order_id": cid, "accepted": True, "by_name": "Alex Moreau", "answered_on": shop_today().isoformat(),
        "how": "email"}), "recording the change order's answer")
    co = one(priya.get(f"money_change_order_v1?select=label,title,status,total_cents&id=eq.{cid}"), "the change order")
    agreed = one(priya.get(f"money_job_agreed_v1?select=quote_number,quote_total_cents,change_orders_cents,"
                           f"agreed_cents,words&job_id=eq.{job_id}"), "the agreed total")
    return {
        "change order": co,
        "work orders": quote_job_work_orders(ctx),
        "agreed": agreed,
    }


def real_quote_isolation(ctx: Context) -> dict:
    priya = office(ctx)
    olive = sign_in(ctx, OLIVE, ctx.password)
    settings = one(priya.get("money_settings?select=next_invoice_number,next_quote_number"), "Grand River's money settings")
    qid, cid, job_id = quote_id(ctx), ctx.data.get("change_order"), quote_job(ctx)
    ids = {"money_quotes": f"id=eq.{qid}", "money_quote_v1": f"id=eq.{qid}", "money_quote_lines": f"quote_id=eq.{qid}",
           "money_planned_work_orders": f"quote_id=eq.{qid}", "money_change_orders": f"id=eq.{cid}",
           "money_change_order_v1": f"id=eq.{cid}", "money_job_agreed_v1": f"job_id=eq.{job_id}",
           "money_quote_documents": f"quote_id=eq.{qid}"}
    return {
        "next invoice number unchanged": settings["next_invoice_number"] == ctx.data.get("next_invoice_before"),
        "next quote number": settings["next_quote_number"],
        "invoices on the quote's job": len(priya.get(f"money_invoices?select=id&job_id=eq.{job_id}")),
        "rows Olive sees": {t: len(olive.get(f"{t}?select=*&{ids[t]}")) for t in OLIVE_TABLES},
        "Olive's own quotes": len(olive.get("money_quote_v1?select=id")),
        "Olive making a job from it": refused(*olive.rpc("money_make_job", {"quote_id": qid}),
                                              "Olive making a job from Grand River's quote"),
    }


# ---------------------------------------------------------------------------------------------
# Steps 14d to 14f: Q-2031's job (step 14a) billed in steps (slice 5.6, Derek 2026-12-22;
# oversight/SPEC_DRAFT_5_6_billing.md "Fake shop"; money's note 2026-12-22). Grand River's tax is
# 13%. Through the calls money's Billing piece makes; Priya has `billing` and approves.
#   14d Deposit 30% of $17,950.00 (the quote; CO-1 is accepted, so the agreed total is $21,150.00,
#       but the spec's worked example takes the quote's own 30%): $5,385.00 + $700.05 = $6,085.05.
#       Approved.
#   14e Progress 1: 40% of $21,150.00 = $8,460.00 + $1,099.80 = $9,559.80. Approved. A second
#       progress invoice of $8,000.00 would pass the agreed total and is refused.
#   14f The office finishes work orders 1 to 6 and marks the job done (the last one goes with it).
#       The final invoice: Q-2031 $17,950.00 + CO-1 $3,200.00, less the deposit and progress 1:
#       $7,305.00 + $949.65 = $8,254.65. Approved. Together $21,150.00 + $2,749.50 = $23,899.50.
#       Quoted vs actual has its five rows; Other Shop's Olive sees none of it.
# ---------------------------------------------------------------------------------------------

DEPOSIT_PERCENT = 30
PROGRESS_PERCENT = 40
PROGRESS_TOO_MUCH_CENTS = 800000
QUOTE_JOB_LAST_MINUTES = 480  # 8 h: CO-1's Rebuild wall, Jordan's time when it comes back done
JORDAN_NAME = "Jordan Price"
STEP_INVOICE_COLUMNS = "id,number,status,kind,percent,sequence,subtotal_cents,tax_cents,total_cents,is_final"


def step_invoice(s: Session, invoice_id: str) -> dict:
    inv = one(s.get(f"money_invoice_v1?select={STEP_INVOICE_COLUMNS}&id=eq.{invoice_id}"), "the invoice")
    lines = s.get(f"money_invoice_lines?select=kind,description,qty,unit_price_cents,billed_invoice_id"
                  f"&invoice_id=eq.{invoice_id}&order=position")
    return {"inv": inv, "lines": lines}


def step_words(found: dict, numbers: dict) -> dict:
    """An invoice as the steps record it: invoice numbers named by the step that made them, so the
    answer doesn't depend on Grand River's next invoice number."""
    inv = found["inv"]
    return {
        "status": inv["status"], "kind": inv["kind"], "percent": inv["percent"], "sequence": inv["sequence"],
        "is_final": inv["is_final"],
        "subtotal_cents": inv["subtotal_cents"], "tax_cents": inv["tax_cents"], "total_cents": inv["total_cents"],
        "lines": [{"kind": r["kind"], "description": named(r["description"], numbers),
                   "qty": plain(Decimal(str(r["qty"]))),
                   "unit_price_cents": r["unit_price_cents"],
                   "less": numbers.get(r["billed_invoice_id"]) if r["billed_invoice_id"] else None}
                  for r in found["lines"]],
    }


def named(words: str, numbers: dict) -> str:
    """Invoice numbers in a line's words, named by the step that made the invoice ("<deposit>")."""
    for key, number in numbers.get("by_number", {}).items():
        words = re.sub(rf"\b{number}\b", f"<{key}>", words)
    return words


def billing_row(s: Session, ctx: Context) -> dict:
    row = one(s.get(f"money_job_billing_v1?select=agreed_cents,billed_cents,left_cents,progress_count,final_made,"
                    f"open_draft,can_add_steps,words&job_id=eq.{quote_job(ctx)}"), "the job's billing")
    return row


def approve_step(ctx: Context, key: str, invoice_id: str) -> dict:
    priya = office(ctx)
    must(*priya.rpc("money_approve", {"invoice_id": invoice_id}), f"approving the {key} invoice")
    ctx.data[f"{key}_invoice"] = invoice_id
    found = step_invoice(priya, invoice_id)
    numbers = ctx.data.setdefault("step_numbers", {})
    numbers[invoice_id] = key
    numbers.setdefault("by_number", {})[key] = str(found["inv"]["number"])
    return found


def real_billing_deposit(ctx: Context) -> dict:
    priya = office(ctx)
    job_id = quote_job(ctx)
    job = one(priya.get(f"jobs?select=number&id=eq.{job_id}"), "the quote's job")
    # The spec's 30% is of the quote ($17,950.00), so the deposit goes in as that amount (rounded
    # half up), the way the Billing piece sends a typed amount.
    q = quote_view(priya, ctx)
    amount = int((Decimal(q["total_cents"]) * DEPOSIT_PERCENT / 100).quantize(Decimal(1), rounding=ROUND_HALF_UP))
    invoice_id = must(*priya.rpc("money_draft_deposit", {"job_id": job_id, "amount_cents": amount, "percent": None,
                                                         "note": f"{DEPOSIT_PERCENT}% of {q['label']}"}),
                      "drafting the deposit")
    draft = step_invoice(priya, str(invoice_id))
    found = approve_step(ctx, "deposit", str(invoice_id))
    return {
        "job number": job["number"],
        "draft status": draft["inv"]["status"],
        "deposit": step_words(found, ctx.data["step_numbers"]),
        "billing": billing_row(priya, ctx),
    }


def real_billing_progress(ctx: Context) -> dict:
    priya = office(ctx)
    job_id = quote_job(ctx)
    invoice_id = must(*priya.rpc("money_draft_progress", {"job_id": job_id, "amount_cents": None,
                                                          "percent": PROGRESS_PERCENT, "note": None}),
                      "drafting progress 1")
    found = approve_step(ctx, "progress", str(invoice_id))
    too_much = refused(*priya.rpc("money_draft_progress", {"job_id": job_id, "amount_cents": PROGRESS_TOO_MUCH_CENTS,
                                                           "percent": None, "note": None}),
                       "a second progress invoice past the agreed total")
    return {
        "progress 1": step_words(found, ctx.data["step_numbers"]),
        "second progress of $8,000.00": too_much,
        "progress invoices": len(priya.get(f"money_invoices?select=id&job_id=eq.{job_id}&kind=eq.progress")),
        "billing": billing_row(priya, ctx),
    }


def real_billing_final(ctx: Context) -> dict:
    priya = office(ctx)
    olive = sign_in(ctx, OLIVE, ctx.password)
    job_id = quote_job(ctx)
    wos = priya.get(f"work_order_v1?select=id,number,title&job_id=eq.{job_id}&order=number")
    last = wos[-1]
    # The last work order (CO-1's Rebuild wall) is put on today with Jordan as its supervisor, the
    # others are finished by the office, and Jordan's tablet brings the last one back done: the
    # check-in that finishes the last work order turns the job done (as in steps 12b and 13c).
    must(*priya.rpc("jobs_save_work_order", {
        "work_order_id": last["id"], "job_id": job_id, "title": last["title"], "work_on": shop_today().isoformat(),
        "start_time": "08:00", "expected_minutes": QUOTE_JOB_LAST_MINUTES, "notes": None, "kind_ids": []}),
        "putting the last work order on today")
    must(*priya.rpc("scheduling_set_supervisor", {"work_order_id": last["id"], "user_id": person_id(priya, JORDAN_NAME)}),
         "the last work order's supervisor")
    for w in wos[:-1]:
        must(*priya.rpc("jobs_mark_work_order_done", {"work_order_id": w["id"]}), f"marking work order {w['number']} done")
    jordan = sign_in(ctx, JORDAN, ctx.password)
    packet = must(*jordan.rpc("jobs_check_out_work_order", {"work_order_id": last["id"],
                                                             "device_id": "known-answer-tablet-quote-job"}),
                  "taking out the last work order")
    body = {
        "id": str(uuid.uuid4()), "client_id": packet["client_id"], "user_id": packet["user_id"],
        "checkout_id": packet["checkout_id"], "done_on": shop_today().isoformat(),
        "time_entries": [{"id": str(uuid.uuid4()), "minutes": QUOTE_JOB_LAST_MINUTES, "user_id": packet["user_id"]}],
        "notes": [], "photos": [], "parts_used": [],
    }
    must(*jordan.rpc("jobs_check_in", {"checkin": body}), "checking in the last work order")
    job = one(priya.get(f"jobs_job_v1?select=status,labour_minutes&id=eq.{job_id}"), "the quote's job")
    invoice_id = must(*priya.rpc("money_draft_from_job", {"job_id": job_id}), "drafting the final invoice")
    found = approve_step(ctx, "final", str(invoice_id))
    steps_made = [step_invoice(priya, ctx.data[f"{k}_invoice"])["inv"] for k in ("deposit", "progress", "final")]
    qva = priya.get(f"money_quoted_vs_actual_v1?select=kind,quoted_cents,quoted_hours,actual_hours,actual_cents"
                    f"&job_id=eq.{job_id}&order=position")
    ids = ",".join(ctx.data[f"{k}_invoice"] for k in ("deposit", "progress", "final"))
    return {
        "job status": job["status"],
        "work orders": {str(r["number"]): r["status"] for r in
                        priya.get(f"work_order_v1?select=number,status&job_id=eq.{job_id}&order=number")},
        "final": step_words(found, ctx.data["step_numbers"]),
        "together": {k: sum(i[k] for i in steps_made) for k in ("subtotal_cents", "tax_cents", "total_cents")},
        "billing": billing_row(priya, ctx),
        "quoted vs actual": qva,
        "rows Olive sees": {
            "money_invoices": len(olive.get(f"money_invoices?select=id&id=in.({ids})")),
            "money_invoice_v1": len(olive.get(f"money_invoice_v1?select=id&job_id=eq.{job_id}")),
            "money_job_billing_v1": len(olive.get(f"money_job_billing_v1?select=job_id&job_id=eq.{job_id}")),
            "money_quoted_vs_actual_v1": len(olive.get(f"money_quoted_vs_actual_v1?select=kind&job_id=eq.{job_id}")),
        },
        "Olive drafting a deposit on it": refused(*olive.rpc("money_draft_deposit", {
            "job_id": job_id, "amount_cents": 100, "percent": None, "note": None}),
            "Olive drafting a deposit on Grand River's job"),
    }


# ---------------------------------------------------------------------------------------------
# Phase 5 slice 5.7 (Derek approved 2026-12-23, oversight/SPEC_DRAFT_5_7_to_buy.md "Fake shop"):
# the to-buy list per work order. The spec's 14g "continues job 1050, work order 5" (the worked
# example's Q-2031 job), but that job is done by step 14f; the overseer chose (2026-12-23, option
# (a), recorded as a spec clarification) that 14g makes its own open job on Acme's site, work order 1
# "Set, level, anchor" with Aaron supervisor and Marcus on the crew, then the spec's 1 to 5:
#   1. Marcus (crew) asks for "Shims, 1 pack" and anchors x 8 (FST-ANCH-12): the work order warns.
#   2. Tom (not on it) can't ask.
#   3. Priya (`buy`) orders the anchors from Wellington Industrial Supply (the seed's supplier) and
#      receives them into Shop: on hand the same, held for the work order +8, shop total +8, the
#      warning names only the shims.
#   4. Priya cancels the shims: no to-buy warning left.
#   5. Olive (Other Shop) sees none of it and can't ask on it.
# Calls are the ones the To buy tab makes (inventory_buy_request/order/receive/cancel).
# ---------------------------------------------------------------------------------------------

MARCUS = "marcus.bell@grandriver.test"
BUY_DAY = GRINDER_DAY + 7  # today + 28: after the grinder move, so nobody's day is full
BUY_WORK_ORDER = "Set, level, anchor"
BUY_SHIMS = {"description": "Shims", "qty": 1, "unit": "pack"}
BUY_ANCHORS = ("FST-ANCH-12", 8)
BUY_VENDOR = "Wellington Industrial Supply"


def buy_wo(ctx: Context) -> str:
    wo = ctx.data.get("buy_wo")
    if not wo:
        raise StepFailed("step 14g made no work order")
    return wo


def buy_warnings(ctx: Context) -> list[str]:
    """The work order's to-buy warnings (jobs_work_order_warnings_v1, kind to_buy), in order."""
    return [r["message"] for r in office(ctx).get(
        f"jobs_work_order_warnings_v1?select=message,position&work_order_id=eq.{buy_wo(ctx)}"
        f"&kind=eq.to_buy&order=position")]


def buy_lines(ctx: Context) -> list[dict]:
    rows_ = office(ctx).get(f"inventory_buy_v1?select=what,qty,unit,vendor_name,status,requested_by_name"
                            f"&work_order_id=eq.{buy_wo(ctx)}&order=requested_at,what")
    return [{"what": r["what"], "qty": whole(r["qty"]), "unit": r["unit"], "vendor": r["vendor_name"],
             "status": r["status"], "asked by": r["requested_by_name"]} for r in rows_]


def anchor_stock(ctx: Context) -> dict[str, int | float]:
    """FST-ANCH-12: on hand in Shop, and held for 14g's work order (allocate less use and return)."""
    part = BUY_ANCHORS[0]
    shop = Decimal(0)
    for r in office(ctx).get(f"inventory_item_v1?select=on_hand,location_name&part_number=eq.{part}"):
        if r["location_name"] == "Shop":
            shop += Decimal(str(r["on_hand"]))
    held = Decimal(0)
    for r in office(ctx).get(f"inventory_job_parts_v1?select=kind,qty&work_order_id=eq.{buy_wo(ctx)}"
                             f"&part_number=eq.{part}"):
        held += Decimal(str(r["qty"])) * (1 if r["kind"] == "allocate" else -1)
    return {"on hand": whole(shop), "held": whole(held)}


def real_to_buy(ctx: Context) -> dict:
    today = shop_today()
    priya = office(ctx)
    # Setup (option (a)): a new open job on the lathe move's customer, site and machine.
    lathe = one(priya.get(f"jobs?select=customer_id,site_id,equipment_id,job_type_id&id=eq.{lathe_job(ctx)}"),
                "the lathe move job")
    made = must(*priya.insert("jobs?select=id,number", {**lathe, "description": f"{BUY_WORK_ORDER}: CNC lathe L-3"}),
                "adding the job")[0]
    job_id = made["id"]
    first = one(priya.get(f"work_order_v1?select=id&job_id=eq.{job_id}&number=eq.1"), "work order 1")
    wo = str(must(*priya.rpc("jobs_save_work_order", {
        "work_order_id": first["id"], "job_id": job_id, "title": BUY_WORK_ORDER, "work_on": None,
        "start_time": None, "expected_minutes": None, "notes": None, "kind_ids": []}), "titling work order 1"))
    ctx.data["buy_wo"] = wo
    must(*priya.rpc("scheduling_assign", {"job_id": job_id, "user_id": person_id(priya, "Aaron Little"),
                                          "work_on": (today + timedelta(days=BUY_DAY)).isoformat(),
                                          "start_time": None, "expected_minutes": None}), "scheduling Aaron")
    must(*priya.rpc("scheduling_add_crew", {"work_order_id": wo, "user_id": person_id(priya, "Marcus Bell")}),
         "adding Marcus to the crew")
    anchors = one(priya.get(f"inventory_item_v1?select=id,location_id&part_number=eq.{BUY_ANCHORS[0]}"
                            f"&location_name=eq.Shop"), BUY_ANCHORS[0])

    # 1. Marcus asks for both.
    marcus = sign_in(ctx, MARCUS, ctx.password)
    must(*marcus.rpc("inventory_buy_request", {"work_order_id": wo, "item_id": None, **BUY_SHIMS,
                                               "needed_by": None, "note": None}), "Marcus asking for shims")
    anchor_line = str(must(*marcus.rpc("inventory_buy_request", {
        "work_order_id": wo, "item_id": anchors["id"], "description": None, "qty": BUY_ANCHORS[1], "unit": None,
        "needed_by": None, "note": None}), "Marcus asking for anchors"))
    asked = {"lines": buy_lines(ctx), "warning": buy_warnings(ctx)}

    # 2. Tom isn't on the work order.
    tom = sign_in(ctx, TOM, ctx.password)
    tom_refused = refused(*tom.rpc("inventory_buy_request", {"work_order_id": wo, "item_id": None,
                                                             "description": "Grease", "qty": 1, "unit": None,
                                                             "needed_by": None, "note": None}),
                          "Tom asking for parts")

    # 3. Priya orders the anchors from the supplier and receives them into Shop.
    vendor = one(priya.get(f"vendors?select=id&name={eq(BUY_VENDOR)}"), BUY_VENDOR)
    before = anchor_stock(ctx)
    must(*priya.rpc("inventory_buy_order", {"line_id": anchor_line, "vendor_id": vendor["id"]}), "ordering the anchors")
    ordered = buy_lines(ctx)
    must(*priya.rpc("inventory_buy_receive", {"line_id": anchor_line, "location_id": anchors["location_id"],
                                              "qty": None}), "receiving the anchors")
    after = anchor_stock(ctx)
    received = {"lines": buy_lines(ctx), "warning": buy_warnings(ctx),
                "on hand change": whole(Decimal(str(after["on hand"])) - Decimal(str(before["on hand"]))),
                "held for the work order": after["held"],
                "shop total change": whole(Decimal(str(after["on hand"])) + Decimal(str(after["held"]))
                                           - Decimal(str(before["on hand"])) - Decimal(str(before["held"])))}

    # 4. Priya cancels the shims.
    shims = one(priya.get(f"inventory_buy_v1?select=id&work_order_id=eq.{wo}&status=eq.requested"), "the shims line")
    must(*priya.rpc("inventory_buy_cancel", {"line_id": shims["id"]}), "cancelling the shims")
    cancelled = {"lines": buy_lines(ctx), "warning": buy_warnings(ctx)}

    # 5. Other Shop.
    olive = sign_in(ctx, OLIVE, ctx.password)
    who = one(priya.get(f"scheduling_work_order_v1?select=title,supervisor_name,crew_names&job_id=eq.{job_id}&number=eq.1"),
              "14g's work order")
    return {
        "work order": {"title": who["title"], "supervisor": who["supervisor_name"], "crew": who["crew_names"]},
        "1 Marcus asks": asked,
        "2 Tom asks": tom_refused,
        "3 ordered": [{k: line[k] for k in ("what", "vendor", "status")} for line in ordered],
        "3 received": received,
        "4 shims cancelled": cancelled,
        "5 rows Olive sees": {
            "inventory_buy_v1": len(olive.get(f"inventory_buy_v1?select=id&work_order_id=eq.{wo}")),
            "inventory_buy_lines": len(olive.get(f"inventory_buy_lines?select=id&work_order_id=eq.{wo}")),
        },
        "5 Olive asks": refused(*olive.rpc("inventory_buy_request", {
            "work_order_id": wo, "item_id": None, "description": "Shims", "qty": 1, "unit": None,
            "needed_by": None, "note": None}), "Olive asking on Grand River's work order"),
    }


# ---------------------------------------------------------------------------------------------
# Phase 5 slice 5.8 (Derek approved 2026-12-23, oversight/SPEC_DRAFT_5_8_shelf_and_move_stock.md
# "Fake shop"): parts past the shelf, and Move stock.
#   1. Priya moves 4 x SK-220 from Shop to Truck 2 (the seed's truck): Shop -4, Truck 2 +4, the
#      shop's total the same.
#   2. Priya holds more SK-220 for a work order (14g's) than Shop has, by 1: saved, Shop shows -1,
#      SK-220 flagged, and the Part page's sentence.
#   3. Priya counts SK-220 at Shop (0 on the shelf): the flag clears.
#   4. Tom (tech, no `stock`) can't move stock; Olive (Other Shop) sees none of it and can't either.
# Calls are the screens' own: inventory_move_stock, inventory_allocate_work_order,
# inventory_shelf_words, and the Count form's inventory_moves insert.
# ---------------------------------------------------------------------------------------------

SHELF_PART = "SK-220"
TRUCK = "Truck 2"
SHELF_MOVE = 4


def shelf_rows(s: Session) -> dict[str, dict]:
    """SK-220 by location: on hand and the flag (inventory_item_v1)."""
    return {r["location_name"]: {"on hand": whole(r["on_hand"]), "flag": r.get("warning")}
            for r in s.get(f"inventory_item_v1?select=location_name,on_hand,warning&part_number=eq.{SHELF_PART}")
            if r.get("location_name")}


def shelf_total(rows_: dict[str, dict]) -> int | float:
    return whole(sum(Decimal(str(v["on hand"])) for v in rows_.values()))


def real_shelf_and_move(ctx: Context) -> dict:
    priya = office(ctx)
    item = one(priya.get(f"inventory_item_v1?select=id&part_number=eq.{SHELF_PART}&location_name=eq.Shop"),
               SHELF_PART)["id"]
    locs = {r["name"]: r["id"] for r in priya.get("inventory_locations?select=id,name")}
    if "Shop" not in locs or TRUCK not in locs:
        raise StepFailed(f"Shop or {TRUCK} is missing: {sorted(locs)}")
    before = shelf_rows(priya)

    # 1. Move 4 onto the truck.
    moved_words = must(*priya.rpc("inventory_move_stock", {"item_id": item, "from_location_id": locs["Shop"],
                                                           "to_location_id": locs[TRUCK], "qty": SHELF_MOVE,
                                                           "note": None}), "moving SK-220 to the truck")
    after_move = shelf_rows(priya)
    names = {v: k for k, v in locs.items()}
    history = [{**r, "location_name": names.get(r["location_id"], "?")} for r in priya.get(
        f"inventory_move_v1?select=kind,qty,location_id,transfer_id&item_id=eq.{item}&kind=in.(move_out,move_in)")]
    moved = {
        "Shop change": whole(Decimal(str(after_move["Shop"]["on hand"])) - Decimal(str(before["Shop"]["on hand"]))),
        "Truck 2 change": whole(Decimal(str(after_move.get(TRUCK, {}).get("on hand", 0)))
                                - Decimal(str(before.get(TRUCK, {}).get("on hand", 0)))),
        "shop total change": whole(Decimal(str(shelf_total(after_move))) - Decimal(str(shelf_total(before)))),
        "answer": moved_words,
        "history rows": sorted([r["kind"], r["location_name"], whole(r["qty"])] for r in history),
        "one move id": len({r["transfer_id"] for r in history}) == 1,
    }

    # 2. Hold one more than Shop has for 14g's work order.
    shop_now = Decimal(str(after_move["Shop"]["on hand"]))
    hold = whole(shop_now + 1)
    must(*priya.rpc("inventory_allocate_work_order", {"work_order_id": buy_wo(ctx), "item_id": item,
                                                      "qty": hold, "location_id": locs["Shop"]}),
         "holding more than Shop has")
    words = must(*priya.rpc("inventory_shelf_words", {"item_id": item, "location_id": locs["Shop"]}),
                 "the shelf sentence")
    held = shelf_rows(priya)
    past = {"held more than Shop had, by": 1, "Shop": held["Shop"], "sentence": words}

    # 3. Count Shop: 0 on the shelf.
    code, answer = priya.insert_only("inventory_moves", {"item_id": item, "kind": "count",
                                                         "qty": -float(held["Shop"]["on hand"]),
                                                         "location_id": locs["Shop"], "reason": "Counted the shelf"})
    if code >= 300:
        raise StepFailed(f"counting SK-220 at Shop gave HTTP {code}: {answer}")
    counted = shelf_rows(priya)["Shop"]

    # 4. Tom and Olive.
    tom = sign_in(ctx, TOM, ctx.password)
    olive = sign_in(ctx, OLIVE, ctx.password)
    move = {"item_id": item, "from_location_id": locs["Shop"], "to_location_id": locs[TRUCK], "qty": 1, "note": None}
    return {
        "1 moved 4 to Truck 2": moved,
        "2 held past the shelf": past,
        "3 counted": counted,
        "4 Tom moves": refused(*tom.rpc("inventory_move_stock", move), "Tom moving stock"),
        "4 Olive": {
            "SK-220 rows she sees": len(olive.get(f"inventory_item_v1?select=part_number&part_number=eq.{SHELF_PART}")),
            "Grand River locations she sees": len(olive.get("inventory_locations?select=id")),
            "moves": refused(*olive.rpc("inventory_move_stock", move), "Olive moving Grand River's stock"),
        },
    }


# ---------------------------------------------------------------------------------------------
# Phase 5 slice 5.9 (Derek approved 2026-12-23, oversight/SPEC_DRAFT_5_9_names_and_overlap.md
# "Fake shop"): techs see names, and the overlapping-times warning.
#   1. Marcus (tech) reads the Jobs list: Sofia's name on her job (job 1352 in the seed), not her
#      email (her users row stays closed to him; the names view has a name and nothing else).
#   2. Priya puts Sofia on two work orders on one day, 9:00 for 2 hours and 10:00 for 1 hour, on a
#      new job like 14g's: both saved, both show the overlap warning.
#   3. Priya moves the second to 11:00: the warning is gone from both.
#   4. Olive (Other Shop) sees none of Grand River's names.
# Calls are the screens' own: scheduling_assign, jobs_save_work_order, scheduling_set_supervisor;
# the Jobs list's scheduling_assignment_v1 plus foundation_person_name_v1.
# ---------------------------------------------------------------------------------------------

SOFIA = "Sofia Duarte"
SOFIA_JOB = 1352  # her scheduled job in the seed (jobs.json)
OVERLAP_DAY = BUY_DAY + 7  # today + 35: after every seeded and earlier step's day for Sofia
OVERLAP_TITLES = ("Lift and set", "Level and grout")


def overlap_warnings(s: Session, wo: str) -> list[str]:
    return [r["message"] for r in s.get(f"jobs_work_order_warnings_v1?select=message,position"
                                        f"&work_order_id=eq.{wo}&kind=eq.overlap&order=position")]


def real_names_and_overlap(ctx: Context) -> dict:
    today = shop_today()
    priya = office(ctx)
    sofia_id = person_id(priya, SOFIA)

    # 1. Marcus reads the Jobs list (assignments, then the names view for people he can't read).
    marcus = sign_in(ctx, MARCUS, ctx.password)
    job = one(marcus.get(f"jobs_job_v1?select=id&number=eq.{SOFIA_JOB}"), f"job {SOFIA_JOB}")
    asg = one(marcus.get(f"scheduling_assignment_v1?select=user_id,person_name&job_id=eq.{job['id']}"),
              f"job {SOFIA_JOB}'s assignment")
    names = {r["user_id"]: r for r in marcus.get("foundation_person_name_v1?select=*")}
    shown = asg["person_name"] or (names.get(asg["user_id"]) or {}).get("full_name") or "Someone else"
    marcus_sees = {
        "job": SOFIA_JOB,
        "name shown": shown,
        "names view columns": sorted(names.get(sofia_id, {}).keys()),
        "Sofia's users rows he reads": len(marcus.get(f"users?select=email&id=eq.{sofia_id}")),
    }

    # 2. Priya puts Sofia on two work orders the same day.
    lathe = one(priya.get(f"jobs?select=customer_id,site_id,equipment_id,job_type_id&id=eq.{lathe_job(ctx)}"),
                "the lathe move job")
    job_id = must(*priya.insert("jobs?select=id", {**lathe, "description": "Overlap check: CNC lathe L-3"}),
                  "adding the job")[0]["id"]
    on = (today + timedelta(days=OVERLAP_DAY)).isoformat()
    first = one(priya.get(f"work_order_v1?select=id&job_id=eq.{job_id}&number=eq.1"), "work order 1")["id"]
    must(*priya.rpc("jobs_save_work_order", {
        "work_order_id": first, "job_id": job_id, "title": OVERLAP_TITLES[0], "work_on": None,
        "start_time": None, "expected_minutes": None, "notes": None, "kind_ids": []}), "titling work order 1")
    must(*priya.rpc("scheduling_assign", {"job_id": job_id, "user_id": sofia_id, "work_on": on,
                                          "start_time": "09:00", "expected_minutes": 120}),
         "putting Sofia on work order 1, 9:00 for 2 hours")
    second = str(must(*priya.rpc("jobs_save_work_order", {
        "work_order_id": None, "job_id": job_id, "title": OVERLAP_TITLES[1], "work_on": on,
        "start_time": "10:00", "expected_minutes": 60, "notes": None, "kind_ids": []}), "adding work order 2"))
    must(*priya.rpc("scheduling_set_supervisor", {"work_order_id": second, "user_id": sofia_id}),
         "putting Sofia on work order 2, 10:00 for 1 hour")
    numbers = {r["id"]: r["number"] for r in priya.get(f"work_order_v1?select=id,number&job_id=eq.{job_id}")}
    job_number = one(priya.get(f"jobs?select=number&id=eq.{job_id}"), "the job")["number"]

    def warned() -> dict:
        return {f"WO {numbers[w]}": [m.replace(f"Job {job_number} ·", "Job <job> ·") for m in overlap_warnings(priya, w)]
                for w in (first, second)}

    both = warned()

    # 3. Priya moves the second to 11:00 (back-to-back: no overlap).
    must(*priya.rpc("jobs_save_work_order", {
        "work_order_id": second, "job_id": job_id, "title": OVERLAP_TITLES[1], "work_on": on,
        "start_time": "11:00", "expected_minutes": 60, "notes": None, "kind_ids": []}), "moving work order 2 to 11:00")
    moved = warned()

    # 4. Other Shop.
    olive = sign_in(ctx, OLIVE, ctx.password)
    olive_names = olive.get("foundation_person_name_v1?select=user_id,full_name")
    return {
        "1 Marcus reads the Jobs list": marcus_sees,
        "2 Sofia on both, 9:00-11:00 and 10:00-11:00": both,
        "3 work order 2 moved to 11:00": moved,
        "4 Olive": {
            "Grand River names she sees": sum(1 for r in olive_names if r["user_id"].startswith("d1")),
            "names she sees": sorted(r["full_name"] for r in olive_names),
        },
    }


# ---------------------------------------------------------------------------------------------
# Phase 5 slice 5.10 (Derek approved 2026-12-23, oversight/SPEC_DRAFT_5_10_people_screens.md
# "Fake shop"): past the plan's limit, Cancel invite, and the turn-off warning.
#   1. Dana invites one person past the plan: saved, the sentence, one overage row; backoffice's
#      overage email run, with a fake mailer, sends one email.
#   2. Dana cancels that invite before it's accepted: the person and the sign-in are gone.
#   3. Dana opens Turn off for Marcus: the box counts his open work orders. She cancels.
#   4. Olive (Other Shop) can't read the overage row.
# As the spec says, the test puts Grand River on a test-only plan exactly at its people count (our
# side, as postgres), and puts team_10 back afterwards. The invite and the cancel go through
# foundation's real invite-user function, served locally with a temporary settings file (as
# foundation's own test does). The fake mailer only keeps the messages; nothing is sent anywhere.
# ---------------------------------------------------------------------------------------------

OVER_PLAN_NAME = "Sam Rivera"
OVER_PLAN_EMAIL = "sam.rivera@grandriver.test"
OUR_OVERAGE_ADDRESS = "plans@horsebenchsuite.test"
OVERAGE_EMAILS = ROOT / "modules" / "backoffice" / "service" / "overage_emails.py"


class InviteFunction:
    """`npx supabase functions serve --env-file <temp file>` (hosted mode), stopped on exit."""

    def __enter__(self) -> "InviteFunction":
        import shutil
        import tempfile
        import threading
        self.folder = tempfile.mkdtemp(prefix="hbs-ka-invite-")
        env_file = Path(self.folder) / "functions.env"
        env_file.write_text(f"HBS_MODE=hosted\nHBS_APP_URL={APP_URL}\n", encoding="ascii")
        npx = shutil.which("npx")
        if not npx:
            raise CannotRun("npx not found (needed to serve invite-user)")
        self.proc = subprocess.Popen([npx, "--yes", "supabase", "functions", "serve", "--env-file", str(env_file)],
                                     cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                     text=True, encoding="utf-8", errors="replace")
        self.ready = threading.Event()
        self.log: list[str] = []

        def pump() -> None:
            try:
                for line in self.proc.stdout:  # type: ignore[union-attr]
                    self.log.append(line)
                    if "Serving functions on" in line:
                        self.ready.set()
            except (OSError, ValueError):
                pass

        threading.Thread(target=pump, daemon=True).start()
        if not self.ready.wait(600):
            self.__exit__()
            raise StepFailed("invite-user did not start: " + "".join(self.log[-10:]))
        time.sleep(2)
        return self

    def __exit__(self, *exc: object) -> None:
        import shutil
        if self.proc.poll() is None:
            if os.name == "nt":
                subprocess.run(["taskkill", "/T", "/F", "/PID", str(self.proc.pid)], capture_output=True)
            else:
                self.proc.terminate()
            try:
                self.proc.wait(timeout=30)
            except subprocess.TimeoutExpired:
                self.proc.kill()
        shutil.rmtree(self.folder, ignore_errors=True)


class KeptMail:
    """backoffice's Mailer, for tests: keeps each message, sends nothing."""

    def __init__(self, _settings: dict) -> None:
        self.messages: list = []

    def send(self, message: object) -> None:
        self.messages.append(message)


def run_overage_emails(ctx: Context) -> tuple[int, list]:
    """backoffice's overage email run, with KeptMail. Settings in its environment argument only."""
    import importlib.util
    spec = importlib.util.spec_from_file_location("hbs_overage_emails", OVERAGE_EMAILS)
    if spec is None or spec.loader is None:
        raise CannotRun("can't load backoffice's overage_emails.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    kept: list[KeptMail] = []

    def make(s: dict) -> KeptMail:
        kept.append(KeptMail(s))
        return kept[-1]

    env = {"SUPABASE_URL": ctx.api, "SUPABASE_SERVICE_ROLE_KEY": ctx.service,
           "HBS_OVERAGE_EMAIL_TO": OUR_OVERAGE_ADDRESS, "HBS_SMTP_HOST": "127.0.0.1",
           "HBS_SMTP_FROM": OUR_OVERAGE_ADDRESS, "HBS_SMTP_TLS": "none"}
    code, _ = mod.run([], env=env, make_mailer=make)
    return code, (kept[0].messages if kept else [])


def overages_for(person: str | None = None) -> list[list[str]]:
    where = f"client_id = {sql_text(GRAND_RIVER)}"
    if person:
        where += f" and person_id = {sql_text(person)}"
    return local_sql("select people_count::text, plan_max_people::text, (emailed_at is not null)::text "
                     f"from public.foundation_plan_overages where {where} and at > now() - interval '1 hour'")


def real_over_plan(ctx: Context) -> dict:
    if not ctx.service:
        raise CannotRun("step 17 needs the local stack's service key (our side's overage email run)")
    dana = sign_in(ctx, GR_OWNER, ctx.password)
    fn = f"{ctx.api}/functions/v1/invite-user"
    seats = int(local_sql(f"select count(*) from public.users where client_id = {sql_text(GRAND_RIVER)} "
                          "and status in ('active', 'invited')")[0][0])
    plan = "zz_known_answer_limit"
    old_plan = local_sql(f"select plan_code from public.clients where id = {sql_text(GRAND_RIVER)}")[0][0]
    local_sql(f"insert into public.plans (code, name, price_cents, currency, max_people) "
              f"values ({sql_text(plan)}, 'Known answer limit', 0, 'CAD', {seats}) on conflict (code) do update "
              f"set max_people = excluded.max_people;"
              f"update public.clients set plan_code = {sql_text(plan)} where id = {sql_text(GRAND_RIVER)};")
    try:
        with InviteFunction():
            # 1. Dana invites one past the plan.
            clear_mail(ctx, OVER_PLAN_EMAIL)
            code, body = call("POST", fn, ctx.anon, {"full_name": OVER_PLAN_NAME, "email": OVER_PLAN_EMAIL,
                                                     "role": "tech"}, bearer=dana.token)
            if code != 200 or not isinstance(body, dict):
                raise StepFailed(f"invite past the plan gave HTTP {code}: {body}")
            sam = local_sql(f"select id::text, status from public.users where lower(email) = {sql_text(OVER_PLAN_EMAIL)}")
            if not sam:
                raise StepFailed("the invite past the plan left no users row")
            sam_id = sam[0][0]
            mail_link(ctx, OVER_PLAN_EMAIL)  # exactly one invite email
            before_email = overages_for(sam_id)
            mail_code, messages = run_overage_emails(ctx)
            invited = {
                "person": {"name": OVER_PLAN_NAME, "status": sam[0][1]},
                "sentence": body.get("over_plan"),
                "overage rows (people, plan, emailed)": before_email,
                "overage email run": {"exit": mail_code, "emails": len(messages),
                                      "subject": [str(m["Subject"]) for m in messages],
                                      "to": [str(m["To"]) for m in messages]},
                "overage rows after the run": overages_for(sam_id),
            }

            # 2. Dana cancels the invite.
            code, body = call("POST", fn, ctx.anon, {"cancel": True, "user_id": sam_id}, bearer=dana.token)
            cancelled = {
                "answer ok": code == 200 and isinstance(body, dict) and bool(body.get("ok")),
                "users rows": int(local_sql(f"select count(*) from public.users where id = {sql_text(sam_id)}")[0][0]),
                "sign-ins": int(local_sql(f"select count(*) from auth.users where id = {sql_text(sam_id)}")[0][0]),
                "directory logins": int(local_sql("select count(*) from directory.logins where email_hash = "
                                                  f"directory.email_hash({sql_text(OVER_PLAN_EMAIL)})")[0][0]),
            }
    finally:
        local_sql(f"update public.clients set plan_code = {sql_text(old_plan)} where id = {sql_text(GRAND_RIVER)};")

    # 3. Turn off for Marcus: the box's count (people's loadOpenWorkOrders), then she cancels.
    marcus_id = person_id(dana, "Marcus Bell")
    open_wos = dana.get("scheduling_work_order_v1?select=job_number,number,status,supervisor_id,crew_ids"
                        f"&status=not.in.(done,cancelled)&or=(supervisor_id.eq.{marcus_id},crew_ids.cs.{{{marcus_id}}})")
    turn_off = {
        "open work orders": len(open_wos),
        "Marcus still": one(dana.get(f"users?select=status&id=eq.{marcus_id}"), "Marcus")["status"],
    }

    # 4. Other Shop (and Dana herself) read no overage rows.
    olive = sign_in(ctx, OLIVE, ctx.password)
    return {
        "1 Dana invites past the plan": invited,
        "2 Dana cancels the invite": cancelled,
        "3 Turn off Marcus, cancelled": turn_off,
        "4 overage rows read": {
            "Olive": len(olive.get("foundation_plan_overages?select=id")),
            "Dana": len(dana.get("foundation_plan_overages?select=id")),
        },
        "plan put back": local_sql(f"select plan_code from public.clients where id = {sql_text(GRAND_RIVER)}")[0][0],
    }


# ---------------------------------------------------------------------------------------------
# Real step 18: manufacturing (slice 6.3, manufacturing's note 2026-12-31). Priya (office) checks
# the material for the seed's order 5001 (Pump cart PC-1 x 2), starts it and finishes it; the
# parts go down, the made PC-1 goes up, and the moves name order 5001. Other Shop sees no order.
# ---------------------------------------------------------------------------------------------

MFG_ORDER = 5001
MFG_PARTS = ["BOLT-M10", "PC-1", "PC-FRAME", "PLATE-6", "TUBE-25", "WHEEL-125"]


def mfg_on_hand(s: Session) -> dict[str, int | float]:
    """On hand in Shop for the Pump cart's parts, by part number."""
    found = {p: Decimal(0) for p in MFG_PARTS}
    for r in s.get("inventory_item_v1?select=part_number,on_hand,location_name"
                   f"&part_number=in.({','.join(MFG_PARTS)})"):
        if r["location_name"] == "Shop":
            found[r["part_number"]] += Decimal(str(r["on_hand"]))
    return {p: whole(q) for p, q in found.items()}


def real_manufacture(ctx: Context) -> dict:
    priya = office(ctx)
    order = one(priya.get(f"mfg_orders_v1?select=id,status&number=eq.{MFG_ORDER}"), f"order {MFG_ORDER}")
    before = mfg_on_hand(priya)

    code, rows_ = priya.rpc("mfg_material_check", {"order_id": order["id"]})
    if code != 200 or not isinstance(rows_, list):
        raise StepFailed(f"mfg_material_check gave HTTP {code}: {rows_}")
    material = {r["part_number"]: {"needed": whole(r["needed"]), "unit": r["unit"], "short": whole(r["short"])}
                for r in sorted(rows_, key=lambda r: r["part_number"])}

    code, warnings = priya.rpc("mfg_start_order", {"order_id": order["id"]})
    if code != 200:
        raise StepFailed(f"mfg_start_order gave HTTP {code}: {warnings}")
    code, body = priya.rpc("mfg_finish_order", {"order_id": order["id"]})
    if code not in (200, 204):
        raise StepFailed(f"mfg_finish_order gave HTTP {code}: {body}")

    after = mfg_on_hand(priya)
    moves = priya.get(f"inventory_move_v1?select=kind,qty,item_id&production_order_no=eq.{MFG_ORDER}")
    olive = sign_in(ctx, OLIVE, ctx.password)
    return {
        "1 order": {"number": MFG_ORDER, "status before": order["status"]},
        "2 material check": material,
        "3 start warnings": warnings,
        "4 status after finish": one(priya.get(f"mfg_orders_v1?select=status&number=eq.{MFG_ORDER}"),
                                     f"order {MFG_ORDER}")["status"],
        "5 on hand (before, after)": {p: [before[p], after[p]] for p in MFG_PARTS},
        "6 moves name order 5001": len(moves) > 0,
        "7 Other Shop sees orders": len(olive.get("mfg_orders_v1?select=id")),
    }


# ---------------------------------------------------------------------------------------------
# Step 19, slice 6.1 (manuals and ai): the sample manual answers the torque question
# ---------------------------------------------------------------------------------------------
# Priya asks "What torque for the GR-200 head bolts?" through ai's own service code (the
# ManualsAsker the HTTP service runs for POST /manuals/ask) with the fake model: no AI key, no
# network. The question runs as her, through manuals' own search, so the answer depends on the
# seeded sample manual (page 2 says 35 ft-lb). Olive (Other Shop: Manuals on with its own H-10
# manual, AI off) searches the same words and finds nothing: Grand River's pages never reach her.

def real_manuals_ask(ctx: Context) -> dict:
    service_dir = ROOT / "modules" / "ai" / "service"
    if str(service_dir) not in sys.path:
        sys.path.insert(0, str(service_dir))
    from hbs_ai.fake_questions import DEMO_MANUAL_ANSWERS, TORQUE  # noqa: E402
    from hbs_ai.manuals import ManualsAsker  # noqa: E402
    from hbs_ai.models import FakeModel  # noqa: E402
    from hbs_ai.settings import DEFAULT_MODEL, Settings  # noqa: E402

    priya = office(ctx)
    require_local(priya.api)
    if not ctx.service:
        raise StepFailed("no local service key: the AI service's code needs it")
    settings = Settings(supabase_url=priya.api, anon_key=priya.key, service_key=ctx.service,
                        model=DEFAULT_MODEL)

    def ask(who: Session):
        return ManualsAsker(settings, FakeModel(DEFAULT_MODEL, {}, manuals=DEMO_MANUAL_ANSWERS)).ask(who.token, TORQUE)

    mine = ask(priya)
    # Other Shop has AI off, so Olive can't ask; she runs manuals' own search for the same words.
    olive = sign_in(ctx, OLIVE, ctx.password)
    code, hits = olive.rpc("manuals_search", {"q": TORQUE, "max": 8})
    if code != 200 or not isinstance(hits, list):
        raise StepFailed(f"Olive's manuals_search gave HTTP {code}: {hits}")
    return {
        "1 status": mine.status,
        "2 answer": mine.message,
        "3 cites": [{"title": c["title"], "page": c["page"]} for c in mine.cites],
        "4 Other Shop searches the same": {
            "pages found": len(hits),
            "Grand River pages": sum(1 for h in hits if str(h.get("manual_id", "")).startswith("d1")),
        },
    }


# ---------------------------------------------------------------------------------------------
# The list
# ---------------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Step:
    id: str
    title: str
    stub: Callable[[Context], dict]
    real: Callable[[Context], dict] | None = None
    blocking: bool = False  # a check that must block something: a stub of it is never a PASS


def stub_unused(ctx: Context) -> dict:  # steps 1, 2, 9 are real from Phase 0
    raise StepFailed("this step has no stub: it is real from Phase 0")


STEPS: list[Step] = [
    Step("1", "New business", stub_unused, real_new_business),
    Step("2", "Sign in at the shop", stub_unused, real_sign_in_at_the_shop),
    Step("3", "Create a job", stub_create_job, real_create_job_step),
    Step("4a", "Schedule: no certs", stub_schedule_no_certs, real_schedule_no_certs, blocking=True),
    Step("4b", "Schedule: cert expired by then", stub_schedule_expired, real_schedule_expired,
         blocking=True),
    Step("4c", "Schedule: certified", stub_schedule_certified, real_schedule_certified),
    Step("5", "Check out", stub_check_out, real_check_out),
    Step("5p", "Check out: parts", stub_check_out_parts, real_check_out_parts),
    Step("6", "Work offline", stub_work_offline, real_work_offline),
    Step("6p", "Work offline: parts", stub_work_offline_parts, real_work_offline_parts),
    Step("7", "Check in", stub_check_in, real_check_in),
    Step("7p", "Check in: parts", stub_check_in_parts, real_check_in_parts),
    Step("7s", "Receive: a tech's stock switch", stub_unused, real_receive_with_switch, blocking=True),
    Step("8", "Invoice", stub_invoice, real_invoice),
    Step("8s", "Suggest techs", stub_unused, real_suggest_techs, blocking=True),
    Step("9", "Isolation spot-check", stub_unused, real_isolation, blocking=True),
    Step("10", "Ask", stub_unused, real_ask),
    Step("11", "Lathe move: five work orders", stub_unused, real_lathe_move),
    Step("11a", "Lathe move: WO 4, Tom holds Rigging", stub_unused, real_lathe_wo4),
    Step("11b", "Lathe move: WO 5, nobody holds Rigging", stub_unused, real_lathe_wo5, blocking=True),
    Step("12", "Lathe move: work orders 1 to 3 finished", stub_unused, real_lathe_finish_1_to_3),
    Step("12a", "Lathe move: WO 4 and WO 5 out at once, WO 4 back done", stub_unused, real_lathe_wo4_field),
    Step("12b", "Lathe move: WO 5 back done, the job is done", stub_unused, real_lathe_wo5_field),
    Step("13", "Grinder move: outside and client work, a permit, waits-for", stub_unused, real_grinder_move,
         blocking=True),
    Step("13a", "Grinder move: WO 4 taken out early warns, WO 1 can't go out", stub_unused, real_grinder_wo4_early,
         blocking=True),
    Step("13b", "Grinder move: permit approved, WO 1 to 3 done, the warnings gone", stub_unused, real_grinder_clear),
    Step("13c", "Grinder move: WO 4 and WO 5 back done, the job is done", stub_unused, real_grinder_finish),
    Step("14", "Quote Q-2031: written, approved by Dana, accepted", stub_unused, real_quote, blocking=True),
    Step("14a", "Quote Q-2031: Make job gives one job and its 5 work orders", stub_unused, real_quote_make_job,
         blocking=True),
    Step("14b", "Change order CO-1: Mold found, accepted, agreed total $21,150", stub_unused, real_quote_change_order),
    Step("14c", "Quotes: no invoice number moved, Other Shop sees none", stub_unused, real_quote_isolation,
         blocking=True),
    Step("14d", "Billing: deposit on Q-2031's job, $6,085.05 with tax", stub_unused, real_billing_deposit),
    Step("14e", "Billing: progress 1, $9,559.80 with tax; past the agreed total refused", stub_unused,
         real_billing_progress, blocking=True),
    Step("14f", "Billing: final invoice $8,254.65; together $23,899.50; Other Shop sees none", stub_unused,
         real_billing_final, blocking=True),
    Step("14g", "To buy: shims and anchors on a work order, ordered, received, cancelled; Other Shop sees none",
         stub_unused, real_to_buy, blocking=True),
    Step("15", "Move stock and the shelf: 4 to Truck 2, held past the shelf and flagged, counted; Tom and Other Shop can't",
         stub_unused, real_shelf_and_move, blocking=True),
    Step("16", "Names and overlap: Marcus sees Sofia's name; two overlapping work orders warn, moved apart they don't",
         stub_unused, real_names_and_overlap, blocking=True),
    Step("17", "Past the plan: invite saved and emailed to us, invite cancelled, Marcus's open work counted",
         stub_unused, real_over_plan, blocking=True),
    Step("18", "Pump cart PC-1: order 5001 for 2 checked, started and finished; stock down and up",
         stub_unused, real_manufacture),
    Step("19", "Manuals: the GR-200 manual answers the head bolt torque (35 ft-lb, page 2); Other Shop finds nothing",
         stub_unused, real_manuals_ask),
]


def version(step: Step) -> str:
    return USE.get(step.id, "stub")


__all__ = ["STEPS", "USE", "Step", "Context", "StepFailed", "CannotRun", "version"]
