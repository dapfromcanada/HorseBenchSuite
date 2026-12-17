"""Check migration names: one timestamp per migration, real times, never older than the newest.

Supabase runs migrations in timestamp order and keys them by the 14-digit timestamp at the start
of the file name, so two migrations sharing one is a fault. That happened three times between
2026-12-12 and 2026-12-17 (ai with money, ai with customers, ...) and was found only by hand.
The go-live plan (docs/PLAN.md, Derek 2026-12-10, outside audit B6) also asks for a check that
refuses a timestamp that isn't a real YYYYMMDDHHMMSS time, or one older than the newest.

Two ways to run it:
  python tools/check_migration_names.py <commit message file>
      As a Git commit-msg hook (.githooks/commit-msg): no two module migrations in the staged tree
      share a timestamp (merges included), and each migration this commit ADDS has a real time
      newer than every migration already there (skipped for a merge or revert Git is making;
      renamed files are not new). Old odd times already in the tree (hour 30 to 70) aren't judged.
  python tools/check_migration_names.py --tree
      For run_all: the timestamp clash check on the files in the folder (a merged tree).

Exit codes follow CONTRACTS.md: 0 pass, 2 found, 3 could not run.
"""

from __future__ import annotations

import re
import subprocess
import sys
from datetime import datetime
from pathlib import Path

from check_commit_message import git_ops as read_git_ops, skipped

MIGRATION = re.compile(r"^modules/([a-z][a-z0-9_]*)/db/migrations/([^/]+\.sql)$")
STAMP = re.compile(r"^(\d{14})_")


def module_migrations(paths: list[str]) -> list[tuple[str, str, str]]:
    """(module, file name, timestamp or "") for every module migration in paths."""
    found = []
    for path in paths:
        match = MIGRATION.match(path.replace("\\", "/"))
        if match:
            stamp = STAMP.match(match.group(2))
            found.append((match.group(1), match.group(2), stamp.group(1) if stamp else ""))
    return found


def clashes(tree: list[str]) -> list[str]:
    by_stamp: dict[str, list[str]] = {}
    for module, name, stamp in module_migrations(tree):
        if stamp:
            by_stamp.setdefault(stamp, []).append(f"{module}/{name}")
    return [f"{stamp}: {', '.join(sorted(names))}" for stamp, names in sorted(by_stamp.items())
            if len(names) > 1]


def real_time(stamp: str) -> bool:
    try:
        datetime.strptime(stamp, "%Y%m%d%H%M%S")
    except ValueError:
        return False
    return True


def new_problems(added: list[str], tree: list[str]) -> list[str]:
    """Problems with the migrations this commit adds, against the rest of the tree."""
    added_set = {p.replace("\\", "/") for p in added}
    others = [(s, f"{m}/{n}") for m, n, s in module_migrations([p for p in tree if p.replace("\\", "/") not in added_set]) if s]
    newest = max(others) if others else None
    found = []
    for module, name, stamp in module_migrations(sorted(added_set)):
        label = f"{module}/{name}"
        if not stamp:
            found.append(f"{label}: the name must start with 14 digits and _")
        elif not real_time(stamp):
            found.append(f"{label}: {stamp} is not a real date and time")
        elif newest and stamp <= newest[0]:
            found.append(f"{label}: older than the newest migration ({newest[0]}, {newest[1]}); use a later time")
    return found


def problems(message: str, changes: list[tuple[str, str]], tree: list[str],
             git_ops: set[str] | None = None) -> list[str]:
    found = [f"two migrations share a timestamp: {c}" for c in clashes(tree)]
    text = "\n".join(line for line in message.splitlines() if not line.startswith("#")).strip()
    if not skipped(text, git_ops):
        found += new_problems([p for s, p in changes if s == "A"], tree)
    return found


def staged() -> tuple[list[tuple[str, str]], list[str]]:
    out = subprocess.run(["git", "diff", "--cached", "--name-status", "-M"],
                         capture_output=True, text=True, check=True).stdout
    changes = []
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) >= 2:
            changes.append((parts[0][:1], parts[-1].replace("\\", "/")))
    tree = subprocess.run(["git", "ls-files", "modules"], capture_output=True, text=True,
                          check=True).stdout.splitlines()
    return changes, tree


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print("check_migration_names: give a commit message file or --tree", file=sys.stderr)
        return 3
    try:
        if argv[1] == "--tree":
            root = Path(__file__).resolve().parents[1]
            tree = [p.relative_to(root).as_posix() for p in root.glob("modules/*/db/migrations/*.sql")]
            found = [f"two migrations share a timestamp: {c}" for c in clashes(tree)]
        else:
            message = open(argv[1], encoding="utf-8").read()
            changes, tree = staged()
            found = problems(message, changes, tree, read_git_ops())
    except (OSError, subprocess.CalledProcessError) as err:
        print(f"check_migration_names: could not run: {err}", file=sys.stderr)
        return 3
    if not found:
        if argv[1] == "--tree":
            print(f"check_migration_names: {len(tree)} module migrations, no shared timestamps.")
        return 0
    print("Commit blocked: migration names:" if argv[1] != "--tree" else "check_migration_names:",
          file=sys.stderr)
    for line in found:
        print(f"  - {line}", file=sys.stderr)
    print("Rename your own new migration (git mv) to a later, real YYYYMMDDHHMMSS time; never rename "
          "another module's or a migration already on main.", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
