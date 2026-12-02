"""Copy each module's database files and Edge Functions to where the Supabase tools expect them.

Each module keeps its own files inside its folder:
    modules/<module>/db/migrations/<timestamp>_<what>.sql
    modules/<module>/db/tests/<what>.sql
    modules/<module>/functions/<name>/...        (Supabase Edge Functions, every file)

The Supabase command line only reads one folder of each, so this script copies them to:
    supabase/migrations/<timestamp>_<module>_<what>.sql
    supabase/tests/<module>_<what>.sql
    supabase/functions/<name>/...

Those copies are GENERATED. Never edit them; edit the module's own file and run this again.
Why: modules stay self-contained (one folder each) and the Supabase tools still work.
Edge Functions keep their own name (the Supabase tools call them by folder name), so two
modules may never use the same function name.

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
FUNCTION_NAME = re.compile(r"^[a-z0-9][a-z0-9_-]*$")
SKIP = {".gitkeep", ".DS_Store"}


def expected_copies(root: Path = ROOT) -> tuple[dict[Path, Path], list[str]]:
    """Map each generated copy to the module file it comes from; also return naming problems."""
    copies: dict[Path, Path] = {}
    problems: list[str] = []
    function_owner: dict[str, str] = {}
    for module_dir in sorted((root / "modules").iterdir()):
        if not module_dir.is_dir():
            continue
        module = module_dir.name
        for src in sorted((module_dir / "db" / "migrations").glob("*.sql")):
            match = MIGRATION_NAME.match(src.name)
            if not match:
                problems.append(f"{src.relative_to(root)}: name must be <timestamp>_<what>.sql")
                continue
            stamp, what = match.groups()
            copies[root / "supabase" / "migrations" / f"{stamp}_{module}_{what}.sql"] = src
        for src in sorted((module_dir / "db" / "tests").glob("*.sql")):
            if not TEST_NAME.match(src.name):
                problems.append(f"{src.relative_to(root)}: name must be lowercase <what>.sql")
                continue
            copies[root / "supabase" / "tests" / f"{module}_{src.name}"] = src
        functions = module_dir / "functions"
        if functions.is_dir():
            for fn_dir in sorted(p for p in functions.iterdir() if p.is_dir()):
                name = fn_dir.name
                if not FUNCTION_NAME.match(name):
                    problems.append(f"{fn_dir.relative_to(root)}: function name must be "
                                    "lowercase letters, digits, - or _")
                    continue
                if name in function_owner:
                    problems.append(f"Edge Function {name!r} is in both {function_owner[name]} "
                                    f"and {module}: names must be unique")
                    continue
                function_owner[name] = module
                for src in sorted(fn_dir.rglob("*")):
                    if src.is_file() and src.name not in SKIP:
                        rel = src.relative_to(fn_dir)
                        copies[root / "supabase" / "functions" / name / rel] = src
    # Two modules must never produce migrations with the same timestamp: the order would be a guess.
    stamps: dict[str, Path] = {}
    for target in copies:
        if target.parent.name == "migrations" and target.parent.parent.name == "supabase":
            stamp = target.name.split("_", 1)[0]
            if stamp in stamps:
                problems.append(f"timestamp {stamp} used twice: {stamps[stamp].name} and {target.name}")
            stamps[stamp] = target
    return copies, problems


def generated_files(root: Path) -> list[Path]:
    """Every file now in the generated folders."""
    found = [p for folder in ("migrations", "tests")
             for p in sorted((root / "supabase" / folder).glob("*.sql"))]
    functions = root / "supabase" / "functions"
    if functions.is_dir():
        found += [p for p in sorted(functions.rglob("*")) if p.is_file() and p.name not in SKIP]
    return found


def main(argv: list[str], root: Path = ROOT) -> int:
    check_only = "--check" in argv
    try:
        copies, problems = expected_copies(root)
        stale = [t for t, s in copies.items() if not t.exists() or t.read_bytes() != s.read_bytes()]
        known = set(copies)
        orphans = [p for p in generated_files(root) if p not in known]

        if not check_only:
            for target in stale:
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(copies[target].read_bytes())
                print(f"copied: {target.relative_to(root).as_posix()}")
            stale = []
    except OSError as err:
        print(f"sync_modules: could not run: {err}", file=sys.stderr)
        return 3

    for p in problems:
        print(f"problem: {p}", file=sys.stderr)
    for t in stale:
        print(f"out of date: {t.relative_to(root).as_posix()} (run: python tools/sync_modules.py)",
              file=sys.stderr)
    for o in orphans:
        print(f"no module file behind: {o.relative_to(root).as_posix()} (check it; this script "
              "never deletes)", file=sys.stderr)

    if problems or stale or orphans:
        return 2
    print("sync_modules: supabase/ matches the modules.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
