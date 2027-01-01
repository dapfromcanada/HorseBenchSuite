"""Put a small photo file in storage for every seeded job_photos row, on the LOCAL stack only.

The seed (supabase/seed/data.sql, from field_work.json) adds job_photos rows, but a database reset
can't put files in file storage. Without them the Job page's Field work tab shows "We couldn't
load this photo." (jobs, 2026-12-07). Run this after every `npx supabase db reset` (Playwright's
reset and the full suite do):

    python tools/seed_photo_files.py           upload, then read one back to prove it
    python tools/seed_photo_files.py --json    the same, JSON summary only (CONTRACTS.md section 6)

Each file goes to bucket job-photos at the row's storage_path (<client_id>/<job_id>/<id>.jpg), the
same small JPEG for each. Slice 5.4: each seeded work_order_documents row (planning.json) gets a
one-page blank PDF in bucket job-documents at its storage_path (<client_id>/<job_id>/<id>.pdf),
so the documents open on the screens and the bucket test can read them. Slice 6.1: each seeded
manuals row gets its own sample PDF (modules/manuals/service/sample) in bucket manuals at its
file_path (<client_id>/<id>.pdf). A file already there
counts as done. The service key is read from
`npx supabase status -o json` at run time and never stored. It refuses (exit 3, having done
nothing) unless the API address is 127.0.0.1 or localhost.

Exit codes (CONTRACTS.md section 6): 0 pass, 2 fail, 3 could not run.
"""

from __future__ import annotations

import argparse
import base64
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

from local_stack import CannotRun, api_url_and_keys, local_sql, require_local

BUCKET = "job-photos"
# An 8x8 blue JPEG (the one jobs' Playwright tests use).
PHOTO = base64.b64decode(
    "/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMU"
    "FRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQU"
    "FBQUFBQUFBT/wAARCAAIAAgDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUF"
    "BAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVW"
    "V1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi"
    "4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAEC"
    "AxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVm"
    "Z2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq"
    "8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDEooor9dPyQ//Z")

MANUALS_BUCKET = "manuals"
# manuals' sample file and its PDFs (slice 6.1): the seed's rows come from the same file (data.sql).
MANUALS_SAMPLE = Path(__file__).resolve().parent.parent / "modules" / "manuals" / "service" / "sample" / "sample_manuals.json"

DOC_BUCKET = "job-documents"
# A one-page blank PDF (slice 5.4's seeded work order documents).
DOCUMENT = (
    b"%PDF-1.4\n"
    b"1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n"
    b"2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n"
    b"3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]>>endobj\n"
    b"trailer<</Root 1 0 R>>\n"
    b"%%EOF\n")


def request(method: str, url: str, service: str, data: bytes | None = None,
            content_type: str | None = None) -> tuple[int, bytes]:
    headers = {"apikey": service, "Authorization": f"Bearer {service}"}
    if content_type:
        headers["Content-Type"] = content_type
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status, resp.read()
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read()


def already_there(code: int, body: bytes) -> bool:
    text = body.decode("utf-8", "replace").lower()
    return code in (400, 409) and ("already exists" in text or "duplicate" in text)


def upload_all(api: str, service: str, bucket: str, paths: list[str], data: bytes, content_type: str,
               problems: list[str]) -> tuple[int, int]:
    """Upload `data` to every path (a file already there counts as done), then read the first back."""
    uploaded = present = 0
    for path in paths:
        code, body = request("POST", f"{api}/storage/v1/object/{bucket}/{path}", service, data, content_type)
        if code < 300:
            uploaded += 1
        elif already_there(code, body):
            present += 1
        else:
            problems.append(f"{path}: upload gave HTTP {code}: {body[:120]!r}")
    if paths and not problems:
        code, body = request("GET", f"{api}/storage/v1/object/{bucket}/{paths[0]}", service)
        if code != 200 or body != data:
            problems.append(f"{paths[0]}: reading it back gave HTTP {code}")
    return uploaded, present


def run(api_url: str | None) -> tuple[int, str, dict, list[str]]:
    if api_url is not None:
        require_local(api_url)  # before reading anything else
    api, _anon, service = api_url_and_keys(api_url)
    paths = [r[0] for r in local_sql("select storage_path from public.job_photos order by storage_path;")]
    problems: list[str] = []
    uploaded, present = upload_all(api, service, BUCKET, paths, PHOTO, "image/jpeg", problems)
    # Slice 5.4: the seeded work order documents (planning.json), one small PDF each.
    docs = [r[0] for r in local_sql(
        "select storage_path from public.work_order_documents order by storage_path;")]
    d_up, d_present = upload_all(api, service, DOC_BUCKET, docs, DOCUMENT, "application/pdf", problems)
    # Slice 6.1: each seeded manual (manuals' sample file) gets its own sample PDF in bucket manuals
    # at the row's file_path (<client_id>/<id>.pdf). A seeded row whose file isn't in the sample is a
    # problem, not a skip.
    samples = {r["id"]: r["file"] for r in json.loads(MANUALS_SAMPLE.read_text(encoding="utf-8"))["rows"]}
    manuals = local_sql("select id::text, file_path from public.manuals order by file_path;")
    m_up = m_present = 0
    for manual_id, file_path in manuals:
        if manual_id not in samples:
            problems.append(f"manual {manual_id}: not in {MANUALS_SAMPLE.name}")
            continue
        pdf = (MANUALS_SAMPLE.parent / samples[manual_id]).read_bytes()
        up, present_one = upload_all(api, service, MANUALS_BUCKET, [file_path], pdf, "application/pdf", problems)
        m_up += up
        m_present += present_one
    counts = {"rows": len(paths), "uploaded": uploaded, "already_there": present,
              "documents": len(docs), "documents_uploaded": d_up, "documents_already_there": d_present,
              "manuals": len(manuals), "manuals_uploaded": m_up, "manuals_already_there": m_present}
    if problems:
        return 2, f"{len(problems)} problem(s)", counts, problems
    return 0, (f"{len(paths)} seeded photos have files ({uploaded} uploaded, {present} already there); "
               f"{len(docs)} seeded documents have files ({d_up} uploaded, {d_present} already there); "
               f"{len(manuals)} seeded manuals have files ({m_up} uploaded, {m_present} already there)"), counts, []


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--json", action="store_true", help="print a JSON summary only")
    ap.add_argument("--api-url", help="API address (default: from npx supabase status)")
    args = ap.parse_args(argv)
    try:
        code, summary, counts, problems = run(args.api_url)
    except CannotRun as exc:
        code, summary, counts, problems = 3, str(exc), {}, [str(exc)]
    except Exception as exc:  # an unhandled error is 3, never 0 (CONTRACTS.md section 6)
        code, summary, counts, problems = 3, f"unexpected error: {exc!r}", {}, [repr(exc)]
    status = {0: "pass", 2: "fail", 3: "could_not_run"}[code]
    if args.json:
        print(json.dumps({"status": status, "summary": summary, "counts": counts, "problems": problems}))
    else:
        print(f"seed_photo_files: {status}: {summary}")
        for p in problems:
            print(f"  - {p}")
    return code


if __name__ == "__main__":
    sys.exit(main())
