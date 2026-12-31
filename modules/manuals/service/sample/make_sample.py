"""Write the fake shops' sample manuals (modules/manuals/SPEC.md "Tests"): text written for the
test, no outside copyrighted text. One manual per fake shop, so the wall tests have rows in both:

  Grand River: "Grand River Shop Compressor GR-200 Service Manual", 3 pages; page 2 holds
               "Torque the head bolts to 35 ft-lb." (the known answer)
  Other Shop:  "Harbour Hoist H-10 Service Manual", 1 page, about the hoist only (no torque line,
               so Other Shop's answer to the torque question is "not found")

Writes, next to this file:
  sample_manuals.json      what shell's seed loads: per manual its fixed id, client, title, make,
                           model, the file's name here and its page texts (the seed's rows)
  grand_river_gr200.pdf, harbour_hoist_h10.pdf   the files (bucket `manuals`, <client_id>/<id>.pdf)

    python modules/manuals/service/sample/make_sample.py          (writes the files)
    python modules/manuals/service/sample/make_sample.py --check  (exit 2 if they are out of date)
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

from hbs_manuals.pdf_write import make_pdf  # noqa: E402

MANUALS = [
    {
        "id": "d1000000-0000-4000-8000-00000000a001",
        "client_id": "d1000000-0000-4000-8000-000000000000",
        "title": "Grand River Shop Compressor GR-200 Service Manual",
        "make": "Grand River",
        "model": "GR-200",
        "file": "grand_river_gr200.pdf",
        "created_by": "d1000000-0000-4000-8000-000000000001",
        "pages": [
            "Grand River Shop Compressor Service Manual. Read this manual before you service the "
            "compressor. Shut off the power and drain the tank before any work. Keep this manual "
            "with the machine.",
            "Cylinder head and valves. Torque the head bolts to 35 ft-lb. Tighten them in a cross "
            "pattern, in two passes. Check the valve plate gasket and replace it if it is torn.",
            "Daily and monthly checks. Drain water from the tank every day. Check the oil level every "
            "week; use SAE 30 compressor oil. Change the intake filter every three months.",
        ],
    },
    {
        "id": "d2000000-0000-4000-8000-00000000a001",
        "client_id": "d2000000-0000-4000-8000-000000000000",
        "title": "Harbour Hoist H-10 Service Manual",
        "make": "Harbour",
        "model": "H-10",
        "file": "harbour_hoist_h10.pdf",
        "created_by": "d2000000-0000-4000-8000-000000000001",
        "pages": [
            "Harbour Hoist H-10. Grease the hoist chain every month. Check the hook latch before each "
            "lift and never lift more than the rated load.",
        ],
    },
]


def outputs() -> dict[Path, bytes]:
    files = {HERE / m["file"]: make_pdf(m["pages"], title=m["title"], compress=False) for m in MANUALS}
    doc = {
        "about": "The fake shops' sample manuals (modules/manuals/service/sample/make_sample.py). "
                 "Text written for the test. Seed rows: manuals (status ready, pages = len(pages)) and "
                 "manual_pages (one per page, page 1 first); file: bucket manuals, <client_id>/<id>.pdf",
        "version": 1,
        "rows": [{**m, "file_bytes": len(files[HERE / m["file"]])} for m in MANUALS],
    }
    files[HERE / "sample_manuals.json"] = (json.dumps(doc, indent=1, ensure_ascii=False) + "\n").encode("utf-8")
    return files


def main(argv: list[str]) -> int:
    files = outputs()
    if "--check" in argv:
        stale = [p.name for p, data in files.items() if not p.exists() or p.read_bytes() != data]
        print("make_sample: out of date: " + ", ".join(stale) if stale else "make_sample: up to date")
        return 2 if stale else 0
    for p, data in files.items():
        p.write_bytes(data)
    print(f"make_sample: wrote {len(files)} files")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
