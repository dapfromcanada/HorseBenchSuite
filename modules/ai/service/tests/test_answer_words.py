"""The answer's own words count rows properly (second exploratory pass #9, 2026-12-31).

The bug: "What do our parts cost?" answered "I found 1 rows."

No network, no database, no key.
Run from the repo root:  python -m unittest discover -s modules/ai/service/tests -v
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from hbs_ai.models import plain_answer  # noqa: E402


class RowWords(unittest.TestCase):
    def test_one_row(self):
        self.assertEqual(plain_answer([{"cost": 1, "price": 2}]), "I found 1 row.")

    def test_two_rows(self):
        self.assertEqual(plain_answer([{"cost": 1, "price": 2}] * 2), "I found 2 rows.")


if __name__ == "__main__":
    unittest.main()