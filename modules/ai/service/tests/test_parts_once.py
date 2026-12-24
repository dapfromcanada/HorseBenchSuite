"""Ask counts each part once, though a part on two shelves is two rows (AUDIT_LOG, slice 5.8).

The bug: inventory_item_v1 is one row per part per stock location (the seed keeps some parts in
the Shop and on Truck 2). "What do our parts cost?" summed the view, so a part kept in two places
was counted twice: Grand River's prices came to 204820 cents, not 197040.

Checked here, with the FAKE model and the app's own fixed questions (hbs_ai/fake_questions.py,
what `python -m hbs_ai.server --fake` answers), on the seeded local stack. Also: the real model is
told the rule (its query rules and the catalog's words for inventory_item_v1).

Needs the local stack, migrated and seeded, with the test passwords (see test_ask.py).
Run from the repo root:  python -m unittest discover -s modules/ai/service/tests -v
"""

from __future__ import annotations

import secrets
import sys
import unittest
from pathlib import Path

SERVICE = Path(__file__).resolve().parents[1]
ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(SERVICE))
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import test_ask as base  # noqa: E402  (helpers only)
from hbs_ai.ask import Asker  # noqa: E402
from hbs_ai.fake_questions import DEMO_QUERIES  # noqa: E402
from hbs_ai.models import QUERY_RULES, FakeModel  # noqa: E402
from hbs_ai.settings import DEFAULT_MODEL, Settings  # noqa: E402
from local_stack import api_url_and_keys, local_sql, test_password  # noqa: E402

GR, PEOPLE, one = base.GR, base.PEOPLE, base.one
Q_PARTS = "What do our parts cost?"
MONTH = f"date_trunc('month', public.foundation_client_today('{GR}'))::date"


class TheRealModelIsTold(unittest.TestCase):
    """No database: the words the real model works from."""

    def test_query_rules_say_count_each_part_once(self) -> None:
        self.assertIn("one row per part per stock location", QUERY_RULES)
        self.assertIn("count each part once", QUERY_RULES)
        self.assertIn("select distinct id, cost_cents, price_cents from inventory_item_v1", QUERY_RULES)


class EachPartOnce(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        try:
            api_url, anon, service = api_url_and_keys()
            base.sign_in(api_url, anon, PEOPLE["dana"][0], test_password())
        except Exception as e:  # noqa: BLE001
            raise unittest.SkipTest(f"needs the local stack with the test passwords: {e}")
        cls.settings = Settings(supabase_url=api_url, anon_key=anon, service_key=service,
                                model=DEFAULT_MODEL, api_key="made-up-test-key-" + secrets.token_hex(20))
        cls.restore = int(one(f"select monthly_allowance_cents from public.ai_settings where client_id = '{GR}'"))
        cls.tokens = {who: base.sign_in(api_url, anon, email, test_password())
                      for who, (email, _) in PEOPLE.items()}

    @classmethod
    def tearDownClass(cls) -> None:
        local_sql(f"update public.ai_settings set monthly_allowance_cents = {cls.restore} where client_id = '{GR}'")

    def setUp(self) -> None:
        used = int(one(f"select coalesce(sum(cost_cents), 0) from public.agent_log "
                       f"where client_id = '{GR}' and month = {MONTH}"))
        local_sql(f"update public.ai_settings set monthly_allowance_cents = {used + 100} where client_id = '{GR}'")

    def parts(self, column: str) -> int:
        return int(one(f"select coalesce(sum({column}), 0) from public.inventory_items where client_id = '{GR}'"))

    def test_some_part_is_kept_in_two_places(self) -> None:
        twice = int(one(f"""select count(*) from (select s.item_id from (select distinct item_id, location_id
                              from public.inventory_moves where client_id = '{GR}' and location_id is not null) s
                              group by s.item_id having count(*) > 1) t"""))
        self.assertGreater(twice, 0, "the seed keeps a part in two places (so this test means something)")

    def test_part_costs_count_each_part_once(self) -> None:
        r = Asker(self.settings, FakeModel(DEFAULT_MODEL, DEMO_QUERIES)).ask(self.tokens["dana"], Q_PARTS)
        self.assertEqual(r.status, "answered", r.message)
        self.assertEqual(r.rows, [{"parts_cost_cents": self.parts("cost_cents"),
                                   "parts_price_cents": self.parts("price_cents")}],
                         "a part kept in two places was counted twice")
        self.assertIn("distinct", r.sql)

    def test_tom_still_gets_no_part_costs(self) -> None:
        r = Asker(self.settings, FakeModel(DEFAULT_MODEL, DEMO_QUERIES)).ask(self.tokens["tom"], Q_PARTS)
        self.assertNotEqual(r.status, "answered", f"Tom saw part costs: {r.rows}")

    def test_the_catalog_tells_the_real_model(self) -> None:
        words = one("select description || ' ' || columns::text from public.ai_catalog "
                    "where view_name = 'inventory_item_v1'")
        self.assertIn("one row per part per stock location", words)
        self.assertIn("count each part once", words)


if __name__ == "__main__":
    unittest.main()
