"""Check: every tracked text file is clean UTF-8 (outside audit C10, 2026-12-12).

apps/web has its own check (apps/web/eslint-rules/check-encoding.test.js); this one covers the
whole repo: SQL, Python, Markdown, PowerShell and the rest. A file fails when it
  - starts with a byte-order mark (PowerShell 5.1's Out-File and Set-Content -Encoding utf8 add one),
  - is not UTF-8, or
  - holds garbled text: UTF-8 read as Windows-1252 and saved again (a section sign or a dash
    turned into two or three odd letters).

Allowed: the one garbled comment in an already-released inventory migration (migrations are
add-only, so it can't be edited) and its generated copy, and oversight/AUDIT_LOG.md, which quotes
garbled text when it reports it. The overseer adds an exception only with a reason.

Usage: python tools/check_encoding.py [folder]   (default: the repo this file is in)
Exit codes follow CONTRACTS.md: 0 pass, 2 found, 3 could not run.
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

TEXT = (".md", ".sql", ".py", ".ts", ".tsx", ".js", ".jsx", ".mjs", ".cjs", ".json", ".jsonc",
        ".ps1", ".sh", ".css", ".html", ".txt", ".yml", ".yaml", ".toml", ".csv")
TEXT_NAMES = ("commit-msg", ".gitignore", ".gitattributes", ".hbs-module")
# What UTF-8 looks like after a wrong read as Windows-1252 (written as escapes so this file stays
# clean): A-circumflex before the section sign, a no-break space or a middle dot; a-circumflex and
# the euro sign before dashes and quotes; A-tilde pairs from doing it twice; U+FFFD, a lost byte.
GARBLED = ("\u00c2\u00a7", "\u00c2\u00a0", "\u00c2\u00b7", "\u00e2\u20ac", "\u00c3\u201a",
           "\u00c3\u0192", "\ufffd")

ALLOWED_LINES = {
    # Released (on main since slice (k), 2026-12-09); add-only, so the comment stays.
    ("modules/inventory/db/migrations/20261209500000_inventory_phase3.sql", 819),
    ("supabase/migrations/20261209500000_inventory_inventory_phase3.sql", 819),
}
ALLOWED_GARBLED_FILES = {"oversight/AUDIT_LOG.md"}  # quotes garbled text when reporting it


def is_text(path: str) -> bool:
    name = path.rsplit("/", 1)[-1]
    return path.endswith(TEXT) or name in TEXT_NAMES


def problems(path: str, data: bytes) -> list[str]:
    found = []
    if data.startswith(b"\xef\xbb\xbf"):
        found.append(f"{path}: starts with a byte-order mark")
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError as err:
        return found + [f"{path}: not UTF-8 (byte {err.start})"]
    if path in ALLOWED_GARBLED_FILES:
        return found
    for number, line in enumerate(text.splitlines(), 1):
        if (path, number) in ALLOWED_LINES:
            continue
        if any(mark in line for mark in GARBLED):
            found.append(f"{path}:{number}: garbled text")
    return found


def tracked_files(root: Path) -> list[str]:
    out = subprocess.run(["git", "ls-files", "-z"], cwd=root, capture_output=True, check=True).stdout
    return [p for p in out.decode("utf-8").split("\0") if p]


def main(argv: list[str]) -> int:
    root = Path(argv[1]) if len(argv) > 1 else Path(__file__).resolve().parents[1]
    try:
        files = [p for p in tracked_files(root) if is_text(p)]
    except (OSError, subprocess.CalledProcessError) as err:
        print(f"check_encoding: could not run: {err}", file=sys.stderr)
        return 3
    found = []
    for path in files:
        full = root / path
        if full.is_file():
            found += problems(path, full.read_bytes())
    if not found:
        print(f"check_encoding: {len(files)} text files, all clean UTF-8.")
        return 0
    print("check_encoding: fix these (save as UTF-8 without a byte-order mark; retype garbled text):",
          file=sys.stderr)
    for line in found[:40]:
        print(f"  - {line}", file=sys.stderr)
    if len(found) > 40:
        print(f"  ... and {len(found) - 40} more", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
