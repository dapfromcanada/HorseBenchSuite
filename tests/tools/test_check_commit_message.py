"""Tests for tools/check_commit_message.py (the commit check for Why: and Tested: lines).

Outside audit B1 (2026-12-10; first reported as A9 on 2026-12-02): a message whose Why: and
Tested: lines were empty passed, because the pattern let the space after "Why:" run onto the
next line.
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))

import check_commit_message as c  # noqa: E402


class CommitMessageTests(unittest.TestCase):
    def test_full_message_passes(self) -> None:
        self.assertEqual(c.problems("Fix a thing\n\nWhy: it broke\nTested: 3 passed, 0 failed\n"), [])

    def test_empty_why_and_tested_are_refused(self) -> None:
        self.assertEqual(
            c.problems("Fix\n\nWhy:\nTested:\nSigned-off-by: x\n"),
            ['a "Why:" line', 'a "Tested:" line'],
        )

    def test_blank_why_with_spaces_is_refused(self) -> None:
        self.assertEqual(c.problems("Fix\n\nWhy:   \nTested: ran it\n"), ['a "Why:" line'])

    def test_missing_lines_are_refused(self) -> None:
        self.assertEqual(c.problems("Fix\n\nsome text\n"), ['a "Why:" line', 'a "Tested:" line'])

    def test_empty_message_is_refused(self) -> None:
        self.assertEqual(c.problems("# only a comment\n"), ["the message is empty"])

    def test_merge_is_skipped(self) -> None:
        self.assertEqual(c.problems("Merge branch 'x' into main\n"), [])

    def test_hook_is_executable_in_git(self) -> None:
        import subprocess

        root = Path(__file__).resolve().parents[2]
        out = subprocess.run(
            ["git", "ls-files", "-s", ".githooks/commit-msg"], cwd=root, capture_output=True, text=True
        ).stdout
        self.assertTrue(out.startswith("100755"), f".githooks/commit-msg mode is {out[:6]!r}, want 100755")


if __name__ == "__main__":
    unittest.main()
