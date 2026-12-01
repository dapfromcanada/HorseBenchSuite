"""Give every fake-shop user (`.test` email) the test password, on the LOCAL stack only.

The seed (supabase/seed/seed.sql) creates users with no usable password, so no password is ever
in Git. Run this after every `npx supabase db reset`:

    python tools/set_test_passwords.py           set passwords, then sign one user in to prove it
    python tools/set_test_passwords.py --json    the same, JSON summary only (CONTRACTS.md §6)

The password is HBS_TEST_PASSWORD, from the environment or `.env` (gitignored; see
`.env.example`). The service key is read from `npx supabase status -o json` at run time and
never stored. It refuses (exit 3, having done nothing) unless the API address is 127.0.0.1 or
localhost; `--api-url` exists to prove that refusal.

Exit codes (CONTRACTS.md §6): 0 pass, 2 fail, 3 could not run.
"""

from __future__ import annotations

import argparse
import json
import sys

from local_stack import CannotRun, api_url_and_keys, call, list_auth_users, require_local, test_password

PROOF_EMAIL = "priya.raman@grandriver.test"


def run(api_url: str | None) -> tuple[int, str, dict, list[str]]:
    if api_url is not None:
        require_local(api_url)  # before reading anything else
    password = test_password()
    api, anon, service = api_url_and_keys(api_url)

    users = [u for u in list_auth_users(api, service)
             if (u.get("email") or "").lower().endswith(".test")]
    if not users:
        return 2, "no .test users found: run npx supabase db reset first", {"users": 0}, \
            ["no .test users"]

    problems: list[str] = []
    for u in users:
        code, _ = call("PUT", f"{api}/auth/v1/admin/users/{u['id']}", service,
                       {"password": password})
        if code != 200:
            problems.append(f"{u['email']}: setting the password failed (HTTP {code})")

    # Proof: sign in the way the app does, with the public key and the password.
    code, body = call("POST", f"{api}/auth/v1/token?grant_type=password", anon,
                      {"email": PROOF_EMAIL, "password": password})
    signed_in = code == 200 and isinstance(body, dict) and bool(body.get("access_token"))
    if not signed_in:
        problems.append(f"{PROOF_EMAIL} could not sign in with the new password (HTTP {code})")

    counts = {"users": len(users), "set": len(users) - sum("setting" in p for p in problems),
              "proof_sign_in": int(signed_in)}
    if problems:
        return 2, f"{len(problems)} problem(s)", counts, problems
    return 0, (f"set the test password for {len(users)} .test users; "
               f"{PROOF_EMAIL} signed in"), counts, []


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--json", action="store_true", help="print a JSON summary only")
    ap.add_argument("--api-url", help="API address (default: from npx supabase status)")
    args = ap.parse_args(argv)
    try:
        code, summary, counts, problems = run(args.api_url)
    except CannotRun as exc:
        code, summary, counts, problems = 3, str(exc), {}, [str(exc)]
    except Exception as exc:  # an unhandled error is 3, never 0 (CONTRACTS.md §6)
        code, summary, counts, problems = 3, f"unexpected error: {exc!r}", {}, [repr(exc)]
    status = {0: "pass", 2: "fail", 3: "could_not_run"}[code]
    if args.json:
        print(json.dumps({"status": status, "summary": summary, "counts": counts,
                          "problems": problems}))
    else:
        print(f"set_test_passwords: {status}: {summary}")
        for p in problems:
            print(f"  - {p}")
    return code


if __name__ == "__main__":
    sys.exit(main())
