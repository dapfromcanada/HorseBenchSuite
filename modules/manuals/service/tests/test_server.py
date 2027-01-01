"""The Add manual path end to end on the local stack, through the service's POST /convert:
Dana adds a manual, uploads its PDF with her own token and asks for it to be read; it comes back
ready and Tom's search finds page 2. Plus: a tech can't upload, Other Shop can't read Grand
River's manual (not found), and a scanned file, a fake PDF and a missing file fail with words.

Needs the local stack, migrated and seeded, and the test password (python tools/set_test_passwords.py).
Turns Manuals on for both fake shops while it runs and puts the switches back; removes every
manual and file it made. Run from the repo root:
    python -m unittest discover -s modules/manuals/service/tests -v
"""

from __future__ import annotations

import json
import sys
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

SERVICE = Path(__file__).resolve().parents[1]
ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(SERVICE))
sys.path.insert(0, str(ROOT / "tools"))

from hbs_manuals import words  # noqa: E402
from hbs_manuals.api import Api  # noqa: E402
from hbs_manuals.pdf_write import make_pdf  # noqa: E402
from hbs_manuals.server import make_handler  # noqa: E402
from hbs_manuals.settings import Settings  # noqa: E402

GR, OS = "d1000000-0000-4000-8000-000000000000", "d2000000-0000-4000-8000-000000000000"
PEOPLE = {"dana": "dana.whitfield@grandriver.test", "tom": "tom.kowalczyk@grandriver.test",
          "olive": "olive.other@othershop.test"}
TITLE = "Server test manual (made by test_server.py)"


def http(method: str, url: str, headers: dict, body: bytes | None = None) -> tuple[int, object]:
    req = urllib.request.Request(url, data=body, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            status, raw = resp.status, resp.read()
    except urllib.error.HTTPError as exc:
        with exc:
            status, raw = exc.code, exc.read()
    try:
        return status, json.loads(raw) if raw else None
    except ValueError:
        return status, raw


class ConvertEndToEnd(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        try:
            from local_stack import CannotRun, api_url_and_keys, local_sql, test_password
            cls.url, cls.anon, service = api_url_and_keys()
            password = test_password()
        except Exception as exc:  # no local stack here: this file can't run (the others can)
            raise unittest.SkipTest(f"needs the local stack and the test password: {type(exc).__name__}")
        cls.sql = staticmethod(local_sql)
        if local_sql("select count(*) from pg_proc where proname = 'manuals_add'")[0][0] == "0":
            raise AssertionError("manuals_add isn't in this database: run the migrations")
        cls.was_on = {c: local_sql(f"select coalesce(bool_or(is_on), false) from public.client_modules "
                                   f"where client_id = '{c}' and module = 'manuals'")[0][0] == "t" for c in (GR, OS)}
        for c in (GR, OS):
            local_sql(f"select public.foundation_turn_module_on('{c}', 'manuals')")
        cls.tokens = {}
        for who, email in PEOPLE.items():
            status, out = http("POST", f"{cls.url}/auth/v1/token?grant_type=password",
                               {"apikey": cls.anon, "Content-Type": "application/json"},
                               json.dumps({"email": email, "password": password}).encode())
            assert status == 200, f"{who} can't sign in ({status}): run tools/set_test_passwords.py"
            cls.tokens[who] = out["access_token"]
        settings = Settings(supabase_url=cls.url, anon_key=cls.anon, service_key=service)
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(Api(settings)))
        cls.base = f"http://127.0.0.1:{cls.server.server_address[1]}"
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls) -> None:
        cls.server.shutdown()
        cls.server.server_close()
        cls.sql(f"""
            select set_config('storage.allow_delete_query', 'true', false);
            delete from storage.objects where bucket_id = 'manuals'
              and name in (select file_path from public.manuals where title = '{TITLE}');
            delete from public.manual_pages where manual_id in (select id from public.manuals where title = '{TITLE}');
            delete from public.manuals where title = '{TITLE}';""")
        for c, on in cls.was_on.items():
            if not on:
                cls.sql(f"update public.client_modules set is_on = false where client_id = '{c}' and module = 'manuals'")

    # ------------------------------------------------------------------ helpers
    def rpc(self, who: str, name: str, args: dict) -> tuple[int, object]:
        return http("POST", f"{self.url}/rest/v1/rpc/{name}",
                    {"apikey": self.anon, "Authorization": f"Bearer {self.tokens[who]}",
                     "Content-Type": "application/json"}, json.dumps(args).encode())

    def add(self, who: str = "dana") -> tuple[str, str]:
        status, mid = self.rpc(who, "manuals_add", {"title": TITLE, "make": "Grand River", "model": "GR-200",
                                                    "file_name": "m.pdf", "file_bytes": 5000})
        self.assertEqual(status, 200, mid)
        path = self.sql(f"select file_path from public.manuals where id = '{mid}'")[0][0]
        return mid, path

    def upload(self, who: str, path: str, data: bytes) -> int:
        status, _ = http("POST", f"{self.url}/storage/v1/object/manuals/{path}",
                         {"apikey": self.anon, "Authorization": f"Bearer {self.tokens[who]}",
                          "Content-Type": "application/pdf"}, data)
        return status

    def convert(self, who: str | None, manual_id: str) -> tuple[int, dict]:
        headers = {"Content-Type": "application/json"}
        if who:
            headers["Authorization"] = f"Bearer {self.tokens[who]}"
        return http("POST", f"{self.base}/convert", headers, json.dumps({"manual_id": manual_id}).encode())

    # ------------------------------------------------------------------ the path
    def test_dana_adds_a_manual_and_tom_finds_page_2(self) -> None:
        mid, path = self.add()
        self.assertEqual(self.upload("dana", path, make_pdf([
            "Server test cover page.", "Torque the flange bolts to 22 ft-lb for the server test.", "Last page."])), 200)
        status, out = self.convert("dana", mid)
        self.assertEqual((status, out["status"], out["pages"], out["message"]), (200, "ready", 3, "Ready."))
        status, hits = self.rpc("tom", "manuals_search", {"q": "What torque for the flange bolts?", "max": 8})
        self.assertEqual(status, 200, hits)
        mine = [h for h in hits if h["manual_id"] == mid]
        self.assertEqual(mine[0]["page"], 2)
        self.assertIn("22 ft-lb", mine[0]["body"])
        self.assertEqual(set(mine[0]), {"manual_id", "title", "make", "model", "page", "snippet", "body", "rank"})
        # Asking again reads nothing twice.
        status, again = self.convert("dana", mid)
        self.assertEqual((status, again["status"], again["pages"]), (200, "ready", 3))

    def test_a_tech_cant_upload(self) -> None:
        mid, path = self.add()
        self.assertNotEqual(self.upload("tom", path, make_pdf(["x"])), 200)

    def test_other_shop_cant_read_grand_rivers_manual(self) -> None:
        mid, path = self.add()
        self.upload("dana", path, make_pdf(["Grand River only."]))
        status, out = self.convert("olive", mid)
        self.assertEqual((status, out["message"]), (404, words.MISSING))
        self.assertEqual(self.sql(f"select status from public.manuals where id = '{mid}'")[0][0], "processing",
                         "Other Shop's call read nothing")
        status, _ = http("GET", f"{self.url}/storage/v1/object/manuals/{path}",
                         {"apikey": self.anon, "Authorization": f"Bearer {self.tokens['olive']}"})
        self.assertNotEqual(status, 200, "Other Shop can't download Grand River's file")

    def test_not_signed_in(self) -> None:
        mid, _ = self.add()
        status, out = self.convert(None, mid)
        self.assertEqual((status, out["message"]), (401, words.SIGN_IN))

    def test_scanned_fake_and_missing_files_fail_with_words(self) -> None:
        scanned, p1 = self.add()
        self.upload("dana", p1, make_pdf([None, None]))
        fake, p2 = self.add()
        self.upload("dana", p2, b"Not a PDF at all, just words.")
        missing, _ = self.add()
        for mid, want in ((scanned, words.SCANNED), (fake, words.NOT_PDF), (missing, words.NO_FILE)):
            status, out = self.convert("dana", mid)
            self.assertEqual((status, out["status"], out["message"]), (200, "failed", want))
            self.assertEqual(self.sql(f"select status, failed_reason from public.manuals where id = '{mid}'")[0],
                             ["failed", want])


if __name__ == "__main__":
    unittest.main()
