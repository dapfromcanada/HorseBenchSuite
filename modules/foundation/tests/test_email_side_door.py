"""No side door for the sign-in email (SPEC.md: "No side door for the sign-in email").

A signed-in person, any role, asks Supabase Auth to change their own email
(`auth.updateUser({ email })`, which is `PUT /auth/v1/user`). It must be refused and leave
nothing pending: the email stays the same, `email_change` stays empty, the old email still
signs in. Our side's Auth admin change (`admin.updateUserById`) must still work.

This goes through the REAL Auth API on the LOCAL stack (a database test can't call Auth).
It needs the seeded fake shop (`npx supabase db reset`) and HBS_TEST_PASSWORD (.env or the
environment); it gives the three people it uses that password itself.

Run from the repo root:   python -m unittest discover -s modules/foundation/tests -v
Refuses anything but 127.0.0.1 / localhost (tools/local_stack.py).
"""

from __future__ import annotations

import json
import re
import secrets
import sys
import unittest
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools"))

from local_stack import (  # noqa: E402
    api_url_and_keys, call, list_auth_users, require_local, supabase_status, test_password)

MAILPIT = ""  # the local mail catcher, from `npx supabase status` (set in setUpClass)

# Grand River Machine & Repair (supabase/seed/seed.sql): one person per role.
PEOPLE = {
    "admin (owner code)": "dana.whitfield@grandriver.test",
    "office": "priya.raman@grandriver.test",
    "tech": "marcus.bell@grandriver.test",
}


class EmailSideDoor(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        global MAILPIT
        cls.api, cls.anon, cls.service = api_url_and_keys(None)
        MAILPIT = supabase_status().get("MAILPIT_URL") or "http://127.0.0.1:54324"
        require_local(MAILPIT)
        cls.password = test_password()
        by_email = {(u.get("email") or "").lower(): u for u in list_auth_users(cls.api, cls.service)}
        cls.ids = {}
        for role, email in PEOPLE.items():
            user = by_email.get(email)
            if user is None:
                raise unittest.SkipTest(f"{email} not found: run `npx supabase db reset` first")
            cls.ids[email] = user["id"]
            code, _ = call("PUT", f"{cls.api}/auth/v1/admin/users/{user['id']}", cls.service,
                           {"password": cls.password})
            assert code == 200, f"setting the test password for {email} failed: HTTP {code}"

    def sign_in(self, email: str) -> tuple[int, object]:
        return call("POST", f"{self.api}/auth/v1/token?grant_type=password", self.anon,
                    {"email": email, "password": self.password})

    def admin_get(self, user_id: str) -> dict:
        code, body = call("GET", f"{self.api}/auth/v1/admin/users/{user_id}", self.service)
        self.assertEqual(code, 200, f"admin read failed: {body}")
        assert isinstance(body, dict)
        return body

    def test_signed_in_people_cannot_change_their_own_email(self) -> None:
        for role, email in PEOPLE.items():
            with self.subTest(role=role):
                code, body = self.sign_in(email)
                self.assertEqual(code, 200, f"{role} could not sign in: {body}")
                assert isinstance(body, dict)
                token = body["access_token"]

                new_email = f"side-door-{secrets.token_hex(4)}@elsewhere.test"
                code, body = call("PUT", f"{self.api}/auth/v1/user", self.anon,
                                  {"email": new_email}, bearer=token)
                print(f"\n  {role}: PUT /auth/v1/user {{email}} -> HTTP {code}: {body}")
                self.assertNotEqual(code, 200, f"{role}: the change-email request was accepted")

                after = self.admin_get(self.ids[email])
                self.assertEqual((after.get("email") or "").lower(), email,
                                 f"{role}: the sign-in email changed")
                self.assertFalse(after.get("new_email"),
                                 f"{role}: a change is pending in auth.users: {after.get('new_email')}")

                # Auth may still email "Confirm your new email address" before the save is
                # refused. Following every such link must change nothing.
                for link in self.confirm_links(new_email):
                    self.follow_without_redirect(link)
                after = self.admin_get(self.ids[email])
                self.assertEqual((after.get("email") or "").lower(), email,
                                 f"{role}: following the emailed link changed the sign-in email")

                code, body = self.sign_in(email)
                self.assertEqual(code, 200, f"{role}: the old email no longer signs in: {body}")

    def confirm_links(self, address: str) -> list[str]:
        """Verify links in the local mail catcher's messages to `address`."""
        base = MAILPIT.rstrip("/")
        with urllib.request.urlopen(f"{base}/api/v1/search?query={urllib.parse.quote(address)}",
                                    timeout=30) as resp:
            found = json.loads(resp.read())
        links = []
        for msg in found.get("messages", []):
            with urllib.request.urlopen(f"{base}/api/v1/message/{msg['ID']}", timeout=30) as resp:
                text = json.loads(resp.read()).get("Text", "")
            links += re.findall(r"http\S+/verify\S+", text)
        return links

    @staticmethod
    def follow_without_redirect(link: str) -> None:
        require_local(link)

        class NoRedirect(urllib.request.HTTPRedirectHandler):
            def redirect_request(self, *args, **kwargs):  # noqa: ANN002, ANN003
                return None

        try:
            urllib.request.build_opener(NoRedirect).open(link, timeout=30).close()
        except urllib.error.HTTPError as exc:
            exc.close()

    def test_our_side_can_still_change_an_email(self) -> None:
        old = f"side-door-admin-{secrets.token_hex(4)}@ourside.test"
        new = f"side-door-admin-{secrets.token_hex(4)}@ourside.test"
        code, body = call("POST", f"{self.api}/auth/v1/admin/users", self.service,
                          {"email": old, "email_confirm": True})
        self.assertEqual(code, 200, f"creating a throwaway Auth user failed: {body}")
        assert isinstance(body, dict)
        user_id = body["id"]
        try:
            code, body = call("PUT", f"{self.api}/auth/v1/admin/users/{user_id}", self.service,
                              {"email": new, "email_confirm": True})
            self.assertEqual(code, 200, f"the admin email change was refused: {body}")
            after = self.admin_get(user_id)
            self.assertEqual(after.get("email"), new)
            self.assertFalse(after.get("new_email"))
        finally:
            call("DELETE", f"{self.api}/auth/v1/admin/users/{user_id}", self.service)


if __name__ == "__main__":
    unittest.main()
