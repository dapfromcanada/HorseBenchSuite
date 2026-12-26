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
| 5. Quotes, work orders, roles (Derek, 2026-12-19) | Quotes (one line, T&M, full) -> job -> work orders (ours, vendor, client; supervisor and crew); vendors, permits, documents, change orders; deposit, progress and final invoices; quoted versus actual; roles with admin on/off switches. Planning items and certifications warn, never block | The known-answer test runs quote -> job -> work orders -> deposit -> progress -> final on the fake shop, and the isolation test covers every new table |
| 6. Add-ons | `manuals`, `stations`, `manufacturing` (moved from Phase 5 by Derek, 2026-12-19) | Each add-on's own known-answer test passes |
| How-to manual (Derek, 2026-12-17) | First an **AI manual**: plain step-by-step instructions for using HorseBenchSuite, written for an AI to follow. The click-through tester follows it exactly, starting with the Phase 4 pass; where it gets stuck, the manual or the app is fixed. **At the very end**, once the AI manual passes, the **human manual** (friendly, with screenshots, Grade 9) is made from it. Separate from the `manuals` add-on, which stores each shop's equipment manuals | The click-through tester completes every task in the AI manual with no stuck steps; then the human manual is approved by Derek |
| Setup wizard (Derek, 2026-12-20) | Built at the very end, after testing and the AI manual are done. Runs once, when a new shop starts: it asks which modules and features the shop uses (work orders, time tracking, quotes required, ...) and sets each feature switch. Until then every feature switch defaults on, so the shops in the database now use everything | A new shop that runs the wizard sees only what it chose, with no trace of the rest; a shop that skips it gets everything on. Other kinds of business (salons, cleaners, accounting firms) are finished here too (Derek, 2026-12-20) |
| Go live (before the first real client; can start any time after Phase 3) | Hosting; daily backups and a tested restore; monitoring and alerts; tag the first release and freeze its migrations (a commit check refuses editing a released migration, a timestamp that isn't a real `YYYYMMDDHHMMSS` time, or one older than the newest); an upgrade test that runs the new migrations on a copy of the released database (`CONTRACTS.md` section 2) | A restore from last night's backup and an upgrade from the released database both pass on a copy, and a real client's data never sits on the fake shop's machine |

## The end-to-end known-answer test

Runs on the fake test shop from Phase 0, with stub modules at first:
a client signs up; a job is created; it is scheduled to a certified tech; checked out; done
offline; checked in; an invoice comes out. Each phase replaces stubs with real modules inside
a test that already passes.

## Phase 1 build order (approved by Derek 2026-12-05, with the four module specs)

Specs: `modules/people/SPEC.md`, `modules/customers/SPEC.md`, `modules/jobs/SPEC.md`,
`modules/scheduling/SPEC.md` (approved 2026-12-05). Each slice ends with every test
passing, a merge and `oversight/STATUS.md` updated.

| Slice | What | Who | Done when |
| --- | --- | --- | --- |
| (f) | people: certification kinds, who holds them, `people_missing_certifications`, setup step, screens | people session (new) | its tests pass; the seed loads `certifications.json` |
| (f) | customers: customers, sites, equipment, `customers_check_place`, import, setup step, screens | customers session (new), at the same time as people | its tests pass; the seed loads `customers.json` |
| (g) | jobs: job types, jobs, numbers, statuses up to `scheduled`, setup step, screens | jobs session (new) | its tests pass; the seed loads job types and the 365 jobs; known-answer step 3 real |
| (h) | scheduling: assignments, the cert check, live problems; then jobs' Mark done | scheduling session (new), then jobs session | known-answer steps 4a, 4b, 4c real; a job is scheduled only to a certified person and marked done |
| each | Seed loaders, routes and menu wiring, the known-answer steps as they turn real | shell session | `check_seed.py` and the runner pass after each slice |

Phase 1 is done when the known-answer runner shows steps 1 to 4c real and passing, and a job on
the fake shop goes open → scheduled (to a certified person only) → done. **Done 2026-12-06.**

## Phase 2 build order (approved by Derek 2026-12-07, with the Phase 2 specs)

Specs: the "Phase 2" parts at the end of `modules/jobs/SPEC.md` and `modules/scheduling/SPEC.md`.

| Slice | What | Who | Done when |
| --- | --- | --- | --- |
| (i) | jobs: check-out, check-in (exactly once, needs review), review, the photo folder; scheduling: recall and "out means frozen". Database only | jobs and scheduling sessions, side by side (they agree the seam by mail, as in (h)); foundation adds the photo folder to the isolation test | their tests pass, including every needs-review case and the isolation test |
| (j) | The offline app: installable, opens with no signal, keeps packets and unsynced work on the device, syncs by itself; jobs' field screens and office additions; scheduling's Recall dialog | shell session (offline app), jobs and scheduling sessions (screens) | the Playwright offline test passes with the network cut; known-answer steps 5 to 7 real |
| each | Seed (a few jobs out on tablets, one recalled), routes, the known-answer steps | shell session | `check_seed.py` and the runner pass after each slice |

Phase 2 is done when a job is taken out, worked with the network cut, and lands on the job
exactly once when the network is back, and work that can't be applied is kept and flagged,
never lost.

## Phase 3 build order (approved by Derek 2026-12-09, with the Phase 3 specs)

Specs: `modules/inventory/SPEC.md`, `modules/money/SPEC.md`, and the "Phase 3" part at the end of
`modules/jobs/SPEC.md`.

| Slice | What | Who | Done when |
| --- | --- | --- | --- |
| (k) | inventory: parts, locations, stock moves, allocate and return, the check-in hook; jobs: parts in the packet and the check-in; money: settings, invoices, lines, approve, void, payments. Database only | inventory, jobs and money sessions, side by side (they agree the seams by mail); foundation adds the new tables to the isolation test | their tests pass, including the arithmetic to the cent and the isolation test |
| (l) | Screens: Parts, Part, the Job page Parts tab, the tablet Parts tab (offline), Invoices, Invoice, Approve, Print, Money settings, Make invoice | inventory, money, jobs sessions (screens), shell (offline store carries parts used) | the offline test marks parts used with the network cut; known-answer steps 5p, 6p, 7p and 8 real |
| each | Seed (parts in Shop, parts on the out jobs, money settings, past invoices), routes, the known-answer steps | shell session | `check_seed.py` and the runner pass after each slice |

Phase 3 is done when a finished job's parts and hours become an approved invoice whose numbers
match the known answer to the cent, and every step of the known-answer test is real.

## Phase 4 build order (approved by Derek 2026-12-12, with `modules/ai/SPEC.md`)

First AI feature: "Ask about your shop" (Derek, 2026-12-12). The agents that propose changes come
in later Phase 4 slices, each with its own spec.

| Slice | What | Who | Done when |
| --- | --- | --- | --- |
| (m) | ai database: `ai_settings`, `agent_log`, `ai_model_prices`, `ai_catalog`, `ai_check_ask`, `ai_log_question`, `ai_my_usage`, `ai_usage_by_person`, `ai_question_v1`; foundation adds the new tables to the isolation test | a new ai session; foundation | `ai.sql` and the isolation test pass |
| (n) | ai service (Python): sign-in check, allowance, the model call (fake model in tests), the query guard, running the query as the person, the answer, cost and log | ai session | `test_guard.py` and `test_ask.py` pass on the fake shop |
| (o) | The Ask page and the admin's Usage view; route, menu ("Ask", marked built), seed (allowances, a planted note, ai on for Grand River, off for Other Shop), the known-answer step "Ask" | ai session (screens), shell | screenshots approved by Derek; known answer all real |

Phase 4's first part is done when a tech, an office person and an admin each ask a question on
the fake shop and get answers that match their own screens, and one by-hand question with the
real key works and is logged with its cost.

Phase 4, part 2 (approved by Derek 2026-12-17; spec: "Phase 4, part 2" at the end of `modules/ai/SPEC.md`): "Suggest techs for jobs" (Derek, 2026-12-17), after slice (o).

| Slice | What | Who | Done when |
| --- | --- | --- | --- |
| (p) | ai database: `ai_suggestions`, `ai_suggest_context`, `ai_save_suggestions`, `ai_approve_suggestion`, `ai_skip_suggestion`; scheduling's booked-minutes view if needed; foundation adds the table to the isolation test | ai; scheduling; foundation | `ai.sql` and isolation pass |
| (q) | ai service: the suggest call (fake model in tests), dropping every pick the database doesn't allow, cost and log | ai | `test_suggest.py` passes |
| (r) | Schedule's "Suggest techs" panel with Approve and Skip; seed (a planted note); known-answer step | scheduling (screen), ai, shell | screenshots approved by Derek; known answer all real |

Go-live row added 2026-12-10 (Derek, outside audit B6): migrations are only safe while every database is rebuilt from zero; before the first hosted client they need a release, a freeze and an upgrade test.

## Phase 5 build order (approved by Derek 2026-12-19, with `oversight/PHASE5_PROPOSAL_2026-12-19.md`)

Each slice gets its spec approved by Derek first, then build, the full suite, a merge and
`oversight/STATUS.md` updated.

| Slice | What | Who |
| --- | --- | --- |
| 5.1 | Roles and switches: a fixed permission list, shop defaults per role, a per-person override, `foundation_caller_can`; the Person page's Permissions tab and the invite screens; each module swaps "is office?" for "can do X?", one module per commit | foundation, people, then each module; shell |
| 5.2 | Work orders: each existing job gets one work order; a supervisor and crew per work order; required certifications per work order, checked across the crew, as a warning | jobs, scheduling; foundation (isolation); shell |
| 5.3 | Field: the tablet takes out a work order; time per person if tracking is on; parts per work order | jobs, inventory, shell |
| 5.4 | Vendor and client work orders, vendors, permits, documents, waits-for, warnings | jobs, customers (vendors), shell |
| 5.5 | Quotes -> job with draft work orders; change orders | money, jobs, shell |
| 5.6 | Billing: deposit, progress, final minus billed, vendor cost choice, quoted versus actual | money, shell |
| 5.7 | A "to buy" list per work order | inventory, shell |
| 5.8 | Parts past the shelf: using more than is on the shelf is saved and flagged "Count this part"; Move stock between locations (Derek, 2026-12-23) | inventory, jobs, shell |
| 5.9 | Techs see other people's names only; two overlapping work orders for one person warn, never block (Derek, 2026-12-23) | scheduling, jobs, people, foundation, shell |
| 5.10 | Past the plan's user limit is allowed and emailed to our side each time; Cancel invite before sign-in; turning a person off warns about their open work orders (Derek, 2026-12-23) | foundation, people, backoffice, shell |

All ten Phase 5 slices are built and merged (2026-12-23). The outside audit of Phases 4 and 5
(2026-12-24, findings D1 to D13) is fixed in main (2026-12-25). Next: the exploratory test
pass, then Phase 6. The setup wizard and the human manual come at the very end.
