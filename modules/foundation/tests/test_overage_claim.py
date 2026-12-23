"""Two overage claims at the same moment never return the same row (backoffice's request,
2026-12-23; foundation_claim_overages in 20261223060000_overage_claim.sql).

Backoffice claims through PostgREST with the service key (POST /rest/v1/rpc/foundation_claim_overages),
so the claims here go that way too. A PostgREST call commits as soon as it answers, so it can't hold
a claim open while another runs; and a pgTAP test is one transaction, which a row lock never blocks.
So:

1. Held claim: connection A (psql in the LOCAL database container, as the service key would: role
   service_role, service_role claim) claims a row and keeps its transaction open (pg_sleep). B, a
   real PostgREST call with the service key, must get the next row, at once: not A's row and not a
   wait. Without FOR UPDATE SKIP LOCKED, B waits for A and this fails.
2. Two PostgREST calls released together (threads and a barrier), a claim of 1 each, over two
   unsent rows: they never get the same row.
3. The anon key can't run the claim.

Each test adds two unsent rows older than any other (year 2000) and deletes them at the end.
Run from the repo root:   python -m unittest discover -s modules/foundation/tests -v
Refuses anything but 127.0.0.1 / localhost (tools/local_stack.py).
"""

from __future__ import annotations

import re
import shutil
import subprocess
import sys
import threading
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools"))

from local_stack import api_url_and_keys, call, local_sql, project_id  # noqa: E402

UUID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
OTHER_SHOP = "d2000000-0000-4000-8000-000000000000"


def ids(text: str) -> list[str]:
    return [line.strip() for line in text.splitlines() if UUID.match(line.strip())]


class OverageClaim(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.api, cls.anon, cls.service = api_url_and_keys()
        cls.rpc = f"{cls.api}/rest/v1/rpc/foundation_claim_overages"

    def setUp(self) -> None:
        rows = local_sql(
            "insert into public.foundation_plan_overages (client_id, people_count, plan_max_people, at) values "
            f"('{OTHER_SHOP}', 4, 3, '2000-01-01T00:00:00Z'), ('{OTHER_SHOP}', 5, 3, '2000-01-02T00:00:00Z') "
            "returning id;")
        self.first, self.second = rows[0][0], rows[1][0]

    def tearDown(self) -> None:
        local_sql(f"delete from public.foundation_plan_overages where id in ('{self.first}', '{self.second}');")

    def claim_one(self) -> list[str]:
        code, body = call("POST", self.rpc, self.service, {"p_limit": 1})
        self.assertEqual(code, 200, f"the service key's claim should work: {body}")
        return [row["id"] for row in body]

    def test_claim_through_postgrest_skips_a_held_claim(self) -> None:
        docker = shutil.which("docker")
        self.assertIsNotNone(docker, "docker not found")
        holder = subprocess.Popen(
            [docker, "exec", "-i", "-e", "PGAPPNAME=hbs_claim_a", f"supabase_db_{project_id()}",
             "psql", "-U", "postgres", "-d", "postgres", "-At", "-v", "ON_ERROR_STOP=1"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        assert holder.stdin is not None
        holder.stdin.write("begin;\nset local role service_role;\n"
                           "select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true);\n"
                           "select id from public.foundation_claim_overages(1);\n"
                           "select pg_sleep(8);\nrollback;\n")
        holder.stdin.close()
        try:
            deadline = time.time() + 20
            while time.time() < deadline:
                waiting = local_sql("select count(*) from pg_stat_activity "
                                    "where application_name = 'hbs_claim_a' and wait_event = 'PgSleep';")
                if waiting and waiting[0][0] == "1":
                    break
                time.sleep(0.2)
            else:
                self.fail("connection A never got to its sleep")
            started = time.time()
            second = self.claim_one()
            took = time.time() - started
        finally:
            out, err = holder.communicate(timeout=30)

        self.assertEqual(ids(out), [self.first], f"connection A should claim the oldest row ({err.strip()[:200]})")
        self.assertEqual(second, [self.second], "the PostgREST claim should get the next row, not A's")
        self.assertLess(took, 3, "the PostgREST claim should not wait for A's lock")

    def test_two_postgrest_claims_at_once_get_different_rows(self) -> None:
        barrier = threading.Barrier(2)
        got: dict[int, object] = {}

        def claim(n: int) -> None:
            barrier.wait()
            got[n] = call("POST", self.rpc, self.service, {"p_limit": 1})

        threads = [threading.Thread(target=claim, args=(n,)) for n in (0, 1)]
        for t in threads:
            t.start()
        for t in threads:
            t.join(30)
        claimed = []
        for n in (0, 1):
            code, body = got[n]
            self.assertEqual(code, 200, f"claim {n}: {body}")
            claimed += [row["id"] for row in body]
        self.assertEqual(sorted(claimed), sorted([self.first, self.second]),
                         "two claims at once each get one row, never the same one")

    def test_anon_key_cannot_claim(self) -> None:
        code, body = call("POST", self.rpc, self.anon, {"p_limit": 1})
        self.assertIn(code, (401, 403, 404), f"the anon key must not run the claim: {code} {body}")
        left = local_sql(f"select count(*) from public.foundation_plan_overages "
                         f"where id in ('{self.first}', '{self.second}') and email_claimed_at is null;")
        self.assertEqual(left[0][0], "2", "nothing was claimed")


if __name__ == "__main__":
    unittest.main()
