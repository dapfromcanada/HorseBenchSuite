"""The create-client script (modules/foundation/SPEC.md, "Create-client script" test row).

Runs the REAL script (a subprocess, settings passed in its environment only) against the LOCAL
stack. The keys come from `npx supabase status` at run time and are never written anywhere.

What it checks:
- Hosted and self-hosted, a business is made end to end: the `clients` row, its Admin's `users`
  row (code `owner`, invited), the directory rows (hosted only), one invite email whose link goes
  to <app>/set-password?kind=invite, and the Admin can set a password, sign in and becomes active.
- Self-hosted touches no directory at all: it still works while every directory insert is made
  to fail.
- An email that already has a sign-in (another business's pending invitee, someone signed up, a
  sign-in with no business) is refused with the neutral words, exit 2, and Auth, `public` and
  `directory` are exactly as before, with no new email.
- A forced failure at each step (Auth create, the invite send, the business rows, the directory
  client, the directory login) exits 2 naming the step and leaves Auth, `public` and `directory`
  exactly as they were. Failures are forced FROM THIS TEST ONLY: as `postgres`, in the local
  database container, a temporary trigger refuses one throwaway email (or business name), and is
  dropped afterwards. The script has no switch for this.
- Bad input exits 1 and missing settings exit 3, with nothing done; `--json` prints one object;
  raw messages and keys never reach the result.

Needs the seeded fake shop (`npx supabase db reset`, then `python tools/set_local_directory.py`).
Run from the repo root:  python -m unittest discover -s modules/backoffice/service/tests -v
Refuses anything but 127.0.0.1 / localhost (tools/local_stack.py).
"""

from __future__ import annotations

import json
import os
import re
import secrets
import subprocess
import sys
import time
import unittest
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
SCRIPT = ROOT / "modules" / "backoffice" / "service" / "create_client.py"
sys.path.insert(0, str(ROOT / "tools"))

from local_stack import (  # noqa: E402
    api_url_and_keys, call, list_auth_users, local_sql, require_local, supabase_status)

APP_URL = "http://127.0.0.1:3000"  # in supabase/config.jsonc additional_redirect_urls
EXPECTED_REDIRECT = f"{APP_URL}/set-password?kind=invite"
CANT_INVITE = "This email can't be invited. Contact HorseBenchSuite if this is wrong."
OTHER_SHOP = "d2000000-0000-4000-8000-000000000000"
SIGNED_UP = "priya.raman@grandriver.test"


def sql_text(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


def new_email(what: str) -> str:
    return f"cc-{what}-{secrets.token_hex(4)}@newbusiness.test"


class Trigger:
    """A temporary trigger (as postgres, local container) that refuses rows matching `match`.
    Dropped on exit, even if the test fails."""

    def __init__(self, table: str, match: str, when: str = "before insert") -> None:
        self.table = table
        self.name = f"zz_test_force_fail_{secrets.token_hex(4)}"
        self.create = f"""
            create function public.{self.name}() returns trigger language plpgsql as $f$
            begin
              if {match} then
                raise exception 'forced failure (test only)';
              end if;
              return new;
            end $f$;
            create trigger {self.name} {when} on {table}
              for each row execute function public.{self.name}();"""

    def __enter__(self) -> "Trigger":
        local_sql(self.create)
        return self

    def __exit__(self, *exc: object) -> None:
        local_sql(f"drop trigger if exists {self.name} on {self.table};"
                  f"drop function if exists public.{self.name}();")


def snapshot() -> dict[str, list[list[str]]]:
    """Auth, `public` (not the audit log, which keeps undo history by design) and `directory`."""
    return {
        "auth": local_sql("select id, email, coalesce(invited_at::text, ''), updated_at::text, "
                          "coalesce(email_confirmed_at::text, ''), "
                          "coalesce(encrypted_password, '') from auth.users order by id"),
        "clients": local_sql("select id, name, status, plan_code from public.clients order by id"),
        "users": local_sql("select id, client_id, email, role, status from public.users order by id"),
        "dir_clients": local_sql("select client_id, name, status, api_url, public_key "
                                 "from directory.clients order by client_id"),
        "dir_logins": local_sql("select email_hash, client_id from directory.logins order by 1"),
        "dir_default": local_sql("select api_url, public_key from directory.default_address"),
    }


class CreateClientTests(unittest.TestCase):

    @classmethod
    def setUpClass(cls) -> None:
        cls.api, cls.anon, cls.service = api_url_and_keys(None)
        cls.mailpit = (supabase_status().get("MAILPIT_URL") or "http://127.0.0.1:54324").rstrip("/")
        require_local(cls.mailpit)
        if not local_sql("select 1 from public.users where email = " + sql_text(SIGNED_UP)):
            raise unittest.SkipTest("the fake shop isn't seeded: run `npx supabase db reset`")
        cls.made: list[tuple[str, str]] = []  # (client_id, email) to clean up

    @classmethod
    def tearDownClass(cls) -> None:
        problems = []
        for client_id, email in cls.made:
            try:
                remove_business(cls.api, cls.service, client_id, email)
            except Exception as exc:  # noqa: BLE001 - clean up the rest, then report
                problems.append(f"{client_id}: {exc}")
        if problems:
            raise RuntimeError("clean-up failed: " + "; ".join(problems))

    # ---------------------------------------------------------------- helpers

    def env(self, mode: str | None = "hosted", **override: str | None) -> dict[str, str]:
        env = {k: v for k, v in os.environ.items()
               if not k.startswith(("HBS_", "SUPABASE_"))}
        settings = {"HBS_MODE": mode, "HBS_APP_URL": APP_URL, "SUPABASE_URL": self.api,
                    "SUPABASE_SERVICE_ROLE_KEY": self.service, "SUPABASE_ANON_KEY": self.anon}
        settings.update(override)
        env.update({k: v for k, v in settings.items() if v is not None})
        return env

    def run_script(self, email: str, name: str = "", env: dict[str, str] | None = None,
                   extra: list[str] | None = None, args: list[str] | None = None,
                   ) -> tuple[int, dict, str]:
        if args is None:
            args = ["--name", name or f"CC Test {secrets.token_hex(3)}", "--admin-email", email,
                    "--admin-name", "Ada Admin", "--plan", "solo"] + (extra or [])
        done = subprocess.run([sys.executable, str(SCRIPT), *args, "--json"], cwd=ROOT,
                              env=env if env is not None else self.env(), capture_output=True,
                              text=True, timeout=180)
        lines = [ln for ln in done.stdout.splitlines() if ln.strip()]
        self.assertEqual(len(lines), 1, f"--json must print one object, got: {done.stdout!r}")
        result = json.loads(lines[0])
        print(f"\n  create_client {email!r} -> exit {done.returncode}: {result}")
        for secret in (self.service, self.anon):
            self.assertNotIn(secret, done.stdout, "a key was printed")
            self.assertNotIn(secret, done.stderr, "a key was printed")
        return done.returncode, result, done.stderr

    def mail_links(self, email: str, wait: int = 20) -> list[str]:
        for _ in range(wait):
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

    def assert_unchanged(self, before: dict, what: str) -> None:
        after = snapshot()
        for part in before:
            self.assertEqual(after[part], before[part], f"{what}: {part} changed")

    # ---------------------------------------------------------------- it works

    def works_end_to_end(self, mode: str, env: dict[str, str] | None = None) -> None:
        email = new_email(f"ok-{mode}")
        name = f"CC New Business {secrets.token_hex(3)}"
        before = snapshot()
        code, result, _ = self.run_script(email, name, env=env or self.env(mode),
                                          extra=["--time-zone", "America/Halifax"])
        self.assertEqual(code, 0, result)
        self.made.append((str(result.get("client_id")), email))
        self.assertEqual((result["status"], result["mode"], result["admin_email"]),
                         ("pass", mode, email))
        client_id, auth_id = result["client_id"], result["admin_user_id"]

        rows = local_sql(f"select name, status, plan_code, time_zone from public.clients "
                         f"where id = {sql_text(client_id)}")
        self.assertEqual(rows, [[name, "active", "solo", "America/Halifax"]])
        self.assertEqual(local_sql(f"select id, email, role, status from public.users "
                                   f"where client_id = {sql_text(client_id)}"),
                         [[auth_id, email, "owner", "invited"]])

        after = snapshot()
        if mode == "hosted":
            self.assertEqual(
                local_sql(f"select name, status, api_url, public_key, placement from directory.clients "
                          f"where client_id = {sql_text(client_id)}"),
                [[name, "active", self.api, self.anon, "own"]])
            self.assertEqual(local_sql(f"select client_id from directory.logins where email_hash "
                                       f"= directory.email_hash({sql_text(email)})"), [[client_id]])
            code, found = call("POST", f"{self.api}/rest/v1/rpc/directory_lookup", self.anon,
                               {"email": email.upper()})
            self.assertEqual(code, 200)
            self.assertEqual(found, [{"api_url": self.api, "public_key": self.anon, "status": "active"}])
        else:
            for part in ("dir_clients", "dir_logins", "dir_default"):
                self.assertEqual(after[part], before[part], f"self-hosted touched {part}")

        links = self.mail_links(email)
        self.assertEqual(len(links), 1, f"expected one invite email, found: {links}")
        query = urllib.parse.parse_qs(urllib.parse.urlparse(links[0]).query)
        self.assertEqual(query.get("type"), ["invite"])
        self.assertEqual(query.get("redirect_to"), [EXPECTED_REDIRECT])
        status, location = self.follow(links[0])
        self.assertIn(status, (302, 303))
        self.assertTrue(location.startswith(EXPECTED_REDIRECT + "#"), location)
        access = urllib.parse.parse_qs(urllib.parse.urlparse(location).fragment)["access_token"][0]
        password = secrets.token_urlsafe(18)
        code, answer = call("PUT", f"{self.api}/auth/v1/user", self.anon, {"password": password},
                            bearer=access)
        self.assertEqual(code, 200, answer)
        self.assertEqual(local_sql(f"select status from public.users where id = {sql_text(auth_id)}"),
                         [["active"]])
        code, answer = call("POST", f"{self.api}/auth/v1/token?grant_type=password", self.anon,
                            {"email": email, "password": password})
        self.assertEqual(code, 200, f"the new Admin can't sign in: {answer}")

    def test_hosted_works_end_to_end(self) -> None:
        self.works_end_to_end("hosted")

    def test_self_hosted_works_end_to_end(self) -> None:
        self.works_end_to_end("self-hosted")

    def test_self_hosted_needs_no_directory(self) -> None:
        """No public key in the settings, and every directory write would fail: still works."""
        with Trigger("directory.clients", "true"), Trigger("directory.logins", "true"), \
                Trigger("directory.default_address", "true", "before insert or update"):
            self.works_end_to_end("self-hosted", env=self.env("self-hosted", SUPABASE_ANON_KEY=None))

    # ---------------------------------------------------------------- an email that has a sign-in

    def refused_untouched(self, email: str) -> None:
        mails = len(self.mail_links(email, wait=1))
        before = snapshot()
        code, result, stderr = self.run_script(email)
        self.assertEqual((code, result["status"], result["step"], result["summary"]),
                         (2, "fail", "auth_invite", CANT_INVITE))
        self.assertNotIn("left_behind", result)
        self.assert_unchanged(before, email)
        time.sleep(2)  # let any mail arrive before counting
        self.assertEqual(len(self.mail_links(email, wait=1)), mails, "a new email went out")

    def test_other_business_pending_invitee_untouched(self) -> None:
        email = new_email("pending")
        code, body = call("POST", f"{self.api}/auth/v1/invite", self.service,
                          {"email": email, "data": {"full_name": "Pending Person"}})
        self.assertEqual(code, 200, body)
        assert isinstance(body, dict)
        code, answer = call("POST", f"{self.api}/rest/v1/rpc/foundation_add_invited_user",
                            self.service, {"client_id": OTHER_SHOP, "auth_id": body["id"],
                                           "email": email, "full_name": "Pending Person",
                                           "role": "tech"})
        self.assertLess(code, 300, answer)
        self.addCleanup(remove_person, self.api, self.service, email)
        self.mail_links(email)  # the first invite email has landed
        self.refused_untouched(email)
        self.refused_untouched(email.upper())

    def test_signed_up_person_untouched(self) -> None:
        self.refused_untouched(SIGNED_UP)

    def test_sign_in_with_no_business_untouched(self) -> None:
        email = new_email("bare")
        code, body = call("POST", f"{self.api}/auth/v1/admin/users", self.service,
                          {"email": email, "user_metadata": {"full_name": "Bare"}})
        self.assertEqual(code, 200, body)
        self.addCleanup(remove_person, self.api, self.service, email)
        self.refused_untouched(email)

    # ---------------------------------------------------------------- all or nothing

    def forced(self, step: str, trigger: Trigger, email: str, name: str = "") -> None:
        before = snapshot()
        with trigger:
            code, result, stderr = self.run_script(email, name)
        self.assertEqual((code, result["status"], result["step"]), (2, "fail", step), result)
        self.assertNotIn("left_behind", result)
        self.assertNotIn("forced failure", json.dumps(result), "raw messages go to stderr only")
        self.assertIn("forced failure", stderr, "the raw message should be on stderr")
        self.assertIn(f"step {['auth_invite', 'create_rows', 'directory'].index(step) + 1}",
                      result["summary"])
        self.assert_unchanged(before, f"forced failure at {step}")
        # An invite email may already be out. Its link must lead nowhere.
        for link in self.mail_links(email, wait=3):
            self.follow(link)
        self.assert_unchanged(before, f"after following the link ({step})")

    def test_forced_failure_creating_the_sign_in(self) -> None:
        email = new_email("fail-create")
        self.forced("auth_invite", Trigger("auth.users", f"lower(new.email) = {sql_text(email)}"),
                    email)

    def test_forced_failure_sending_the_invite(self) -> None:
        email = new_email("fail-send")
        self.forced("auth_invite", Trigger(
            "auth.users", f"lower(new.email) = {sql_text(email)} and "
                          f"new.invited_at is distinct from old.invited_at", "before update"), email)

    def test_forced_failure_creating_the_business(self) -> None:
        email = new_email("fail-rows")
        self.forced("create_rows",
                    Trigger("public.users", f"lower(new.email) = {sql_text(email)}"), email)

    def test_forced_failure_adding_the_directory_client(self) -> None:
        email, name = new_email("fail-dirclient"), f"CC Fail Dir {secrets.token_hex(3)}"
        self.forced("directory", Trigger("directory.clients", f"new.name = {sql_text(name)}"),
                    email, name)

    def test_forced_failure_adding_the_directory_login(self) -> None:
        email = new_email("fail-dirlogin")
        self.forced("directory", Trigger(
            "directory.logins", f"new.email_hash = directory.email_hash({sql_text(email)})"), email)

    def test_secret_key_as_public_key_is_refused_and_undone(self) -> None:
        """Not forced: the directory's own check refuses a non-public key at step 3."""
        email = new_email("secretkey")
        before = snapshot()
        code, result, _ = self.run_script(email, env=self.env(SUPABASE_ANON_KEY="sb_secret_notarealkey"))
        self.assertEqual((code, result["step"]), (2, "directory"), result)
        self.assertNotIn("sb_secret_notarealkey", json.dumps(result))
        self.assert_unchanged(before, "secret key refused")

    # ---------------------------------------------------------------- bad input, settings

    def test_bad_input_exits_1_and_does_nothing(self) -> None:
        email = new_email("input")
        base = {"--name": "CC Input", "--admin-email": email, "--admin-name": "Ada", "--plan": "solo"}
        cases = [
            ({"--admin-email": "not-an-email"}, "Enter a valid email address for the Admin."),
            ({"--name": "   "}, "Enter the business's name."),
            ({"--admin-name": " "}, "Enter the Admin's full name."),
            ({"--plan": "platinum"}, "Choose a plan: solo, team_10, team_5."),
            ({"--time-zone": "Mars/Olympus"}, "Enter a time zone such as America/Toronto."),
        ]
        before = snapshot()
        for change, words in cases:
            with self.subTest(change=change):
                args = [x for k, v in {**base, **change}.items() for x in (k, v)]
                code, result, _ = self.run_script(email, args=args)
                self.assertEqual((code, result["status"], result["step"], result["summary"]),
                                 (1, "warn", "input", words))
        code, result, _ = self.run_script(email, args=["--name", "CC Input"])
        self.assertEqual((code, result["step"]), (1, "input"))
        self.assert_unchanged(before, "bad input")

    def test_missing_settings_exit_3_and_do_nothing(self) -> None:
        email = new_email("settings")
        cases = [
            (self.env(None), "Set the mode"),
            (self.env("sideways"), "Set the mode"),
            (self.env(HBS_APP_URL=None), "Set the app's address"),
            (self.env(HBS_APP_URL=f"{APP_URL}/somewhere"), "Set the app's address"),
            (self.env(SUPABASE_SERVICE_ROLE_KEY=None), "SUPABASE_SERVICE_ROLE_KEY is not set"),
            (self.env(SUPABASE_ANON_KEY=None), "Hosted mode needs SUPABASE_ANON_KEY"),
            (self.env(SUPABASE_ANON_KEY=self.service), "must be the public key"),
            (self.env(SUPABASE_URL="http://db.example.com"), "must use https"),
        ]
        before = snapshot()
        for env, words in cases:
            with self.subTest(words=words):
                code, result, _ = self.run_script(email, env=env)
                self.assertEqual((code, result["status"]), (3, "could_not_run"), result)
                self.assertIn(words, result["summary"])
        self.assert_unchanged(before, "missing settings")

    def test_mode_argument_overrides_the_setting(self) -> None:
        email = new_email("modearg")
        code, result, _ = self.run_script(email, env=self.env("hosted", SUPABASE_ANON_KEY=None),
                                          extra=["--mode", "self-hosted"])
        self.assertEqual((code, result.get("mode")), (0, "self-hosted"), result)
        self.made.append((str(result["client_id"]), email))


# ------------------------------------------------------------------ clean-up (local only)

def remove_person(api: str, service: str, email: str) -> None:
    call("POST", f"{api}/rest/v1/rpc/backoffice_directory_write", service,
         {"action": "remove_login", "args": {"email": email}})
    local_sql(f"delete from public.users where lower(email) = {sql_text(email.lower())}")
    for user in list_auth_users(api, service):
        if (user.get("email") or "").lower() == email.lower():
            call("DELETE", f"{api}/auth/v1/admin/users/{user['id']}", service)


def remove_business(api: str, service: str, client_id: str, email: str) -> None:
    """Take away a business a test made. Its Admin has signed in, so the script's undo refuses,
    and "at least one admin" stops deleting its only active Admin. Test clean-up only, local
    only, in one transaction: that one rule is switched off just for the delete."""
    call("POST", f"{api}/rest/v1/rpc/backoffice_directory_write", service,
         {"action": "remove_login", "args": {"email": email}})
    call("POST", f"{api}/rest/v1/rpc/backoffice_directory_write", service,
         {"action": "remove_client", "args": {"client_id": client_id}})
    cid = sql_text(client_id)
    local_sql("begin;"
              "alter table public.users disable trigger foundation_users_rules;"
              f"delete from public.users where client_id = {cid};"
              "alter table public.users enable trigger foundation_users_rules;"
              f"delete from public.clients where id = {cid};"
              "commit;")
    remove_person(api, service, email)


if __name__ == "__main__":
    unittest.main()
