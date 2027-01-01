"""Does the scan-point firmware compile? (modules/stations/SPEC.md, "Firmware builds")

Builds firmware/scan_point with ESP-IDF inside the espressif/idf container, if Docker has that
image already. It never downloads the image itself (several GB): with no image, or no Docker, the
check is marked skipped with the reason (exit 1, warn). To get the image once:
    docker pull espressif/idf:v5.3
Exit codes (CONTRACTS §6): 0 built, 1 skipped, 2 failed to build, 3 could not run. --json prints a summary.
"""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path

IMAGE = "espressif/idf:v5.3"
PROJECT = Path(__file__).resolve().parent / "scan_point"


def result(status: str, summary: str, code: int, as_json: bool) -> int:
    if as_json:
        print(json.dumps({"status": status, "summary": summary, "counts": {}, "problems": [] if code == 0 else [summary]}))
    else:
        print(f"firmware build: {status}: {summary}")
    return code


def main(argv: list[str]) -> int:
    as_json = "--json" in argv
    docker = shutil.which("docker")
    if not docker:
        return result("skipped", "Docker isn't installed, so ESP-IDF can't run here", 1, as_json)
    have = subprocess.run([docker, "image", "inspect", IMAGE], capture_output=True, text=True)
    if have.returncode != 0:
        return result("skipped", f"the ESP-IDF image {IMAGE} isn't on this machine (docker pull {IMAGE})", 1, as_json)
    run = subprocess.run(
        [docker, "run", "--rm", "-v", f"{PROJECT}:/project", "-w", "/project", IMAGE, "idf.py", "set-target", "esp32", "build"],
        capture_output=True, text=True, timeout=1800)
    if run.returncode != 0:
        tail = (run.stdout + run.stderr).strip().splitlines()[-15:]
        if not as_json:
            print("\n".join(tail))
        return result("fail", "the scan-point firmware did not compile", 2, as_json)
    return result("pass", "the scan-point firmware compiles (ESP-IDF v5.3, esp32)", 0, as_json)


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except SystemExit:
        raise
    except Exception as exc:
        print(f"firmware build: could not run: {exc}", file=sys.stderr)
        sys.exit(3)
