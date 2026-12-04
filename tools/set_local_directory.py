"""Write the LOCAL directory rows for hosted-mode sign-in (never a live directory).

Hosted mode asks `directory_lookup(email)` where each business lives, so the local directory
needs: the default address, both fake shops, and a login for every fake-shop person. Every row
holds the local PUBLIC key, which must not go in Git (finding #36), so this runs after each
`npx supabase db reset` instead of being part of the seed:

    python tools/set_local_directory.py           write the rows, then look one email up to prove it
    python tools/set_local_directory.py --json    the same, JSON summary only (CONTRACTS.md section 6)

Rows are written only through `backoffice_directory_write` (the directory's one writer), with the
service key read from `npx supabase status -o json` at run time and never stored. The businesses
and emails come from the seeded database itself. It refuses (exit 3, having done nothing) unless
the API address is 127.0.0.1 or localhost; `--api-url` exists to prove that refusal. Safe to run
again.

Exit codes (CONTRACTS.md section 6): 0 pass, 2 fail, 3 could not run.
"""

from __future__ import annotations

import argparse
import json
import sys

from local_stack import CannotRun, api_url_and_keys, call, require_local, write_local_directory

PROOF_EMAIL = "priya.raman@grandriver.test"


def run(api_url: str | None) -> tuple[int, str, dict, list[str]]:
    if api_url is not None:
        require_local(api_url)  # before reading anything else
    api, anon, service = api_url_and_keys(api_url)
    counts = write_local_directory(api, anon, service)

    # Proof: look an email up the way the app does (public key, before sign-in).
    code, body = call("POST", f"{api}/rest/v1/rpc/directory_lookup", anon, {"email": PROOF_EMAIL})
    row = body[0] if code == 200 and isinstance(body, list) and body else {}
    ok = row.get("api_url") == api and row.get("status") == "active"
    counts["proof_lookup"] = int(ok)
    if not ok:
        return 2, f"lookup of {PROOF_EMAIL} did not give the local address (HTTP {code})", counts, \
            [f"directory_lookup({PROOF_EMAIL}) failed"]
    return 0, (f"directory: default address, {counts['clients']} businesses, "
               f"{counts['logins']} logins; {PROOF_EMAIL} looks up to {api}"), counts, []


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
        print(json.dumps({"status": status, "summary": summary, "counts": counts,
                          "problems": problems}))
    else:
        print(f"set_local_directory: {status}: {summary}")
        for p in problems:
            print(f"  - {p}")
    return code


if __name__ == "__main__":
    sys.exit(main())
