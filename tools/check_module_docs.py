"""Commit check: a module's code can't change without its MODULE.md changing too.

Runs as a Git commit-msg hook (see .githooks/commit-msg). It looks at the files staged for
this commit, works out which modules they belong to, and blocks the commit if any of those
modules' MODULE.md files is not also staged. Why: the old pipeline's docs drifted because
updating them depended on memory. This makes it automatic.

Not counted as code: a module's tests, its SPEC.md and its CLAUDE.md (see NOT_CODE). Files
outside modules/ never count. So test-only and oversight-only commits need nothing.

Escape hatch: put "[no-doc: <reason>]" in the commit message when a code change really doesn't
affect what MODULE.md says (a typo fix). The reason stays in Git history.

Exit codes follow CONTRACTS.md: 0 pass, 2 fail (commit blocked), 3 could not run.
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import PurePosixPath

# Where a module's code can live. Each pattern captures the module name.
# Everything a module owns lives in its own folder. Generated copies in supabase/ don't count:
# the module's own file in modules/<name>/db/ changes in the same commit and is what counts.
MODULE_PATTERNS = [
    re.compile(r"^modules/([^/]+)/"),
]
# The reason needs a real word, 3 letters or more: "[no-doc: ]" doesn't count (outside audit C7).
NO_DOC = re.compile(r"\[no-doc:[^\]]*[A-Za-z]{3}[^\]]*\]", re.IGNORECASE)
# Not the module's code (Derek, 2026-12-10, outside audit B5): its tests (db/tests/, tests/, any
# tests/ folder below), its SPEC.md (the plan, changed only on Derek's decision) and its
# CLAUDE.md. A commit touching only these needs no MODULE.md change and no [no-doc] tag.
NOT_CODE = re.compile(r"^modules/[^/]+/(?:SPEC\.md$|CLAUDE\.md$|(?:.*/)?tests/)")


def staged_files() -> list[str]:
    """Return the paths staged for this commit, with forward slashes."""
    out = subprocess.run(
        ["git", "diff", "--cached", "--name-only", "--diff-filter=ACMRD"],
        capture_output=True, text=True, check=True,
    ).stdout
    return [str(PurePosixPath(line.strip().replace("\\", "/"))) for line in out.splitlines() if line.strip()]


def modules_touched(files: list[str]) -> set[str]:
    """Modules whose code changed. A change to MODULE.md alone doesn't count as code."""
    found: set[str] = set()
    for path in files:
        if path.endswith("/MODULE.md") or NOT_CODE.match(path):
            continue
        for pattern in MODULE_PATTERNS:
            match = pattern.match(path)
            if match:
                found.add(match.group(1))
                break
    return found


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print("check_module_docs: no commit message file given", file=sys.stderr)
        return 3
    try:
        message = open(argv[1], encoding="utf-8").read()
        files = staged_files()
    except (OSError, subprocess.CalledProcessError) as err:
        print(f"check_module_docs: could not run: {err}", file=sys.stderr)
        return 3

    if NO_DOC.search(message):
        return 0

    missing = sorted(
        module for module in modules_touched(files)
        if f"modules/{module}/MODULE.md" not in files
    )
    if not missing:
        return 0

    print("Commit blocked: code changed but MODULE.md was not updated for:", file=sys.stderr)
    for module in missing:
        print(f"  - {module}  (update modules/{module}/MODULE.md)", file=sys.stderr)
    print('If no doc change is needed, add "[no-doc: reason]" to the commit message.', file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
