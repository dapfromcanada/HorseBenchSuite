"""Void and draft invoices never count in Ask's money totals (click-through pass 3, 2026-12-19).

The bug: Ask "What is the total of all invoices?" answered $161,316.49; the approved invoices
total $161,067.89. The difference was void invoice 2327 ($248.60). A void invoice never counts,
and a draft isn't billed yet, so totals count approved invoices only, and the query under
"How I got this" says so.

Checked here, with the FAKE model and the app's own fixed questions (hbs_ai/fake_questions.py,
what `python -m hbs_ai.server --fake` answers), on the local stack with one void and one draft
invoice added for Grand River (taken out again afterwards). Also: the real model is told the rule
(its query rules and the catalog's words for money_invoice_v1).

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
Q_INVOICES = "What is the total of all invoices?"
MONTH = f"date_trunc('month', public.foundation_client_today('{GR}'))::date"
VOID_ID = "d1000000-0000-4000-8000-00000000f0d1"
DRAFT_ID = "d1000000-0000-4000-8000-00000000f0d2"
VOID_CENTS, DRAFT_CENTS = 24860, 99900


class TheRealModelIsTold(unittest.TestCase):
    """No database: the words the real model works from."""

    def test_query_rules_say_only_approved_invoices_count(self) -> None:
        self.assertIn("status = 'approved'", QUERY_RULES)
        self.assertIn("void", QUERY_RULES)
        self.assertIn("draft", QUERY_RULES)


class VoidAndDraftDontCount(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        try:
            api_url, anon, service = api_url_and_keys()
            base.sign_in(api_url, anon, PEOPLE["priya"][0], test_password())
        except Exception as e:  # noqa: BLE001
            raise unittest.SkipTest(f"needs the local stack with the test passwords: {e}")
        cls.settings = Settings(supabase_url=api_url, anon_key=anon, service_key=service,
                                model=DEFAULT_MODEL, api_key="made-up-test-key-" + secrets.token_hex(20))
        cls.restore = int(one(f"select monthly_allowance_cents from public.ai_settings where client_id = '{GR}'"))
        customer = one(f"select id from public.customers where client_id = '{GR}' order by id limit 1")
        top = int(one(f"select coalesce(max(number), 0) from public.money_invoices where client_id = '{GR}'"))
        # Test rows only, straight in (every seed invoice is paid, so none can be voided the
        # app's way); the invoice rules are off for this one statement and back on after it.
        local_sql(f"""
            set session_replication_role = replica;
            insert into public.money_invoices (id, client_id, number, customer_id, status, tax_name,
                tax_rate_percent, subtotal_cents, tax_cents, total_cents, currency, issued_on, due_on,
                void_reason, voided_at)
            values ('{VOID_ID}', '{GR}', {top + 1}, '{customer}', 'void', 'HST', 13, 22000, 2860,
                    {VOID_CENTS}, 'CAD', current_date, current_date + 30, 'Test: entered twice.', now()),
                   ('{DRAFT_ID}', '{GR}', null, '{customer}', 'draft', 'HST', 13, 88407, 11493,
                    {DRAFT_CENTS}, 'CAD', null, null, null, null);
            set session_replication_role = origin;
        """)
        cls.tokens = {who: base.sign_in(api_url, anon, email, test_password())
                      for who, (email, _) in PEOPLE.items()}

    @classmethod
    def tearDownClass(cls) -> None:
        local_sql(f"""
            set session_replication_role = replica;
            delete from public.money_invoices where id in ('{VOID_ID}', '{DRAFT_ID}');
            set session_replication_role = origin;
            update public.ai_settings set monthly_allowance_cents = {cls.restore} where client_id = '{GR}';
        """)

    def setUp(self) -> None:
        used = int(one(f"select coalesce(sum(cost_cents), 0) from public.agent_log "
                       f"where client_id = '{GR}' and month = {MONTH}"))
        local_sql(f"update public.ai_settings set monthly_allowance_cents = {used + 100} where client_id = '{GR}'")

    def cents(self, status_rule: str) -> int:
        return int(one(f"select coalesce(sum(total_cents), 0) from public.money_invoices "
                       f"where client_id = '{GR}' and {status_rule}"))

    def test_the_test_rows_are_there(self) -> None:
        self.assertEqual(self.cents(f"id = '{VOID_ID}' and status = 'void'"), VOID_CENTS)
        self.assertEqual(self.cents(f"id = '{DRAFT_ID}' and status = 'draft'"), DRAFT_CENTS)

    def test_invoice_total_counts_approved_only(self) -> None:
        approved = self.cents("status = 'approved'")
        everything = self.cents("true")
        self.assertEqual(everything, approved + VOID_CENTS + DRAFT_CENTS)
        r = Asker(self.settings, FakeModel(DEFAULT_MODEL, DEMO_QUERIES)).ask(self.tokens["priya"], Q_INVOICES)
        self.assertEqual(r.status, "answered", r.message)
        self.assertEqual(r.message, f"The answer is ${approved / 100:,.2f}.",
                         f"not ${everything / 100:,.2f} (void and draft counted)")

    def test_how_i_got_this_says_what_counts(self) -> None:
        r = Asker(self.settings, FakeModel(DEFAULT_MODEL, DEMO_QUERIES)).ask(self.tokens["priya"], Q_INVOICES)
        self.assertEqual(r.status, "answered", r.message)
        self.assertIn("status = 'approved'", r.sql)
        self.assertEqual(list(r.rows[0]), ["approved_invoices_total_cents"])
        self.assertEqual(r.rows[0]["approved_invoices_total_cents"], self.cents("status = 'approved'"))

    def test_the_catalog_tells_the_real_model(self) -> None:
        words = one("select description || ' ' || columns::text from public.ai_catalog "
                    "where view_name = 'money_invoice_v1'")
        self.assertIn("approved", words)
        self.assertIn("void", words)
        self.assertIn("never count", words)


if __name__ == "__main__":
    unittest.main()
