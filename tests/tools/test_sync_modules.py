"""Tests for tools/sync_modules.py: db files and Edge Functions copied into supabase/.

Each test builds a small fake repo in a temp folder, so the real repo is never touched.

Run from the repo root:  python -m unittest discover -s tests/tools -v
"""

from __future__ import annotations

import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(ROOT / "tools"))

import sync_modules  # noqa: E402


class SyncModules(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        for folder in ("migrations", "tests"):
            (self.root / "supabase" / folder).mkdir(parents=True)
        (self.root / "modules").mkdir()

    def tearDown(self):
        self._tmp.cleanup()

    def put(self, rel: str, text: str = "x") -> Path:
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def run_sync(self, *args: str) -> tuple[int, str]:
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = sync_modules.main(["sync_modules.py", *args], root=self.root)
        return code, out.getvalue() + err.getvalue()

    def test_copies_db_files_as_before(self):
        self.put("modules/jobs/db/migrations/20261201120000_jobs.sql", "create table t ();")
        self.put("modules/jobs/db/tests/jobs.sql", "select 1;")
        self.assertEqual(self.run_sync()[0], 0)
        self.assertTrue((self.root / "supabase/migrations/20261201120000_jobs_jobs.sql").exists())
        self.assertTrue((self.root / "supabase/tests/jobs_jobs.sql").exists())
        self.assertEqual(self.run_sync("--check")[0], 0)

    def test_copies_edge_functions_with_every_file(self):
        self.put("modules/foundation/functions/invite-user/index.ts", "export {}")
        self.put("modules/foundation/functions/invite-user/lib/steps.ts", "export const a = 1")
        self.put("modules/foundation/functions/invite-user/.gitkeep", "")
        code, _ = self.run_sync()
        self.assertEqual(code, 0)
        fn = self.root / "supabase/functions/invite-user"
        self.assertEqual((fn / "index.ts").read_text(), "export {}")
        self.assertEqual((fn / "lib/steps.ts").read_text(), "export const a = 1")
        self.assertFalse((fn / ".gitkeep").exists())
        self.assertEqual(self.run_sync("--check")[0], 0)

    def test_check_fails_when_a_function_is_missing_or_different(self):
        src = self.put("modules/foundation/functions/invite-user/index.ts", "v1")
        code, out = self.run_sync("--check")
        self.assertEqual(code, 2)
        self.assertIn("supabase/functions/invite-user/index.ts", out)
        self.run_sync()
        src.write_text("v2", encoding="utf-8")
        code, out = self.run_sync("--check")
        self.assertEqual(code, 2)
        self.assertIn("out of date", out)
        # --check never writes
        self.assertEqual((self.root / "supabase/functions/invite-user/index.ts").read_text(), "v1")

    def test_check_fails_on_a_function_copy_with_no_module_file(self):
        self.put("supabase/functions/stray/index.ts")
        code, out = self.run_sync("--check")
        self.assertEqual(code, 2)
        self.assertIn("no module file behind: supabase/functions/stray/index.ts", out)
        self.assertTrue((self.root / "supabase/functions/stray/index.ts").exists())  # never deletes

    def test_same_function_name_in_two_modules_fails(self):
        self.put("modules/foundation/functions/notify/index.ts")
        self.put("modules/jobs/functions/notify/index.ts")
        code, out = self.run_sync()
        self.assertEqual(code, 2)
        self.assertIn("'notify' is in both foundation and jobs", out)

    def test_bad_function_name_fails(self):
        self.put("modules/jobs/functions/Bad Name/index.ts")
        code, out = self.run_sync()
        self.assertEqual(code, 2)
        self.assertIn("function name must be", out)


class RealRepo(unittest.TestCase):
    def test_real_repo_is_in_sync(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            code = sync_modules.main(["sync_modules.py", "--check"])
        self.assertEqual(code, 0, out.getvalue())


if __name__ == "__main__":
    unittest.main()
