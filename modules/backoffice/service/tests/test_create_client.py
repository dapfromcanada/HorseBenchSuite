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

When a test ERRORs (a tool or server didn't answer, not a wrong answer), it names its cause: each
outside step runs in `step(...)`, which prints one line "ERROR: cause: <step> after <seconds>: ..."
(tools/run_all.ps1 shows lines that start with ERROR:). A failed database step also lists what the
database was doing, and who blocks whom. Nothing is retried: a flake must show.

Needs the seeded fake shop (`npx supabase db reset`, then `python tools/set_local_directory.py`).
Run from the repo root:  python -m unittest discover -s modules/backoffice/service/tests -v
Refuses anything but 127.0.0.1 / localhost (tools/local_stack.py).
"""

from __future__ import annotations

import contextlib
import io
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
from unittest import mock

ROOT = Path(__file__).resolve().parents[4]
SCRIPT = ROOT / "modules" / "backoffice" / "service" / "create_client.py"
sys.path.insert(0, str(ROOT / "tools"))

import local_stack  # noqa: E402
from local_stack import api_url_and_keys, list_auth_users, require_local, supabase_status  # noqa: E402

APP_URL = "http://127.0.0.1:3000"  # in supabase/config.jsonc additional_redirect_urls
EXPECTED_REDIRECT = f"{APP_URL}/set-password?kind=invite"
CANT_INVITE = "This email can't be invited. Contact HorseBenchSuite if this is wrong."
OTHER_SHOP = "d2000000-0000-4000-8000-000000000000"
SIGNED_UP = "priya.raman@grandriver.test"


class StepError(Exception):
    """An outside step (database, Auth, Mailpit, the script) didn't answer. Names the step."""


@contextlib.contextmanager
def step(what: str, more=None):  # noqa: ANN001, ANN201
    """Name `what` and how long it took if anything but a failed check is raised inside.
    `more()` adds detail. Never swallows and never retries."""
    start = time.monotonic()
    try:
        yield
    except (StepError, AssertionError, unittest.SkipTest):
        raise
    except Exception as exc:
        took = time.monotonic() - start
        words = f"{what} after {took:.1f} s: {type(exc).__name__}: {' '.join(str(exc).split())[:400]}"
        if more is not None:
            words += f" | {more()}"
        print(f"\nERROR: cause: {words}", file=sys.stderr, flush=True)
        raise StepError(words) from exc


def database_activity() -> str:
    """What the database is doing now and who blocks whom: tells a lock from a slow machine."""
    try:
        rows = local_stack.local_sql(
            "select pid, coalesce(state, '?'), 'wait=' || coalesce(wait_event_type || '/' || wait_event, 'none'),"
            " 'blocked_by=' || pg_blocking_pids(pid)::text,"
            r" left(regexp_replace(query, '\s+', ' ', 'g'), 80) from pg_stat_activity"
            " where backend_type = 'client backend' and state <> 'idle' and pid <> pg_backend_pid()")
    except Exception as exc:  # noqa: BLE001 - extra detail only; the first error is what counts
        return f"database activity: couldn't ask ({type(exc).__name__}: {str(exc)[:120]})"
    return "database activity: " + ("; ".join(" ".join(r) for r in rows) or "nothing running, nothing blocked")


def local_sql(sql: str) -> list[list[str]]:
    with step(f"SQL [{' '.join(sql.split())[:90]}]", database_activity):
        return local_stack.local_sql(sql)


def call(method: str, url: str, key: str, body: dict | None = None,
         bearer: str | None = None) -> tuple[int, object]:
    with step(f"{method} {urllib.parse.urlsplit(url).path}"):
        return local_stack.call(method, url, key, body, bearer)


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
        try:
            local_sql(self.create)
        except StepError:
            self.__exit__()  # it may have been made anyway (a timeout): never leave it behind
            raise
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
        with step("npx supabase status"):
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
        with step("running create_client.py", database_activity):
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
            with step("Mailpit search"), urllib.request.urlopen(
                    f"{self.mailpit}/api/v1/search?query={urllib.parse.quote('to:' + email)}",
                    timeout=30) as r:
                found = json.loads(r.read())
            links: list[str] = []
            for msg in found.get("messages", []):
                with step("Mailpit read message"), urllib.request.urlopen(
                        f"{self.mailpit}/api/v1/message/{msg['ID']}", timeout=30) as r:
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

        with step("following the invite link (Auth /verify)"):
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


class ErrorsNameTheirCause(unittest.TestCase):
    """A flake that only says ERROR can't be fixed (overseer run 63, 2026-12-24)."""

    def raised(self, do) -> tuple[str, str]:  # noqa: ANN001
        err = io.StringIO()
        with contextlib.redirect_stderr(err), self.assertRaises(StepError) as caught:
            do()
        lines = [ln for ln in err.getvalue().splitlines() if ln.startswith("ERROR: cause: ")]
        self.assertEqual(len(lines), 1, "one line that run_all.ps1 shows")
        return lines[0], str(caught.exception)

    def test_a_slow_database_step_is_named_with_what_blocks_it(self) -> None:
        answers = [local_stack.CannotRun("psql in x failed: timed out after 60 seconds"),
                   [["41", "active", "wait=Lock/relation", "blocked_by={40}", "drop trigger zz"]]]
        with mock.patch.object(local_stack, "local_sql", side_effect=answers):
            line, words = self.raised(lambda: local_sql("drop trigger  zz\n on public.users"))
        for part in ("SQL [drop trigger zz on public.users]", "timed out after 60 seconds",
                     "wait=Lock/relation blocked_by={40}"):
            self.assertIn(part, line)
            self.assertIn(part, words)

    def test_the_first_error_is_named_even_if_the_database_is_gone(self) -> None:
        with mock.patch.object(local_stack, "local_sql", side_effect=local_stack.CannotRun("gone")):
            line, _ = self.raised(lambda: local_sql("select 1"))
        self.assertIn("SQL [select 1]", line)
        self.assertIn("couldn't ask", line)

    def test_mail_link_and_script_steps_are_named(self) -> None:
        t = CreateClientTests()
        t.mailpit, t.api, t.anon, t.service = "http://127.0.0.1:9", "http://127.0.0.1:9", "a", "b"
        slow = subprocess.TimeoutExpired("create_client.py", 180)
        with mock.patch.object(urllib.request, "urlopen", side_effect=TimeoutError("timed out")):
            self.assertIn("Mailpit search", self.raised(lambda: t.mail_links("a@b.test"))[0])
        with mock.patch.object(urllib.request.OpenerDirector, "open", side_effect=TimeoutError("timed out")):
            self.assertIn("following the invite link",
                          self.raised(lambda: t.follow("http://127.0.0.1:9/verify?token=t0ken"))[0])
        with mock.patch.object(subprocess, "run", side_effect=slow), \
                mock.patch.object(local_stack, "local_sql", return_value=[]):
            line, _ = self.raised(lambda: t.run_script("a@b.test"))
        self.assertIn("running create_client.py", line)
        self.assertIn("nothing running, nothing blocked", line)

    def test_a_trigger_that_timed_out_is_still_removed(self) -> None:
        asked: list[str] = []

        def slow_create(sql: str) -> list[list[str]]:
            asked.append(sql)
            if "create trigger" in sql:
                raise local_stack.CannotRun("timed out")
            return []

        with mock.patch.object(local_stack, "local_sql", side_effect=slow_create):
            self.raised(lambda: Trigger("public.users", "true").__enter__())
        self.assertTrue(asked[-1].startswith("drop trigger if exists zz_test_force_fail_"), asked[-1])


# ------------------------------------------------------------------ clean-up (local only)

def remove_person(api: str, service: str, email: str) -> None:
    call("POST", f"{api}/rest/v1/rpc/backoffice_directory_write", service,
         {"action": "remove_login", "args": {"email": email}})
    local_sql(f"delete from public.users where lower(email) = {sql_text(email.lower())}")
    with step("listing the Auth users"):
        users = list_auth_users(api, service)
    for user in users:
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
