"""Claude Code hook: a module session can only edit its own module's files.

Runs before every Edit, Write, MultiEdit or NotebookEdit (see .claude/settings.json).

Which session is this? In order:
  1. A marker file called `.hbs-module` at the root of the folder the session was opened in,
     holding one word: a module name (e.g. `jobs`), `shell` (the app shell agent) or `overseer`.
     This works from the Claude Code desktop app (Code tab), where no launcher script sets
     anything. The file is gitignored, so each folder keeps its own: each agent works in its own
     copy of the repo (a git worktree) inside the main folder, e.g.
     E:\\HorseBenchSuite\\.agent-copies\\foundation.
  2. Otherwise the OPS_MODULE environment variable (set by tools/session.sh or session.ps1).
  3. Neither: in the main folder (the one holding the real .git folder) the session is the
     overseer (oversight/LEAD.md) and has no limit. In an agent copy it is blocked: a copy that
     lost its marker must not get the overseer's freedom (outside audit B4, 2026-12-10).

A module session may not edit its own SPEC.md: the plan changes only when Derek decides, and
the overseer writes it (outside audit B4). Nor its own CLAUDE.md, its rules (outside audit C8).

Every session may also write in the shared mailbox, `mail/` in the main folder (the folder that
holds the real .git), wherever the session itself was opened. That is how sessions pass notes.

When in doubt it blocks: a marker it can't read, a marker that isn't one known module name, or
a marker and OPS_MODULE that disagree all block every edit, with a message saying why.

Why: "one owner per table" was only a rule in the old pipeline, and rules get broken under
pressure. This makes the boundary a tool, not a request.

Limit: this covers Claude's Edit and Write tools. A shell command can still write files, so the
commit checks and code review remain the backstop.
"""

from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

MARKER = ".hbs-module"
MODULE_NAME = re.compile(r"^[a-z0-9_]+$")
SHELL = "shell"
OVERSEER = "overseer"

# What the shell agent may edit: the app shell, the fake test shop, the known-answer test, the
# generated types, the dependency list and the seed tools with their tests.
SHELL_PATTERNS = [
    re.compile(r"^apps/web/"),
    re.compile(r"^supabase/seed/"),
    re.compile(r"^tests/known_answer/"),
    re.compile(r"^packages/db-types/database\.ts$"),
    re.compile(r"^docs/DEPENDENCIES\.md$"),
    re.compile(r"^tools/(check_seed|make_seed_data_sql|seed_photo_files|set_test_passwords|set_local_directory)\.py$"),
    re.compile(r"^tests/tools/test_(seed_tools|make_seed_data_sql|local_directory|known_answer)\.py$"),
]


class GuardError(Exception):
    """Something is wrong with the session's module setting; every edit is blocked."""


def allowed_patterns(module: str) -> list[re.Pattern[str]]:
    """Paths a session for this module may edit, relative to the repo root."""
    if module == SHELL:
        return SHELL_PATTERNS
    m = re.escape(module)
    return [
        re.compile(rf"^modules/{m}/"),  # everything the module owns lives here
        # supabase/ is not listed on purpose: its files are generated copies, never edited.
        # tools/sync_modules.py writes them itself and does not go through this guard.
        re.compile(r"^packages/db-types/database\.ts$"),  # regenerated after a migration
        re.compile(r"^docs/DEPENDENCIES\.md$"),  # new tables and readers are recorded here
    ]


def find_root(start: str) -> Path:
    """The folder the session was opened in: the nearest folder at or above `start` holding
    .git (a folder in the main checkout, a file in a git worktree). `start` if none is found."""
    here = Path(start).resolve()
    for folder in (here, *here.parents):
        if (folder / ".git").exists():
            return folder
    return here


def main_folder(root: Path) -> Path | None:
    """The main folder: the one holding the real .git folder. For an agent copy (a git worktree,
    whose .git is a file pointing into the main .git), follow that pointer. None if unsure."""
    dot_git = root / ".git"
    if dot_git.is_dir():
        return root
    try:
        line = dot_git.read_text(encoding="utf-8").strip()
        if not line.startswith("gitdir:"):
            return None
        gitdir = Path(line[len("gitdir:"):].strip())
        if not gitdir.is_absolute():
            gitdir = root / gitdir
        common = (gitdir / (gitdir / "commondir").read_text(encoding="utf-8").strip()).resolve()
    except (OSError, UnicodeDecodeError):
        return None
    if common.name != ".git" or not common.is_dir():
        return None
    return common.parent


def in_mailbox(file_path: str, root: Path) -> bool:
    """True if the file is inside the shared mailbox, <main folder>/mail/."""
    main = main_folder(root)
    if main is None:
        return False
    try:
        Path(file_path).resolve().relative_to((main / "mail").resolve())
    except ValueError:
        return False
    return True


def read_marker(root: Path) -> str | None:
    """The module named in the marker file, or None if there is no marker file."""
    marker = root / MARKER
    if not marker.exists():
        return None
    try:
        # utf-8-sig: PowerShell's Out-File adds a byte-order mark; it is not part of the name.
        text = marker.read_text(encoding="utf-8-sig").strip()
    except (OSError, UnicodeDecodeError) as err:
        raise GuardError(f"could not read {MARKER}: {err}") from err
    if not MODULE_NAME.match(text):
        raise GuardError(f"{MARKER} must hold one module name, like 'jobs'; it holds {text!r}")
    return text


def blocked_for_module(rel: str, module: str) -> bool:
    """Files a module session may not edit even inside its own folder: its SPEC.md (the plan,
    outside audit B4) and its CLAUDE.md (its own rules, outside audit C8). Compared without case:
    Windows opens modules/jobs/claude.md as CLAUDE.md."""
    if module == SHELL:
        return False
    own = {f"modules/{module}/spec.md", f"modules/{module}/claude.md"}
    return rel.casefold() in own


def session_module(root: Path) -> str:
    """The module (or `shell`) this session is limited to; empty for the overseer."""
    marked = read_marker(root)
    env = os.environ.get("OPS_MODULE", "").strip()
    if marked and env and marked != env:
        raise GuardError(f"{MARKER} says '{marked}' but OPS_MODULE says '{env}'; fix one of them")
    module = marked or env
    if module == OVERSEER:
        return ""
    if not module:
        if (root / ".git").is_dir():
            return ""  # the main folder: the overseer
        raise GuardError(
            f"this agent copy has no {MARKER}; write the module name (or 'shell') into "
            f"{root / MARKER}, or ask the overseer"
        )
    if module == SHELL:
        return SHELL
    if not (root / "modules" / module / "MODULE.md").is_file():
        raise GuardError(f"there is no module called '{module}' (modules/{module}/MODULE.md is missing)")
    return module


def relative_path(file_path: str, root: Path) -> str | None:
    """The file's path relative to the repo root, with forward slashes; None if outside it."""
    try:
        rel = Path(file_path).resolve().relative_to(root.resolve())
    except ValueError:
        return None
    return rel.as_posix()


def main() -> int:
    try:
        event = json.load(sys.stdin)
        if not isinstance(event, dict):
            raise ValueError("not an object")
    except ValueError:
        event = None
    start = os.environ.get("CLAUDE_PROJECT_DIR") or (event or {}).get("cwd") or os.getcwd()
    root = find_root(start)

    try:
        module = session_module(root)
    except GuardError as err:
        print(f"Blocked: the module guard can't tell which module this session is for: {err}.",
              file=sys.stderr)
        return 2
    if not module:
        return 0  # the overseer: no limit
    if event is None:
        print("module_guard: could not read the hook input", file=sys.stderr)
        return 2  # fail closed: a guard that can't read its input blocks

    tool_input = event.get("tool_input") or {}
    file_path = tool_input.get("file_path") or tool_input.get("notebook_path") or ""
    if file_path and in_mailbox(file_path, root):
        return 0  # the shared mailbox: every session may leave notes there
    rel = relative_path(file_path, root) if file_path else None
    if rel is not None and blocked_for_module(rel, module):
        print(
            f"Blocked: {rel} is the plan or the rules for '{module}'. It changes only when Derek decides, and "
            f"the overseer writes it. Mail the overseer (mail\\overseer\\) with what should change.",
            file=sys.stderr,
        )
        return 2
    if rel is not None and any(p.match(rel) for p in allowed_patterns(module)):
        return 0
    shown = rel or file_path or "(no path)"
    print(
        f"Blocked: this is the '{module}' session and {shown} is not one of its files. "
        f"If another module needs a change, send it a note in the shared mailbox "
        f"(mail\\<module>\\ in the main folder; see CLAUDE.md). Never ask Derek to carry it.",
        file=sys.stderr,
    )
    return 2


if __name__ == "__main__":
    sys.exit(main())
