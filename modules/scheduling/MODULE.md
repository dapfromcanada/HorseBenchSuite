# MODULE: scheduling

**Version:** 0.9.4 · **Status:** Phase 1 built (slice h): assigning and the certification check.
Phase 2 database part built (slice i, merged): recall, and the schedule frozen while a job is out
on a tablet. Phase 2 screens (slice j): "Out" badge on the Schedule list, Move refused while out,
`RecallDialog` for jobs' Job page. Outside audit C2: a person (not an agent) makes every
schedule change. Slice 5.1: the 'schedule' permission decides who changes the schedule. Slice 5.2:
crews per work order, and certifications warn, never block. Slice 5.3: out on a tablet and recall,
per work order. Slice 5.4: nobody on outside or client work; they show on the schedule with the
vendor or "Client", and jobs' planning warnings. Slice 5.9: the overlap warning (one person, two
work orders, the same day, times that overlap; warns, never blocks), and names on the schedule for
everyone (`foundation_person_name_v1`) ·
**Last verified against code:** scheduling/explore-3, 2026-12-28 (see the commit)
**Owner of:** `assignments`, `work_order_people` · **Depends on:** foundation, people, jobs, customers

Keep this file short: two pages at most. It describes what the code does now, not plans.

## What it does, in one sentence

The office puts people on work orders (one supervisor, a crew; work order 1 is the job's
assignment to one person on a day); the database refuses another business, a turned-off person,
a past day or a job out on a tablet, and warns, naming every problem, when nobody on it holds a
certification the work order needs, valid on that day.

## Tables it owns

| Table | What one row is | Key columns |
| --- | --- | --- |
| `work_order_people` | One person on one work order (client data, `foundation_protect_table`, audited) | `work_order_id` → jobs' `work_orders` (on delete cascade); `user_id` → `users`; `role` supervisor or crew; one supervisor at most (partial unique index); a person once per work order; `assigned_by`, `assigned_at`. Work order 1's supervisor follows `assignments` (trigger `scheduling_work_order_one`) |
| `assignments` | One job given to one person on one day (client data, `foundation_protect_table`, audited) | `job_id` unique (one per job) → `jobs`; `user_id` → `users`; `work_on` date; `start_time` time (null ok); `expected_minutes` ≥ 0 (null = not given, never a guess); `assigned_by` (null = our side) |

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `people_missing_certifications(user_id, kind_ids, on_day)`, `people_certification_v1` | people | the check; `issued_on` for "isn't valid until" |
| `jobs_job_v1`, `jobs_job_type_v1` | jobs | the job's type and its required certifications; the view's job columns |
| `jobs_mark_scheduled`, `jobs_mark_unscheduled`, `jobs_cancel` | jobs | called inside assign / unassign / cancel (plpgsql: looked up when they run) |
| `jobs_checkout_v1` (`job_id`, `user_id`, `person_name`) | jobs | is the job out, and on whose tablet: `scheduling_assignment_v2`'s three new columns and the "Recall it first" sentence. A SQL view reads it, so jobs' Phase 2 migration must run first |
| `jobs_mark_recalled(job_id, reason)` | jobs | called by `scheduling_recall` (reason already trimmed) |
| `jobs` table (row lock only, inside scheduling's own security definer functions) | jobs | lock the job so two saves queue; status read for done/cancelled |
| `foundation_current_client_id`, `foundation_client_today()`, `foundation_user_v1`, `users` | foundation | who and which business; "today" is the shop's date (finding 54); the Person filter's active people; the active-member check |
| `foundation_person_name_v1` | foundation | names in `scheduling_assignment_v1`/`v2` and `scheduling_work_order_people_v1` (so `supervisor_name`, `crew_names`): own shop, the name only; a tech sees everyone's (slice 5.9, 0.8.1) |
| `foundation_caller_can('schedule')`, `foundation_caller_is_person()` | foundation | inside `scheduling_caller_can_change()`: the 'schedule' permission (slice 5.1; was `foundation_caller_is_office()`, B7), and a person, not an agent (C2). The screens ask `foundation_caller_can('schedule')` too (`useMe`) |
| `customers_customer_v1`, `customers_site_v1` | customers | names on the Schedule list |
| `customers_vendor_v1` | customers | slice 5.4: the vendor's name (`scheduling_work_order_v1.vendor_name`), in place of a crew on outside work |
| `work_order_v1.kind`, `vendor_id`; `jobs_work_order_warnings_v1` | jobs | slice 5.4: outside and client work refuse people (our rule on `work_order_people`); `scheduling_work_order_v1.kind` and `planning_warnings` (the non-certification warnings, in jobs' order) |
| `jobs_work_order_checkout_v1`, `jobs_work_order_out_message(work_order_id)`, `jobs_mark_work_order_recalled(work_order_id, reason)` | jobs | slice 5.3: the Out badge per work order (`scheduling_work_order_v1.checked_out`); the refusal for a work order 2+ that's out; recall per work order |
| `jobs_work_order_status_follow(work_order_id)` | jobs | called by our trigger `scheduling_status_follow` after any change to `work_order_people`: work order 2 and up turns scheduled with a day and a supervisor, open without |
| `work_orders` (row lock and read, inside scheduling's security definer functions), `work_order_certifications`, `work_order_v1`, `jobs_work_orders_on()` | jobs | slice 5.2: which work order, its day, what it needs; the Schedule list shows work orders when the setting is on |
| `SuggestTechs` (`@modules/ai/ui/SuggestTechs`, a screen piece, not the database) | ai | the "Suggest techs" panel under the Schedule list's search row (only for someone who can change the schedule); its approvals go through `scheduling_assign` as the person. Needs ai/suggest-q merged first |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `scheduling_assignment_v1` | `job_id`, `user_id`, `person_name`, `work_on`, `start_time`, `expected_minutes`, `problems` text[] (live phrases; `{}` = fine; open and scheduled jobs only; only for a viewer who may know that person's certification problems: an admin, anyone with the `certifications` permission, the person, our side; anyone else `{}`, 0.9.1), `job_number`, `job_status`, `job_type_id`, `job_type_name`, `usual_labour_minutes`, `customer_id`, `site_id` | jobs (Jobs list, Job page, mark scheduled / unscheduled), reports |
| `scheduling_assignment_v2` (0.2.0) | v1's columns (`problems` also for checked-out jobs), then `checked_out`, `checked_out_by`, `checked_out_by_name` (from `jobs_checkout_v1`; null when not out). v1 is unchanged (CONTRACTS) | scheduling's screens (slice j) |
| `scheduling_check_assignment(job_id, on_day)` | → `kind_id`, `kind_name`, `problem`, `expires_on` (people's, in its order), `valid_from`, `user_id`, `person_name`, `message`; `not_assigned` when none; no rows = fine | `jobs_mark_done` |
| `scheduling_assign(job_id, user_id, work_on, start_time, expected_minutes)` → id | save or move, then `jobs_mark_scheduled` (every save) | Schedule form; known answer 4a-4c |
| `scheduling_unassign(job_id)`, `scheduling_cancel_job(job_id, reason)` | take off (then `jobs_mark_unscheduled`); cancel (take off, then `jobs_cancel`) | jobs' Job page |
| `scheduling_recall(job_id, reason)` | admin / office; job `checked_out`; reason required; then `jobs_mark_recalled` (job back to scheduled, same person and day) | `RecallDialog` (on jobs' Job page) |
| `scheduling_out_sentence(job_id)` | "This job is out on <name>'s tablet. Recall it first." or null | the three writers (internal helper) |
| `scheduling_who_can_do(job_id, on_day)`, `scheduling_people_for_job(job_id, on_day)` | people who can / everyone with `can_do`, `reason`. Everyone for someone with `schedule` (or office with `certifications`), else only themself; `can_do` is always true to the facts; `reason` only for those who may know it (null otherwise, except "not an active member of this business") (0.9.1) | Schedule form; ai's Suggest techs |
| `scheduling_work_order_v1`, `scheduling_work_order_people_v1` (0.5.0) | per work order: jobs' `work_order_v1` columns, then `job_status`, `job_type_id`, `job_type_name`, `customer_id`, `site_id`, `supervisor_id`, `supervisor_name`, `crew_ids`, `crew_names`, `warnings` text[] (each "Warning: ..."), `checked_out`, `checked_out_by`, `checked_out_by_name`; people: `work_order_id`, `user_id`, `person_name`, `role`, `assigned_by`, `assigned_at` | Schedule list and form; jobs, ai, the tablet (docs/DEPENDENCIES.md) |
| `scheduling_set_supervisor(work_order_id, user_id)`, `scheduling_add_crew(work_order_id, user_id)`, `scheduling_remove_person(work_order_id, user_id)` → warnings text[] | 'schedule'; work order 1's supervisor moves the assignment (same day) or takes the job off the schedule | jobs' Work order page |
| `scheduling_work_order_overlaps(work_order_id)` (0.8.0; words 0.9.3) | text[]: "Sofia Duarte is also on Job 1347 · WO 2 from 9:00 AM to 11:00 AM." per person and other work order whose times overlap the same day; no "Warning: " in front; '{}' = none; own business; never raises | jobs (`jobs_work_order_warnings_v1`, kind 'overlap', slice 5.9), `scheduling_work_order_v1.overlap_warnings` |
| `scheduling_recall_work_order(work_order_id, reason)` (0.6.0) | 'schedule', a person, own business; work order 1 = `scheduling_recall`; 2 and up: "This work order isn't out on a tablet.", a reason, then `jobs_mark_work_order_recalled` | `RecallDialog` with `workOrder` (jobs' Work order page) |
| `scheduling_work_order_warnings(work_order_id)` | → text[]: the check across everyone on it, on its own day, open or scheduled only; names only the people this viewer may see (0.9.0) | the view, jobs, ai |
| `scheduling_work_order_cert_warnings(work_order_id, on_day, show_all)` | → text[]: the same check for any day and any status; `show_all` = every name. Our side only (no app user can call it) | `scheduling_work_order_warnings`; jobs' Mark done and check-in (to come) |
| `scheduling_setup_status()` | (`done` true, `missing` `{}`); no row with nobody signed in. No setup step registered | — |

## Rules it enforces

| Rule | Where (constraint, function, screen) | Test |
| --- | --- | --- |
| Certifications warn, never block (slice 5.2): per work order on its day, across everyone on it (the supervisor counts as a holder, needs none). One person: today's sentence with "Warning: " in front ("Warning: Jordan Price can't do this job on Dec 22, 2026: missing Hydraulics repair and Lockout/tagout."); several: "Warning: Nobody on this work order holds Hydraulics repair on Dec 22, 2026."; nobody on it: the same "Nobody on this work order holds ..."; no day yet: always that sentence, without the day, for what nobody active on it holds today (never a name; 0.9.3); not on outside or client work; someone turned off later: "Warning: Jordan Price isn't an active member of this business." A named certification problem is only for an admin, the person, and people with the `certifications` permission; everyone else gets the unnamed sentence. The "isn't an active member" one also goes to people with `schedule` (Derek 2026-12-24) and to office staff whatever their switches say (0.9.4), never to other techs | `scheduling_work_order_warnings` (view `warnings`; the writers return it); `scheduling_assign` saves; the form shows the warnings in a yellow box | `certs.sql`, `work_orders.sql`, `cert_privacy.sql`, `no_day_certs.sql`, `read_only.sql` |
| Who is on a work order: one supervisor at most, a person once ("Tom Kowalczyk is already on this work order."), "This person isn't on this work order." when taking off someone who isn't; refused as the other writers: 'schedule', a person, this business, an active person, not a past day, not done or cancelled, not out on a tablet; app users never write the table ("Use Schedule to change the schedule.") | `scheduling_set_supervisor`, `_add_crew`, `_remove_person`; trigger `scheduling_rules`; unique indexes | `work_orders.sql` |
| Active member of this business; another business's person never named | `scheduling_assign` | `certs.sql`, `rules.sql` |
| Only open or scheduled jobs | `scheduling_assign` | `rules.sql` |
| No past days, against `foundation_client_today()` (never `current_date`) | `scheduling_assign`; form `min` and check | `certs.sql` (time zone far from UTC), `rules.sql` |
| Only a person with the 'schedule' permission assigns, moves, takes off and recalls (admin always; office and tech by switch, shop default, then built-in default: office on, tech off), before scheduling's own checks. Refused: an office person switched off "You can't change the schedule. Ask an admin to turn it on for you."; anyone else "Only an admin or office staff can change the schedule." (42501). Cancel stays on the office check (jobs' `jobs_cancel` needs 'jobs'). Screens follow it (`useMe`: `canChange`, `switchedOff`; `seesAll`: office always sees the whole shop's schedule, Derek 2026-12-28) | `scheduling_caller_can_change()` → `foundation_caller_can('schedule')`; `scheduling_caller_can_cancel()` → `foundation_caller_is_office()` | `rules.sql`, `permissions.sql` (both ways) |
| Only this business's jobs: assign, move, take off, cancel and recall refuse another business's job with "This record belongs to another business." (42501), both ways, and change nothing | the five writers (job looked up with `client_id = me`) | `rules.sql`, `recall.sql`, `cross_business.sql` (real Other Shop and Grand River rows) |
| A person, not an agent, changes the schedule: a token with the `hbs_agent` mark (top level or in `app_metadata`) gets "A person has to do this." (42501) on assign, move, unassign, cancel and recall, before any other check and before jobs is called. Reading stays allowed | `scheduling_caller_can_change()`, first thing in the four writers | `person_check.sql` |
| Only through the functions: "Use Schedule to change the schedule." for any app user's insert / update / delete | trigger `scheduling_rules` | `rules.sql` |
| Job and person in the row's business, our side included; one assignment per job | trigger; unique `job_id` | `rules.sql` |
| All or nothing with jobs' mark functions | one transaction | `rules.sql` |
| Out means frozen: move, take off, cancel refused while the job is out ("This job is out on Tom Kowalczyk's tablet. Recall it first.") | the three writers, before any other check | `recall.sql` |
| Out per work order (slice 5.3): a work order 2+ out on a tablet can't change supervisor or crew ("This work order is out on Tom Kowalczyk's tablet. Recall it first.", jobs' words); the job's other work orders stay free; work order 1 out is the job out, as above. Recall per work order | `scheduling_work_order_for_change`, `scheduling_recall_work_order` | `work_order_out.sql` |
| Outside and client work (slice 5.4): nobody can be supervisor or crew on one, for anyone, our side included ("Outside and client work orders aren't done on our tablets. Mark it done here."); so a job whose work order 1 is outside can't be assigned; ours work orders of the same job stay free. Planning warns, never blocks | `scheduling_work_order_people_rules` (trigger on `work_order_people`) | `outside_work.sql` |
| Recall: 'schedule' permission only, job must be out, reason required; the job returns to scheduled with the same person and day; a later check-in is kept as needs review (jobs) | `scheduling_recall` | `recall.sql` |
| Live problems after a cert or job type changes | view `problems`; `scheduling_check_assignment` | `certs.sql` |

## Screens

| Screen | Layout (list, detail, form, dashboard) | File in `ui/` |
| --- | --- | --- |
| Schedule (office; read-only with "Assign people" off: the same rows and warnings, no Suggest techs) / My schedule (tech, own rows, read-only): 7 days from today by default, by day then time; search; filters person, week from, problems only; red "Problem" badge; amber "Out" status badge for a job out on a tablet (reads `scheduling_assignment_v2`). With work orders on (jobs' setting, the default): one row per work order with a day and someone on it (`scheduling_work_order_v1`): "Work order 1: Hydraulic pump rebuild" under the job, the supervisor and "Crew: ...", amber "Warning" badge and the warning sentences, the badge is the work order's own status ("Out" while that work order is on a tablet, slice 5.3), "Warnings only" filter; outside and client work orders with a day show too (slice 5.4), with the vendor's name or "Client" in the Person column, and jobs' planning warnings join the warning text and mark ("Warning: " in front); person and My schedule match the supervisor or the crew. Off: as before. Only for someone who can change the schedule: ai's "Suggest techs" panel under the search row (it hides itself for techs and with AI off); after an approval the list reloads quietly (`refresh`, no "Loading…", so the panel keeps its other suggestions) | List page | `ScheduleList.tsx` |
| Schedule a job / Move job: day, person (who can do it; "Show everyone, with the reason they can't"; without the `certifications` permission "Show everyone", and "Jordan Price: can't do this job" with no reason), start time, expected time (usual time shown). Saved with warnings: a yellow box, "Saved." and the warnings, "Back to job". A job out on a tablet: only the error box ("This job is out on Marcus Bell's tablet. Recall it first.") and Back to job | Form | `ScheduleForm.tsx` |
| Recall dialog (jobs' Job page renders it behind its "Recall" button; with `workOrder` it recalls one work order: "Recall work order 2 of job 1356 from Tom Kowalczyk's tablet?", `scheduling_recall_work_order`): "Recall job 1356 from Marcus Bell's tablet?", "Reason" box, "Recall" / "Keep it out"; blank reason: "Say why you're recalling it."; calls `scheduling_recall` | Confirm dialog | `RecallDialog.tsx` |

Routes (`index.tsx`, `SchedulingRoutes` under `/m/scheduling/*`): `/m/scheduling`,
`/m/scheduling/job/:jobId`. Any other address under it shows the shell's `NotFound` ("We couldn't find that page."),
address kept as typed (test `tests/e2e/scheduling-not-found.spec.ts`, for shell to copy). The Job page's pieces are jobs' (agreed by mail 2026-12-06).
Node tests: `node --test modules/scheduling/tests/rules.test.ts` (messages word for word the
migration's).

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| mail | scheduling → foundation | `foundation_client_today()` | done: `80b66c3`, merged. Inside security definer functions use the `(client_id)` form |
| mail | scheduling ↔ jobs | `jobs_mark_scheduled` / `_unscheduled` / `_done` | done: `dba3333`, and `1b62531` (mark done's `foundation_client_today(me)`), merged |
| mail | scheduling → shell | seed assignments (both shops, done jobs too), routes, known answer 4a-4c | done in shell's `af9b1ef`; re-take the Schedule phone images after the search row change |
| mail | scheduling ↔ jobs | Recall on the Job page: jobs' "Recall" button renders scheduling's `RecallDialog`; "Out" badge tone `todo` in both lists | done: jobs `30edefb` renders `RecallDialog` |
| mail | scheduling → shell | Playwright for slice (j): Out badge, Move refused while out, Recall dialog (both buttons, blank reason); 18 new images | sent 2026-12-07 with the test code; open |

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
- 2026-12-07: Phase 2 database part (slice i), 0.2.0: `scheduling_recall`; assign / unassign /
  cancel refuse a checked-out job; new view `scheduling_assignment_v2` (v1's columns plus
  `checked_out`, `checked_out_by`, `checked_out_by_name`); v1 unchanged, per CONTRACTS (overseer,
  2026-12-07); test `recall.sql`
- 2026-12-07: Phase 2 screens (slice j): Schedule list and form read `scheduling_assignment_v2`;
  "Out" badge; Move refused while out; `RecallDialog` exported for jobs' Job page; Node tests for
  the recall words (and the word-for-word check now reads both migrations)
- 2026-12-12: outside audit B7: `scheduling_caller_can_change()` now asks foundation's
  `foundation_caller_is_office()` instead of its own role list (migration
  `20261212160300_scheduling_office_check.sql`); same people, same answers
- 2026-12-17: outside audit C2, 0.3.0: `scheduling_caller_can_change()` first refuses a signed-in
  token with the `hbs_agent` mark ("A person has to do this."), so assign, move, unassign, cancel
  and recall need a person (migration `20261217120000_scheduling_person_check.sql`); test
  `person_check.sql`. Until now an agent was stopped only by jobs' check, after scheduling's own
  refusals
- 2026-12-17: ai's "Suggest techs" panel placed on the office Schedule list, under the search row
  (ai's request, ai SPEC Phase 4 part 2); `useLoad` gains `refresh` (load again without
  "Loading…") for the panel's `onChanged`. Needs ai/suggest-q merged first
- 2026-12-18: outside audit Phase 4, T8: new test `cross_business.sql`, with no code change. Using
  real seed rows (Other Shop 1004 and 1005, a scheduled Grand River job), it checks that cancel,
  recall, take off, move and assign each refuse another business's job both ways, and that nothing
  changes. T12: jobs told its `marks.sql` stand-in can go (scheduling's view and functions have
  been there since Phase 1)
- 2026-12-19: slice 5.1 step 3, 0.4.0: `scheduling_caller_can_change()` asks
  `foundation_caller_can('schedule')` instead of `foundation_caller_is_office()` for assign, move, take off and recall; cancel keeps the office check through the new `scheduling_caller_can_cancel()` (migration
  `20261219220000_scheduling_schedule_permission.sql`); the person check stays first. An office person switched off gets
  "You can't change the schedule. Ask an admin to turn it on for you." (overseer-approved). With no
  switches set, same people, same answers. The screens' `useMe().canChange` asks the same
  permission (role default until it answers). Test `permissions.sql`: a tech with it on is allowed,
  an office person with it off is refused and nothing changes, the shop default, back to default
- 2026-12-20: slice 5.2 step 2, 0.5.0: table `work_order_people` (supervisor and crew per
  work order; the seed's and today's assignments become work order 1's supervisors, and a trigger keeps
  it so); the certification check per work order across everyone on it warns, never blocks
  (`scheduling_work_order_warnings`); `scheduling_assign` saves with a warning; writers
  `scheduling_set_supervisor`, `_add_crew`, `_remove_person`; views `scheduling_work_order_v1`,
  `scheduling_work_order_people_v1`; Schedule list shows work orders when the setting is on; the form
  shows warnings after a save. Test `work_orders.sql`; `certs.sql` and `rules.sql` expect warnings
  instead of refusals (Derek approved warn-not-block)
- 2026-12-20: slice 5.2 fix: trigger `scheduling_status_follow` on `work_order_people` calls
  jobs' `jobs_work_order_status_follow`, so work order 2 and up is scheduled with a day and a supervisor
  and open again when the supervisor is taken off. Test `work_order_status.sql`
- 2026-12-20: slice 5.3, 0.6.0: a work order 2+ out on a tablet is frozen in the schedule (jobs'
  "This work order is out on <name>'s tablet. Recall it first."), the job's other work orders stay free;
  `scheduling_work_order_v1`'s Out columns per work order; `scheduling_recall_work_order`; Schedule
  list badge per work order; `RecallDialog` takes a `workOrder`. Tests `work_order_out.sql`,
  `work_order_out.test.ts`
- 2026-12-21: slice 5.4, 0.7.0: nobody stands on an outside or client work order ("Outside and
  client work orders aren't done on our tablets. Mark it done here.", the rule on `work_order_people`,
  so it covers assigning a job whose work order 1 is outside); `scheduling_work_order_v1` gains `kind`,
  `planning_warnings`, `vendor_id`, `vendor_name`; the Schedule list shows outside and client work on
  its day with the vendor or "Client" in the Person column, and jobs' warnings in the warning text
  and mark. Tests `outside_work.sql`, `outside_work.test.ts`; six version lines to 0.7.0 (approved)
- 2026-12-23: slice 5.9, 0.8.0: `scheduling_work_order_overlaps(work_order_id)`: "Sofia Duarte is
  also on WO 1347-2 from 9:00 to 11:00." for each person on two work orders the same day whose
  start and expected times overlap (back-to-back isn't; no time on either, nothing to compare; done
  or cancelled don't count); `scheduling_work_order_v1.overlap_warnings`, and `planning_warnings`
  leaves out jobs' coming 'overlap' kind; the Schedule list and the Schedule form (work order 1,
  after a save) show it with the other warnings. Tests `overlap.sql`, `overlap.test.ts`; seven version lines to 0.8.0.
  The Schedule loads only the week on show (all 342 seeded work orders took 4-5 s, mostly jobs'
  `jobs_work_order_warnings_v1` read per row, and failed the screenshots); "Week from" loads again
  quietly; the Person filter lists every active person (`foundation_user_v1`). The overlap read starts
  from the one work order (0.1-0.3 s for all rows). Tests `schedule_speed.sql` (one week as Tom and
  Priya under 1 s) and four tech-path tests in `overlap.sql`. Loads that overlap (a week picked
  while the first load runs) show only the newest answer (`newestOnly` in `rules.ts`, used by
  `useLoad`); test `newest_load.test.ts`.
- 2026-12-23: slice 5.9, 0.8.1: names on the schedule. `scheduling_assignment_v1`, `v2` and
  `scheduling_work_order_people_v1` (so `supervisor_name` and `crew_names`) take names from foundation's
  `foundation_person_name_v1` (be0cd60, merged in) in place of `foundation_user_v1`, which shows a tech
  only themselves: a tech saw no name on 275 of the seed's rows and now sees every name, the name only.
  Same columns. Test `person_names.sql` (14); eight version lines to 0.8.1.
- 2026-12-23: slice 5.9, 0.8.2: problems only where the viewer may read them. With names showing, jobs
  put a red Problem on other people's jobs for a tech (Tom on Aaron's 1353): people answers "missing" /
  "not an active member" on purpose to anyone who can't read that person (C3). `scheduling_assignment_v1`
  and `v2` now give `problems` only to office or admin, the person, or our side; anyone else `{}`.
  Unchanged: `scheduling_check_assignment`, `scheduling_assign` (they block or send work to review),
  `scheduling_people_for_job`, `scheduling_who_can_do`, `scheduling_work_order_warnings` (definer; the
  crew's warnings for everyone, 5.2). Test `cert_visibility.sql` (12); nine version lines to 0.8.2.
- 2026-12-23: 0.8.3: Tom's "My schedule" stayed on "Loading…" in the full run (menu-prices.spec.ts).
  Jobs' `work_order_v1` reads `scheduling_assignment_v1` once per work order; with no planner statistics
  (a reset, a new shop) the planner walked every job for each work order (352 x 360 on the seed:
  275 ms). `scheduling_assignment_v1` and `v2` now start from the assignment and read its one job by key
  (a lateral lookup behind `offset 0`): Tom's week 55-67 ms on a fresh seed. Same columns, rows and
  rules. Test `schedule_speed_fresh.sql` (6); ten version lines to 0.8.3.
- 2026-12-24: 0.9.0, Derek's answers to the outside audit. D1: a work order that needs a certification and
  has nobody on it warns. D5: a named certification problem is private (the rule above); `scheduling_assignment_v1`
  and `v2` ask for the `certifications` permission too. D3: nothing to change, all eight functions that change
  the schedule already refuse an agent; `cert_privacy.sql` now reads the list from the database, so a new one
  can't be missed. New `scheduling_work_order_cert_warnings` for jobs. The speed tests also time the week
  with every column read (`count(*)` alone let the planner skip the warnings; audit D8).
- 2026-12-24: 0.9.1, the Schedule form's part of D5, with people's 0.7.0 (merge them together): who can do a
  job without saying why. `scheduling_people_for_job` is security definer. Test `who_can_do.sql`.
- 2026-12-25: 0.9.2, audit D8 ("My schedule" stuck on "Loading..."): `scheduling_work_order_v1` finds each work
  order's job by its key, so it is quick with no table statistics too (the first minute after a reset, a restore or a
  new shop's load: 5.8 s before, under 0.1 s now; same rows, columns and rules). Keep the `offset 0`. The screen
  reads the week once on first load, not three times on the development server. Tests `test_schedule_cold.py` (needs
  the local stack), `one_load.test.ts`.
- 2026-12-27: 0.9.3, explore pass #4 and #12. #4: a work order with no day lost every certification warning as soon as
  anyone was on it; now the people on it are checked as of today, and someone turned off is named with no day too
  (`no_day_certs.sql`). #12: the overlap warning says "Job 1347 · WO 2 from 9:00 AM to 11:00 AM".
- 2026-12-27: explore pass #19 (shell's request): a wrong address under `/m/scheduling/` says "We couldn't find that
  page." with a link Home; it jumped to the Schedule with no message. New `tests/e2e/scheduling-not-found.spec.ts`
  (2) with its own config, for shell to place. No database change; version stays 0.9.3.
- 2026-12-28: 0.9.4, explore #3 (Derek): an office person with "Assign people" off sees the whole shop's Schedule, read
  only; it turned into "My schedule". No Suggest techs, and an empty week says "Nothing scheduled this week." The
  database gave her the rows already; it now also keeps "isn't an active member" for office staff with
  `certifications` off too. Tests `read_only.sql`, `rules.test.ts`, `tests/e2e/scheduling-read-only.spec.ts` (2, for shell).
