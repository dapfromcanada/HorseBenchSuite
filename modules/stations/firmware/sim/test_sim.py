"""The scan-point simulator against the local stack (modules/stations/SPEC.md, "Simulator").

Grand River's key scans a start and a stop: 'ok', with the warning for an uncertified person
(Jordan holds no certifications); a revoked key gets the key words. Sets itself up through the real
calls: Stations turned on (our side, locally), then Dana (admin) adds a station, makes a key and
gives Jordan a badge. Needs the local stack, migrated and seeded, and HBS_TEST_PASSWORD (never
printed). A fresh `npx supabase db reset` clears what it adds.

In a full run (tools/run_all.ps1) set HBS_REQUIRE_SIM=1: then a stack that isn't ready fails the test
instead of skipping it, since this is the only test that goes through the real API (overseer,
2026-12-31).
"""

from __future__ import annotations

import os
import secrets
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(ROOT / "tools"))

from sim import ScanPoint  # noqa: E402
from local_stack import CannotRun, api_url_and_keys, call, local_sql, test_password  # noqa: E402

GR = "d1000000-0000-4000-8000-000000000000"
DANA = "dana.whitfield@grandriver.test"
JORDAN = "d1000000-0000-4000-8000-000000000008"
MEI = "d1000000-0000-4000-8000-000000000007"
MEI_EMAIL = "mei.chen@grandriver.test"
KEY_WORDS = "This station's key isn't working. Ask the office."


def sign_in(api: str, anon: str, email: str, password: str) -> str:
    code, body = call("POST", f"{api}/auth/v1/token?grant_type=password", anon,
                      {"email": email, "password": password})
    if code != 200 or not isinstance(body, dict) or "access_token" not in body:
        raise CannotRun(f"can't sign in as {email} (HTTP {code})")
    return body["access_token"]


def rpc(api: str, anon: str, token: str, fn: str, args: dict) -> object:
    code, body = call("POST", f"{api}/rest/v1/rpc/{fn}", anon, args, bearer=token)
    if code not in (200, 204):
        raise AssertionError(f"{fn}: HTTP {code}: {body}")
    return body


class SimulatorScans(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        try:
            cls.api, cls.anon, _ = api_url_and_keys()
            password = test_password()
            local_sql(f"select public.foundation_turn_module_on('{GR}', 'stations');")
            # An open Grand River work order that needs a certification (Jordan holds none).
            rows = local_sql(
                "select j.number || '-' || w.number, (select ck.name from public.work_order_certifications c "
                "join public.certification_kinds ck on ck.id = c.kind_id where c.work_order_id = w.id "
                "order by ck.name limit 1) "
                "from public.work_orders w join public.jobs j on j.id = w.job_id "
                f"where w.client_id = '{GR}' and w.status in ('open', 'scheduled') "
                "and exists (select 1 from public.work_order_certifications c where c.work_order_id = w.id) "
                "order by j.number, w.number limit 1;")
            token = sign_in(cls.api, cls.anon, DANA, password)
        except CannotRun as exc:
            if os.environ.get("HBS_REQUIRE_SIM") == "1":
                raise AssertionError(f"the simulator must run in a full run, but the local stack isn't ready: {exc}")
            raise unittest.SkipTest(f"local stack not ready: {exc}")
        cls.password = password
        if not rows or not rows[0] or not rows[0][0]:
            raise AssertionError("the seed has no open Grand River work order that needs a certification")
        cls.work_order, cls.first_cert = rows[0][0], rows[0][1]
        station = rpc(cls.api, cls.anon, token, "stations_add_station",
                      {"name": f"Sim bay {secrets.token_hex(3)}", "place": "simulator", "kind": "scan_point"})
        made = rpc(cls.api, cls.anon, token, "stations_make_key", {"station_id": station, "label": "sim"})
        cls.key_id, cls.device_key = made[0]["key_id"], made[0]["device_key"]
        rpc(cls.api, cls.anon, token, "stations_set_badge", {"person_id": JORDAN, "code": "SIM0008"})
        cls.token = token

    def test_1_start_and_stop(self):
        dev = ScanPoint(self.api, self.anon, self.device_key)
        start = dev.scan("SIM0008", self.work_order, "start")
        self.assertEqual(start.result, "ok", start.screen())
        self.assertEqual(start.message, f"Started: Jordan on Job {self.work_order}.")
        self.assertIn(f"Jordan isn't certified for {self.first_cert}.", start.warnings)
        self.assertEqual(start.screen()[0], start.message)
        stop = dev.scan("sim0008", self.work_order, "stop")
        self.assertEqual(stop.result, "ok", stop.screen())
        self.assertEqual(stop.message, f"Stopped: Jordan on Job {self.work_order}.")
        self.assertEqual(stop.warnings, [])

    def test_2_unknown_badge(self):
        ans = ScanPoint(self.api, self.anon, self.device_key).scan("NOBODY42", self.work_order, "start")
        self.assertEqual((ans.result, ans.message), ("unknown_badge", "We don't know that badge."))

    def test_3_revoked_key(self):
        rpc(self.api, self.anon, self.token, "stations_revoke_key", {"key_id": self.key_id})
        ans = ScanPoint(self.api, self.anon, self.device_key).scan("SIM0008", self.work_order, "start")
        self.assertEqual((ans.result, ans.message), ("bad_key", KEY_WORDS))
        self.assertEqual(ans.screen(), [KEY_WORDS])

    def test_4_key_reads_nothing(self):
        # The device's own credentials (anon key, no sign-in) on a table and another function.
        code, body = call("GET", f"{self.api}/rest/v1/badges?select=code", self.anon)
        self.assertTrue(code in (401, 403) or body == [], (code, body))
        code, _ = call("POST", f"{self.api}/rest/v1/rpc/stations_make_key", self.anon,
                       {"station_id": "00000000-0000-0000-0000-000000000000", "label": "x"})
        self.assertIn(code, (401, 403, 404))

    def test_5_kiosk_with_a_turned_off_person_signed_in(self):
        # A kiosk tablet where Mei is still signed in, after the office turned her off. The kiosk's
        # call (ui/rules.ts kioskRequest) carries the public key as bearer and the device key, never
        # her session, so the scan is saved against her badge: Start refused for a turned-off
        # person, Stop saved.
        mei_token = sign_in(self.api, self.anon, MEI_EMAIL, self.password)
        station = rpc(self.api, self.anon, self.token, "stations_add_station",
                      {"name": f"Sim kiosk {secrets.token_hex(3)}", "place": "simulator", "kind": "kiosk"})
        made = rpc(self.api, self.anon, self.token, "stations_make_key", {"station_id": station, "label": "kiosk"})
        rpc(self.api, self.anon, self.token, "stations_set_badge", {"person_id": MEI, "code": "SIM0007"})
        local_sql(f"update public.users set status = 'disabled' where id = '{MEI}';")
        try:
            def kiosk(action: str) -> dict:
                code, body = call("POST", f"{self.api}/rest/v1/rpc/stations_scan", self.anon,
                                  {"key": made[0]["device_key"], "badge": "SIM0007", "work_order": self.work_order,
                                   "action": action, "scanned_at": None}, bearer=self.anon)
                self.assertEqual(code, 200, body)
                return body
            start = kiosk("start")
            self.assertEqual((start["result"], start["message"]),
                             ("not_allowed", "This badge belongs to someone who's turned off."))
            stop = kiosk("stop")
            self.assertEqual(stop["result"], "ok", stop)
            rows = local_sql(f"select action || ':' || result || ':' || coalesce(person_id::text, '') from public.scans "
                             f"where station_id = '{station}' order by received_at, action desc;")
            self.assertEqual([r[0] for r in rows], [f"start:not_allowed:{MEI}", f"stop:ok:{MEI}"])
            # The way the kiosk must never call: with her session. The wall refuses it, no row.
            code, body = call("POST", f"{self.api}/rest/v1/rpc/stations_scan", self.anon,
                              {"key": made[0]["device_key"], "badge": "SIM0007", "work_order": self.work_order,
                               "action": "stop", "scanned_at": None}, bearer=mei_token)
            self.assertNotEqual((code, body.get("result") if isinstance(body, dict) else None), (200, "ok"), body)
            self.assertEqual(local_sql(f"select count(*) from public.scans where station_id = '{station}';")[0][0], "2")
        finally:
            local_sql(f"update public.users set status = 'active' where id = '{MEI}';")


if __name__ == "__main__":
    unittest.main()
