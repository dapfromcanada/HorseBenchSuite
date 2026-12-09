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

## Phase 3 (slice k)

Steps 5p, 6p and 7p are real, through inventory's and jobs' functions (no screens: the tablet's
Parts tab is slice (l)). 5p: before step 5 takes the job out, Priya puts SK-220 x 1 and
HYD-OIL-46 x 4 on it from Shop (`inventory_allocate`; a job that is out can't take parts, so
this has to come first and step 5 does it when 5p is real). 5p then checks the job's allocation
(`inventory_job_parts_v1`), Shop's on hand down by those amounts, and the packet carrying them.
6p: both parts marked used on the device (`parts_used`, ids made on the device) and none on the
server yet. 7p: step 7's two sends carry them; each is used on the job once, at 6450 and 925
a litre, and nothing is left allocated. Step 8 (`real_invoice`): Priya makes the invoice with
`money_draft_from_job` and approves it with `money_approve`; lines, totals and tax as money
worked them out, and its number is the one `money_settings` said was next (2326, after the seed's
325 past invoices, Derek's numbering 2026-12-09). Now: 14 checks, all 14 real. No expected
answer changed.

## Phase 2 (slice j)

Steps 5, 6 and 7 are real, as Tom (`real_check_out`, `real_work_offline`, `real_check_in`): the
tablet's calls, made the way the offline app (`apps/web/src/lib/offline`) makes them.
5: `jobs_check_out` with a device id; the job is `checked_out`. 6: the work is held the way the
device holds it (3.5 h in two entries, the note, one photo, every id made on the device) and
nothing has reached the server (`synced: false`). 7: the photo goes to storage first, then
`jobs_check_in`, then the SAME check-in again; both answers must be equal and `applied`, and the
office reads the job `done` with 3.5 h, one photo and the note, each once. The device itself (no
signal, IndexedDB, reload) is proved by `apps/web/tests/offline.spec.ts`. 5p, 6p, 7p (inventory)
and 8 (money) stay stubs until Phase 3: 14 checks, 10 real and 4 stubs. No expected answer changed.

## Parts split out (2026-12-07)

Steps 5, 6 and 7 each have a parts half: 5p, 6p and 7p (inventory, Phase 3). This lets 5 to 7
turn real in Phase 2, before inventory exists. The answers were moved, not changed: 5 keeps
`checked_out` and 5p has the parts allocated and the stock change. 6 keeps the labour, photo and
note, and 6p has the parts used. 7 keeps the status, labour, photo and note, and 7p has the parts
on the job. The chain is 14 checks: 7 real and 7 stubs (5, 5p, 6, 6p, 7, 7p, 8).

## Phase 1 (slice h)

Steps 3, 4a, 4b and 4c are real (`real_create_job`, `real_try_schedule`), with scheduling's
`scheduling_assign` and `scheduling_assignment_v1`. Steps 5 to 8 are still stubs.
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
