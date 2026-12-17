"""Commit check: a module's new migration sets the module's version (outside audit C9, 2026-12-12).

docs/CONTRACTS.md section 2: each module's version in module_versions is bumped by its
migrations, so a hosted database can say what it runs (go-live, B6). The audit found five modules
had added migrations without moving their version. From now on, a commit that adds a migration
under modules/<module>/db/migrations/ must also set that module's version (an update of, or
insert into, module_versions) in one of the migrations it adds for that module.

Escape: "[no-version: <reason>]" in the message (a real word, 3 letters or more), for a migration
that really changes nothing a version should show. backoffice has no version row (its database
part is the directory). A merge or revert Git itself is making is skipped, as in
check_commit_message.py. Renamed or edited migrations need nothing.

Runs as a Git commit-msg hook (see .githooks/commit-msg).
Exit codes follow CONTRACTS.md: 0 pass, 2 fail (commit blocked), 3 could not run.
"""

from __future__ import annotations

import re
import subprocess
import sys
from typing import Callable

from check_commit_message import git_ops as read_git_ops, skipped

MIGRATION = re.compile(r"^modules/([a-z][a-z0-9_]*)/db/migrations/[^/]+\.sql$")
SETS_VERSION = re.compile(r"\bmodule_versions\b", re.IGNORECASE)
TAG = re.compile(r"\[no-version:[^\]]*[A-Za-z]{3}[^\]]*\]", re.IGNORECASE)
NO_VERSION_ROW = {"backoffice"}


def staged_changes() -> list[tuple[str, str]]:
    out = subprocess.run(["git", "diff", "--cached", "--name-status", "-M"],
                         capture_output=True, text=True, check=True).stdout
    changes = []
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) >= 2:
            changes.append((parts[0][:1], parts[-1].replace("\\", "/")))
    return changes


def staged_text(path: str) -> str:
    return subprocess.run(["git", "show", f":{path}"], capture_output=True, text=True,
                          encoding="utf-8", check=True).stdout


def problems(message: str, changes: list[tuple[str, str]], read: Callable[[str], str] = staged_text,
             git_ops: set[str] | None = None) -> list[str]:
    """Modules that got a new migration in this commit but no version change."""
    text = "\n".join(line for line in message.splitlines() if not line.startswith("#")).strip()
    if skipped(text, git_ops) or TAG.search(text):
        return []
    added: dict[str, list[str]] = {}
    for status, path in changes:
        match = MIGRATION.match(path)
        if status == "A" and match and match.group(1) not in NO_VERSION_ROW:
            added.setdefault(match.group(1), []).append(path)
    return sorted(module for module, paths in added.items()
                  if not any(SETS_VERSION.search(read(p)) for p in paths))


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print("check_module_versions: no commit message file given", file=sys.stderr)
        return 3
    try:
        message = open(argv[1], encoding="utf-8").read()
        changes = staged_changes()
        found = problems(message, changes, staged_text, read_git_ops())
    except (OSError, subprocess.CalledProcessError) as err:
        print(f"check_module_versions: could not run: {err}", file=sys.stderr)
        return 3
    if not found:
        return 0
    print("Commit blocked: a new migration doesn't set its module's version: " + ", ".join(found) + ".",
          file=sys.stderr)
    print("Bump it in that migration (update public.module_versions ...), or say why:",
          file=sys.stderr)
    print('"[no-version: reason]". docs/CONTRACTS.md section 2; outside audit C9.', file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
