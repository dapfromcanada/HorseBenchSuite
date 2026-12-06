# MODULE: scheduling

**Version:** 0.1.0 · **Status:** Phase 1 built (slice h): assigning and the certification check.
Merged foundation `80b66c3` and jobs `dba3333` + `1b62531`; full suite green on shell's
integration branch with the seed's assignments ·
**Last verified against code:** scheduling/phase1, 2026-12-06 (see the commit)
**Owner of:** `assignments` · **Depends on:** foundation, people, jobs, customers

Keep this file short: two pages at most. It describes what the code does now, not plans.

## What it does, in one sentence

The office assigns a job to one person on a day; the database refuses it, naming every problem,
unless that person is active and holds every certification the job type needs, valid on that day.

## Tables it owns

| Table | What one row is | Key columns |
| --- | --- | --- |
| `assignments` | One job given to one person on one day (client data, `foundation_protect_table`, audited) | `job_id` unique (one per job) → `jobs`; `user_id` → `users`; `work_on` date; `start_time` time (null ok); `expected_minutes` ≥ 0 (null = not given, never a guess); `assigned_by` (null = our side) |

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `people_missing_certifications(user_id, kind_ids, on_day)`, `people_certification_v1` | people | the check; `issued_on` for "isn't valid until" |
| `jobs_job_v1`, `jobs_job_type_v1` | jobs | the job's type and its required certifications; the view's job columns |
| `jobs_mark_scheduled`, `jobs_mark_unscheduled`, `jobs_cancel` | jobs | called inside assign / unassign / cancel (plpgsql: looked up when they run) |
| `jobs` table (row lock only, inside scheduling's own security definer functions) | jobs | lock the job so two saves queue; status read for done/cancelled |
| `foundation_current_client_id`, `foundation_client_today()`, `foundation_user_v1`, `users` | foundation | who and which business; "today" is the shop's date (finding 54); names; the active-member check |
| `customers_customer_v1`, `customers_site_v1` | customers | names on the Schedule list |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `scheduling_assignment_v1` | `job_id`, `user_id`, `person_name`, `work_on`, `start_time`, `expected_minutes`, `problems` text[] (live phrases; `{}` = fine; open and scheduled jobs only), `job_number`, `job_status`, `job_type_id`, `job_type_name`, `usual_labour_minutes`, `customer_id`, `site_id` | jobs (Jobs list, Job page, mark scheduled / unscheduled), reports |
| `scheduling_check_assignment(job_id, on_day)` | → `kind_id`, `kind_name`, `problem`, `expires_on` (people's, in its order), `valid_from`, `user_id`, `person_name`, `message`; `not_assigned` when none; no rows = fine | `jobs_mark_done` |
| `scheduling_assign(job_id, user_id, work_on, start_time, expected_minutes)` → id | save or move, then `jobs_mark_scheduled` (every save) | Schedule form; known answer 4a-4c |
| `scheduling_unassign(job_id)`, `scheduling_cancel_job(job_id, reason)` | take off (then `jobs_mark_unscheduled`); cancel (take off, then `jobs_cancel`) | jobs' Job page |
| `scheduling_who_can_do(job_id, on_day)`, `scheduling_people_for_job(job_id, on_day)` | people who can / everyone with `can_do`, `reason` | Schedule form |
| `scheduling_setup_status()` | (`done` true, `missing` `{}`); no row with nobody signed in. No setup step registered | — |

## Rules it enforces

| Rule | Where (constraint, function, screen) | Test |
| --- | --- | --- |
| Certified on the work day, every problem named (missing grouped "missing A and B"; expired, not yet valid, archived each named) | `scheduling_assign` via `scheduling_cert_sentence`; form shows the refusal | `certs.sql` |
| Active member of this business; another business's person never named | `scheduling_assign` | `certs.sql`, `rules.sql` |
| Only open or scheduled jobs | `scheduling_assign` | `rules.sql` |
| No past days, against `foundation_client_today()` (never `current_date`) | `scheduling_assign`; form `min` and check | `certs.sql` (time zone far from UTC), `rules.sql` |
| Only admin / office change the schedule | the three writers (`auth.uid()`) | `rules.sql` |
| Only through the functions: "Use Schedule to change the schedule." for any app user's insert / update / delete | trigger `scheduling_rules` | `rules.sql` |
| Job and person in the row's business, our side included; one assignment per job | trigger; unique `job_id` | `rules.sql` |
| All or nothing with jobs' mark functions | one transaction | `rules.sql` |
| Live problems after a cert or job type changes | view `problems`; `scheduling_check_assignment` | `certs.sql` |

## Screens

| Screen | Layout (list, detail, form, dashboard) | File in `ui/` |
| --- | --- | --- |
| Schedule (office) / My schedule (tech, own rows, read-only): 7 days from today by default, by day then time; search; filters person, week from, problems only; red "Problem" badge | List page | `ScheduleList.tsx` |
| Schedule a job / Move job: day, person (who can do it; "show everyone" with the reason), start time, expected time (usual time shown) | Form | `ScheduleForm.tsx` |

Routes (`index.tsx`, `SchedulingRoutes` under `/m/scheduling/*`): `/m/scheduling`,
`/m/scheduling/job/:jobId`. The Job page's pieces are jobs' (agreed by mail 2026-12-06).
Node tests: `node --test modules/scheduling/tests/rules.test.ts` (messages word for word the
migration's).

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| mail | scheduling → foundation | `foundation_client_today()` | done: `80b66c3`, merged. Inside security definer functions use the `(client_id)` form |
| mail | scheduling ↔ jobs | `jobs_mark_scheduled` / `_unscheduled` / `_done` | done: `dba3333`, and `1b62531` (mark done's `foundation_client_today(me)`), merged |
| mail | scheduling → shell | seed assignments (both shops, done jobs too), routes, known answer 4a-4c | done in shell's `af9b1ef`; re-take the Schedule phone images after the search row change |

## Known limits

- One person per job; no working hours, time off or capacity (later, per SPEC).
- `problems` is computed live per row (people's check); fine for the fake shop's size.

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-06: Phase 1 (slice h): `assignments`, the writers, the check, the view, the Schedule list
  and form; tests `certs.sql`, `rules.sql`, `tests/rules.test.ts`
- 2026-12-06: `rules.sql` "our side may load history" no longer depends on job 1001 having no
  seeded assignment; Schedule list on touch puts the search on its own full-width row, filters
  below
