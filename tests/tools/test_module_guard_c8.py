"""Outside audit C8 (2026-12-12): a module session could edit its own CLAUDE.md (its own rules).

Like SPEC.md (outside audit B4), a module's CLAUDE.md is now the overseer's to change: a module
session that wants a rule changed mails the overseer. Both the live guard and the template are
checked, as in test_module_guard.py.
"""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))

from test_module_guard import make_copy, make_repo, run_guard  # noqa: E402

LIVE = ROOT / ".claude" / "hooks" / "module_guard.py"
TEMPLATE = ROOT / "templates" / "dot-claude" / "hooks" / "module_guard.py"


class OwnClaudeMdTests(unittest.TestCase):
    def check(self, script: Path) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "main").mkdir()
            main = make_repo(Path(tmp) / "main")
            copy = make_copy(main, "jobs", marker="jobs")
            (copy / "modules" / "jobs" / "CLAUDE.md").write_text("rules\n", encoding="utf-8")
            for path in ("modules/jobs/CLAUDE.md", "modules/jobs/claude.md", "modules/jobs/./CLAUDE.md"):
                with self.subTest(script=script.parent.parent.name, path=path):
                    self.assertEqual(run_guard(script, copy, path), 2)
            # Its other files stay open.
            self.assertEqual(run_guard(script, copy, "modules/jobs/MODULE.md"), 0)
            # The overseer (main folder, no marker) may still edit it.
            self.assertEqual(run_guard(script, main, "modules/jobs/CLAUDE.md"), 0)

    def test_live_guard(self) -> None:
        self.check(LIVE)

    def test_template_guard(self) -> None:
        self.check(TEMPLATE)


if __name__ == "__main__":
    unittest.main()
