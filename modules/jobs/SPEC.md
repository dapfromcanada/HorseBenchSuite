# SPEC: jobs, Phase 1

**Status:** approved by Derek 2026-12-05 · **Phase:** 1 (office part; check-out,
offline work and check-in are Phase 2) · **Depends on:** foundation, customers, people;
`scheduling` for "scheduled" and "done"

SPEC.md says **what to build and how it's tested**. MODULE.md says **what is actually built
now**. The overseer compares the two. A spec changes only when Derek decides; record the change
under "Changes" with the date and why.

## Goal, in one sentence

The office creates a numbered job for a customer's site (and machine), of a job type that says
which certifications the work needs; it gets scheduled to a certified person, and is marked done
with the time worked, never by someone who wasn't certified on the day.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| Job types belong to `jobs` and say which certification kinds the work needs (from `people`) | The plan: "required certs per job type"; scheduling and check-out both read it | business plan (Decided); `supabase/seed/data/job_types.json` |
| Job numbers count up per business, given by the database, never typed; unique per business | `docs/CONTRACTS.md` §1; known answer step 3 ("next after the seed's highest") | CONTRACTS §1 |
| Statuses in Phase 1: `open` → `scheduled` → `done`, and `cancelled`. `checked_out` is added in Phase 2 | The plan names no statuses; these match the fake shop's 365 jobs and the known-answer steps | this spec |
| Status changes only through jobs' functions, never by editing the column | So every change runs its checks (a wrong "OK" is worse than an error) | this spec |
| Marking a job done re-runs the certification check for the person on the day the work was done, through scheduling | Certs can be changed or removed after the job was scheduled | `modules/jobs/CLAUDE.md`; root `CLAUDE.md` worst bug #2 |
| No free-form "extra fields" (JSON) for add-ons in Phase 1 | The plan lists it as Proposed, not agreed | business plan; Derek 2026-12-05 |

## In scope / not in scope

**In:**
- Job types: name, certifications needed, usual time, archived.
- Jobs: number, customer, site, machine (optional), job type, description, due date, status,
  done date, time worked, done note, cancel reason.
- Creating, changing, cancelling and marking done.
- Each customer's, site's and machine's job history (offered to `customers` through a view).
- Setup step "Jobs" (job types and the first job number).
- Loading `job_types.json` and the 365 jobs in `jobs.json` into the fake shop (shell session).

**Not in (and where it goes instead):**
- Assigning people and dates: `scheduling`.
- Check-out to a tablet, offline work, check-in, recall: Phase 2 (jobs and scheduling).
- Parts on a job: Phase 3 (inventory). Invoices: Phase 3 (money).
- Photos, documents, templates and forms, PDF report, AI intake: later (plan: Planned).
- Recurring jobs and maintenance plans: later.
- Reopening a done job: not in Phase 1.

## Tables

All client data, set up with `foundation_protect_table`, audited.

| Table | What one row is | Columns (type, rule) | Client data? |
| --- | --- | --- | --- |
| `job_types` | A kind of work ("Hydraulic pump rebuild") | `id`; `client_id`; `name` required, unique per business ignoring case; `usual_labour_minutes` int ≥ 0, optional; `archived_at`; timestamps | yes |
| `job_type_certifications` | One certification a job type needs | `client_id`; `job_type_id` → `job_types`; `kind_id` → people's `certification_kinds` (same business; read through `people_certification_kind_v1`); unique pair | yes |
| `jobs` | One job | `id`; `client_id`; `number` int, set by the database, `unique (client_id, number)`; `customer_id`, `site_id` (required), `equipment_id` (optional) → customers' tables; `job_type_id` required; `description` text, required; `due_on` date, optional; `status` (`open`, `scheduled`, `done`, `cancelled`), set only by functions; `done_on` date; `labour_minutes` int ≥ 0; `done_note` text; `cancel_reason` text; `created_by`, `done_by`; timestamps | yes |
| `job_numbers` | The next job number for one business | `client_id` (unique); `next_number` int ≥ 1 | yes |

- Foreign keys to `customers` and `people` tables only point at ids; those modules never delete a
  row a job points at (they archive). This is the one way jobs depends on their tables besides
  their views.
- Numbers are given inside the insert's transaction from `job_numbers`, locked for the business,
  so two people saving at once can never get the same number or skip one.

## Functions and views offered to other modules

| Name | Inputs | Returns or does | Who will use it |
| --- | --- | --- | --- |
| `jobs_job_v1` (view) | | `id`, `number`, `customer_id`, `site_id`, `equipment_id`, `job_type_id`, `job_type_name`, `status`, `due_on`, `done_on`, `labour_minutes`, `created_at` | `scheduling`, `customers` (history tabs), `money`, `reports` |
| `jobs_job_type_v1` (view) | | `id`, `name`, `required_kind_ids` uuid[], `usual_labour_minutes`, `archived` | `scheduling` (the cert check) |
| `jobs_mark_scheduled(job_id)` / `jobs_mark_unscheduled(job_id)` | a job | Moves `open` ↔ `scheduled`. Each first checks scheduling's view: refuses "scheduled" unless the job has a valid assignment, and "open" unless it has none | `scheduling` only (called inside its assign and unassign functions) |
| `jobs_mark_done(job_id, done_on, labour_minutes, note)` | | Moves `scheduled` → `done` after `scheduling_check_assignment(job_id, done_on)` finds no problem | the Job screen |
| `jobs_cancel(job_id, reason)` | | Moves `open` → `cancelled`. A scheduled job is cancelled through `scheduling_cancel_job` (which removes the assignment first) | the Job screen |
| `jobs_setup_status()` | none | (`done`, `missing`) | `foundation_setup_overview()` |

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| Only the office makes and changes jobs | A tech creates, edits or cancels a job | "Only an admin or office staff can change jobs." |
| A job needs its place and type | No customer, site, job type or description | "Choose a customer." / "Choose a site." / "Choose a job type." / "Add a description." |
| The place fits together | Site not that customer's; machine not at that site; archived customer | customers' messages (`customers_check_place`) |
| Job types aren't archived | New job with an archived job type | "Hydraulic pump rebuild is archived. Bring it back first." |
| Numbers come from the database | Insert or update that sets `number` | "Job numbers are given automatically." |
| Status only through functions | Any direct change of `status`, `done_on`, `done_by` | "Use Mark done, Schedule or Cancel to change a job's status." |
| Done needs a valid assignment | Mark done on a job that isn't scheduled | "Schedule this job before marking it done." |
| Done only by someone certified that day | The assigned person lacks, or has an expired, not yet valid or archived certification on `done_on`, or isn't active | "Tom Kowalczyk's Lockout/tagout expired on Dec 12, 2026. This job can't be marked done for that day." (from people's check, through scheduling). Also "… Welding isn't valid until Jan 4, 2027. …", "… Hydraulics repair is missing. …", "… Lockout/tagout is archived. …"; several joined "A, B and C"; "Sofia Duarte isn't an active member of this business. This job can't be marked done for that day." |
| Done details are sensible | `labour_minutes` missing or negative; `done_on` missing or in the future | "Add the time worked." / "Choose the done date." / "The done date can't be in the future." |
| Status moves match the schedule (backstops behind scheduling's own messages) | `jobs_mark_scheduled` without a valid assignment; `jobs_mark_unscheduled` while still assigned | "This job has no valid assignment, so it can't be scheduled." / "Take the job off the schedule first." |
| Who marks done | A tech marks done a job assigned to someone else | "Only the person assigned, an admin or office staff can mark this job done." |
| Done is final in Phase 1 | Any change to a done or cancelled job | "This job is done and can't be changed." / "This job is cancelled and can't be changed." |
| A job type's certifications are the business's own, not archived | Adding an archived or another business's kind | people's messages; the wall's "This record belongs to another business." |
| Need setup first | New job before any job type exists | "Add a job type first." |
| Cancel only unscheduled jobs here | `jobs_cancel` on a scheduled job (the Job screen uses `scheduling_cancel_job`, which takes it off the schedule first) | "Take this job off the schedule before cancelling it." |
| Jobs and job types aren't deleted | Deleting a job or a job type from the app | "Jobs can't be deleted. Cancel it instead." / "Job types can't be deleted. Archive it instead." |
| The next job number is sensible | Below 1, or at or below a number already given | "The first job number must be 1 or more." / "Job numbers already go up to 1360. Choose a number above 1360." |
| Job type names are unique | A second type with the same name, ignoring case, archived ones included | "There's already a job type called Hydraulic pump rebuild." |

## Screens

| Screen | Layout | What it must do |
| --- | --- | --- |
| Jobs | List page | Number, status badge, customer, site, job type, due, assigned person and date (from scheduling). Search by number, customer, machine. Filter by status. "Add job" (Admin, office) |
| Job | Detail page | Title "Job 1361" with status badge; side panel: customer, site, machine, job type and its certifications, due. Buttons by status: Schedule (opens scheduling's form), Mark done, Cancel |
| Job form | Form | Customer, then site (only that customer's), machine (only that site's, optional), job type, description, due date |
| Mark done | Form | Done date (today by default, shown), time worked (hours and minutes), note. The certification problem, if any, shown with the error box and no save |
| Job types | List page + Form | Name, certifications needed (choose from people's list), usual time; archive / bring back |

A tech sees the Jobs list and the Job page read-only, plus Mark done on jobs assigned to them.

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** yes · **After:** foundation, people · **Add-on:** no

| What the owner enters or imports | Saved in | Missing means (blocked feature and its message) |
| --- | --- | --- |
| At least one job type, with the certifications it needs (or none) | `job_types`, `job_type_certifications` | New job: "Add a job type first." |
| The first job number (the number the business wants its next job to have) | `job_numbers` | New job: "Choose your first job number in Setup." (no guessed number) |

`jobs_setup_status()` says "done" when there is at least one job type that isn't archived **and**
a first job number has been chosen. Missing lines: "Add at least one job type." / "Choose your
first job number."

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Isolation | foundation's `isolation.sql` | Passes with the four tables in it |
| Numbers | `modules/jobs/db/tests/numbers.sql` | On the seed, Grand River's next job is 1361; two jobs saved in the same moment get two numbers, no gap, no duplicate; Other Shop's numbers are separate; setting `number` is refused |
| Status | `modules/jobs/db/tests/status.sql` | Every refused move in "Rules" is refused with its message; `open` → `scheduled` only with an assignment; mark done with a certified person passes; with the person's cert expired on `done_on` it's refused and names the cert and date; a tech can mark only their own job done |
| Rules | `modules/jobs/db/tests/rules.sql` | Every other blocked case in "Rules" |
| Setup | `modules/jobs/db/tests/setup.sql` | Brand-new business: not done with both lines; fake shops: done |
| Seed | `tools/check_seed.py` | 10 job types with their certifications and 365 jobs with their statuses (333 done, 10 cancelled, 9 open, 13 scheduled); highest Grand River number 1360 |
| Known answer | `tests/known_answer/` step 3 real | "Status `open`; job number 1361" |
| Screens | Playwright | Jobs, Job, forms; light and dark, desktop and phone |

## Done when

- [ ] Four tables with row rules and audit; numbers given safely
- [ ] Views and functions as above, in `docs/DEPENDENCIES.md`
- [ ] Every rule refuses with its message; done re-checks certifications for the done day
- [ ] Setup step registered and tested both ways
- [ ] Seed loads job types and the 365 jobs; `check_seed.py` passes
- [ ] Known-answer step 3 real and passing
- [ ] Screens built; images approved by Derek
- [ ] `module_versions` shows jobs `0.1.0`; full suite passes

## Open questions for Derek

None right now. Answered (Derek, 2026-12-05): statuses open, scheduled, done, cancelled (checked_out in Phase 2); done is final in Phase 1; techs see every job in the business; no JSON extra fields in Phase 1; jobs links to customers' and people's rows by id, and those are archived, never deleted; the Admin chooses the first job number in setup.

## Changes

- 2026-12-05: first draft (overseer), from the business plan, the fake shop data and
  `tests/known_answer/SPEC.md`
- 2026-12-05: approved by Derek, with the overseer's recommended answers to every open question (listed above). Changes from here on need his OK and a dated line here
- 2026-12-05: four rules and their messages added (Derek): cancel only unscheduled jobs through
  `jobs_cancel`; jobs and job types aren't deleted; the next job number's limits; job type names
  unique including archived ones. Found by the jobs session in slice (g) (`e89fa45`)
- 2026-12-06: mark done's messages for every certification problem and an inactive person,
  "Choose the done date.", and the two status backstops added (Derek approved). From the jobs
  session in slice (h) (`dba3333`)
