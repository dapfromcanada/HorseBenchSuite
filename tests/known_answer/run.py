"""The end-to-end known-answer test (tests/known_answer/SPEC.md).

    python tests/known_answer/run.py            # prints each step and a summary
    python tests/known_answer/run.py --json     # one JSON summary, no prompts (CONTRACTS.md §6)

Runs the whole chain on the fake test shop and compares every step's result to its known answer
in `expected/<step>.json`. Steps are real or stubs (`steps.py`, `USE`).

- LOCAL ONLY. Before doing anything it refuses (exit 3) a database address that isn't
  127.0.0.1 / localhost: `--api-url`, or `SUPABASE_URL` if set, then the running stack's own
  API and database addresses. It also stops with 3 if the stack isn't running or
  HBS_TEST_PASSWORD (`.env`) is missing.
- Fresh start: `npx supabase db reset`, then `tools/set_test_passwords.py` and
  `tools/set_local_directory.py`, as the other tests do. Afterwards the same again, so the next
  suite finds the plain fake shop (`--keep` leaves Known Answer Co. in place to look at).
- Exit codes: 0 every step passed and every check was real; 1 every step passed but some were
  stubs (each named as a warning); 2 a step failed (named); 3 could not run.
- A stub of a blocking check (something that must be refused) shows WARN (stub, not checked),
  never PASS.
- Results are compared on business values only. A result holding an id or a clock time is a
  failure of its own: those must never be part of a known answer.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Callable

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import steps as steps_mod  # noqa: E402
from steps import ROOT, CannotRun, Context, Step, StepFailed  # noqa: E402

sys.path.insert(0, str(ROOT / "tools"))
from local_stack import require_local, supabase_status, test_password  # noqa: E402

EXPECTED = HERE / "expected"

UUID = re.compile(r"\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b", re.I)
CLOCK = re.compile(r"\b\d{4}-\d{2}-\d{2}([T ]\d{2}:\d{2})?")


@dataclass
class Outcome:
    step: Step
    version: str          # "real" or "stub"
    status: str           # PASS, PASS (stub), WARN (stub, not checked), FAIL
    problem: str = ""

    @property
    def failed(self) -> bool:
        return self.status == "FAIL"


# ---------------------------------------------------------------------------------------------
# Comparing
# ---------------------------------------------------------------------------------------------

def not_business_values(value: object, path: str = "") -> list[str]:
    """Ids and clock times anywhere in a result or an answer (they must never be compared)."""
    found: list[str] = []
    if isinstance(value, dict):
        for k, v in value.items():
            found += not_business_values(v, f"{path}.{k}" if path else str(k))
    elif isinstance(value, list):
        for i, v in enumerate(value):
            found += not_business_values(v, f"{path}[{i}]")
    elif isinstance(value, str) and (UUID.search(value) or CLOCK.search(value)):
        found.append(path or "(the whole result)")
    return found


def differences(expected: object, got: object, path: str = "") -> list[str]:
    """Where `got` differs from `expected`, as short readable lines."""
    here = path or "(result)"
    if isinstance(expected, dict) and isinstance(got, dict):
        out: list[str] = []
        for k in expected:
            if k not in got:
                out.append(f"{path + '.' if path else ''}{k}: missing")
            else:
                out += differences(expected[k], got[k], f"{path}.{k}" if path else str(k))
        out += [f"{path + '.' if path else ''}{k}: not expected" for k in got if k not in expected]
        return out
    if isinstance(expected, list) and isinstance(got, list) and len(expected) == len(got):
        out = []
        for i, (e, g) in enumerate(zip(expected, got)):
            out += differences(e, g, f"{path}[{i}]")
        return out
    # bool is an int in Python: True must never match 1.
    if type(expected) is not type(got) or expected != got:
        return [f"{here}: expected {json.dumps(expected)}, got {json.dumps(got)}"]
    return []


def load_expected(step_id: str, folder: Path = EXPECTED) -> dict:
    data = json.loads((folder / f"{step_id}.json").read_text(encoding="utf-8"))
    return data["answer"]


def compare(step_id: str, got: dict, folder: Path = EXPECTED) -> list[str]:
    expected = load_expected(step_id, folder)
    bad = [f"{p}: holds an id or a clock time, not a business value" for p in not_business_values(got)]
    bad += [f"expected/{step_id}.json {p}: holds an id or a clock time" for p in not_business_values(expected)]
    return bad + differences(expected, got)


# ---------------------------------------------------------------------------------------------
# Running the chain
# ---------------------------------------------------------------------------------------------

def run_step(step: Step, ctx: Context, folder: Path = EXPECTED) -> Outcome:
    use = steps_mod.version(step)
    fn = step.real if use == "real" else step.stub
    if fn is None:
        return Outcome(step, use, "FAIL", "set to real, but the step has no real version")
    try:
        got = fn(ctx)
    except CannotRun:
        raise
    except (StepFailed, KeyError, StopIteration, ValueError, TypeError) as exc:
        return Outcome(step, use, "FAIL", f"{type(exc).__name__}: {exc}")
    problems = compare(step.id, got, folder)
    if problems:
        return Outcome(step, use, "FAIL", "; ".join(problems))
    if use == "real":
        return Outcome(step, use, "PASS")
    if step.blocking:
        return Outcome(step, use, "WARN (stub, not checked)")
    return Outcome(step, use, "PASS (stub)")


def run_chain(ctx: Context, chain: list[Step] | None = None, folder: Path = EXPECTED) -> list[Outcome]:
    return [run_step(s, ctx, folder) for s in (chain if chain is not None else steps_mod.STEPS)]


def exit_code(outcomes: list[Outcome]) -> int:
    if any(o.failed for o in outcomes):
        return 2
    if any(o.version == "stub" for o in outcomes):
        return 1
    return 0


def summary(outcomes: list[Outcome], code: int) -> str:
    real = sum(o.version == "real" for o in outcomes)
    failed = sum(o.failed for o in outcomes)
    why = {0: "all real", 1: "stubs", 2: "failed", 3: "could not run"}[code]
    return (f"{len(outcomes)} checks, {failed} failed; {real} real, {len(outcomes) - real} stub; "
            f"exit {code} ({why})")


def table(outcomes: list[Outcome]) -> list[str]:
    lines = [f"{o.step.id:<3}{o.step.title:<32}{o.status}" for o in outcomes]
    failures = [o for o in outcomes if o.failed]
    warnings = [o for o in outcomes if not o.failed and o.version == "stub"]
    if failures:
        lines.append("Failed:")
        lines += [f"  {o.step.id} {o.step.title}: {o.problem}" for o in failures]
    if warnings:
        lines.append("Warnings (stubs, not real yet):")
        lines += [f"  {o.step.id} {o.step.title}: {o.status}" for o in warnings]
    return lines


# ---------------------------------------------------------------------------------------------
# Preparing the local stack
# ---------------------------------------------------------------------------------------------

def check_address(api_url: str | None) -> None:
    """The first thing a run does: refuse a non-local address before anything else happens."""
    given = api_url if api_url is not None else os.environ.get("SUPABASE_URL")
    if given:
        require_local(given)


def quiet(cmd: list[str], what: str) -> None:
    try:
        done = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, timeout=600)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise CannotRun(f"{what} failed: {exc}") from exc
    if done.returncode != 0:
        raise CannotRun(f"{what} failed (exit {done.returncode})")


def fresh_fake_shop() -> None:
    """`db reset` (migrations and the fake test shop), test passwords, the local directory."""
    import shutil
    npx = shutil.which("npx")
    if not npx:
        raise CannotRun("npx not found; install Node.js")
    quiet([npx, "--yes", "supabase", "db", "reset"], "npx supabase db reset")
    quiet([sys.executable, str(ROOT / "tools" / "set_test_passwords.py")], "set_test_passwords.py")
    quiet([sys.executable, str(ROOT / "tools" / "set_local_directory.py")], "set_local_directory.py")


def prepare(api_url: str | None) -> Context:
    """Everything is checked before the database is touched; then it is reset."""
    password = test_password()
    status = supabase_status()
    api = (api_url or os.environ.get("SUPABASE_URL") or status.get("API_URL", "")).rstrip("/")
    db = status.get("DB_URL", "")
    mailpit = (status.get("MAILPIT_URL") or "").rstrip("/")
    for address in (api, db, mailpit):
        require_local(address)
    anon, service = status.get("ANON_KEY"), status.get("SERVICE_ROLE_KEY")
    if not anon or not service:
        raise CannotRun("`npx supabase status` gave no ANON_KEY / SERVICE_ROLE_KEY")
    fresh_fake_shop()
    return Context(api=api, anon=anon, service=service, mailpit=mailpit, password=password)


# ---------------------------------------------------------------------------------------------

def main(argv: list[str] | None = None, *, prepare_fn: Callable[[str | None], Context] = prepare,
         restore_fn: Callable[[], None] = fresh_fake_shop) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--json", action="store_true", help="print one JSON summary only")
    ap.add_argument("--api-url", help="the local API address (default: the running stack's)")
    ap.add_argument("--keep", action="store_true",
                    help="leave Known Answer Co. in the database afterwards (no closing reset)")
    args = ap.parse_args(argv)

    outcomes: list[Outcome] = []
    problems: list[str] = []
    try:
        check_address(args.api_url)
        ctx = prepare_fn(args.api_url)
        try:
            outcomes = run_chain(ctx)
        finally:
            if not args.keep:
                restore_fn()
        code = exit_code(outcomes)
        text = summary(outcomes, code)
        problems = [f"{o.step.id} {o.step.title}: {o.problem}" for o in outcomes if o.failed]
    except CannotRun as exc:
        code, text = 3, f"could not run: {exc}"
        problems = [str(exc)]
    except Exception as exc:  # an unhandled error is 3, never 0 or 1 (CONTRACTS.md §6)
        code, text = 3, f"unexpected error: {exc!r}"
        problems = [repr(exc)]

    if args.json:
        status = {0: "pass", 1: "warn", 2: "fail", 3: "could_not_run"}[code]
        print(json.dumps({
            "status": status, "summary": text,
            "counts": {"checks": len(outcomes), "failed": sum(o.failed for o in outcomes),
                       "real": sum(o.version == "real" for o in outcomes),
                       "stub": sum(o.version == "stub" for o in outcomes)},
            "problems": problems,
            "warnings": [f"{o.step.id} {o.step.title}: {o.status}" for o in outcomes
                         if not o.failed and o.version == "stub"],
            "steps": [{"step": o.step.id, "title": o.step.title, "version": o.version,
                       "result": o.status, **({"problem": o.problem} if o.problem else {})}
                      for o in outcomes],
        }))
    else:
        for line in table(outcomes):
            print(line)
        if code == 3:
            print(f"Could not run: {problems[0] if problems else text}")
        print(f"Summary: {text}")
    return code


if __name__ == "__main__":
    sys.exit(main())
