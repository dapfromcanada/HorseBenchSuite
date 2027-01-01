"""Read an uploaded manual: PDF bytes in, one text per page out, or the reason it failed.

    convert(data) -> Converted(status 'ready' | 'failed', pages, reason)

The database decides 'ready' or 'failed (scanned)' again when the pages are saved
(manuals_save_pages); this gives the same answer, so the command line can say it too.

Command line (docs/CONTRACTS.md §6: exit 0 pass, 2 fail, 3 could not run; --json for a summary):
    python -m hbs_manuals.convert [--json] FILE.pdf        (run from modules/manuals/service)
"""

from __future__ import annotations

import argparse
import json
import sys
from dataclasses import dataclass, field
from pathlib import Path

from . import words
from .pdf_text import Broken, Locked, NotPdf, TooBig, extract_pages

MAX_BYTES = 50 * 1024 * 1024


@dataclass
class Converted:
    status: str
    pages: list[str] = field(default_factory=list)
    reason: str | None = None


def convert(data: bytes) -> Converted:
    if len(data) > MAX_BYTES:
        return Converted("failed", reason=words.TOO_BIG)
    try:
        pages = extract_pages(data)
    except NotPdf:
        return Converted("failed", reason=words.NOT_PDF)
    except Locked:
        return Converted("failed", reason=words.LOCKED)
    except TooBig:
        return Converted("failed", reason=words.TOO_BIG_TO_READ)
    except (Broken, RecursionError, MemoryError, ValueError, IndexError, KeyError, TypeError):
        return Converted("failed", reason=words.BROKEN)
    if not any(p.strip() for p in pages):
        return Converted("failed", pages=pages, reason=words.SCANNED)
    return Converted("ready", pages=pages)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Read a PDF manual into one text per page.")
    parser.add_argument("file", type=Path)
    parser.add_argument("--json", action="store_true", help="print a JSON summary only")
    args = parser.parse_args(argv)
    try:
        data = args.file.read_bytes()
    except OSError as exc:
        summary = {"status": "could not run", "summary": f"can't read the file: {type(exc).__name__}",
                   "counts": {"pages": 0, "pages_with_text": 0}, "problems": [str(args.file)]}
        print(json.dumps(summary) if args.json else summary["summary"])
        return 3
    r = convert(data)
    with_text = sum(1 for p in r.pages if p.strip())
    summary = {"status": "pass" if r.status == "ready" else "fail",
               "summary": words.READY if r.status == "ready" else r.reason,
               "counts": {"pages": len(r.pages), "pages_with_text": with_text},
               "problems": [] if r.status == "ready" else [r.reason]}
    if args.json:
        print(json.dumps(summary))
    else:
        print(f"{summary['summary']} {len(r.pages)} pages, {with_text} with text.")
        for i, page in enumerate(r.pages, start=1):
            print(f"--- page {i}\n{page}")
    return 0 if r.status == "ready" else 2


if __name__ == "__main__":
    try:
        sys.exit(main())
    except SystemExit:
        raise
    except BaseException as exc:  # an unhandled error is 3, never 0 or 1
        print(f"could not run: {type(exc).__name__}", file=sys.stderr)
        sys.exit(3)
