"""tools/make_seed_data_sql.py: supabase/seed/data.sql is made from the data files (no database).

- The committed data.sql is up to date (--check exits 0), and a changed file is caught (exit 2).
- It holds every certification and every customer, site and machine of the data files, and only
  the columns the tables store.
- Each customer and its sites are loaded in the same block (a customer must have a site when the
  transaction ends).

Run from the repo root:  python -m unittest discover -s tests/tools -v
"""

from __future__ import annotations

import contextlib
import io
import json
import re
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import make_seed_data_sql as gen  # noqa: E402


def embedded(sql: str) -> list[object]:
    """The JSON values in data.sql, in order."""
    return [json.loads(m) for m in re.findall(r"\$json\$(.*?)\$json\$", sql, re.S)]


class MakeSeedDataSqlTests(unittest.TestCase):

    def quiet(self, argv: list[str]) -> int:
        with contextlib.redirect_stdout(io.StringIO()):
            return gen.main(argv)

    def test_committed_file_is_up_to_date(self) -> None:
        self.assertEqual(self.quiet(["--check"]), 0)

    def test_check_catches_a_stale_file(self) -> None:
        with mock.patch.object(gen, "render", return_value="-- something else\n"):
            self.assertEqual(self.quiet(["--check"]), 2)

    def test_holds_every_row_of_the_data_files(self) -> None:
        settings, certs, customers = embedded(gen.render())
        assert isinstance(settings, list) and isinstance(certs, list) and isinstance(customers, list)
        self.assertEqual(sorted((s["client_id"], s["tracks_certifications"]) for s in settings),
                         [("d1000000-0000-4000-8000-000000000000", True), ("d2000000-0000-4000-8000-000000000000", True)])
        self.assertEqual(len(certs), len(gen.load("certifications")))
        self.assertEqual(len(certs), 16)
        tom = [c for c in certs if c["user_id"].endswith("0005") and c["certification"] == "Lockout/tagout"]
        self.assertEqual([c["expires_day"] for c in tom], [7])
        self.assertEqual(len(customers), 6)
        self.assertEqual(sum(len(c["sites"]) for c in customers), 8)
        self.assertEqual(sum(len(s["equipment"]) for c in customers for s in c["sites"]), 17)
        self.assertEqual({c["name"] for c in customers}, {c["name"] for c in gen.load("customers")})

    def test_only_the_stored_columns(self) -> None:
        settings, certs, customers = embedded(gen.render())
        assert isinstance(settings, list) and isinstance(certs, list) and isinstance(customers, list)
        self.assertEqual({k for s in settings for k in s}, set(gen.SETTINGS_KEYS))
        self.assertEqual({k for c in certs for k in c}, set(gen.CERT_KEYS))
        self.assertEqual({k for c in customers for k in c}, set(gen.CUSTOMER_KEYS) | {"sites"})

    def test_customer_and_sites_in_one_block(self) -> None:
        sql = gen.render()
        block = sql[sql.index("-- customers.json"):]
        self.assertEqual(block.count("do $load$"), 1)
        self.assertLess(block.index("insert into public.customers"), block.index("insert into public.customer_sites"))
        self.assertLess(block.index("insert into public.customer_sites"), block.index("end\n$load$;"))


if __name__ == "__main__":
    unittest.main()
