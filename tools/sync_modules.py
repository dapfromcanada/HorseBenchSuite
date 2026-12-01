"""Copy each module's database files to where the Supabase tools expect them.

Each module keeps its own database files inside its folder:
    modules/<module>/db/migrations/<timestamp>_<what>.sql
    modules/<module>/db/tests/<what>.sql

The Supabase command line only reads one folder of each, so this script copies them to:
    supabase/migrations/<timestamp>_<module>_<what>.sql
    supabase/tests/<module>_<what>.sql

Those copies are GENERATED. Never edit them; edit the module's own file and run this again.
Why: modules stay self-contained (one folder each) and the Supabase tools still work.

    python tools/sync_modules.py          copy anything new or changed
    python tools/sync_modules.py --check  only report; fail if the copies are out of date

It never deletes. A copy with no module file behind it is reported, for a person to look at.
Exit codes follow CONTRACTS.md: 0 pass, 2 fail (out of date or a bad name), 3 could not run.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIGRATION_NAME = re.compile(r"^(\d{8,14})_([a-z0-9_]+)\.sql$")
TEST_NAME = re.compile(r"^([a-z0-9_]+)\.sql$")


def expected_copies() -> tuple[dict[Path, Path], list[str]]:
    """Map each generated copy to the module file it comes from; also return naming problems."""
    copies: dict[Path, Path] = {}
    problems: list[str] = []
    for module_dir in sorted((ROOT / "modules").iterdir()):
        if not module_dir.is_dir():
            continue
        module = module_dir.name
        for src in sorted((module_dir / "db" / "migrations").glob("*.sql")):
            match = MIGRATION_NAME.match(src.name)
            if not match:
                problems.append(f"{src.relative_to(ROOT)}: name must be <timestamp>_<what>.sql")
                continue
            stamp, what = match.groups()
            copies[ROOT / "supabase" / "migrations" / f"{stamp}_{module}_{what}.sql"] = src
        for src in sorted((module_dir / "db" / "tests").glob("*.sql")):
            if not TEST_NAME.match(src.name):
                problems.append(f"{src.relative_to(ROOT)}: name must be lowercase <what>.sql")
                continue
            copies[ROOT / "supabase" / "tests" / f"{module}_{src.name}"] = src
    # Two modules must never produce migrations with the same timestamp: the order would be a guess.
    stamps: dict[str, Path] = {}
    for target in copies:
        if target.parent.name == "migrations":
            stamp = target.name.split("_", 1)[0]
            if stamp in stamps:
                problems.append(f"timestamp {stamp} used twice: {stamps[stamp].name} and {target.name}")
            stamps[stamp] = target
    return copies, problems


def main(argv: list[str]) -> int:
    check_only = "--check" in argv
    try:
        copies, problems = expected_copies()
    except OSError as err:
        print(f"sync_modules: could not run: {err}", file=sys.stderr)
        return 3

    stale = [t for t, s in copies.items() if not t.exists() or t.read_bytes() != s.read_bytes()]
    known = set(copies)
    orphans = [
        p for folder in ("migrations", "tests")
        for p in sorted((ROOT / "supabase" / folder).glob("*.sql")) if p not in known
    ]

    if not check_only:
        for target in stale:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(copies[target].read_bytes())
            print(f"copied: {target.relative_to(ROOT)}")
        stale = []

    for p in problems:
        print(f"problem: {p}", file=sys.stderr)
    for t in stale:
        print(f"out of date: {t.relative_to(ROOT)} (run: python tools/sync_modules.py)", file=sys.stderr)
    for o in orphans:
        print(f"no module file behind: {o.relative_to(ROOT)} (check it; this script never deletes)",
              file=sys.stderr)

    if problems or stale or orphans:
        return 2
    print("sync_modules: supabase/ matches the modules.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
