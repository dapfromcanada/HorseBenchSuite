"""Claude Code hook: a module session can only edit its own module's files.

Runs before every Edit or Write (see .claude/settings.json). If the session was started for
one module (tools/session.sh <module>, which sets OPS_MODULE), edits outside that module are
blocked with a message telling the agent to open a request instead. A lead session (no
OPS_MODULE) can edit anything.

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


def allowed_patterns(module: str) -> list[re.Pattern[str]]:
    """Paths a session for this module may edit, relative to the repo root."""
    m = re.escape(module)
    return [
        re.compile(rf"^modules/{m}/"),
        re.compile(rf"^apps/web/src/modules/{m}/"),
        re.compile(rf"^services/{m}/"),
        re.compile(rf"^firmware/{m}/"),
        re.compile(rf"^supabase/migrations/\d+_{m}_[^/]+\.sql$"),
        re.compile(rf"^supabase/tests/{m}_[^/]+\.sql$"),
        re.compile(r"^packages/db-types/database\.ts$"),  # regenerated after a migration
        re.compile(r"^docs/DEPENDENCIES\.md$"),  # new tables and readers are recorded here
    ]


def relative_path(file_path: str, root: str) -> str | None:
    """The file's path relative to the repo root, with forward slashes; None if outside it."""
    try:
        rel = Path(file_path).resolve().relative_to(Path(root).resolve())
    except ValueError:
        return None
    return rel.as_posix()


def main() -> int:
    module = os.environ.get("OPS_MODULE", "").strip()
    if not module:
        return 0  # lead session: no limit
    try:
        event = json.load(sys.stdin)
    except json.JSONDecodeError:
        print("module_guard: could not read the hook input", file=sys.stderr)
        return 2  # fail closed: a guard that can't read its input blocks
    file_path = (event.get("tool_input") or {}).get("file_path", "")
    root = os.environ.get("CLAUDE_PROJECT_DIR") or event.get("cwd") or os.getcwd()
    rel = relative_path(file_path, root) if file_path else None
    if rel is not None and any(p.match(rel) for p in allowed_patterns(module)):
        return 0
    shown = rel or file_path or "(no path)"
    print(
        f"Blocked: this is the '{module}' session and {shown} is not one of its files. "
        f"If another module needs a change, open a GitHub issue with the Request template "
        f"(label to:<module>), or ask Derek to do it in the lead session.",
        file=sys.stderr,
    )
    return 2


if __name__ == "__main__":
    sys.exit(main())
