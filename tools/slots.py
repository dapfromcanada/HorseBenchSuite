"""Test slots: up to four private local databases, so full test runs don't queue behind one lock.

Derek, 2026-12-12: three test slots, not one per agent (memory); 2026-12-23: a fourth. The main folder's own database
(project "HorseBenchSuite", ports 543xx) is not a slot: it stays for Derek and the overseer.

A slot N (1, 2, 3, 4) lives in <main folder>/.slots/slotN/supabase/ (gitignored). It is always a
copy of the running folder's supabase/ (migrations, tests, seed, functions), with config.jsonc
changed so the slot's stack has its own name and ports:

    project_id        "HBS_slotN"
    every port        moved by port_for(): the 54xxx ones to 44xxx, 45xxx, 46xxx, 47xxx (api 54321 ->
                      44321, 45321, 46321, 47321; db, shadow, mail ...), others (the 8083 inspector) + N*1000.
                      Why below 49152: Windows hands out 49152-65535 to ordinary outgoing
                      connections, so any program can hold a port there (2026-12-13: the Claude app
                      held 56321 and slot 2 would not start).
    web app ports     3000 -> 3000 + 10*N, 3001 -> 3001 + 10*N (site_url, redirect urls)
    studio, analytics turned off (a test slot doesn't need them; saves memory)

The slot folder sits in one fixed place on purpose: the running stack mounts the Edge Functions
folder from where it was started, so every run of slot N must use the same folder.

    python tools/slots.py prepare N --from <folder>   copy and patch; print the env lines
    python tools/slots.py env N                       print the env lines only

The env lines (KEY=VALUE) are what tools read; unset means today's defaults:
    HBS_SUPABASE_WORKDIR, HBS_WEB_PORT, HBS_WEB_PORT_SELFHOSTED, HBS_MAILPIT_URL, HBS_DB_CONTAINER
Exit codes follow CONTRACTS.md: 0 pass, 2 bad input, 3 could not run.
"""

from __future__ import annotations

import re
import shutil
import sys
from pathlib import Path

def find_main(start: Path) -> Path:
    """The main folder: the nearest folder at or above start that holds mail\\. An agent copy
    (.agent-copies\\<name>\\) runs its own copy of this script, but every slot must live in the
    main folder, in one fixed place (found 2026-12-12: a slot built inside a copy)."""
    for folder in (start, *start.parents):
        if (folder / "mail").is_dir():
            return folder
    return start


MAIN = find_main(Path(__file__).resolve().parent.parent)
SLOTS = (1, 2, 3, 4)
COPY_DIRS = ("migrations", "tests", "seed", "functions")


def slot_dir(n: int, main: Path = MAIN) -> Path:
    return main / ".slots" / f"slot{n}"


DYNAMIC_FIRST = 49152  # Windows' first port for ordinary outgoing connections


def port_for(port: int, n: int) -> int:
    """Slot n's copy of a main-stack port. 54xxx -> 44xxx/45xxx/46xxx; other ports + n*1000."""
    if 54000 <= port < 55000:
        return port - 10000 + (n - 1) * 1000
    return port + 1000 * n


def env_lines(n: int, main: Path = MAIN) -> dict[str, str]:
    return {
        "HBS_SUPABASE_WORKDIR": str(slot_dir(n, main)),
        "HBS_WEB_PORT": str(3000 + 10 * n),
        "HBS_WEB_PORT_SELFHOSTED": str(3001 + 10 * n),
        "HBS_MAILPIT_URL": f"http://127.0.0.1:{port_for(54324, n)}",
        "HBS_DB_CONTAINER": f"supabase_db_HBS_slot{n}",
    }


def patch_config(text: str, n: int) -> str:
    """config.jsonc for slot n. Text edits, so the comments stay as they are."""
    out, count = re.subn(r'("project_id"\s*:\s*)"[^"]*"', rf'\g<1>"HBS_slot{n}"', text, count=1)
    if count != 1:
        raise ValueError("config.jsonc has no project_id")

    def bump(m: re.Match[str]) -> str:
        moved = port_for(int(m.group(2)), n)
        if moved >= DYNAMIC_FIRST:
            raise ValueError(f"slot {n} port {moved} is in Windows' dynamic range")
        return f"{m.group(1)}{moved}"

    # Every live "...port": number (commented lines start with // and are left alone).
    out = re.sub(r'(?m)^(\s*"\w*port"\s*:\s*)(\d+)', bump, out)
    # The web app: site_url moves to the slot's port; the redirect list gains the slot's two ports
    # and keeps 3000/3001, so tests that only name 3000 as a link target (no server) still pass.
    out, count = re.subn(r'("site_url"\s*:\s*"http://127\.0\.0\.1:)3000"', rf'\g<1>{3000 + 10 * n}"', out)
    if count != 1:
        raise ValueError("config.jsonc has no site_url on 127.0.0.1:3000")
    extra = f'"http://127.0.0.1:{3000 + 10 * n}/**", "http://127.0.0.1:{3001 + 10 * n}/**", '
    out, count = re.subn(r'("additional_redirect_urls"\s*:\s*\[)', rf"\g<1>{extra}", out)
    if count != 1:
        raise ValueError("config.jsonc has no additional_redirect_urls")
    # Studio and analytics off: the top-level blocks only (two-space indent; storage has its own
    # "analytics" block), whose first line is "enabled".
    for block in ("studio", "analytics"):
        pattern = rf'(?m)^(  "{block}"\s*:\s*\{{\s*"enabled"\s*:\s*)true'
        out = re.sub(pattern, r"\g<1>false", out, count=1)
    return out


def prepare(n: int, source: Path, main: Path = MAIN) -> Path:
    src = source / "supabase"
    if not (src / "config.jsonc").is_file():
        raise FileNotFoundError(f"{src / 'config.jsonc'} not found")
    dest = slot_dir(n, main) / "supabase"
    dest.mkdir(parents=True, exist_ok=True)
    for name in COPY_DIRS:
        if (dest / name).exists():
            shutil.rmtree(dest / name)
        if (src / name).is_dir():
            shutil.copytree(src / name, dest / name)
    config = (src / "config.jsonc").read_text(encoding="utf-8")
    (dest / "config.jsonc").write_text(patch_config(config, n), encoding="utf-8", newline="")
    return dest


def main(argv: list[str]) -> int:
    if len(argv) < 3 or argv[1] not in ("prepare", "env") or not argv[2].isdigit() \
            or int(argv[2]) not in SLOTS:
        print("usage: slots.py prepare N --from <folder> | slots.py env N   (N = 1, 2 or 3)",
              file=sys.stderr)
        return 2
    n = int(argv[2])
    if argv[1] == "prepare":
        if len(argv) != 5 or argv[3] != "--from":
            print("usage: slots.py prepare N --from <folder>", file=sys.stderr)
            return 2
        try:
            prepare(n, Path(argv[4]).resolve())
        except (OSError, ValueError) as err:
            print(f"slots: could not prepare slot {n}: {err}", file=sys.stderr)
            return 3
    for key, value in env_lines(n).items():
        print(f"{key}={value}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
