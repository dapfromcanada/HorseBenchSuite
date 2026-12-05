# PLAN.md

The full business plan lives in the Claude doc (master copy):
https://claude.ai/artifact/QUE2kb3W7FukTkur8LUtfU
A snapshot is in `F:\Business Plan`. This file holds only the build order.

## Phases

| Phase | What | Done when |
| --- | --- | --- |
| 0. Foundation | Supabase project, `foundation` tables (clients, users, roles, plans, module versions), `client_id` and row rules, login, the directory, the fake test shop, the web app shell, the commit checks working | The isolation test passes, and the end-to-end test runs on stub modules |
| 1. Core you can demo | `people` (training matrix), `scheduling` with the cert check, `jobs`, `customers` | A job is scheduled only to a certified tech and completed end to end on the fake shop |
| 2. Field | Offline tablet work orders (PWA): check-out, offline work, check-in, recall | A job done fully offline syncs correctly |
| 3. Stock and money | `inventory`, then `money` (or QuickBooks/Xero sync) | Parts and invoices flow from a finished job |
| 4. AI | AI reports, agents with approvals, metering | Agents propose and a person approves, all logged |
| 5. Add-ons | `manuals`, `stations`, `manufacturing` | Each add-on's own known-answer test passes |

## The end-to-end known-answer test

Runs on the fake test shop from Phase 0, with stub modules at first:
a client signs up; a job is created; it is scheduled to a certified tech; checked out; done
offline; checked in; an invoice comes out. Each phase replaces stubs with real modules inside
a test that already passes.

## Phase 1 build order (draft 2026-12-05, with the four module specs)

Specs: `modules/people/SPEC.md`, `modules/customers/SPEC.md`, `modules/jobs/SPEC.md`,
`modules/scheduling/SPEC.md` (drafts until Derek approves them). Each slice ends with every test
passing, a merge and `oversight/STATUS.md` updated.

| Slice | What | Who | Done when |
| --- | --- | --- | --- |
| (f) | people: certification kinds, who holds them, `people_missing_certifications`, setup step, screens | people session (new) | its tests pass; the seed loads `certifications.json` |
| (f) | customers: customers, sites, equipment, `customers_check_place`, import, setup step, screens | customers session (new), at the same time as people | its tests pass; the seed loads `customers.json` |
| (g) | jobs: job types, jobs, numbers, statuses up to `scheduled`, setup step, screens | jobs session (new) | its tests pass; the seed loads job types and the 365 jobs; known-answer step 3 real |
| (h) | scheduling: assignments, the cert check, live problems; then jobs' Mark done | scheduling session (new), then jobs session | known-answer steps 4a, 4b, 4c real; a job is scheduled only to a certified person and marked done |
| each | Seed loaders, routes and menu wiring, the known-answer steps as they turn real | shell session | `check_seed.py` and the runner pass after each slice |

Phase 1 is done when the known-answer runner shows steps 1 to 4c real and passing, and a job on
the fake shop goes open → scheduled (to a certified person only) → done.