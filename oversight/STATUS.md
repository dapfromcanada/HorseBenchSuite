# STATUS.md: where everything stands

Kept by the overseer (see `LEAD.md`). Marks: **not started**, **in progress**, **done**,
**blocked**. Every change gets the date and one line of why.

**Last updated:** 2026-12-01

## Phases (from `docs/PLAN.md`)

| Phase | What | Status | Note |
| --- | --- | --- | --- |
| 0. Foundation | Database, clients, login, isolation, fake test shop, app shell, commit checks | in progress | 2026-12-01: both specs drafted, all questions answered, waiting on Derek's final OK. No code yet |
| 1. Core you can demo | people, scheduling with the cert check, jobs, customers | not started | |
| 2. Field | Offline tablet work orders | not started | |
| 3. Stock and money | inventory, money | not started | |
| 4. AI | AI reports, agents with approvals, metering | not started | |
| 5. Add-ons | manuals, stations, manufacturing | not started | |

## Modules

| Module | Phase | Status | SPEC.md | Note |
| --- | --- | --- | --- | --- |
| foundation | 0 | not started | draft | Setup step and modules-per-business added; core list confirmed; all questions answered; waiting on Derek's final OK |
| customers | 1 | not started | none | |
| people | 1 | not started | none | |
| scheduling | 1 | not started | none | |
| jobs | 1 | not started | none | |
| inventory | 3 | not started | none | |
| money | 3 | not started | none | Core module (always on) although built in Phase 3; until then the known-answer invoice step is a stub |
| reports | 4 | not started | none | |
| ai | 4 | not started | none | |
| manuals | 5 | not started | none | |
| stations | 5 | not started | none | |
| manufacturing | 5 | not started | none | |
| backoffice | later | not started | none | Our side (provisioning, billing); no phase set yet |

## Shared pieces

| Piece | Status | Note |
| --- | --- | --- |
| Repo structure and rules | done | 2026-12-01 |
| Commit checks (Why/Tested, MODULE.md, sync) | done | Turned on with `git config core.hooksPath .githooks` |
| Module guard | done | Module from the `.hbs-module` marker (Code tab) or `OPS_MODULE`; 2026-12-01 |
| Module worktree folders (`E:\HBS-<module>`) | not started | One per module, each with its marker; set up when module work starts |
| Web app shell (`apps/web/`) | not started | Phase 0 |
| Fake test shop (`supabase/seed/`) | not started | Phase 0 |
| End-to-end known-answer test | not started | Phase 0; spec drafted (`tests/known_answer/SPEC.md`), all questions answered, waiting on Derek's final OK |
