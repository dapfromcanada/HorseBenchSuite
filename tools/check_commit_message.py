"""Commit check: every commit message carries a Why and a Tested line.

The commit is the detailed memory of each change; MODULE.md keeps only the current picture
and a one-line entry. So the message must say why the change was made and how it was tested.

Required format (subject line first, then these sections; "Why:" and "Tested:" are enforced):

    Short subject line

    Why: what was wrong or needed, with a real example
    What changed: the main changes
    Tested: what was run and the result ("42 passed, 0 failed")
    Still open: anything left to do (optional)

A merge or revert is skipped only while Git is making it (MERGE_HEAD or REVERT_HEAD in the Git
folder); a normal commit whose subject merely starts with "Merge " or "Revert " is checked, and
fixup! and squash! are always checked (outside audit C7, 2026-12-12).
Exit codes follow CONTRACTS.md: 0 pass, 2 fail (commit blocked), 3 could not run.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys

SKIP = re.compile(r"^(Merge |Revert |fixup! |squash! )")
# The subject that may skip, and the file Git keeps while it makes that commit.
SKIP_WHEN = {"Merge ": "MERGE_HEAD", "Revert ": "REVERT_HEAD"}


def git_ops(cwd: str | None = None) -> set[str]:
    """Which of MERGE_HEAD and REVERT_HEAD exist in the Git folder right now."""
    found = set()
    for name in SKIP_WHEN.values():
        path = subprocess.run(
            ["git", "rev-parse", "--git-path", name], cwd=cwd, capture_output=True, text=True, check=True
        ).stdout.strip()
        if not os.path.isabs(path) and cwd:
            path = os.path.join(cwd, path)
        if os.path.exists(path):
            found.add(name)
    return found


def skipped(text: str, ops: set[str] | None) -> bool:
    """True when this commit is a merge or revert Git itself is making.

    ops is what git_ops() found. None (the caller didn't say) keeps the old rule, subject only;
    the hook always passes the real state."""
    if not SKIP.match(text):
        return False
    if ops is None:
        return True
    return any(text.startswith(subject) and head in ops for subject, head in SKIP_WHEN.items())
# Text must follow on the same line: [ \t]* (not \s*), so an empty "Why:" can't borrow the next
# line's words (outside audit B1, 2026-12-10).
REQUIRED = {
    "Why:": re.compile(r"^[ \t]*Why:[ \t]*\S", re.MULTILINE | re.IGNORECASE),
    "Tested:": re.compile(r"^[ \t]*Tested:[ \t]*\S", re.MULTILINE | re.IGNORECASE),
}


def problems(message: str, git_ops: set[str] | None = None) -> list[str]:
    """Return what's missing from the message; empty means it passes."""
    # Git leaves comment lines (starting with #) in the file; they are not part of the message.
    text = "\n".join(line for line in message.splitlines() if not line.startswith("#")).strip()
    if not text:
        return ["the message is empty"]
    if skipped(text, git_ops):
        return []
    return [f'a "{name}" line' for name, pattern in REQUIRED.items() if not pattern.search(text)]


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print("check_commit_message: no commit message file given", file=sys.stderr)
        return 3
    try:
        message = open(argv[1], encoding="utf-8").read()
        ops = git_ops()
    except (OSError, subprocess.CalledProcessError) as err:
        print(f"check_commit_message: could not run: {err}", file=sys.stderr)
        return 3
    missing = problems(message, ops)
    if not missing:
        return 0
    print("Commit blocked: the message needs " + " and ".join(missing) + ".", file=sys.stderr)
    print("Format: subject line, blank line, then Why: / What changed: / Tested: / Still open:",
          file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
