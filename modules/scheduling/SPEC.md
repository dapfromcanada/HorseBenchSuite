# SPEC: scheduling, Phase 1

**Status:** approved by Derek 2026-12-05 · **Phase:** 1 (assigning and the
certification check; recall is Phase 2) · **Depends on:** foundation, people, jobs, customers

SPEC.md says **what to build and how it's tested**. MODULE.md says **what is actually built
now**. The overseer compares the two. A spec changes only when Derek decides; record the change
under "Changes" with the date and why.

## Goal, in one sentence

The office assigns a job to a person on a day, and the database refuses it, naming the problem,
unless that person holds every certification the job type needs, valid on that day.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| The certification check **blocks**; it never only warns | "Work let through that should have been blocked" is one of the two worst bugs; known answer 4a and 4b say **Blocked** | root `CLAUDE.md`; `tests/known_answer/SPEC.md` |
| Checked against **the day of the work**, using people's `people_missing_certifications` | A cert valid today but expired by the job day must block (Tom, known answer 4b) | business plan ("Cert check against the job date", Decided); `modules/scheduling/CLAUDE.md` |
| The check is in the database, not only the screen | Direct database calls must be refused too | business plan ("cert checks" in SQL) |
| One person per job in Phase 1 | The fake shop's jobs each have one person; enough to demo | this spec |
| An assignment is checked again whenever it matters (shown live, and before mark done), not only when it's made | Certs can be changed, removed or archived after a job is scheduled | this spec |
| Views in Phase 1 use the four layouts in `GUI_Standards.md`: the schedule is a List page by day. A calendar or Gantt view needs a new layout, so it comes later | `GUI_Standards.md` §8; Derek 2026-12-05 |

## In scope / not in scope

**In:**
- Assigning a job to a person on a day (optional start time and expected time).
- Moving it (new day or person), taking it off the schedule, and cancelling a scheduled job.
- The certification check, every time, plus "who can do this job on that day".
- A live list of problems: scheduled jobs whose person is no longer certified for that day.
- Loading the fake shop's assignments from `jobs.json` (shell session).

**Not in (and where it goes instead):**
- Recall of a checked-out job: Phase 2 (with check-out).
- Calendar and Gantt views, map and route planning: later.
- Time off, working hours and capacity: later.
- Several people on one job: later.
- Recurring jobs: later.

## Tables

| Table | What one row is | Columns (type, rule) | Client data? |
| --- | --- | --- | --- |
| `assignments` | One job given to one person on one day | `id`; `client_id`; `job_id` → jobs' `jobs`, **unique** (one per job); `user_id` → foundation's `users`, same business; `work_on` date, required; `start_time` time, optional; `expected_minutes` int ≥ 0, optional (defaults to the job type's usual time when shown, never saved as a guess); `assigned_by`; timestamps | yes |

Set up with `foundation_protect_table`, audited. Rows are written only by the functions below,
never by a plain insert or update from the app.

## Functions and views offered to other modules

| Name | Inputs | Returns or does | Who will use it |
| --- | --- | --- | --- |
| `scheduling_assign(job_id, user_id, work_on, start_time, expected_minutes)` | | Checks everything in "Rules", saves or moves the assignment, then `jobs_mark_scheduled(job_id)`. All or nothing | the Schedule form |
| `scheduling_unassign(job_id)` | | Removes the assignment, then `jobs_mark_unscheduled(job_id)` | the Job and Schedule screens |
| `scheduling_cancel_job(job_id, reason)` | | Removes the assignment, then cancels the job through jobs | the Job screen |
| `scheduling_check_assignment(job_id, on_day)` | | One row per problem (people's rows, plus `not_assigned`); no rows = fine | `jobs_mark_done`; later check-out (Phase 2) |
| `scheduling_who_can_do(job_id, on_day)` | | Active people of the business with no problem for that job type that day | the Schedule form's person list |
| `scheduling_assignment_v1` (view) | | `job_id`, `user_id`, `person_name`, `work_on`, `start_time`, `expected_minutes`, `problems` (live, from people's check for `work_on`) | `jobs` (lists, checks), `reports` |
| `scheduling_setup_status()` | none | Always done in Phase 1 (nothing to set up yet) | `foundation_setup_overview()` (no step registered in Phase 1; Derek 2026-12-05) |

## Rules to enforce

Dates in messages follow `GUI_Standards.md` ("Dec 7, 2026").

| Rule | Blocked case | Message |
| --- | --- | --- |
| **Certified on the day** | The person lacks a certification the job type needs | "Jordan Price can't do this job on Dec 7, 2026: missing Hydraulics repair and Lockout/tagout." (known answer 4a: names both) |
| **Still certified on the day** | A needed certification expires before `work_on` | "Tom Kowalczyk can't do this job on Dec 15, 2026: Lockout/tagout expired on Dec 12, 2026." (known answer 4b: names the cert and its expiry) |
| Not yet valid | A certification issued after `work_on` | "… Welding isn't valid until Jan 4, 2027." |
| Active people only | A disabled or invited person, or someone from another business | "Otto Other can't be scheduled: not an active member of this business." (another business's person is never named: "This person can't be scheduled.") |
| Only open or scheduled jobs | Assigning a done or cancelled job | "This job is done and can't be scheduled." / "… cancelled …" |
| No past days | `work_on` before today in the business's time zone | "Choose today or a later day." |
| Only the office schedules | A tech assigns, moves or removes | "Only an admin or office staff can change the schedule." |
| Only through the functions | A plain insert, update or delete on `assignments` | "Use Schedule to change the schedule." |
| The job type changed | A job type's certifications change after scheduling | Not blocked at the time; the assignment shows its problem in `problems`, the Schedule list's Problems filter, and mark done refuses it |

Each message lists **every** problem, not just the first, so the office can fix it in one go.

## Screens

| Screen | Layout | What it must do |
| --- | --- | --- |
| Schedule | List page | Rows grouped by day (today first), filter by person and by date range (this week by default); each row: day, time, person, job number, customer, site, job type, status badge; a red "Problem" badge on any assignment that has one, and a "Problems" filter. On touch: one card per assignment |
| Schedule a job | Form (from the Job page) | Person (only people who can do it that day are offered, from `scheduling_who_can_do`; a toggle shows everyone, each with the reason they can't), day, start time (optional), expected time (shows the job type's usual time). Save runs the full check and shows any refusal with the error box |
| Job page additions | (jobs' Detail page) | Assigned person and day; Move, Take off schedule, Cancel job |

Techs see the Schedule list for themselves ("My schedule") read-only.
An office person with **Assign people** Off still sees the whole shop's Schedule list, read-only: no assign, move or remove, and the database still refuses her changes.

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** no step in Phase 1 · **After:** — · **Add-on:** no

Scheduling has no settings in Phase 1 (no working hours or time off yet), so it registers no step
and `scheduling_setup_status()` always says done. A step comes with working hours, later
(Derek, 2026-12-05).

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Isolation | foundation's `isolation.sql` | Passes with `assignments` in it |
| The cert check | `modules/scheduling/db/tests/certs.sql` | On the seed, a Hydraulic pump rebuild job: Jordan, today+2 → refused naming both certs; Tom, today+10 → refused naming Lockout/tagout and its expiry; Tom, today+7 (the last valid day) → allowed; Tom, today+2 → allowed, job `scheduled`; Mei, a CNC turned part today → refused (expired); a job type with no certifications → any active person allowed; a disabled person → refused; another business's person → refused without their name |
| Live problems | same file | Schedule Tom for today+2, then shorten his cert's expiry to today+1 (as an Admin): the view shows the problem; restore it: problem gone. Mark done: a job scheduled for today whose cert expired yesterday: `jobs_mark_done` for today refuses (a future done day is refused anyway) |
| Rules | `modules/scheduling/db/tests/rules.sql` | Every blocked case in "Rules", for a tech and for direct table writes |
| All or nothing | same file | If `jobs_mark_scheduled` fails, no assignment is saved |
| Seed | `tools/check_seed.py` | 13 scheduled future jobs and the history's people loaded; every scheduled seed job passes the check on its day [the generator must have made them that way; if not, that's a finding about the data, not a reason to loosen the check] |
| Known answer | `tests/known_answer/` steps 4a, 4b, 4c real | 4a and 4b **blocked** with their messages; 4c scheduled, status `scheduled`, assigned to Tom |
| Screens | Playwright | Schedule and the Schedule form; light and dark, desktop and phone; the refusal shows in the error box |

## Done when

- [ ] `assignments` with row rules and audit, written only through the functions
- [ ] The check refuses every case above, naming every problem, against the work day
- [ ] Live problems shown and enforced at mark done
- [ ] Seed loads the fake shop's assignments; `check_seed.py` passes
- [ ] Known-answer steps 4a, 4b, 4c real and passing (Jordan and Tom blocked, Tom scheduled)
- [ ] Screens built; images approved by Derek
- [ ] `module_versions` shows scheduling `0.1.0`; full suite passes

## Open questions for Derek

None right now. Answered (Derek, 2026-12-05): one person per job in Phase 1; no scheduling on past days; a list by day for Phase 1, calendar later; no setup step for scheduling in Phase 1.

## Changes

- 2026-12-05: first draft (overseer), from the business plan, the fake shop data and
  `tests/known_answer/SPEC.md`
- 2026-12-05: approved by Derek, with the overseer's recommended answers to every open question (listed above). Changes from here on need his OK and a dated line here
- 2026-12-06: Phase 2 part (recall) drafted below (overseer). **Not approved yet**. Also
  proposed with it: the "Live problems" test line above should test mark done with the done day
  today and the cert expired yesterday, since a future done day is refused anyway (finding 56)
- 2026-12-07: approved by Derek: the Phase 2 part, and the "Live problems" test line reworded
  as proposed (finding 56). Changes from here on need his OK and a dated line here
- 2026-12-07: the "out" columns go in a new `scheduling_assignment_v2`, not in v1, because a view
  another module reads never changes shape (`docs/CONTRACTS.md`). Derek approved

---

# Phase 2: recall · approved 2026-12-07

**Status:** approved by Derek 2026-12-07 · **Depends on:** jobs Phase 2
(`job_checkouts`, `jobs_mark_recalled`)

## Goal, in one sentence

The office can take back a job that is out on a tablet, so it can be moved, given to someone
else or cancelled, without losing whatever the tablet sends later.

## Decisions

| Decision | Why | Where |
| --- | --- | --- |
| Recall belongs to scheduling; the check-out row belongs to jobs | Business plan: "Scheduling: Recall a checked-out job" (Decided); jobs owns field check-out (`docs/DEPENDENCIES.md`) | business plan, DEPENDENCIES |
| While a job is out, the schedule can't change until it is recalled | Otherwise the tablet's work could land on a job given to someone else | this part |
| Work the tablet sends after a recall is kept and flagged (jobs' rule) | Jobs Phase 2, Q1 | jobs SPEC |

## Functions

| Name | Does | Who |
| --- | --- | --- |
| `scheduling_recall(job_id, reason)` | Office only. Job must be `checked_out`. Calls `jobs_mark_recalled`: the job is back to `scheduled` with the same person and day, and the tablet is told at its next sync ("Recalled by the office: <reason>"). A reason is required | Job page |
| Changes to `scheduling_assign` / `_unassign` / `_cancel_job` | Refused while the job is out: "This job is out on Tom Kowalczyk's tablet. Recall it first." | |
| `scheduling_assignment_v2` (new; v1 unchanged, `docs/CONTRACTS.md`) | v1's columns plus `checked_out` (true/false) and the device's owner, read from jobs' `jobs_checkout_v1` | Schedule list |

## Rules

| Rule | Blocked case | Message |
| --- | --- | --- |
| Only the office recalls | A tech recalls | "Only an admin or office staff can change the schedule." |
| Only a job that is out | Recall of a job that isn't out | "This job isn't out on a tablet." |
| A reason | No reason | "Say why you're recalling it." |
| Out means frozen | Move, take off, cancel while out | "This job is out on Tom Kowalczyk's tablet. Recall it first." |

## Screens

Schedule list: an "Out" badge on jobs out on a tablet. Job page (jobs' page, scheduling's piece):
"Recall" with a reason box, confirmed: "Recall job 1361 from Tom Kowalczyk's tablet?" /
"Recall" / "Keep it out".

## Tests

`modules/scheduling/db/tests/recall.sql`: office recalls an out job (back to `scheduled`, same
person and day); a tech is refused; recall of a job not out refused; move, take off and cancel
refused while out and allowed after recall; then a check-in for the recalled check-out is saved
as needs review (with jobs). Playwright: the Recall dialog.

## Done when (Phase 2)

- [ ] Recall and the "out means frozen" rules, tested both ways
- [ ] `module_versions` scheduling `0.2.0`; full suite passes; screens approved by Derek


## Phase 5, slice 5.1: roles and switches (approved by Derek 2026-12-19)

Full draft as approved: `oversight/SPEC_DRAFT_5_1_roles_switches.md`. After foundation's step 1 is merged, one commit, as in B7:

- Assigning, moving and recalling ask `foundation_caller_can('schedule')` in the scheduling office check. The person check stays on the office check.
- Tests: its existing tests are unchanged and passing. Each permission is tested both ways: a tech with it on is allowed, and an office person with it off is refused at the database with a plain sentence.

## Slice 5.2: work orders (Derek approved 2026-12-20)

The full spec is `oversight/SPEC_DRAFT_5_2_work_orders.md`, approved by Derek on 2026-12-20
("Approve 5.2"). It is part of this SPEC. This module's parts:
- scheduling owns `work_order_people` (one supervisor at most, plus a crew). The certification check moves to the work order, across everyone assigned, and **warns, never blocks**, with today's words prefixed "Warning:". Old functions and views keep today's answers: `scheduling_assign` sets work order 1's supervisor, and `assignments` keeps being written for work order 1. Assigning asks 'schedule'. When work orders are on, the Schedule shows work orders. Tests that expect a refusal for a missing certification change to expect a warning, with `[test-change]` (Derek approved the rule change on 2026-12-19).

## Slice 5.3: field work per work order (Derek approved 2026-12-20)

The full spec is `oversight/SPEC_DRAFT_5_3_field_work.md`, approved by Derek on 2026-12-20
("Approve 5.3"). It is part of this SPEC. This module's parts:
- scheduling shows the "Out" badge per work order and refuses moving or unscheduling a work order while it is out ("This work order is out on <name>'s tablet. Recall it first."). Another work order of the same job stays free to move.

## Slice 5.4: outside and client work, vendors, permits, documents, waits-for, warnings (Derek approved 2026-12-21)

The full spec is `oversight/SPEC_DRAFT_5_4_planning.md`, approved by Derek on 2026-12-21
("Approve 5.4"). It is part of this SPEC. This module's parts:
- scheduling refuses crew on outside and client work orders ("Outside and client work orders aren't done on our tablets. Mark it done here." / "Take the crew off this work order first." as the spec says), shows outside and client work on its day with the vendor or "Client" in place of a crew, and a warning mark from `jobs_work_order_warnings_v1`.

## Slice 5.7: the to-buy list (Derek approved 2026-12-23)

The full spec is `oversight/SPEC_DRAFT_5_7_to_buy.md`, approved by Derek on 2026-12-23
("Approve 5.7"), with the suggested small points. It is part of this SPEC. This module's parts:
- scheduling checks that its warning marks show the new `to_buy` kind from `jobs_work_order_warnings_v1`, and changes only if they don't.

## Slice 5.9: overlap warning, names (Derek approved 2026-12-23)

The full spec is `oversight/SPEC_DRAFT_5_9_names_and_overlap.md`, approved by Derek on 2026-12-23 ("Approve all three"), with the suggested small points. It is part of this SPEC. This module's parts:
- scheduling adds the `overlap` warning (same person, same day, start and expected time on both, times overlap; back-to-back is not; done or cancelled don't count; warns, never blocks) and shows names on the schedule.

## Explore fix #3 (Derek decided 2026-12-28)

An office person with **Assign people** Off keeps the whole shop's Schedule list, read-only, instead of
"My schedule" (rule added under Screens above). Only the right to change it goes, not the view.
