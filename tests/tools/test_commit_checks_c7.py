"""Outside audit C7 (2026-12-12): small holes in the commit checks.

1. A normal commit whose subject starts with "Merge " or "Revert " (or "fixup! ", "squash! ")
   skipped the Why/Tested check and the test-change check. Now the skip holds only when Git
   itself is in the middle of that merge or revert (MERGE_HEAD / REVERT_HEAD); fixup! and squash!
   are never skipped. The hook passes what Git shows; problems() called without it keeps the old
   behaviour, so older callers and tests still work.
2. "[no-doc: ]" and "[test-change: .]" passed. A reason now needs a real word (3 letters or more).
3. The test-change check now covers the fake shop's data in supabase/seed/ (CLAUDE.md: changing
   it needs a note) and test files anywhere under apps/web (the eslint-rules tests).
"""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import check_commit_message as cm  # noqa: E402
import check_module_docs as md  # noqa: E402
import check_test_changes as tc  # noqa: E402

GOOD = "Fix\n\nWhy: it broke\nTested: 3 passed, 0 failed\n"


class MergeSubjectTests(unittest.TestCase):
    def test_fake_merge_subject_needs_why_and_tested(self) -> None:
        msg = "Merge the two cert checks into one\n\nno why here\n"
        self.assertEqual(cm.problems(msg, git_ops=set()), ['a "Why:" line', 'a "Tested:" line'])

    def test_fake_revert_fixup_squash_need_why_and_tested(self) -> None:
        for subject in ("Revert the thing", "fixup! Fix", "squash! Fix"):
            with self.subTest(subject=subject):
                self.assertEqual(cm.problems(subject + "\n", git_ops=set()),
                                 ['a "Why:" line', 'a "Tested:" line'])

    def test_real_merge_and_revert_are_skipped(self) -> None:
        self.assertEqual(cm.problems("Merge branch 'x'\n", git_ops={"MERGE_HEAD"}), [])
        self.assertEqual(cm.problems('Revert "x"\n', git_ops={"REVERT_HEAD"}), [])

    def test_merge_subject_during_a_revert_is_not_skipped(self) -> None:
        self.assertEqual(cm.problems("Merge x\n", git_ops={"REVERT_HEAD"}),
                         ['a "Why:" line', 'a "Tested:" line'])

    def test_fake_merge_cannot_change_tests_untagged(self) -> None:
        change = [("D", "tests/tools/test_x.py")]
        self.assertEqual(tc.problems("Merge the checks\n", change, git_ops=set()),
                         ["tests/tools/test_x.py"])
        self.assertEqual(tc.problems("Merge branch 'x'\n", change, git_ops={"MERGE_HEAD"}), [])

    def test_git_ops_reads_the_git_folder(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            subprocess.run(["git", "init", "-q", tmp], check=True)
            self.assertEqual(cm.git_ops(tmp), set())
            git_dir = Path(tmp) / ".git"
            (git_dir / "MERGE_HEAD").write_text("0" * 40 + "\n", encoding="utf-8")
            self.assertEqual(cm.git_ops(tmp), {"MERGE_HEAD"})


class EmptyReasonTests(unittest.TestCase):
    def test_test_change_reason_needs_a_word(self) -> None:
        change = [("M", "tests/tools/x.py")]
        for tag in ("[test-change: .]", "[test-change: ok]", "[test-change: - ]", "[test-change:]"):
            with self.subTest(tag=tag):
                self.assertEqual(tc.problems(GOOD + tag + "\n", change), ["tests/tools/x.py"])
        self.assertEqual(tc.problems(GOOD + "[test-change: version is 0.5.0]\n", change), [])

    def test_no_doc_reason_needs_a_word(self) -> None:
        for tag in ("[no-doc: ]", "[no-doc: .]", "[no-doc:   ]"):
            with self.subTest(tag=tag):
                self.assertIsNone(md.NO_DOC.search(GOOD + tag))
        self.assertIsNotNone(md.NO_DOC.search(GOOD + "[no-doc: tests only]"))


class CoveredPathTests(unittest.TestCase):
    def test_seed_and_eslint_rule_tests_need_a_tag(self) -> None:
        for path in (
            "supabase/seed/seed.sql",
            "supabase/seed/data.sql",
            "supabase/seed/data/jobs.json",
            "apps/web/eslint-rules/no-raw-styles.test.js",
            "apps/web/eslint-rules/check-encoding.test.js",
        ):
            for status in ("M", "D", "R"):
                with self.subTest(path=path, status=status):
                    self.assertEqual(tc.problems(GOOD, [(status, path)]), [path])

    def test_new_seed_file_and_rule_source_need_nothing(self) -> None:
        changes = [("A", "supabase/seed/data/ai.json"), ("M", "apps/web/eslint-rules/no-raw-styles.js"),
                   ("M", "supabase/seed/README.md")]
        self.assertEqual(tc.problems(GOOD, changes), [])


class HookTests(unittest.TestCase):
    def test_main_passes_git_state(self) -> None:
        """A real commit through main() refuses a fake "Merge " subject with no Why/Tested."""
        with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False, encoding="utf-8") as f:
            f.write("Merge the two cert checks into one\n\nno why here\n")
        try:
            self.assertEqual(cm.main(["x", f.name]), 2)
        finally:
            os.unlink(f.name)


if __name__ == "__main__":
    unittest.main()
