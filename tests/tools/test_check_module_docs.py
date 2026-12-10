"""Tests for tools/check_module_docs.py (code changes need a MODULE.md change).

Outside audit B5 (2026-12-10): 100 of 176 commits carried [no-doc: ...], so the tag no longer
meant anything. Derek decided test-only and oversight-only changes need no MODULE.md change: a
module's tests, its SPEC.md and its CLAUDE.md aren't its code.
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))

import check_module_docs as c  # noqa: E402


class ModulesTouchedTests(unittest.TestCase):
    def test_code_counts(self) -> None:
        self.assertEqual(
            c.modules_touched(["modules/jobs/db/migrations/20261210_x.sql", "modules/money/ui/Invoice.tsx"]),
            {"jobs", "money"},
        )

    def test_module_tests_dont_count(self) -> None:
        self.assertEqual(
            c.modules_touched(["modules/jobs/db/tests/checkin.sql", "modules/inventory/tests/import.test.ts"]),
            set(),
        )

    def test_spec_and_claude_md_dont_count(self) -> None:
        self.assertEqual(c.modules_touched(["modules/foundation/SPEC.md", "modules/people/CLAUDE.md"]), set())

    def test_module_md_alone_doesnt_count(self) -> None:
        self.assertEqual(c.modules_touched(["modules/jobs/MODULE.md"]), set())

    def test_outside_modules_dont_count(self) -> None:
        self.assertEqual(
            c.modules_touched(["oversight/STATUS.md", "docs/DECISIONS.md", "tools/run_all.ps1", "apps/web/src/App.tsx"]),
            set(),
        )

    def test_service_code_counts(self) -> None:
        self.assertEqual(c.modules_touched(["modules/backoffice/service/directory.py"]), {"backoffice"})

    def test_service_tests_dont_count(self) -> None:
        self.assertEqual(c.modules_touched(["modules/backoffice/service/tests/test_directory.py"]), set())


if __name__ == "__main__":
    unittest.main()
