# STATUS.md: where everything stands

Kept by the overseer (see `LEAD.md`). Marks: **not started**, **in progress**, **done**,
**blocked**. Every change gets the date and one line of why.

**Last updated:** 2026-12-05

## Phases (from `docs/PLAN.md`)

| Phase | What | Status | Note |
| --- | --- | --- | --- |
| 0. Foundation | Database, clients, login, isolation, fake test shop, app shell, commit checks | **done** (2026-12-05) | 2026-12-01: "Before (a)" done (`5b838f3`); slice (a) first half, the client wall, done (`a4f0389`, merged `98d9192`); the fake shop seed done (merged `0ee7c11`); slice (b) app shell and sign-in screens done (merged `f4754e8`, 2026-12-02). Slice (c) part 1, foundation's create and invite helpers, done (merged `773f232`, 2026-12-02). 2026-12-04: the directory merged `c892378`; shell's sign-in through it merged `4a4ec7e`. Foundation's `invite-user` merged `228ea21`. Backoffice's create-client script merged `75a3ad1`: **slice (c) done**. Slice (d): foundation's part merged `91451cc`; shell's part (seed, menu from the database, Setup list; no Foundation menu item, Derek 2026-12-05) merged `62b6869`: **slice (d) done**. 2026-12-05: the known-answer runner merged `bc4e9c9`: **slice (e) done** (exit 1: 11 checks, 0 failed, 3 real, 8 stub). Foundation's wrap-up (version 0.1.0) merged `a89fb89`: **Phase 0 done**, every item on foundation's 'Done when' list met. Next: Phase 1 (people, scheduling, jobs, customers) once Derek approves their specs and the known-answer test |
| 1. Core you can demo | people, scheduling with the cert check, jobs, customers | **done** (2026-12-06) | 2026-12-05: the four specs drafted and the build order added to `docs/PLAN.md`; approved by Derek 2026-12-05. Slice (f) started 2026-12-05: people and customers sessions building side by side (copies on `people/phase1`, `customers/phase1`). Foundation's tests made to hold with other modules' tables and steps, merged `21ebf6f`. **Slice (f) done**: shell's integration branch merged `2110c4f` (Derek approved 60 screenshots): pgTAP 864, Playwright 115, check_seed 134, overseer probes 38/38. Cleanup merged `7a2fde9` (shared components, stronger isolation test, people_settings seed; Derek approved 18 screenshots): pgTAP 1054, Playwright 116, check_seed 135, probes 38/38. Slice (g), jobs, started 2026-12-05 (copy `.agent-copies\jobs\` on `jobs/phase1`, from `d2b8c43`). Touch main button in thumb reach (#53) merged `a732151` (Derek approved 16 screenshots): pgTAP 1054, Playwright 119, check_seed 135, probes 38/38. **Slice (g) office part done**: jobs merged `66cbc70` (Derek approved 36 screenshots): pgTAP 1350, Playwright 150, check_seed 150, probes 38/38 + 44/44. Customers' open-jobs column and Jobs tabs merged `fa9528a` (Derek approved 6 screenshots, 2026-12-06): pgTAP 1364, Playwright 150, probes 38/38, 44/44, 7/7. **Slice (g) done.** Slice (h), scheduling, started 2026-12-06; merged `b337c7a` (Derek approved 36 screenshots): pgTAP 1559, Playwright 174, check_seed 163, probes 38/38, 44/44, 7/7, 49/49; known-answer 7 real, 4 stub, 0 failed. **Phase 1 done**: a job goes open, scheduled (only to a person certified that day), done, on the fake shop. Next: Phase 2 (offline tablet work orders), when Derek says |
| 2. Field | Offline tablet work orders | started (2026-12-07) | 2026-12-06: Phase 2 specs drafted (jobs field work, scheduling recall, build order in `docs/PLAN.md`); approved by Derek 2026-12-07 with the recommended answers to Q1 to Q4. Evening full-suite run on main `2ada1cf` (7:08-7:20 PM Toronto, UTC date already the next day): every count the same as the day run, 0 failed. Slice (i), the database part, started 2026-12-07: jobs and scheduling side by side; foundation adds the photo folder to the isolation test. Known-answer parts split (5p, 6p, 7p) merged from `shell/phase2` `714f72b`: tools tests 113 passed, known-answer 14 checks, 0 failed, 7 real, 7 stub, exit 1 [measured] |
| 3. Stock and money | inventory, money | not started | |
| 4. AI | AI reports, agents with approvals, metering | not started | |
| 5. Add-ons | manuals, stations, manufacturing | not started | |

## Modules

| Module | Phase | Status | SPEC.md | Note |
| --- | --- | --- | --- | --- |
| foundation | 0 | done | approved | Slice (a) wall built 2026-12-01: 6 tables, protect-table helper, 138 pgTAP passed, 0 failed; overseer probes 25 passed, 0 failed. Slice (c) part 1 (create, invite, undo helpers; invited -> active) merged `773f232` 2026-12-02: 212 pgTAP passed, 0 failed. 2026-12-03: "Admin" words, email side door closed, inactive businesses locked out, `foundation_my_status()`: merged `21be728` (270 pgTAP passed, 0 failed; Auth API test 2 OK). 2026-12-04: the `invite-user` Edge Function (create first, neutral 409) merged `228ea21` (350 pgTAP passed, 0 failed; Python 30 OK). Slice (d) part (modules per business, setup steps, Business details screen) merged `91451cc` (485 pgTAP passed, 0 failed; overseer probe 35 held). 2026-12-05: Phase 0 wrap-up merged `a89fb89`: version 0.1.0, stopgap test lines out, shared ChoiceFields (485 pgTAP passed; known-answer 0 failed) |
| customers | 1 | done | approved (2026-12-05) | 2026-12-05: slice (f) started in `.agent-copies\customers\`; built (`9545994`) and merged with shell's wiring `2110c4f`: 3 tables, place check, CSV import, setup step, screens. Shared components and seed-only tests merged `7a2fde9`; site-move rule kept by Derek. 2026-12-06: open-jobs column and real Jobs tabs merged `fa9528a` (#52 fixed) |
| people | 1 | done | approved (2026-12-05) | 2026-12-05: slice (f) started in `.agent-copies\people\`; built (`d4748c7`) and merged with shell's wiring `2110c4f`: cert kinds, person certs, `people_missing_certifications`, setup step, screens. Shared components (red Expired, Delete with confirm, Person on DetailPage) and seed-only tests merged `7a2fde9`. Phase 1 work done for slice (f) |
| scheduling | 1 | done | approved (2026-12-05) | 2026-12-06: slice (h) started (Derek: "Yes, start Scheduling") in `.agent-copies\scheduling\` on `scheduling/phase1` from `514492a`. Merged `b337c7a` 2026-12-06: version 0.1.0, assignments only through its functions, the cert check against the work day naming every problem, live problems, Schedule / My schedule / Schedule form. Phase 1 done |
| jobs | 1 | done | approved (2026-12-05) |  2026-12-05: slice (g) started in `.agent-copies\jobs\`; office part merged `66cbc70`: job types with required certifications, job numbers, add/edit/cancel jobs, setup step, `jobs_job_v1`/`jobs_job_type_v1`. Slice (h) merged `b337c7a`: version 0.2.0, mark scheduled/unscheduled/done (done re-checks certs on the done day), Mark done form, Assigned column. Phase 1 done |
| inventory | 3 | not started | none | |
| money | 3 | not started | none | Core module (always on) although built in Phase 3; until then the known-answer invoice step is a stub |
| reports | 4 | not started | none | |
| ai | 4 | not started | none | |
| manuals | 5 | not started | none | |
| stations | 5 | not started | none | |
| manufacturing | 5 | not started | none | |
| backoffice | 0 (part) | in progress | none | Phase 0 part: the directory and the create-client script (foundation spec, slice (c)); rest later. Directory merged `c892378` 2026-12-03 (343 pgTAP passed, 0 failed). 2026-12-04: the create-client script (hosted and self-hosted, create first, undo reports `left_behind`) merged `75a3ad1` (350 pgTAP passed; backoffice Python 22 OK). Phase 0 part done; rest later |

## Shared pieces

| Piece | Status | Note |
| --- | --- | --- |
| Repo structure and rules | done | 2026-12-01 |
| Commit checks (Why/Tested, MODULE.md, sync) | done | Turned on with `git config core.hooksPath .githooks` |
| Module guard | done | Module from the `.hbs-module` marker (Code tab) or `OPS_MODULE`; 2026-12-01 |
| Agent copies (`.agent-copies\<name>\`) | in progress | Inside the main folder, gitignored; `foundation` (marker) and `shell` (no marker) set up 2026-12-01 |
| Local Supabase stack | done | 2026-12-01, `5b838f3` (shell agent): CLI 3.4.0, `supabase/config.jsonc`, project `HorseBenchSuite`, Postgres 17. Checked by the overseer: no keys committed, 50 passed, 0 failed |
| Shared mailbox (`mail\`) | done | 2026-12-01, `059af39`; first task and report went through it |
| Web app shell (`apps/web/`) | done | 2026-12-02, shell agent, merged `f4754e8`: frame, tokens, lint rule, Sign in / Forgot password / Set password / Home. Playwright 34 passed, 0 failed; 24 reference images approved by Derek. 2026-12-04, merged `4a4ec7e`: hosted and self-hosted sign-in through the directory, build check, `foundation_my_status` messages, Admin words; Playwright 43 passed. 2026-12-05: slice (d) menu, Setup list and seed merged `62b6869` (Playwright 62 passed; 24 reference images approved by Derek) |
| Fake test shop (`supabase/seed/`) | done | 2026-12-01, shell agent (`ecf482d`, `900c540`), merged `0ee7c11`: Grand River (8 people, 5 customers, 40 parts, 360 jobs) and Other Shop. On main: db reset clean, 138 pgTAP, check_seed 101 passed, 0 failed, tools 64 passed |
| End-to-end known-answer test | in progress | Phase 0; spec approved 2026-12-01 (`tests/known_answer/SPEC.md`). 2026-12-05: runner merged `bc4e9c9`; steps 1, 2, 9 real and passing, 3 to 8 stubs; exits 1 as it should until those modules exist. Run: `python tests/known_answer/run.py` (needs `.env`) |
