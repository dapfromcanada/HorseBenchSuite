"""Tests for tools/check_encoding.py (outside audit C10, 2026-12-12).

The encoding check covered only apps/web. The audit found a byte-order mark in
tests/overseer/probe_slice_f.sql and garbled text ("\u00c2\u00a79" read twice the wrong way) in an inventory
migration. Now every tracked text file is checked.
"""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import check_encoding as c  # noqa: E402


class ProblemsTests(unittest.TestCase):
    def test_clean_utf8_passes(self) -> None:
        self.assertEqual(c.problems("a.md", "Jobs 51\u2013100 of 360 \u2014 \u00a79 \u201cok\u201d\n".encode("utf-8")), [])

    def test_byte_order_mark_is_found(self) -> None:
        self.assertEqual(c.problems("a.sql", b"\xef\xbb\xbfselect 1;\n"), ["a.sql: starts with a byte-order mark"])

    def test_not_utf8_is_found(self) -> None:
        self.assertEqual(c.problems("a.py", b"x = '\xe9'\n"), ["a.py: not UTF-8 (byte 5)"])

    def test_garbled_text_is_found_with_its_line(self) -> None:
        for garbled in ("\u00c2\u00a79", "\u00c3\u201a\u00c2\u00a79", "Loading\u00e2\u20ac\u00a6", "\u00e2\u20ac\u201c", "\ufffd"):
            with self.subTest(garbled=garbled):
                data = f"line one\n-- see {garbled}\n".encode("utf-8")
                self.assertEqual(c.problems("m.sql", data), ["m.sql:2: garbled text"])

    def test_only_text_files_are_read(self) -> None:
        self.assertTrue(c.is_text("modules/jobs/ui/JobList.tsx"))
        self.assertTrue(c.is_text("tools/run_all.ps1"))
        self.assertFalse(c.is_text("apps/web/tests/screens.spec.ts-snapshots/home.png"))
        self.assertFalse(c.is_text("supabase/seed/photos/a.jpg"))


class AllowedTests(unittest.TestCase):
    def test_released_migration_line_is_allowed_only_there(self) -> None:
        data = ("x\n" * 818 + "-- 8. Setup (docs/CONTRACTS.md \u00c3\u201a\u00c2\u00a79)\n").encode("utf-8")
        path = "modules/inventory/db/migrations/20261209500000_inventory_phase3.sql"
        self.assertEqual(c.problems(path, data), [])
        moved = ("x\n" * 10 + "-- \u00c3\u201a\u00c2\u00a79\n").encode("utf-8")
        self.assertEqual(c.problems(path, moved), [f"{path}:11: garbled text"])

    def test_audit_log_may_quote_garbled_text(self) -> None:
        self.assertEqual(c.problems("oversight/AUDIT_LOG.md", "quote: \u00c2\u00a7\n".encode("utf-8")), [])
        self.assertEqual(c.problems("oversight/AUDIT_LOG.md", b"\xef\xbb\xbfx\n"),
                         ["oversight/AUDIT_LOG.md: starts with a byte-order mark"])


class MainTests(unittest.TestCase):
    def test_main_reads_a_folder_of_tracked_files(self) -> None:
        import subprocess

        with tempfile.TemporaryDirectory() as tmp:
            subprocess.run(["git", "init", "-q", tmp], check=True)
            Path(tmp, "ok.md").write_text("fine\n", encoding="utf-8")
            Path(tmp, "bad.sql").write_bytes(b"\xef\xbb\xbfselect 1;\n")
            subprocess.run(["git", "add", "."], cwd=tmp, check=True)
            self.assertEqual(c.main(["x", tmp]), 2)
            Path(tmp, "bad.sql").write_bytes(b"select 1;\n")
            self.assertEqual(c.main(["x", tmp]), 0)

    def test_repo_is_clean(self) -> None:
        self.assertEqual(c.main(["x", str(ROOT)]), 0)

    def test_run_all_runs_it(self) -> None:
        text = (ROOT / "tools" / "run_all.ps1").read_text(encoding="utf-8")
        self.assertIn("tools/check_encoding.py", text)


if __name__ == "__main__":
    unittest.main()
