"""Tests for the module guard hook (.claude/hooks/module_guard.py and its template copy).

The guard is run the way Claude Code runs it: as a separate program, with the edit described
as JSON on standard input and the module name in OPS_MODULE. Exit 0 lets the edit through;
exit 2 blocks it.

Run from the repo root:  python -m unittest discover -s tests/tools -v
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
LIVE = ROOT / ".claude" / "hooks" / "module_guard.py"
TEMPLATE = ROOT / "templates" / "dot-claude" / "hooks" / "module_guard.py"

# A "jobs" session may edit these.
ALLOWED = [
    "modules/jobs/MODULE.md",
    "modules/jobs/db/migrations/20261201120000_jobs.sql",
    "modules/jobs/db/tests/jobs.sql",
    "modules/jobs/ui/JobList.tsx",
    "modules/jobs/service/main.py",
    "packages/db-types/database.ts",
    "docs/DEPENDENCIES.md",
]

# A "jobs" session must be blocked from these.
BLOCKED = [
    "modules/people/MODULE.md",  # another module
    "modules/jobs_extra/MODULE.md",  # a name that only starts the same
    "modules/jobs/../people/MODULE.md",  # climbing out of its own folder
    "supabase/migrations/20261201120000_jobs_jobs.sql",  # generated copy: never edited
    "supabase/tests/jobs_jobs.sql",  # generated copy: never edited
    "apps/web/src/modules/jobs/JobList.tsx",  # old split layout
    "services/jobs/main.py",  # old split layout
    "firmware/jobs/main.c",  # old split layout
    "apps/web/src/App.tsx",  # the app shell belongs to the lead session
    "docs/CONTRACTS.md",
    "CLAUDE.md",
    "tools/sync_modules.py",
    ".claude/hooks/module_guard.py",  # the guard itself
]


def run_guard(script: Path, module: str, rel_path: str | None, raw_input: str | None = None) -> int:
    """Run the guard for one edit and return its exit code."""
    env = dict(os.environ)
    env.pop("OPS_MODULE", None)
    if module:
        env["OPS_MODULE"] = module
    env["CLAUDE_PROJECT_DIR"] = str(ROOT)
    if raw_input is None:
        tool_input = {} if rel_path is None else {"file_path": str(ROOT / rel_path)}
        raw_input = json.dumps({"tool_name": "Edit", "tool_input": tool_input, "cwd": str(ROOT)})
    done = subprocess.run(
        [sys.executable, str(script)], input=raw_input, env=env, capture_output=True, text=True
    )
    return done.returncode


class GuardCases:
    """The cases every copy of the guard must pass. SCRIPT is set by the subclasses."""

    SCRIPT: Path

    def test_own_files_allowed(self) -> None:
        for path in ALLOWED:
            with self.subTest(path=path):
                self.assertEqual(run_guard(self.SCRIPT, "jobs", path), 0)

    def test_other_files_blocked(self) -> None:
        for path in BLOCKED:
            with self.subTest(path=path):
                self.assertEqual(run_guard(self.SCRIPT, "jobs", path), 2)

    def test_file_outside_repo_blocked(self) -> None:
        outside = json.dumps({"tool_input": {"file_path": str(ROOT.parent / "elsewhere.txt")}})
        self.assertEqual(run_guard(self.SCRIPT, "jobs", None, raw_input=outside), 2)

    def test_no_path_blocked(self) -> None:
        self.assertEqual(run_guard(self.SCRIPT, "jobs", None), 2)

    def test_unreadable_input_blocked(self) -> None:
        self.assertEqual(run_guard(self.SCRIPT, "jobs", None, raw_input="not json"), 2)

    def test_lead_session_not_limited(self) -> None:
        for path in ("modules/people/MODULE.md", "docs/CONTRACTS.md"):
            with self.subTest(path=path):
                self.assertEqual(run_guard(self.SCRIPT, "", path), 0)


class LiveGuardTest(GuardCases, unittest.TestCase):
    SCRIPT = LIVE


class TemplateGuardTest(GuardCases, unittest.TestCase):
    SCRIPT = TEMPLATE


class CopiesMatchTest(unittest.TestCase):
    def test_live_guard_matches_template(self) -> None:
        """setup.ps1 copies the template to .claude/; a stale live copy is the bug this catches."""
        self.assertEqual(LIVE.read_bytes(), TEMPLATE.read_bytes())


if __name__ == "__main__":
    unittest.main()
