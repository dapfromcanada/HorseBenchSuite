# MODULE: jobs

**Version:** 0.2.0 · **Status:** Phase 1 built (slices g and h); slice (h) tested against stand-ins until scheduling is merged · **Last verified against code:** branch `jobs/phase1`, slice (h) commit (2026-12-06)
**Owner of:** `job_types`, `job_type_certifications`, `jobs`, `job_numbers` · **Depends on:** foundation, customers, people, scheduling

Keep this file short: two pages at most. It describes what the code does now, not plans.

## What it does, in one sentence

The office keeps job types (each with the certifications the work needs) and creates numbered
jobs for a customer's site and machine, which it can edit and cancel; scheduling moves a job to
scheduled and back through jobs' functions, and the assigned person (or the office) marks it done
once scheduling's check finds them certified on the done date.

## Tables it owns

All client data: `foundation_protect_table`, `foundation_audit()` on every change.

| Table | What one row is | Key columns |
| --- | --- | --- |
| `job_types` | A kind of work | `name` (unique per business, any case, archived included), `usual_labour_minutes` (≥ 0, optional), `archived_at` |
| `job_type_certifications` | One certification a job type needs | `job_type_id`, `kind_id` → people's `certification_kinds`; unique pair |
| `jobs` | One job | `number` (`unique (client_id, number)`, given by the database), `customer_id`, `site_id`, `equipment_id` (optional) → customers' tables; `job_type_id`; `description`; `due_on`; `status` (`open`, `scheduled`, `done`, `cancelled`); `done_on`, `labour_minutes`, `done_note`, `done_by`, `cancel_reason`; `created_by` |
| `job_numbers` | A business's next job number | `client_id` (one row), `next_number` ≥ 1 |

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `customers_check_place` | customers | Every new job, and every change of its customer, site or machine |
| `customers_customer_v1`, `customers_site_v1`, `customers_equipment_v1` | customers | Names on the screens; the Job form's choices |
| `people_certification_kind_v1` | people | A job type's certifications: must be the business's own (app users) and not archived; names on the screens |
| `scheduling_assignment_v1` | scheduling | Who is assigned when (Jobs list, Job page, Mark done); `problems` text[] for the "Problem" badge; mark scheduled / unscheduled check a row exists |
| `scheduling_check_assignment(job_id, on_day)` | scheduling | Mark scheduled (for `work_on`) and mark done (for `done_on`): no rows = fine; read by column name |
| `scheduling_unassign`, `scheduling_cancel_job` (RPC), route `/m/scheduling/job/:jobId` | scheduling | The Job page's Take off schedule, Cancel job (scheduled), Schedule and Move |
| `foundation_client_today(client_id)` | foundation | Mark done: "in the future" means after the shop's own today. The business is passed: inside the definer function the no-argument form sees "our side" and refuses |
| `foundation_client_v1.time_zone` | foundation | The Mark done form's default date: the shop's today (`todayIn` in `ui/rules.ts`) |
| `customers.client_id`, `certification_kinds.client_id` (tables) | customers, people | **Our side only** (seed, scripts: no signed-in business, so the views show nothing): the business check on a job's customer and a job type's certification. In `docs/DEPENDENCIES.md` |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `jobs_job_v1` | `id`, `number`, `customer_id`, `site_id`, `equipment_id`, `job_type_id`, `job_type_name`, `status`, `due_on`, `done_on`, `labour_minutes`, `created_at` | scheduling, customers (history tabs), money, reports |
| `jobs_job_type_v1` | `id`, `name`, `required_kind_ids` uuid[] (empty = none), `usual_labour_minutes`, `archived` | scheduling |
| `jobs_cancel(job_id, reason)` | open → cancelled | the Job screen; `scheduling_cancel_job` (after unscheduling) |
| `jobs_mark_scheduled(job_id)` | open → scheduled; on a scheduled job only the checks (a move). Refuses unless scheduling's view has the job and its check for `work_on` is clean | `scheduling_assign` |
| `jobs_mark_unscheduled(job_id)` | scheduled → open; on an open job nothing. Refuses while scheduling's view still has the job | `scheduling_unassign`, `scheduling_cancel_job` |
| `jobs_mark_done(job_id, done_on, labour_minutes, note)` | scheduled → done; `done_by` = the assigned person | the Mark done form |
| `jobs_save_job_type(job_type_id, name, usual_labour_minutes, kind_ids)` | a type and its whole certification list, all or nothing | the Job type form |
| `jobs_setup_status()` | (`done`, `missing`) | `foundation_setup_overview()` |

Module row `jobs` (core); `module_versions` jobs `0.2.0` (slice h); setup step "Jobs" (required, after
foundation and people, screen `/m/jobs/types`).

## Rules it enforces

All in the trigger `jobs_rules` on each table (after foundation's wall), `jobs_cancel` or the three mark functions (migration `20261207300200_jobs_slice_h.sql`; all security definer, checking the caller by `auth.uid()`).

| Rule | Where | Test |
| --- | --- | --- |
| Only an active admin or office person changes jobs, job types, their certifications, the next number | `jobs_require_changer` in each trigger, `jobs_cancel`, `jobs_save_job_type` | `rules.sql`, `numbers.sql` |
| A job needs customer, site, job type, description ("Choose a customer." ...) | `jobs_rules` | `rules.sql` |
| The place fits (customers' words), checked on insert and when the place changes | `customers_check_place`; our side also checks the customer's business | `rules.sql` |
| Job type: this business's, not archived ("X is archived. Bring it back first."), on insert or type change | `jobs_rules` | `rules.sql` |
| Numbers: never typed or changed ("Job numbers are given automatically."); given in the insert from `job_numbers` under its row lock (no duplicate, no gap); our side loading a job with its number moves the next number past it | `jobs_rules` | `numbers.sql` |
| Status, done date, done by, time worked, done note, cancel reason: only through jobs' functions ("Use Mark done, Schedule or Cancel ...") | `jobs_rules` (app users); `jobs_cancel` is security definer and checks the caller itself | `status.sql` |
| Done and cancelled jobs never change, for anyone ("This job is done ..." / "cancelled ...") | `jobs_rules`, `jobs_cancel` | `status.sql` |
| Cancel only an open job; scheduled: "Take this job off the schedule before cancelling it." | `jobs_cancel` | `status.sql` |
| A done job has a done date and time worked; nothing else has a done date | `jobs_done_details` check | `status.sql` |
| Setup first: "Add a job type first." / "Choose your first job number in Setup." | `jobs_rules` (insert) | `setup.sql` |
| Job type: a name, unique any case ("There's already a job type called X."), usual time ≥ 0, never deleted from the app | `jobs_rules` on `job_types` | `rules.sql` |
| Certifications on a job type: the business's own (wall's words), not archived (people's words), once each ("This job type already needs X.") | `jobs_rules` on `job_type_certifications` | `rules.sql` |
| Next job number ≥ 1 and above any number given ("Job numbers already go up to N. Choose a number above N."); never removed from the app | `jobs_rules` on `job_numbers` | `numbers.sql` |
| Jobs are never deleted from the app ("Jobs can't be deleted. Cancel it instead.") | `jobs_rules` | `rules.sql` |
| Customers' rows with jobs can't be deleted (customers' rule, found through jobs' foreign keys) | customers | `rules.sql` |
| Mark scheduled / unscheduled: admin or office only; scheduled only with a valid assignment ("This job has no valid assignment, so it can't be scheduled."); open only once it's gone ("Take the job off the schedule first.") | `jobs_mark_scheduled`, `jobs_mark_unscheduled` | `marks.sql` |
| Mark done: scheduled first ("Schedule this job before marking it done."); a done date ("Choose the done date."), not after the shop's today ("The done date can't be in the future."); time worked ≥ 0 ("Add the time worked."); the person assigned, an admin or office ("Only the person assigned, ..."); the assigned person certified on the done date, every problem named ("Tom Kowalczyk's Lockout/tagout expired on Dec 12, 2026. This job can't be marked done for that day.") | `jobs_mark_done` | `marks.sql` |

**Approved by Derek 2026-12-05** (SPEC rules added in 09bc0a7, merged here), with the pgTAP test that checks each:

- Cancel only unscheduled jobs: `status.sql` "a scheduled job isn't cancelled here (scheduling does it)"
- No deleting jobs or job types: `rules.sql` "a job can't be deleted from the app", "a job type can't be deleted"
- Next job number limits: `numbers.sql` "the next number can't go back to one already given", "nor to the highest one", "a number below 1 is refused", "the next number can't be removed"
- Job type names unique, archived included: `rules.sql` "a duplicate name (any case) is refused", "even when the other one is archived"

## Screens

All under `/m/jobs` (`JobsRoutes` in `ui/index.tsx`). A tech sees everything read-only; the
forms tell a tech who may change; a tech also gets Mark done on a job assigned to them. Who is
assigned comes from scheduling's view; if it can't be read, the list hides "Assigned" and the Job
page says "We couldn't load the schedule." (never a blank that reads as "nobody").

| Screen | Layout | File in `ui/` |
| --- | --- | --- |
| Jobs (`/m/jobs`): number, status, customer, site, job type, due, assigned (person, day); search number/customer/machine; status filter; Add job | List | `JobsList.tsx` |
| Job (`/m/jobs/job/:jobId`): "Job 1361", badge, side panel (customer, site, machine, job type, certifications needed, due), Details tab; scheduled: "Assigned" (person, day, red "Problem" badge). Open: Cancel job, Edit job, Schedule. Scheduled: Cancel job (via `scheduling_cancel_job`), Take off schedule (asks), Edit job, Move, Mark done. Cancel asks ("Cancel job" / "Keep job") | Detail | `JobPage.tsx` |
| Mark done (`/m/jobs/job/:jobId/done`): who is assigned for which day; done date (the shop's today by default, shown), time worked (hours, minutes), note; the database's refusal in the error box, nothing saved | Form | `MarkDone.tsx` |
| Add / Edit job (`/m/jobs/new`, `/m/jobs/job/:jobId/edit`) | Form | `JobForm.tsx` |
| Job types (`/m/jobs/types`, the setup step's screen): list, archive / bring back, first or next job number | List | `JobTypes.tsx` |
| Add / Edit job type (`/m/jobs/types/new`, `/m/jobs/types/:typeId`) | Form | `JobTypes.tsx` |

Checks and words shared with the Node tests: `ui/rules.ts` (`tests/rules.test.ts` also checks
each message is word for word in the migration).

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| mail | jobs → shell | Wire `/m/jobs/*`; load `job_types.json` and `jobs.json` in the seed; screenshot tests | done: shell b7d03a1 (merged here) |
| mail | jobs ↔ scheduling | The slice (h) seam (functions, view, check columns, form route) | agreed 2026-12-06 |
| mail | jobs → overseer | Version bump for slice (h) | done: 0.2.0 (overseer, 2026-12-06) |

## Known limits

- Two saves at the same moment: pgTAP can only save two in one statement. Tried by hand with two
  real connections as Priya (2026-12-05): the second waited about 3.4 s for the first to commit,
  then got 1362 after the first's 1361; next number 1363.
- `marks.sql` makes stand-ins for `foundation_client_today()` / `(client_id)` (the no-argument one refuses our side, as foundation's does) and scheduling's view and check
  (`-- UNTIL ... HAS ...`), only if the real ones don't exist, inside its rolled-back transaction.
  Until scheduling is merged, the mark functions ran on those stand-ins, and the screens were
  tried by hand with the same stand-ins loaded (2026-12-06, 30 checks passed).
- pgTAP tests use the seeded fake shop (shell's `job_types.json`, `jobs.json`); they need `npx supabase db reset` first. Dates count from the shop's own date (`pg_temp.shop_today()`, Grand River's time zone), as the seed does, not `current_date` (UTC), which is a day ahead from 7 PM to midnight in Toronto.

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-05: slice (g): four tables, numbers, rules, `jobs_cancel`, `jobs_save_job_type`, setup step, two views, five screens; version 0.1.0
- 2026-12-05: tests use the seeded jobs data (stopgap blocks removed); cancel dialog's other button says "Keep job"; the four rules Derek approved are named with their tests
- 2026-12-05: tests count seeded dates from the shop's date, not `current_date` (merged shell 5f6dba4)
- 2026-12-06: slice (h): `jobs_mark_scheduled`, `jobs_mark_unscheduled`, `jobs_mark_done`; Mark done form; Job page assigned person, Schedule / Move / Take off schedule / Mark done; Jobs list Assigned column
- 2026-12-06: version 0.2.0 for slice (h)
- 2026-12-06: mark done passes the business to `foundation_client_today(client_id)` (it was refused every time on foundation's real function; found by scheduling); test stand-in made as strict as foundation's
