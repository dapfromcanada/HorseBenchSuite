"""Tests for the module guard hook (.claude/hooks/module_guard.py and its template copy).

The guard is run the way Claude Code runs it: as a separate program, with the edit described
as JSON on standard input. Exit 0 lets the edit through; exit 2 blocks it.

The session's module comes from a `.hbs-module` marker file at the root of the opened folder,
or else from OPS_MODULE. Each test builds its own small fake repo in a temp folder, so a marker
file in the real repo can never change the results.

Run from the repo root:  python -m unittest discover -s tests/tools -v
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
LIVE = ROOT / ".claude" / "hooks" / "module_guard.py"
TEMPLATE = ROOT / "templates" / "dot-claude" / "hooks" / "module_guard.py"
MODULES = ["foundation", "jobs", "jobs_extra", "people"]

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
    "apps/web/src/App.tsx",  # the app shell belongs to the overseer
    "docs/CONTRACTS.md",
    "oversight/STATUS.md",
    "CLAUDE.md",
    "tools/sync_modules.py",
    ".hbs-module",  # its own marker
    ".claude/hooks/module_guard.py",  # the guard itself
    "modules/jobs/SPEC.md",  # its own plan: changes only on Derek's decision (outside audit B4)
]

# The shell session (marker "shell") may edit these (outside audit B4, 2026-12-10).
SHELL_ALLOWED = [
    "apps/web/src/App.tsx",
    "apps/web/tests/screens.spec.ts",
    "apps/web/README.md",
    "supabase/seed/data/jobs.json",
    "tests/known_answer/run.py",
    "packages/db-types/database.ts",
    "docs/DEPENDENCIES.md",
    "tools/check_seed.py",
    "tools/make_seed_data_sql.py",
    "tools/seed_photo_files.py",
    "tools/set_test_passwords.py",
    "tools/set_local_directory.py",
    "tests/tools/test_seed_tools.py",
    "tests/tools/test_known_answer.py",
]

# ... and must be blocked from these.
SHELL_BLOCKED = [
    "modules/jobs/MODULE.md",
    "modules/jobs/ui/JobList.tsx",
    "supabase/migrations/20261201120000_jobs_jobs.sql",
    "supabase/tests/jobs_jobs.sql",
    "docs/CONTRACTS.md",
    "docs/DECISIONS.md",
    "oversight/STATUS.md",
    "CLAUDE.md",
    "tools/sync_modules.py",
    "tools/check_commit_message.py",
    "tests/tools/test_module_guard.py",
    "tests/overseer/probe_slice_k.sql",
    ".claude/hooks/module_guard.py",
    ".hbs-module",
    "apps/web/../../docs/CONTRACTS.md",
]


def make_repo(folder: Path, marker: str | bytes | None = None, git_file: bool = False) -> Path:
    """A fake repo: .git, a MODULE.md per module, and optionally a marker file.
    git_file=True makes a .git *file* pointing nowhere real (a worktree whose main repo is gone)."""
    if git_file:
        (folder / ".git").write_text(f"gitdir: {folder / 'missing' / '.git' / 'worktrees' / 'x'}\n")
    else:
        (folder / ".git").mkdir()
    for name in MODULES:
        (folder / "modules" / name).mkdir(parents=True)
        (folder / "modules" / name / "MODULE.md").write_text(f"# MODULE: {name}\n")
    if marker is not None:
        data = marker.encode("utf-8") if isinstance(marker, str) else marker
        (folder / ".hbs-module").write_bytes(data)
    return folder


def make_copy(main: Path, name: str, marker: str | None) -> Path:
    """An agent copy the way `git worktree add` makes it: main/.agent-copies/<name>/ with a .git
    file pointing at main/.git/worktrees/<name>/, which holds commondir = ../.."""
    gitdir = main / ".git" / "worktrees" / name
    gitdir.mkdir(parents=True)
    (gitdir / "commondir").write_text("../..\n")
    copy = main / ".agent-copies" / name
    copy.mkdir(parents=True)
    for module in MODULES:
        (copy / "modules" / module).mkdir(parents=True)
        (copy / "modules" / module / "MODULE.md").write_text(f"# MODULE: {module}\n")
    (copy / ".git").write_text(f"gitdir: {gitdir}\n")
    if marker is not None:
        (copy / ".hbs-module").write_text(marker)
    return copy


def run_guard(
    script: Path,
    repo: Path,
    rel_path: str | None,
    env_module: str = "",
    raw_input: str | None = None,
    project_dir: Path | None = None,
    cwd: Path | None = None,
) -> int:
    """Run the guard for one edit and return its exit code.

    project_dir is what Claude Code puts in CLAUDE_PROJECT_DIR (default: the repo root);
    pass cwd instead to test the fallback when that variable is missing."""
    env = dict(os.environ)
    env.pop("OPS_MODULE", None)
    env.pop("CLAUDE_PROJECT_DIR", None)
    if env_module:
        env["OPS_MODULE"] = env_module
    if cwd is None:
        env["CLAUDE_PROJECT_DIR"] = str(project_dir or repo)
    if raw_input is None:
        tool_input = {} if rel_path is None else {"file_path": str(repo / rel_path)}
        event: dict = {"tool_name": "Edit", "tool_input": tool_input}
        if cwd is not None:
            event["cwd"] = str(cwd)
        raw_input = json.dumps(event)
    done = subprocess.run(
        [sys.executable, str(script)], input=raw_input, env=env, capture_output=True, text=True,
        cwd=str(cwd or repo),
    )
    return done.returncode


class GuardCases:
    """The cases every copy of the guard must pass. SCRIPT is set by the subclasses."""

    SCRIPT: Path

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.base = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def repo(self, marker: str | bytes | None = None, git_file: bool = False) -> Path:
        folder = self.base / f"repo{len(list(self.base.iterdir()))}"
        folder.mkdir()
        return make_repo(folder, marker, git_file)

    def assert_jobs_session(self, repo: Path, **kwargs) -> None:
        """The session behaves as a 'jobs' session: its own files allowed, everything else blocked."""
        for path in ALLOWED:
            with self.subTest(path=path, allowed=True):
                self.assertEqual(run_guard(self.SCRIPT, repo, path, **kwargs), 0)
        for path in BLOCKED:
            with self.subTest(path=path, allowed=False):
                self.assertEqual(run_guard(self.SCRIPT, repo, path, **kwargs), 2)

    def assert_all_blocked(self, repo: Path, **kwargs) -> None:
        for path in ("modules/jobs/MODULE.md", "docs/CONTRACTS.md"):
            with self.subTest(path=path):
                self.assertEqual(run_guard(self.SCRIPT, repo, path, **kwargs), 2)

    # --- the module from OPS_MODULE (launcher scripts) ---

    def test_env_module_limits_edits(self) -> None:
        self.assert_jobs_session(self.repo(), env_module="jobs")

    # --- the module from the marker file (Code tab) ---

    def test_marker_limits_edits(self) -> None:
        self.assert_jobs_session(self.repo(marker="jobs"))

    def test_marker_with_byte_order_mark_and_newline(self) -> None:
        """What PowerShell's Out-File writes: BOM + name + CRLF."""
        self.assert_jobs_session(self.repo(marker="\ufeffjobs\r\n".encode("utf-8")))

    def test_marker_in_git_worktree_folder(self) -> None:
        """An agent copy (git worktree) has a .git file, not a folder."""
        self.assert_jobs_session(self.repo(marker="jobs", git_file=True))

    def test_agent_copy_inside_main_folder(self) -> None:
        """An agent copy lives in <main>/.agent-copies/<name>/. The session opened there is limited
        by the copy's own marker, and can't edit the main folder's files around it."""
        main = self.repo()  # the main folder: no marker, so a session opened there is the overseer
        copy = make_copy(main, "jobs", marker="jobs")
        self.assert_jobs_session(copy)
        for path in ("modules/jobs/MODULE.md", "modules/people/MODULE.md", "docs/CONTRACTS.md"):
            with self.subTest(main_folder_path=path):
                outside = json.dumps({"tool_input": {"file_path": str(main / path)}})
                self.assertEqual(run_guard(self.SCRIPT, copy, None, raw_input=outside), 2)
        # The overseer, opened in the main folder, is not limited by the copy's marker.
        self.assertEqual(run_guard(self.SCRIPT, main, "docs/CONTRACTS.md"), 0)

    # --- the shared mailbox: <main folder>/mail/ ---

    def mail_case(self, copy: Path, path: Path, **kwargs) -> int:
        raw = json.dumps({"tool_input": {"file_path": str(path)}})
        return run_guard(self.SCRIPT, copy, None, raw_input=raw, **kwargs)

    def test_module_copy_can_write_any_mailbox(self) -> None:
        main = self.repo()
        copy = make_copy(main, "jobs", marker="jobs")
        for box in ("overseer", "people", "shell", "jobs", "jobs/done"):
            with self.subTest(box=box):
                self.assertEqual(self.mail_case(copy, main / "mail" / box / "2026-12-01-jobs-x.md"), 0)

    def test_mail_tricks_blocked(self) -> None:
        main = self.repo()
        copy = make_copy(main, "jobs", marker="jobs")
        for path in (
            main / "mail" / ".." / "docs" / "CONTRACTS.md",  # climbing out of mail/
            main / "mail_extra" / "x.md",  # a name that only starts the same
            main / "mailx.md",
            copy / "mail" / "people" / "x.md",  # the copy's own mail/ is not the shared mailbox
        ):
            with self.subTest(path=str(path)):
                self.assertEqual(self.mail_case(copy, path), 2)

    def test_mail_from_module_session_in_main_folder(self) -> None:
        main = self.repo()
        self.assertEqual(run_guard(self.SCRIPT, main, "mail/overseer/x.md", env_module="jobs"), 0)

    def test_mail_blocked_when_main_folder_unknown(self) -> None:
        """A copy whose .git file points nowhere: the guard can't find the mailbox, so it blocks."""
        copy = self.repo(marker="jobs", git_file=True)
        self.assertEqual(self.mail_case(copy, copy.parent / "mail" / "overseer" / "x.md"), 2)

    def test_bad_marker_blocks_mail_too(self) -> None:
        main = self.repo()
        copy = make_copy(main, "jobs", marker="nosuch")
        self.assertEqual(self.mail_case(copy, main / "mail" / "overseer" / "x.md"), 2)

    def test_marker_found_from_subfolder_cwd(self) -> None:
        """Without CLAUDE_PROJECT_DIR, the guard looks up from cwd to the folder holding .git."""
        repo = self.repo(marker="jobs")
        self.assert_jobs_session(repo, cwd=repo / "modules" / "jobs")

    def test_marker_and_env_agree(self) -> None:
        self.assert_jobs_session(self.repo(marker="jobs"), env_module="jobs")

    def test_marker_and_env_disagree_blocks_all(self) -> None:
        self.assert_all_blocked(self.repo(marker="jobs"), env_module="people")

    def test_marker_unknown_module_blocks_all(self) -> None:
        self.assert_all_blocked(self.repo(marker="nosuch"))

    def test_env_unknown_module_blocks_all(self) -> None:
        self.assert_all_blocked(self.repo(), env_module="nosuch")

    def test_marker_empty_blocks_all(self) -> None:
        self.assert_all_blocked(self.repo(marker=""))

    def test_marker_two_words_blocks_all(self) -> None:
        self.assert_all_blocked(self.repo(marker="jobs people"))

    def test_marker_path_tricks_block_all(self) -> None:
        for bad in ("../jobs", "jobs/..", "Jobs", "modules/jobs"):
            with self.subTest(marker=bad):
                self.assert_all_blocked(self.repo(marker=bad))

    def test_marker_not_utf8_blocks_all(self) -> None:
        self.assert_all_blocked(self.repo(marker=b"\xff\xfej\x00o\x00b\x00s\x00"))

    # --- inputs ---

    def test_file_outside_repo_blocked(self) -> None:
        repo = self.repo(marker="jobs")
        outside = json.dumps({"tool_input": {"file_path": str(self.base / "elsewhere.txt")}})
        self.assertEqual(run_guard(self.SCRIPT, repo, None, raw_input=outside), 2)

    def test_no_path_blocked(self) -> None:
        self.assertEqual(run_guard(self.SCRIPT, self.repo(marker="jobs"), None), 2)

    def test_unreadable_input_blocked(self) -> None:
        for raw in ("not json", "[1, 2]"):
            with self.subTest(raw=raw):
                self.assertEqual(run_guard(self.SCRIPT, self.repo(marker="jobs"), None, raw_input=raw), 2)

    # --- the overseer ---

    def test_overseer_not_limited(self) -> None:
        """The main folder with no marker and no OPS_MODULE: the overseer, who may edit anything."""
        repo = self.repo()
        for path in ("modules/people/MODULE.md", "docs/CONTRACTS.md", "oversight/STATUS.md"):
            with self.subTest(path=path):
                self.assertEqual(run_guard(self.SCRIPT, repo, path), 0)

    def test_overseer_marker_not_limited(self) -> None:
        main = self.repo()
        copy = make_copy(main, "check", marker="overseer")
        for path in ("modules/people/MODULE.md", "docs/CONTRACTS.md"):
            with self.subTest(path=path):
                self.assertEqual(run_guard(self.SCRIPT, copy, path), 0)

    # --- outside audit B4 (2026-12-10): a missing marker in a copy fails closed ---

    def test_agent_copy_without_marker_blocks_all(self) -> None:
        main = self.repo()
        copy = make_copy(main, "lost", marker=None)
        self.assert_all_blocked(copy)
        self.assertEqual(self.mail_case(copy, main / "mail" / "overseer" / "x.md"), 2)

    def test_worktree_without_marker_blocks_all(self) -> None:
        self.assert_all_blocked(self.repo(git_file=True))

    # --- the shell session ---

    def assert_shell_session(self, repo: Path, **kwargs) -> None:
        for path in SHELL_ALLOWED:
            with self.subTest(path=path, allowed=True):
                self.assertEqual(run_guard(self.SCRIPT, repo, path, **kwargs), 0)
        for path in SHELL_BLOCKED:
            with self.subTest(path=path, allowed=False):
                self.assertEqual(run_guard(self.SCRIPT, repo, path, **kwargs), 2)

    def test_shell_marker_limits_edits(self) -> None:
        main = self.repo()
        self.assert_shell_session(make_copy(main, "shell", marker="shell"))

    def test_shell_env_limits_edits(self) -> None:
        self.assert_shell_session(self.repo(), env_module="shell")

    def test_shell_can_write_mail(self) -> None:
        main = self.repo()
        copy = make_copy(main, "shell", marker="shell")
        self.assertEqual(self.mail_case(copy, main / "mail" / "overseer" / "x.md"), 0)

    # --- other edit tools ---

    def test_notebook_path_is_checked(self) -> None:
        repo = self.repo(marker="jobs")
        for path, want in (("modules/people/x.ipynb", 2), ("modules/jobs/x.ipynb", 0)):
            with self.subTest(path=path):
                raw = json.dumps({"tool_name": "NotebookEdit", "tool_input": {"notebook_path": str(repo / path)}})
                self.assertEqual(run_guard(self.SCRIPT, repo, None, raw_input=raw), want)


class LiveGuardTest(GuardCases, unittest.TestCase):
    SCRIPT = LIVE


class TemplateGuardTest(GuardCases, unittest.TestCase):
    SCRIPT = TEMPLATE


class HookSettingsTest(unittest.TestCase):
    def test_every_edit_tool_is_guarded(self) -> None:
        """Outside audit B4: the hook ran for Edit and Write only."""
        for path in (ROOT / ".claude" / "settings.json", ROOT / "templates" / "dot-claude" / "settings.json"):
            with self.subTest(path=str(path)):
                matcher = json.loads(path.read_text(encoding="utf-8"))["hooks"]["PreToolUse"][0]["matcher"]
                for tool in ("Edit", "Write", "MultiEdit", "NotebookEdit"):
                    self.assertIn(tool, matcher.split("|"))


class CopiesMatchTest(unittest.TestCase):
    def test_live_guard_matches_template(self) -> None:
        """setup.ps1 copies the template to .claude/; a stale live copy is the bug this catches."""
        self.assertEqual(LIVE.read_bytes(), TEMPLATE.read_bytes())


class MarkerIgnoredTest(unittest.TestCase):
    def test_marker_is_gitignored(self) -> None:
        """Each folder keeps its own marker; it must never be committed."""
        done = subprocess.run(
            ["git", "check-ignore", "-q", ".hbs-module"], cwd=str(ROOT), capture_output=True
        )
        self.assertEqual(done.returncode, 0, ".hbs-module is not in .gitignore")

    def test_agent_copies_are_gitignored(self) -> None:
        """Agent copies live inside the main folder and must never be committed."""
        done = subprocess.run(
            ["git", "check-ignore", "-q", ".agent-copies/foundation/x"], cwd=str(ROOT),
            capture_output=True,
        )
        self.assertEqual(done.returncode, 0, ".agent-copies/ is not in .gitignore")

    def test_mailbox_is_gitignored(self) -> None:
        """The shared mailbox is coordination only and must never be committed."""
        done = subprocess.run(
            ["git", "check-ignore", "-q", "mail/overseer/x.md"], cwd=str(ROOT), capture_output=True
        )
        self.assertEqual(done.returncode, 0, "mail/ is not in .gitignore")


if __name__ == "__main__":
    unittest.main()
