"""Ask the manuals against manuals' own manuals_search and the seeded sample manual: the fixed
question's known answer, and the wall (Other Shop's pages never reach the model, and the reverse).

Skipped, loudly, only while the database has no manuals_search (before the manuals module is
merged). Once the function exists, nothing here skips: a missing sample manual is a failure.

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
from hbs_ai.fake_questions import DEMO_MANUAL_ANSWERS, GR200_TITLE, TORQUE  # noqa: E402
from hbs_ai.manuals import NOT_FOUND, ManualsAsker  # noqa: E402
from hbs_ai.models import FakeModel  # noqa: E402
from hbs_ai.settings import DEFAULT_MODEL, Settings  # noqa: E402
from local_stack import api_url_and_keys, local_sql, test_password  # noqa: E402

GR, OS, PEOPLE, one = base.GR, base.OS, base.PEOPLE, base.one


class RealSearch(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        if one("select count(*) from pg_proc where proname = 'manuals_search'") == "0":
            raise unittest.SkipTest("manuals_search isn't in this database yet (the manuals module, slice 6.1)")
        url, anon, service = api_url_and_keys()
        cls.settings = Settings(supabase_url=url, anon_key=anon, service_key=service, model=DEFAULT_MODEL,
                                api_key="made-up-test-key-" + secrets.token_hex(20))
        cls.tokens = {who: base.sign_in(url, anon, email, test_password()) for who, (email, _) in PEOPLE.items()}

    def ask(self, who: str):
        model = FakeModel(DEFAULT_MODEL, {}, manuals=DEMO_MANUAL_ANSWERS)
        return ManualsAsker(self.settings, model).ask(self.tokens[who], TORQUE), model

    def test_known_answer(self) -> None:
        r, _ = self.ask("tom")
        self.assertEqual(r.status, "answered", r.message)
        self.assertIn("35 ft-lb", r.message)
        self.assertEqual([(c["title"], c["page"]) for c in r.cites], [(GR200_TITLE, 2)])

    def test_other_shop_never_gets_grand_rivers_pages(self) -> None:
        """AI and Manuals turned on at Other Shop for a moment; put back afterwards."""
        was_on = {m: one(f"select coalesce(bool_or(is_on), false) from public.client_modules "
                         f"where client_id = '{OS}' and module = '{m}'") in ("t", "true") for m in ("ai", "manuals")}
        had = one(f"select monthly_allowance_cents from public.ai_settings where client_id = '{OS}'")
        try:
            for m in was_on:
                local_sql(f"select public.foundation_turn_module_on('{OS}', '{m}')")
            local_sql(f"insert into public.ai_settings (client_id, monthly_allowance_cents) values ('{OS}', 1000) "
                      "on conflict (client_id) do update set monthly_allowance_cents = 1000")
            r, model = self.ask("otto")
            own = {row[0] for row in local_sql(f"select id from public.manuals where client_id = '{OS}'")}
            given = {p["manual_id"] for pages in model.manual_pages for p in pages}
            self.assertLessEqual(given, own, "only Other Shop's own pages")
            self.assertEqual((r.status, r.message), ("no_answer", NOT_FOUND))
        finally:
            for m, on in was_on.items():
                if not on:
                    local_sql(f"update public.client_modules set is_on = false where client_id = '{OS}' and module = '{m}'")
            local_sql(f"update public.ai_settings set monthly_allowance_cents = {int(had or 0)} where client_id = '{OS}'")


if __name__ == "__main__":
    unittest.main()