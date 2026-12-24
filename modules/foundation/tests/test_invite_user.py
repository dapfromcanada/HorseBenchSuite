"""The invite-user Edge Function (SPEC.md: "Creating a business and inviting people").

Runs the REAL function (`npx supabase functions serve`) against the LOCAL stack, three times:
hosted mode, self-hosted mode, and with no settings. Each run writes its own settings file in a
temporary folder (deleted afterwards) and passes it with `--env-file`; nothing is written to
the repo. `functions serve` takes over the local edge runtime container while it runs and leaves
it serving the last settings afterwards (local only; harmless).

What it checks:
- An admin's invite works: answer 200, a `users` row (invited) in the ADMIN's business (a
  client_id in the request is ignored), the directory login (hosted only), the email in the
  local mail catcher with redirect_to = <HBS_APP_URL>/set-password?kind=invite, and the person
  can follow it, set a password, sign in, and becomes `active`.
- Refused: nobody signed in, the public key alone, office, tech, a disabled admin, an admin of
  a suspended business; a bad email, an empty name, an unknown role, an email already used.
- The plan's people limit (slice 5.10): one under the limit is allowed; past the limit it's saved,
  an overage row records it (by the admin) and the answer carries the "over_plan" sentence.
- Cancel invite (slice 5.10): an admin cancels an invited person who never signed in: nothing is
  left and the email can be invited again. Refused for office, tech, another business, an active
  person, a person who has signed in, and a person with data.
- Send invite again (slice 5.1): a second invite email; a set-password email once the first link
  was followed; refused for office, tech, another business, an active or turned-off person.
- A forced failure at each step leaves nothing behind: no Auth user, no `users` row, no
  directory login. Failures are forced FROM THIS TEST ONLY: as `postgres`, inside the local
  database container (docker exec), it adds a temporary trigger that refuses one throwaway
  email, and drops it afterwards. The function itself has no switch for this: no request
  field, header or setting can make it fail on purpose.

Needs the seeded fake shop (`npx supabase db reset`, then `python tools/set_local_directory.py`).
Gives the three seeded people it signs in as a fresh random password (never stored).

Run from the repo root:   python -m unittest discover -s modules/foundation/tests -v
                     or:  python -m unittest modules/foundation/tests/test_invite_user.py -v
Refuses anything but 127.0.0.1 / localhost (tools/local_stack.py). Takes a few minutes: each of
the three server starts takes 10 to 60 seconds.
"""

from __future__ import annotations

import json
import os
import queue
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools"))

from local_stack import (  # noqa: E402
    api_url_and_keys, call, list_auth_users, local_sql, require_local, supabase_status)

APP_URL = "http://127.0.0.1:3000"  # in supabase/config.jsonc additional_redirect_urls
EXPECTED_REDIRECT = f"{APP_URL}/set-password?kind=invite"
ADMIN_ONLY = "Only an admin can invite people."

GRAND_RIVER = "d1000000-0000-4000-8000-000000000000"
OTHER_SHOP = "d2000000-0000-4000-8000-000000000000"
ADMIN = "dana.whitfield@grandriver.test"
OFFICE = "priya.raman@grandriver.test"
TECH = "marcus.bell@grandriver.test"
OTHER_ADMIN = "olive.other@othershop.test"
CANT_INVITE = "This email can't be invited. Contact HorseBenchSuite if this is wrong."


def sql_text(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


def new_email(what: str) -> str:
    return f"invite-{what}-{secrets.token_hex(4)}@newhire.test"


class FunctionServer:
    """`npx supabase functions serve --env-file <temp file>`, stopped (process tree) on exit."""

    def __init__(self, settings: dict[str, str]) -> None:
        self.settings = settings
        self.proc: subprocess.Popen | None = None
        self.folder = tempfile.mkdtemp(prefix="hbs-invite-")
        self.log: list[str] = []

    def __enter__(self) -> "FunctionServer":
        env_file = Path(self.folder) / "functions.env"
        env_file.write_text("".join(f"{k}={v}\n" for k, v in self.settings.items()),
                            encoding="ascii")
        npx = shutil.which("npx")
        if not npx:
            raise unittest.SkipTest("npx not found")
        self.proc = subprocess.Popen([npx, "--yes", "supabase", "functions", "serve",
                                      "--env-file", str(env_file)], cwd=ROOT,
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                     text=True, encoding="utf-8", errors="replace")
        lines: queue.Queue[str | None] = queue.Queue()

        def pump() -> None:
            assert self.proc and self.proc.stdout
            try:
                for line in self.proc.stdout:
                    lines.put(line)
            except (OSError, ValueError):
                pass  # closed by __exit__
            lines.put(None)

        threading.Thread(target=pump, daemon=True).start()
        deadline = time.time() + 600
        while time.time() < deadline:
            try:
                line = lines.get(timeout=5)
            except queue.Empty:
                continue
            if line is None:
                self.__exit__()
                raise RuntimeError("functions serve stopped:\n" + "".join(self.log[-20:]))
            self.log.append(line)
            if "Serving functions on" in line:
                time.sleep(2)  # the route list is printed right after; let it settle
                return self
        self.__exit__()
        raise RuntimeError("functions serve did not start in 10 minutes")

    def __exit__(self, *exc: object) -> None:
        if self.proc and self.proc.poll() is None:
            if os.name == "nt":
                subprocess.run(["taskkill", "/T", "/F", "/PID", str(self.proc.pid)],
                               capture_output=True)
            else:
                self.proc.terminate()
            try:
                self.proc.wait(timeout=30)
            except subprocess.TimeoutExpired:
                self.proc.kill()
        if self.proc and self.proc.stdout:
            self.proc.stdout.close()
        shutil.rmtree(self.folder, ignore_errors=True)


class ForcedFailure:
    """A temporary trigger (as postgres, in the local database container) that refuses one
    email at one step. Dropped on exit, even if the test fails."""

    TABLES = {"auth_invite": ("auth", "users"),
              "add_user": ("public", "users"),
              "directory": ("directory", "logins")}

    def __init__(self, step: str, email: str) -> None:
        self.schema, self.table = self.TABLES[step]
        self.name = f"zz_test_force_fail_{secrets.token_hex(4)}"
        match = ("new.email_hash = directory.email_hash(" + sql_text(email) + ")"
                 if step == "directory" else f"lower(new.email) = {sql_text(email)}")
        self.create = f"""
            create function public.{self.name}() returns trigger language plpgsql as $f$
            begin
              if {match} then
                raise exception 'forced failure (test only)';
              end if;
              return new;
            end $f$;
            create trigger {self.name} before insert on {self.schema}.{self.table}
              for each row execute function public.{self.name}();"""

    def __enter__(self) -> "ForcedFailure":
        local_sql(self.create)
        return self

    def __exit__(self, *exc: object) -> None:
        local_sql(f"drop trigger if exists {self.name} on {self.schema}.{self.table};"
                  f"drop function if exists public.{self.name}();")


class InviteChecks:
    """Checks shared by both modes. MODE is set by the subclass."""

    MODE = ""
    server: FunctionServer

    @classmethod
    def setUpClass(cls) -> None:
        cls.api, cls.anon, cls.service = api_url_and_keys(None)
        cls.mailpit = (supabase_status().get("MAILPIT_URL") or "http://127.0.0.1:54324").rstrip("/")
        require_local(cls.mailpit)
        cls.fn = f"{cls.api}/functions/v1/invite-user"
        cls.password = secrets.token_urlsafe(18)
        by_email = {(u.get("email") or "").lower(): u["id"]
                    for u in list_auth_users(cls.api, cls.service)}
        cls.ids = {}
        for email in (ADMIN, OFFICE, TECH, OTHER_ADMIN):
            if email not in by_email:
                raise unittest.SkipTest(f"{email} not found: run `npx supabase db reset` first")
            cls.ids[email] = by_email[email]
            code, _ = call("PUT", f"{cls.api}/auth/v1/admin/users/{by_email[email]}", cls.service,
                           {"password": cls.password})
            assert code == 200, f"setting a test password for {email} failed: HTTP {code}"
        cls.server = FunctionServer({"HBS_MODE": cls.MODE, "HBS_APP_URL": APP_URL}).__enter__()
        cls.made: list[str] = []

    @classmethod
    def tearDownClass(cls) -> None:
        try:
            for email in cls.made:
                remove_person(cls.api, cls.service, email)
        finally:
            cls.server.__exit__()

    def tearDown(self) -> None:
        # Each test's people go right after it (slice 5.1): Grand River has 8 of its plan's 10
        # seats, so people left over from earlier tests would hit the people limit.
        while self.made:
            remove_person(self.api, self.service, self.made.pop())

    # ---------------------------------------------------------------- helpers

    def token(self, email: str) -> str:
        code, body = call("POST", f"{self.api}/auth/v1/token?grant_type=password", self.anon,
                          {"email": email, "password": self.password})
        self.assertEqual(code, 200, f"{email} could not sign in: {body}")
        assert isinstance(body, dict)
        return body["access_token"]

    def invite(self, body: dict, bearer: str | None, apikey: bool = True) -> tuple[int, dict]:
        headers = {"Content-Type": "application/json"}
        if apikey:
            headers["apikey"] = self.anon
        if bearer is not None:
            headers["Authorization"] = f"Bearer {bearer}"
        req = urllib.request.Request(self.fn, data=json.dumps(body).encode(), method="POST",
                                     headers=headers)
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                code, raw = resp.status, resp.read()
        except urllib.error.HTTPError as exc:
            code, raw = exc.code, exc.read()
            exc.close()
        text = raw.decode("utf-8", "replace")
        try:
            parsed = json.loads(text) if text else {}
        except ValueError:
            parsed = {"text": text}
        print(f"\n  [{self.MODE}] invite {body.get('email')!r} -> HTTP {code}: {parsed}")
        return code, parsed

    def as_admin(self, email: str, role: str = "office", admin: str = ADMIN,
                 **extra: object) -> tuple[int, dict]:
        self.made.append(email)
        return self.invite({"email": email, "full_name": "New Person", "role": role, **extra},
                           self.token(admin))

    def auth_user(self, email: str) -> dict | None:
        found = [u for u in list_auth_users(self.api, self.service)
                 if (u.get("email") or "").lower() == email]
        self.assertLessEqual(len(found), 1)
        return found[0] if found else None

    def mail_count(self, email: str) -> int:
        with urllib.request.urlopen(f"{self.mailpit}/api/v1/search?query="
                                    f"{urllib.parse.quote('to:' + email)}", timeout=30) as r:
            return len(json.loads(r.read()).get("messages", []))

    def left_behind(self, email: str) -> dict[str, object]:
        """What exists for this email: Auth user, users row, directory login."""
        auth = [u for u in list_auth_users(self.api, self.service)
                if (u.get("email") or "").lower() == email]
        rows = local_sql(f"select client_id, status, role from public.users "
                         f"where lower(email) = {sql_text(email)}")
        logins = local_sql(f"select client_id from directory.logins "
                           f"where email_hash = directory.email_hash({sql_text(email)})")
        return {"auth": auth, "users": rows, "directory": logins}

    def assert_nothing_left(self, email: str) -> None:
        found = self.left_behind(email)
        self.assertEqual(found, {"auth": [], "users": [], "directory": []},
                         f"left behind for {email}: {found}")

    def mail_links(self, email: str) -> list[str]:
        for _ in range(20):
            with urllib.request.urlopen(f"{self.mailpit}/api/v1/search?query="
                                        f"{urllib.parse.quote('to:' + email)}", timeout=30) as r:
                found = json.loads(r.read())
            links: list[str] = []
            for msg in found.get("messages", []):
                with urllib.request.urlopen(f"{self.mailpit}/api/v1/message/{msg['ID']}",
                                            timeout=30) as r:
                    text = json.loads(r.read()).get("Text", "")
                links += re.findall(r"http\S+/verify\S+", text)
            if links:
                return links
            time.sleep(1)
        return []

    @staticmethod
    def follow(link: str) -> tuple[int, str]:
        """Open an emailed link without following the redirect; (status, Location)."""
        require_local(link)

        class NoRedirect(urllib.request.HTTPRedirectHandler):
            def redirect_request(self, *args, **kwargs):  # noqa: ANN002, ANN003
                return None

        try:
            with urllib.request.build_opener(NoRedirect).open(link, timeout=30) as resp:
                return resp.status, resp.headers.get("Location", "")
        except urllib.error.HTTPError as exc:
            exc.close()
            return exc.code, exc.headers.get("Location", "")

    # ---------------------------------------------------------------- an admin's invite works

    def test_admin_invite_works_end_to_end(self) -> None:
        email = new_email("ok")
        # A client_id in the request must be ignored: the business is always the caller's.
        code, body = self.as_admin(email, role="tech", client_id=OTHER_SHOP)
        self.assertEqual(code, 200, body)
        self.assertEqual(body.get("mode"), self.MODE, "the server is not in the expected mode")

        found = self.left_behind(email)
        self.assertEqual(len(found["auth"]), 1)
        self.assertEqual(found["users"], [[GRAND_RIVER, "invited", "tech"]])
        expected_logins = [[GRAND_RIVER]] if self.MODE == "hosted" else []
        self.assertEqual(found["directory"], expected_logins)

        links = self.mail_links(email)
        self.assertEqual(len(links), 1, f"expected one invite email, found links: {links}")
        query = urllib.parse.parse_qs(urllib.parse.urlparse(links[0]).query)
        self.assertEqual(query.get("type"), ["invite"])
        self.assertEqual(query.get("redirect_to"), [EXPECTED_REDIRECT])

        status, location = self.follow(links[0])
        self.assertIn(status, (302, 303), f"the invite link did not redirect: {status}")
        self.assertTrue(location.startswith(EXPECTED_REDIRECT + "#"), location)
        fragment = urllib.parse.parse_qs(urllib.parse.urlparse(location).fragment)
        access = fragment.get("access_token", [""])[0]
        self.assertTrue(access, f"no session in the redirect: {location}")

        new_password = secrets.token_urlsafe(18)
        code, answer = call("PUT", f"{self.api}/auth/v1/user", self.anon,
                            {"password": new_password}, bearer=access)
        self.assertEqual(code, 200, f"setting the password failed: {answer}")
        self.assertEqual(self.left_behind(email)["users"], [[GRAND_RIVER, "active", "tech"]])
        code, answer = call("POST", f"{self.api}/auth/v1/token?grant_type=password", self.anon,
                            {"email": email, "password": new_password})
        self.assertEqual(code, 200, f"the new person can't sign in: {answer}")

    # ---------------------------------------------------------------- who may call

    def test_nobody_signed_in_is_refused(self) -> None:
        email = new_email("nobody")
        ask = {"email": email, "full_name": "X", "role": "tech"}
        # No key and no token: the Supabase gateway refuses before the function runs.
        code, body = self.invite(ask, None, apikey=False)
        self.assertEqual(code, 401, body)
        # The public key alone (the gateway passes it on as the token), or as the token: the
        # function refuses, since it is nobody's sign-in.
        for bearer in (None, self.anon):
            code, body = self.invite(ask, bearer)
            self.assertEqual((code, body.get("error")), (403, ADMIN_ONLY))
        self.assert_nothing_left(email)

    def test_office_and_tech_are_refused(self) -> None:
        for who in (OFFICE, TECH):
            with self.subTest(who=who):
                email = new_email("byrole")
                code, body = self.invite({"email": email, "full_name": "X", "role": "tech"},
                                         self.token(who))
                self.assertEqual((code, body.get("error")), (403, ADMIN_ONLY))
                self.assert_nothing_left(email)

    def test_disabled_admin_is_refused(self) -> None:
        token = self.token(ADMIN)  # signed in BEFORE being disabled: the token is still valid
        # "At least one admin": make the office person an admin while Dana is disabled.
        local_sql(f"update public.users set role = 'owner' where email = {sql_text(OFFICE)};"
                  f"update public.users set status = 'disabled' where email = {sql_text(ADMIN)};")
        try:
            email = new_email("disabled")
            code, body = self.invite({"email": email, "full_name": "X", "role": "tech"}, token)
            self.assertEqual((code, body.get("error")), (403, ADMIN_ONLY))
            self.assert_nothing_left(email)
        finally:
            local_sql(f"update public.users set status = 'active' where email = {sql_text(ADMIN)};"
                      f"update public.users set role = 'office' where email = {sql_text(OFFICE)};")

    def test_admin_of_suspended_business_is_refused(self) -> None:
        token = self.token(ADMIN)
        local_sql(f"update public.clients set status = 'suspended' where id = {sql_text(GRAND_RIVER)}")
        try:
            email = new_email("suspended")
            code, body = self.invite({"email": email, "full_name": "X", "role": "tech"}, token)
            self.assertEqual((code, body.get("error")), (403, ADMIN_ONLY))
            self.assert_nothing_left(email)
        finally:
            local_sql(f"update public.clients set status = 'active' where id = {sql_text(GRAND_RIVER)}")

    def test_an_agent_with_an_admins_token_is_refused(self) -> None:
        # Audit D3: a token marked as an agent's (hbs_agent) invites, resends and cancels nothing.
        email = new_email("agent-target")
        code, body = self.as_admin(email)
        self.assertEqual(code, 200, body)
        person = self.auth_user(email)
        assert person is not None
        mails = self.mail_count(email)
        dana = sql_text(self.ids[ADMIN])
        local_sql("update auth.users set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb)"
                  f" || '{{\"hbs_agent\": true}}'::jsonb where id = {dana}")
        try:
            token = self.token(ADMIN)
        finally:
            local_sql("update auth.users set raw_app_meta_data = raw_app_meta_data - 'hbs_agent'"
                      f" where id = {dana}")
        fresh = new_email("by-agent")
        self.made.append(fresh)
        for body_in in ({"email": fresh, "full_name": "X", "role": "tech"},
                        {"resend": True, "user_id": person["id"]},
                        {"cancel": True, "user_id": person["id"]}):
            with self.subTest(asked=body_in):
                code, body = self.invite(body_in, token)
                self.assertEqual((code, body.get("error")), (403, "A person has to do this."))
        self.assert_nothing_left(fresh)
        self.assertIsNotNone(self.auth_user(email), "the invited person is still there")
        self.assertEqual(self.mail_count(email), mails, "no second invite email")

    # ---------------------------------------------------------------- what is asked for

    def test_bad_input_is_refused(self) -> None:
        good = new_email("input")
        cases = [
            ({"email": "not-an-email", "full_name": "X", "role": "tech"}, "Enter a valid email address."),
            ({"email": good, "full_name": "   ", "role": "tech"}, "Enter the person's full name."),
            ({"email": good, "full_name": "X", "role": "boss"}, "Choose a role: Admin, Office or Tech."),
            ({"email": good, "full_name": "X"}, "Choose a role: Admin, Office or Tech."),
        ]
        token = self.token(ADMIN)
        for body, message in cases:
            with self.subTest(body=body):
                code, answer = self.invite(body, token)
                self.assertEqual((code, answer.get("error")), (400, message))
        self.assert_nothing_left(good)

    def test_email_already_in_a_business_is_refused(self) -> None:
        token = self.token(ADMIN)
        for email in (OFFICE, "Otto.Other@othershop.test"):
            with self.subTest(email=email):
                code, body = self.invite({"email": email, "full_name": "X", "role": "tech"}, token)
                self.assertEqual((code, body.get("error")), (409, CANT_INVITE))
                self.assertNotIn("detail", body)
        rows = local_sql("select client_id, status from public.users where email = "
                         "'otto.other@othershop.test'")
        self.assertEqual(rows, [[OTHER_SHOP, "active"]], "the other shop's person was changed")

    # ---------------------------------------------------------------- all or nothing

    def forced(self, step: str) -> None:
        email = new_email(f"fail-{step}")
        with ForcedFailure(step, email):
            code, body = self.as_admin(email)
        self.assertEqual(body.get("step"), step, body)
        self.assertGreaterEqual(code, 500, body)
        self.assertNotIn("left_behind", body, body)
        self.assertNotIn("detail", body, "raw messages belong in the server log only")
        self.assertNotIn("forced failure", json.dumps(body))
        self.assert_nothing_left(email)
        # An invite email may already be out (step 1 sends it). Its link must lead nowhere.
        for link in self.mail_links(email) if step != "auth_invite" else []:
            self.follow(link)
        self.assert_nothing_left(email)

    # ---------------------------------------------------------------- never touch someone else's sign-in

    def existing_sign_in_untouched(self, email: str, client: str | None) -> None:
        """`email` already has an Auth user (pending invite of `client`, or no users row if
        None). Grand River's admin invites it: refused, and the Auth user, its row and its mail
        are exactly as before."""
        self.made.append(email)
        before = self.auth_user(email)
        assert before is not None
        rows_before = self.left_behind(email)["users"]
        mails_before = self.mail_count(email)
        code, body = self.invite({"email": email, "full_name": "Someone Else", "role": "tech"},
                                 self.token(ADMIN))
        self.assertEqual((code, body.get("error")), (409, CANT_INVITE))
        self.assertNotIn("detail", body)
        self.assertNotIn("left_behind", body)
        after = self.auth_user(email)
        self.assertIsNotNone(after, "the existing sign-in was deleted")
        assert after is not None
        for key in ("id", "invited_at", "user_metadata", "email", "confirmed_at", "updated_at"):
            self.assertEqual(after.get(key), before.get(key), f"{key} changed")
        self.assertEqual(self.left_behind(email)["users"], rows_before)
        if client is not None:
            self.assertEqual(rows_before, [[client, "invited", "tech"]])
        time.sleep(2)  # let any mail arrive before counting
        self.assertEqual(self.mail_count(email), mails_before, "a new email went out")

    def pending_invitee(self, client: str) -> str:
        """Our side invites a person to `client` (Auth invite + users row); not accepted."""
        email = new_email("pending")
        code, body = call("POST", f"{self.api}/auth/v1/invite", self.service,
                          {"email": email, "data": {"full_name": "Pending Person"}})
        self.assertEqual(code, 200, body)
        assert isinstance(body, dict)
        code, answer = call("POST", f"{self.api}/rest/v1/rpc/foundation_add_invited_user",
                            self.service, {"client_id": client, "auth_id": body["id"],
                                           "email": email, "full_name": "Pending Person",
                                           "role": "tech"})
        self.assertLess(code, 300, answer)
        self.mail_links(email)  # wait for the first invite email to land
        return email

    def test_other_business_pending_invitee_untouched(self) -> None:
        self.existing_sign_in_untouched(self.pending_invitee(OTHER_SHOP), OTHER_SHOP)

    def test_own_business_pending_invitee_untouched(self) -> None:
        self.existing_sign_in_untouched(self.pending_invitee(GRAND_RIVER), GRAND_RIVER)

    def test_sign_in_with_no_users_row_untouched(self) -> None:
        email = new_email("bare")
        code, body = call("POST", f"{self.api}/auth/v1/admin/users", self.service,
                          {"email": email, "user_metadata": {"full_name": "Bare"}})
        self.assertEqual(code, 200, body)
        self.existing_sign_in_untouched(email, None)

    def test_two_admins_invite_the_same_new_email_at_once(self) -> None:
        for _ in range(3):
            email = new_email("race")
            self.made.append(email)
            tokens = {ADMIN: self.token(ADMIN), OTHER_ADMIN: self.token(OTHER_ADMIN)}
            answers: dict[str, tuple[int, dict]] = {}
            start = threading.Barrier(2)

            def go(admin: str) -> None:
                start.wait()
                answers[admin] = self.invite(
                    {"email": email, "full_name": "Race", "role": "tech"}, tokens[admin])

            threads = [threading.Thread(target=go, args=(a,)) for a in tokens]
            for th in threads:
                th.start()
            for th in threads:
                th.join()
            codes = sorted(code for code, _ in answers.values())
            self.assertEqual(codes, [200, 409], answers)
            winner = next(a for a, (code, _) in answers.items() if code == 200)
            loser_body = next(b for code, b in answers.values() if code != 200)
            self.assertEqual(loser_body.get("error"), CANT_INVITE)
            client = GRAND_RIVER if winner == ADMIN else OTHER_SHOP
            found = self.left_behind(email)
            self.assertEqual(len(found["auth"]), 1, found)
            self.assertEqual(found["auth"][0]["id"], answers[winner][1].get("user_id"))
            self.assertEqual(found["users"], [[client, "invited", "tech"]])
            remove_person(self.api, self.service, email)  # free the seat (people limit)

    # ---------------------------------------------------------------- the plan's people limit

    def test_invite_limit(self) -> None:
        """SPEC "Invite limit": one under the limit is allowed; past the limit it's saved, recorded
        and the answer says so. Grand River goes on a test-only plan with room for exactly one more
        (local only; put back)."""
        seats = int(local_sql(f"select count(*) from public.users where client_id = "
                              f"{sql_text(GRAND_RIVER)} and status in ('active', 'invited')")[0][0])
        plan = f"zz_test_limit_{secrets.token_hex(3)}"
        local_sql(f"insert into public.plans (code, name, price_cents, currency, max_people) "
                  f"values ({sql_text(plan)}, 'Test limit', 0, 'CAD', {seats + 1});"
                  f"update public.clients set plan_code = {sql_text(plan)} where id = {sql_text(GRAND_RIVER)};")
        try:
            under = new_email("limit-ok")
            code, body = self.as_admin(under, role="tech")
            self.assertEqual(code, 200, f"one under the limit must be allowed: {body}")
            self.assertEqual(self.left_behind(under)["users"], [[GRAND_RIVER, "invited", "tech"]])
            self.assertNotIn("over_plan", body, "within the plan the answer has no over_plan")

            at = new_email("limit-over")
            code, body = self.as_admin(at, role="tech")
            self.assertEqual((code, body.get("over_plan")),
                             (200, f"You now have {seats + 2} people; your plan covers {seats + 1}. "
                                   f"We'll contact you about your plan."))
            self.assertEqual(self.left_behind(at)["users"], [[GRAND_RIVER, "invited", "tech"]])
            rows = local_sql(f"select people_count, plan_max_people, by_user_id from public.foundation_plan_overages "
                             f"where person_id = {sql_text(body['user_id'])}")
            self.assertEqual(rows, [[str(seats + 2), str(seats + 1), self.ids[ADMIN]]],
                             "one overage row, by the admin")
            self.assertTrue(self.mail_links(at), "the invite email goes out past the limit too")
        finally:
            local_sql(f"update public.clients set plan_code = 'team_10' where id = {sql_text(GRAND_RIVER)};"
                      f"delete from public.plans where code = {sql_text(plan)};")

    # ---------------------------------------------------------------- send invite again

    def test_send_invite_again(self) -> None:
        email = new_email("again")
        code, body = self.as_admin(email, role="tech")
        self.assertEqual(code, 200, body)
        user_id = body["user_id"]
        self.assertEqual(len(self.mail_links(email)), 1)

        # Not followed yet: a second invite email.
        code, body = self.invite({"resend": True, "user_id": user_id}, self.token(ADMIN))
        self.assertEqual((code, body.get("ok"), body.get("how")), (200, True, "invite"), body)
        for _ in range(20):
            if len(self.mail_links(email)) == 2:
                break
            time.sleep(1)
        links = self.mail_links(email)
        self.assertEqual(len(links), 2, links)

        # Followed (signed in by the link) but no password chosen: Auth won't invite again, so a
        # set-password email goes out instead, to the same page.
        # The mail catcher lists the newest message first: links[0] is the newest link.
        status, location = self.follow(links[0])
        self.assertIn(status, (302, 303))
        self.assertNotIn("error", location, location)
        followed = self.auth_user(email)
        self.assertTrue(followed and followed.get("email_confirmed_at"), "following the link didn't confirm the email")
        self.assertEqual(self.left_behind(email)["users"], [[GRAND_RIVER, "invited", "tech"]])
        time.sleep(2)  # Auth's minimum time between emails to one person (local: 1s)
        code, body = self.invite({"resend": True, "user_id": user_id}, self.token(ADMIN))
        self.assertEqual((code, body.get("ok"), body.get("how")), (200, True, "recovery"), body)
        for _ in range(20):
            if len(self.mail_links(email)) == 3:
                break
            time.sleep(1)
        links = self.mail_links(email)
        self.assertEqual(len(links), 3, links)
        query = urllib.parse.parse_qs(urllib.parse.urlparse(links[0]).query)
        self.assertEqual(query.get("redirect_to"), [EXPECTED_REDIRECT])

        # The newest link lets them choose a password: then they're active, and no more resends.
        status, location = self.follow(links[0])
        access = urllib.parse.parse_qs(urllib.parse.urlparse(location).fragment).get("access_token", [""])[0]
        self.assertTrue(access, location)
        code, answer = call("PUT", f"{self.api}/auth/v1/user", self.anon,
                            {"password": secrets.token_urlsafe(18)}, bearer=access)
        self.assertEqual(code, 200, answer)
        self.assertEqual(self.left_behind(email)["users"], [[GRAND_RIVER, "active", "tech"]])
        code, body = self.invite({"resend": True, "user_id": user_id}, self.token(ADMIN))
        self.assertEqual((code, body.get("step"), body.get("error")),
                         (409, "resend", "Only a person who is still invited can get the invite again."))

    def test_send_invite_again_refusals(self) -> None:
        email = new_email("again-no")
        code, body = self.as_admin(email, role="tech")
        self.assertEqual(code, 200, body)
        user_id = body["user_id"]
        self.mail_links(email)
        mails = self.mail_count(email)
        ask = {"resend": True, "user_id": user_id}
        for who in (OFFICE, TECH):
            with self.subTest(who=who):
                code, body = self.invite(ask, self.token(who))
                self.assertEqual((code, body.get("error")), (403, ADMIN_ONLY))
        code, body = self.invite(ask, self.token(OTHER_ADMIN))
        self.assertEqual((code, body.get("step"), body.get("error")),
                         (404, "resend", "That person isn't in this business."), "another business's admin")
        code, body = self.invite({"resend": True, "user_id": self.ids[TECH]}, self.token(ADMIN))
        self.assertEqual((code, body.get("error")),
                         (409, "Only a person who is still invited can get the invite again."), "an active person")
        code, body = self.invite({"resend": True, "user_id": "d2000000-0000-4000-8000-000000000002"},
                                 self.token(ADMIN))
        self.assertEqual((code, body.get("error")), (404, "That person isn't in this business."),
                         "another business's person")
        code, body = self.invite({"resend": True, "user_id": "not-an-id"}, self.token(ADMIN))
        self.assertEqual((code, body.get("error")),
                         (400, "Choose the person to send the invite to again."))
        local_sql(f"update public.users set status = 'disabled' where lower(email) = {sql_text(email)}")
        code, body = self.invite(ask, self.token(ADMIN))
        self.assertEqual((code, body.get("error")),
                         (409, "Only a person who is still invited can get the invite again."), "a turned-off person")
        time.sleep(2)
        self.assertEqual(self.mail_count(email), mails, "a refused resend sent an email")

    # ---------------------------------------------------------------- Cancel invite (slice 5.10)

    def test_cancel_invite(self) -> None:
        email = new_email("cancel")
        code, body = self.as_admin(email, role="tech")
        self.assertEqual(code, 200, body)
        user_id = body["user_id"]
        ask = {"cancel": True, "user_id": user_id}
        for who in (OFFICE, TECH):
            with self.subTest(who=who):
                code, body = self.invite(ask, self.token(who))
                self.assertEqual((code, body.get("error")), (403, ADMIN_ONLY))
        code, body = self.invite(ask, self.token(OTHER_ADMIN))
        self.assertEqual((code, body.get("step"), body.get("error")),
                         (404, "cancel", "That person isn't in this business."), "another business's admin")
        code, body = self.invite({"cancel": True, "user_id": "not-an-id"}, self.token(ADMIN))
        self.assertEqual((code, body.get("error")), (400, "Choose the person whose invite to cancel."))
        code, body = self.invite({"cancel": True, "user_id": self.ids[TECH]}, self.token(ADMIN))
        self.assertEqual((code, body.get("error")),
                         (409, "Only a person who is still invited can have the invite cancelled."), "an active person")
        code, body = self.invite({"cancel": True, "user_id": "d2000000-0000-4000-8000-000000000002"},
                                 self.token(ADMIN))
        self.assertEqual((code, body.get("error")), (404, "That person isn't in this business."),
                         "another business's person")
        self.assertEqual(self.left_behind(email)["users"], [[GRAND_RIVER, "invited", "tech"]],
                         "refused cancels changed nothing")

        code, body = self.invite(ask, self.token(ADMIN))
        self.assertEqual((code, body.get("ok"), body.get("cancelled"), body.get("user_id")),
                         (200, True, True, user_id), body)
        self.assert_nothing_left(email)

        # The email is free again: the admin can invite it (the right email, in real life).
        code, body = self.as_admin(email, role="tech")
        self.assertEqual(code, 200, body)

    def test_cancel_invite_refused_after_sign_in(self) -> None:
        email = new_email("cancel-seen")
        code, body = self.as_admin(email, role="tech")
        self.assertEqual(code, 200, body)
        links = self.mail_links(email)
        self.assertTrue(links)
        status, _ = self.follow(links[0])  # following the link signs them in
        self.assertIn(status, (302, 303))
        code, body = self.invite({"cancel": True, "user_id": body["user_id"]}, self.token(ADMIN))
        self.assertEqual((code, body.get("step"), body.get("error")),
                         (409, "cancel", "New Person has signed in. To change the email, contact us."))
        self.assertEqual(self.left_behind(email)["users"], [[GRAND_RIVER, "invited", "tech"]])

    def test_cancel_invite_refused_with_data(self) -> None:
        email = new_email("cancel-data")
        code, body = self.as_admin(email, role="tech")
        self.assertEqual(code, 200, body)
        user_id = body["user_id"]
        local_sql(f"insert into public.person_menu (client_id, user_id, module_code, shown) "
                  f"values ({sql_text(GRAND_RIVER)}, {sql_text(user_id)}, 'inventory', false)")
        try:
            code, body = self.invite({"cancel": True, "user_id": user_id}, self.token(ADMIN))
            self.assertEqual((code, body.get("error")),
                             (409, "New Person already has work or records here, so the invite can't be "
                                   "cancelled. Turn them off instead."))
            self.assertEqual(self.left_behind(email)["users"], [[GRAND_RIVER, "invited", "tech"]])
        finally:
            local_sql(f"delete from public.person_menu where user_id = {sql_text(user_id)}")

    def test_forced_failure_at_auth_invite_leaves_nothing(self) -> None:
        self.forced("auth_invite")

    def test_forced_failure_at_add_user_leaves_nothing(self) -> None:
        self.forced("add_user")


def remove_person(api: str, service: str, email: str) -> None:
    """Test clean-up: take away whatever a test invite made (local only)."""
    call("POST", f"{api}/rest/v1/rpc/backoffice_directory_write", service,
         {"action": "remove_login", "args": {"email": email}})
    local_sql(f"delete from public.foundation_plan_overages where person_id in "
              f"(select id from public.users where lower(email) = {sql_text(email)});"
              f"delete from public.users where lower(email) = {sql_text(email)}")
    for user in list_auth_users(api, service):
        if (user.get("email") or "").lower() == email:
            call("DELETE", f"{api}/auth/v1/admin/users/{user['id']}", service)


class HostedMode(InviteChecks, unittest.TestCase):
    MODE = "hosted"

    def test_forced_failure_at_directory_leaves_nothing(self) -> None:
        self.forced("directory")


class SelfHostedMode(InviteChecks, unittest.TestCase):
    MODE = "self-hosted"


class NotSetUp(unittest.TestCase):
    """No HBS_MODE / HBS_APP_URL: every call is refused and nothing is made."""

    def test_missing_settings_refuse_everything(self) -> None:
        api, anon, service = api_url_and_keys(None)
        email = new_email("nosettings")
        with FunctionServer({"HBS_MODE": "", "HBS_APP_URL": ""}):
            req = urllib.request.Request(
                f"{api}/functions/v1/invite-user", method="POST",
                data=json.dumps({"email": email, "full_name": "X", "role": "tech"}).encode(),
                headers={"Content-Type": "application/json", "apikey": anon,
                         "Authorization": f"Bearer {anon}"})
            try:
                with urllib.request.urlopen(req, timeout=120) as resp:
                    code, raw = resp.status, resp.read()
            except urllib.error.HTTPError as exc:
                code, raw = exc.code, exc.read()
                exc.close()
        body = json.loads(raw)
        print(f"\n  [no settings] -> HTTP {code}: {body}")
        self.assertEqual((code, body.get("step"), body.get("error")),
                         (500, "settings", "Inviting isn't set up on this server."))
        self.assertFalse([u for u in list_auth_users(api, service)
                          if (u.get("email") or "").lower() == email])


if __name__ == "__main__":
    unittest.main()
