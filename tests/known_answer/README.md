# Known-answer test

The end-to-end test on the fake test shop (see `/docs/PLAN.md`):
new business set up (owner accepts invite) -> create job -> schedule to a certified tech -> check out -> work offline -> check in
-> invoice. Expected results are stored here as files; the runner compares every run to them.
What to build and the known answers: `SPEC.md`.

## Running it

```
python tests/known_answer/run.py           # prints each step and a summary
python tests/known_answer/run.py --json    # one JSON summary, no prompts
python tests/known_answer/run.py --keep    # leave Known Answer Co. in the database afterwards
```

- Needs the local stack running (`npx supabase start`) and `HBS_TEST_PASSWORD` in `.env` at the
  repo root (copy `.env.example`). Anything else, or a non-local address (`--api-url` or
  `SUPABASE_URL`), stops it with exit 3 before it touches anything.
- It resets the local database first (`db reset`, test passwords, local directory) and again at
  the end, so the next test finds the plain fake shop. About 1.5 minutes.
- Exit codes: 0 all steps real and passed; 1 passed, but some steps are stubs (named as
  warnings; Phase 0 ends here); 2 a step failed (named); 3 could not run.

## Files

| File | What |
| --- | --- |
| `run.py` | The runner: checks, resets, runs the chain, compares, prints |
| `steps.py` | Each step, stub and real; `USE` at the top says which runs |
| `expected/<step>.json` | The known answers (business values only: names, statuses, amounts, relative dates) |
| `expected/CHANGES.md` | Every change to an answer: date, what, why, Derek's OK |

Unit tests (no database): `tests/tools/test_known_answer.py`, run with the tools tests.

## Phase 1 (slice h)

Real versions of steps 3, 4a, 4b and 4c are written (`real_create_job`, `real_try_schedule`) and
switch on together once scheduling ships `scheduling_assign` and `scheduling_assignment_v1`.
Step 3 is Priya (office) adding the job with the same insert as the Add job screen. Steps
4a-4c call `scheduling_assign` as the Schedule form does. A refusal counts only for what its
**message** names: the person, the day, each missing certification, and "<cert> expired on <date>".
Dates in messages ("Dec 12, 2026") become days from the shop's own date. A missing function
fails the step; it never counts as "blocked".

## Phase 0

Steps 1, 2 and 9 are real; 3 to 8 are stubs that pass data along from the fake shop's data
files (`supabase/seed/data/`). A stub of a blocking check (4a, 4b) shows
`WARN (stub, not checked)`, never PASS. Step 9 checks the tables that exist (clients, users,
client modules); the job, schedule and invoice are listed as not checked until their tables exist.
To make a step real: write its real function in `steps.py` and set it to `"real"` in `USE`. Never
change its expected answer to fit.
