"""A scan-point simulator: makes the same HTTP call the ESP32 firmware makes (slice 6.2).

The firmware (../scan_point/main/scan_point.c) does, for each scan:

    POST <api>/rest/v1/rpc/stations_scan
    apikey: <the project's public anon key>        (the same for every device; it opens nothing)
    Content-Type: application/json
    {"key": "<this device's key>", "badge": "...", "work_order": "...",
     "action": "start" | "stop", "scanned_at": "<device time, ISO 8601 UTC>"}

and shows `message` and each line of `warnings` from the JSON answer on its screen. The device key
is the only secret; it can only add scan records through stations_scan (SPEC.md, "Key does only one
thing"). This file does the same, so the tests can drive a "device" with no hardware.

Run by hand:  python sim.py --api http://127.0.0.1:54321 --anon <anon key> --key <device key>
                  --badge B-TOM --work-order WO-0001 --action start
"""

from __future__ import annotations

import argparse
import json
import sys
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from datetime import datetime, timezone

# The words the firmware shows when the answer can't be read. Same text in scan_point.c.
NO_ANSWER = "No answer from the office. Try again."


@dataclass
class Answer:
    """What the device shows after one scan."""
    http_status: int
    result: str                     # ok, unknown_badge, unknown_work_order, not_allowed, bad_key, too_many, error
    message: str
    first_name: str | None = None
    warnings: list[str] = field(default_factory=list)

    def screen(self) -> list[str]:
        """The lines on the device's screen, top to bottom (the firmware's show_answer())."""
        return [self.message, *self.warnings]


def iso_now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


class ScanPoint:
    """One simulated scan point: its API address, the public anon key and its own device key."""

    def __init__(self, api_url: str, anon_key: str, device_key: str, timeout_s: float = 15):
        self.api_url = api_url.rstrip("/")
        self.anon_key = anon_key
        self.device_key = device_key
        self.timeout_s = timeout_s

    def body(self, badge: str, work_order: str, action: str, scanned_at: str | None) -> dict:
        return {"key": self.device_key, "badge": badge, "work_order": work_order,
                "action": action, "scanned_at": scanned_at or iso_now()}

    def scan(self, badge: str, work_order: str, action: str, scanned_at: str | None = None) -> Answer:
        if action not in ("start", "stop"):
            raise ValueError("action is start or stop")
        data = json.dumps(self.body(badge, work_order, action, scanned_at)).encode()
        req = urllib.request.Request(
            f"{self.api_url}/rest/v1/rpc/stations_scan", data=data, method="POST",
            headers={"apikey": self.anon_key, "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=self.timeout_s) as resp:
                status, raw = resp.status, resp.read()
        except urllib.error.HTTPError as exc:
            status, raw = exc.code, exc.read()
        except (urllib.error.URLError, OSError):
            return Answer(0, "error", NO_ANSWER)
        try:
            j = json.loads(raw.decode("utf-8", "replace"))
        except ValueError:
            return Answer(status, "error", NO_ANSWER)
        if status != 200 or not isinstance(j, dict) or "result" not in j:
            # A refused call (a PostgREST error) shows its message, never "OK".
            msg = j.get("message") if isinstance(j, dict) else None
            return Answer(status, "error", msg or NO_ANSWER)
        return Answer(status, str(j["result"]), str(j.get("message") or ""),
                      j.get("first_name"), [str(w) for w in (j.get("warnings") or [])])


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description="Scan once, as a scan point would.")
    p.add_argument("--api", required=True)
    p.add_argument("--anon", required=True, help="the project's public anon key")
    p.add_argument("--key", required=True, help="this device's key")
    p.add_argument("--badge", required=True)
    p.add_argument("--work-order", required=True)
    p.add_argument("--action", choices=("start", "stop"), required=True)
    p.add_argument("--json", action="store_true")
    a = p.parse_args(argv)
    ans = ScanPoint(a.api, a.anon, a.key).scan(a.badge, a.work_order, a.action)
    if a.json:
        print(json.dumps({"status": "pass" if ans.result == "ok" else "fail",
                          "summary": ans.message, "result": ans.result, "warnings": ans.warnings}))
    else:
        print("\n".join(ans.screen()))
    return 0 if ans.result == "ok" else 2


if __name__ == "__main__":
    try:
        sys.exit(main())
    except SystemExit:
        raise
    except Exception as exc:  # an unhandled error is 3 (CONTRACTS §6)
        print(f"sim: could not run: {exc}", file=sys.stderr)
        sys.exit(3)
