# MODULE: jobs

**Version:** 0.8.0 · **Status:** Phases 1 and 2 built and merged; Phase 3 slice (k) merged; slice (l) (tablet Parts tab, Job page pieces) built on `jobs/phase3` · **Last verified against code:** branch `jobs/slice-5-3-tablet`, from shell's b60bb9b (on jobs' abed88e) with scheduling's 4a486cc (2026-12-20)
**Owner of:** `job_types`, `job_type_certifications`, `jobs`, `job_numbers`, `job_checkouts`, `job_checkins`, `job_time_entries`, `job_notes`, `job_photos`, storage bucket `job-photos` · **Depends on:** foundation, customers, people, scheduling

Keep this file short: two pages at most. It describes what the code does now, not plans.

## What it does, in one sentence

The office keeps job types (each with the certifications the work needs) and creates numbered
jobs for a customer's site and machine, which it can edit and cancel; scheduling moves a job to
scheduled and back through jobs' functions, and the assigned person (or the office) marks it done
(a certification problem on the done date is a warning, saved with the job; slice 5.2). In the database (no screens yet),
the assigned tech can take a scheduled job out onto a tablet and check the work back in exactly
once: applied (job done) when every check passes, otherwise kept as "needs review" for the office.

## Tables it owns

All client data: `foundation_protect_table`, `foundation_audit()` on every change.

| Table | What one row is | Key columns |
| --- | --- | --- |
| `job_types` | A kind of work | `name` (unique per business, any case, archived included), `usual_labour_minutes` (≥ 0, optional), `archived_at` |
| `job_type_certifications` | One certification a job type needs | `job_type_id`, `kind_id` → people's `certification_kinds`; unique pair |
| `jobs` | One job | `number` (`unique (client_id, number)`, given by the database), `customer_id`, `site_id`, `equipment_id` (optional) → customers' tables; `job_type_id`; `description`; `due_on`; `status` (`open`, `scheduled`, `checked_out`, `done`, `cancelled`); `done_on`, `labour_minutes`, `done_note`, `done_by`, `done_warnings` (text[], Mark done's certification warnings, `{}` when none; only Mark done writes it, trigger `jobs_rules_done_warnings`), `cancel_reason`; `created_by` |
| `job_numbers` | A business's next job number | `client_id` (one row), `next_number` ≥ 1 |
| `work_orders` | One part of a job (slice 5.2) | `job_id`, `number` within the job (1, 2, 3..., given by the database), `title` (not blank), `status` (`open`, `scheduled`, `done`, `cancelled`; only through functions), `work_on`, `start_time`, `expected_minutes` (≥ 0), `notes` (trimmed, blank = null), `created_by`; `unique (job_id, number)` |
| `work_order_certifications` | One certification a work order needs | `client_id`, `work_order_id`, `kind_id` → people's `certification_kinds`; unique pair |
| `jobs_settings` | A business's jobs settings | `client_id` (one row; made with the business's first job type), `work_orders_on` (default on; only an admin changes it), `time_per_person_on` (slice 5.3; default on; admin only) |
| `job_checkouts` | One work order taken onto one tablet | `job_id`, `work_order_id` (slice 5.3; none given = work order 1), `user_id`, `device_id`, `work_on`, `packet` jsonb (as sent), `state` (`out`, `checked_in`, `recalled`), `checked_out_at`, `checked_in_at`, `recalled_at`, `recalled_by`, `recall_reason`; one `out` row per work order (partial unique index; was per job) |
| `job_checkins` | One check-in from a tablet | `id` (made on the tablet: exactly once), `checkout_id`, `received_at`, `outcome` (`applied`, `needs_review`), `problems` text[], `warnings` text[] (slice 5.2: certification warnings, `{}` when none), `done_on`, `reviewed_by`, `reviewed_at`, `review_note`, `parts_used` jsonb (Phase 3: the tablet's parts lines exactly as sent, an array, default `[]`; kept even when inventory refuses a line) |
| `job_time_entries`, `job_notes`, `job_photos` | Work typed on the tablet | `id` (tablet), `job_id`, `checkin_id`, `user_id`; time: `work_order_id` (slice 5.3), `user_id` the person it's for, `entered_by` (who typed it), `work_on`, `minutes` > 0; note: `body` (not blank), `written_at`; photo: `storage_path` `<client_id>/<job_id>/<id>.jpg`, `taken_at`, `caption` |

App users read the five field-work tables (own business) but never write them: only jobs'
functions do (trigger `jobs_rules`: "Field work is saved only by taking a job out and checking it
in."). Photos: private bucket `job-photos`; a signed-in person reads and adds files only under
their business's folder (`storage.foldername(name)[1]`); no update or delete rule.

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `customers_check_place` | customers | Every new job, and every change of its customer, site or machine |
| `customers_customer_v1`, `customers_site_v1`, `customers_equipment_v1` | customers | Names on the screens; the Job form's choices |
| `people_certification_kind_v1` | people | A job type's certifications: must be the business's own (app users) and not archived; names on the screens |
| `scheduling_assignment_v1` | scheduling | Who is assigned when (Jobs list, Job page, Mark done); `problems` text[] for the "Problem" badge; mark scheduled / unscheduled check a row exists |
| `scheduling_check_assignment(job_id, on_day)` | scheduling | Mark scheduled (for `work_on`), mark done and check-in (for `done_on`): no rows = fine; read by column name |
| `scheduling_cert_sentence(person_name, user_id, kind_ids, on_day)` | scheduling | Check-out: the refusal sentence for the assignment's day ("Tom Kowalczyk can't do this job on ...") |
| `inventory_packet_parts(job_id)` | inventory | Phase 3, check-out: the packet's `parts` (`allocated` [{item_id, part_number, name, unit, qty}], `list` [{item_id, part_number, name, unit, category, barcode}]), only when `foundation_module_is_on('inventory')` |
| `inventory_apply_checkin(checkin_id, job_id, lines, outcome)` | inventory | Phase 3, check-in: parts used, inside `jobs_check_in`'s transaction, after the check-in row is saved, in a savepoint; 42501 = a refused line (needs review); anything else refuses the whole check-in. Seam agreed by mail 2026-12-09 |
| `foundation_module_is_on('inventory')` | foundation | Phase 3: parts only when the add-on is on |
| `storage.objects` (`job-photos` rows) | Supabase storage | Check-in: every listed photo must already be uploaded |
| `scheduling_unassign`, `scheduling_cancel_job` (RPC), route `/m/scheduling/job/:jobId` | scheduling | The Job page's Take off schedule, Cancel job (scheduled), Schedule and Move |
| `foundation_client_today(client_id)`, `clients.time_zone` | foundation | Mark done and check-in: "in the future" means after the shop's own today; check-in turns the check-out and recall times into shop dates. The business is passed: inside the definer function the no-argument form sees "our side" and refuses |
| `foundation_client_v1.time_zone` | foundation | The Mark done form's default date: the shop's today (`todayIn` in `ui/rules.ts`) |
| `customers.client_id`, `certification_kinds.client_id` (tables) | customers, people | **Our side only** (seed, scripts: no signed-in business, so the views show nothing): the business check on a job's customer and a job type's certification. In `docs/DEPENDENCIES.md` |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `jobs_job_v1` | `id`, `number`, `customer_id`, `site_id`, `equipment_id`, `job_type_id`, `job_type_name`, `status`, `due_on`, `done_on`, `labour_minutes`, `created_at` | scheduling, customers (history tabs), money, reports |
| `jobs_job_type_v1` | `id`, `name`, `required_kind_ids` uuid[] (empty = none), `usual_labour_minutes`, `archived` | scheduling |
| `jobs_cancel(job_id, reason)` | open → cancelled | the Job screen; `scheduling_cancel_job` (after unscheduling) |
| `jobs_mark_scheduled(job_id)` | open → scheduled; on a scheduled job only the checks (a move). Refuses unless scheduling's view has the job and its check for `work_on` finds the person assigned and active (certification problems only warn, slice 5.2) | `scheduling_assign` |
| `jobs_mark_unscheduled(job_id)` | scheduled → open; on an open job nothing. Refuses while scheduling's view still has the job | `scheduling_unassign`, `scheduling_cancel_job` |
| `jobs_mark_done(job_id, done_on, labour_minutes, note)` | scheduled → done; `done_by` = the assigned person | the Mark done form |
| `jobs_save_job_type(job_type_id, name, usual_labour_minutes, kind_ids)` | a type and its whole certification list, all or nothing | the Job type form |
| `jobs_setup_status()` | (`done`, `missing`) | `foundation_setup_overview()` |
| `jobs_checkout_v1` | Out check-outs only: `job_id`, `checkout_id`, `user_id`, `person_name`, `device_id`, `work_on`, `checked_out_at` (order agreed with scheduling) | scheduling (recall, schedule screens); Job page, Jobs list (slice j) |
| `jobs_field_work_v1` | One row per item: `job_id`, `kind` (time, note, photo), `item_id`, `checkin_id`, `user_id`, `needs_review`, `problems`, `reviewed`, `work_on`, `minutes`, `body`, `storage_path`, `caption`, `at` | Job page (slice j); later money, reports |
| `jobs_check_out(job_id, device_id)` | scheduled → checked_out; returns the packet (`checkout_id`, `job_id`, `client_id`, `user_id`, `person_name`, `device_id`, `work_on`, `start_time`, `expected_minutes`, `warnings` (slice 5.2), `job_number`, `description`, `due_on`, `job_type`, `certifications`, `customer`, `customer_contact`, `customer_phone`, `site`{...}, `machine`{...} or null, `checked_out_at`; Phase 3: `parts` from inventory, only when the inventory add-on is on, the key absent when off) | the tablet |
| `jobs_check_in(checkin jsonb)` | `{id, client_id, user_id, checkout_id, done_on, time_entries[], notes[], photos[], parts_used[]}` → `{checkin_id, outcome, problems}` (Phase 3: `parts_used` [{id, item_id, qty}] passed to inventory) | the tablet's sync (shell) |
| `jobs_my_checkout_state_v1` | The signed-in person's own check-outs only: `checkout_id`, `job_id`, `state` (out, checked_in, recalled), `recalled_at`, `recall_reason`, `recalled_on` (the shop's date). Migration `20261209300200_jobs_my_checkout_state.sql` (agreed with shell 2026-12-07) | the tablet's sync (shell), to show a recall |
| `jobs_review_field_work(checkin_id, note)` | marks a needs-review check-in reviewed; never changes the job | Job page (slice j) |
| `jobs_mark_recalled(job_id, reason)` | out check-out → recalled; job checked_out → scheduled; assignment untouched | `scheduling_recall` only |
| `work_order_v1` | One row per work order: `id`, `job_id`, `job_number`, `number`, `title`, `status`, `work_on`, `start_time`, `expected_minutes` (work order 1: its job's assignment's while it has one, else its own), `notes`, `required_kind_ids` uuid[], `job_type_id`, `customer_id`, `site_id`, `created_at` | scheduling, ai (slice 5.2); the Work order screens |
| `jobs_save_work_order(work_order_id, job_id, title, work_on, start_time, expected_minutes, notes, kind_ids)` | a work order and its whole certification list, all or nothing (kind_ids null = leave as is; a new one starts with its job type's) | the Work order form |
| `jobs_mark_work_order_done(work_order_id)`, `jobs_cancel_work_order(work_order_id)` | open or scheduled → done; open → cancelled. Never the job's last unfinished one (the job's Mark done or Cancel job does that) | the Work order page |
| `jobs_work_order_status_follow(work_order_id)` | work order 2 and up: open → scheduled with a day and a supervisor, back to open when either goes; nothing for work order 1 (follows its job), done or cancelled. Our side only; jobs' trigger calls it when the day changes | scheduling's trigger on `work_order_people` (requested 2026-12-20) |
| `jobs_check_out_work_order(work_order_id, device_id)` | slice 5.3: takes out one work order, only for its supervisor; two of one job can be out at once; work order 1 out = the job checked_out. The packet adds `work_order_id`, `work_order_number`, `work_order_title`, `work_order_notes`, `crew` (user_id, name, role), `time_per_person`; `warnings` are scheduling's for the work order; `parts`: inventory's per work order once it exists (until then work order 1 only, the job's) | shell's tablet |
| `jobs_mark_work_order_recalled(work_order_id, reason)`, `jobs_work_order_out_message(work_order_id)` | slice 5.3: recall one work order (work order 1: the job back to scheduled); "This work order is out on <name>'s tablet. Recall it first." | scheduling |
| `jobs_work_order_checkout_v1`, `jobs_my_work_order_checkout_state_v1` | slice 5.3: who has which work order out; the tablet's own check-outs with their work order | scheduling, shell, the Work orders tab |
| `jobs_time_per_person_on()`, `jobs_set_time_per_person_on(is_on)` | slice 5.3: "Time per person" (default on; admin only). Off: the packet says one total, saved under the supervisor | shell's Settings |
| `jobs_work_orders_on()`, `jobs_set_work_orders_on(is_on)` | the business's "Work orders" setting (no row = on); setting it: admin only | the Job page; shell's Settings (slice 5.2 step 5) |

Module row `jobs` (core); `module_versions` jobs `0.8.0` (slice 5.3 field work per work order, migration `20261220170000_jobs_field_work_per_work_order.sql`; 0.7.3 slice 5.2 work order status, migration `20261220150000_jobs_work_order_status.sql`; 0.7.2 slice 5.2 check-in warns too, migration `20261220123000_jobs_checkin_cert_warning.sql`; 0.7.1 slice 5.2 certifications warn, migration `20261220120000_jobs_cert_warnings.sql`; 0.7.0 slice 5.2 work orders, migration `20261220101500_jobs_work_orders.sql`; after 0.6.0, slice 5.1 permissions; after 0.5.1, time own only; 0.5.0, outside audit C2; 0.4.3, the exploratory pass fixes, came before it); setup step "Jobs" (required, after
foundation and people, screen `/m/jobs/types`).

## Rules it enforces

All in the trigger `jobs_rules` on each table (after foundation's wall), `jobs_cancel` or the three mark functions (migration `20261207300200_jobs_slice_h.sql`; all security definer, checking the caller by `auth.uid()`).

| Rule | Where | Test |
| --- | --- | --- |
| A tech reads only their own check-outs and packets; office and admin read everyone's in their business (outside audit C3) | restrictive row rule `jobs_own_packets` on `job_checkouts` (also through `jobs_checkout_v1`) | `own_packets.sql` |
| A person reads their own time entries, and other people's only with the `see_others_time` permission (slice 5.1; by default office and admin have it, techs don't); jobs, notes and photos stay readable to the whole business (Derek 2026-12-12, "Jobs yes, time own only") | restrictive row rule `jobs_own_time` on `job_time_entries`, asking `foundation_caller_can('see_others_time')` (also through `jobs_field_work_v1`; migrations `20261213115500_jobs_own_time.sql`, `20261219213100_jobs_permissions.sql`). Jobs' own sums run as the owner and still see all | `time_own_only.sql` |
| Job photos are pictures only (JPEG, PNG, HEIC, WebP), at most 10 MB each (outside audit C4); the tablet refuses others before saving with "Only photos can be added (JPEG, PNG, HEIC or WebP), up to 10 MB." | bucket `job-photos` `allowed_mime_types` and `file_size_limit` (10485760), migration `20261212171200_jobs_photo_limits.sql`; `checkPhoto` in `rules.ts`, used by the tablet's Take photo | `photo_limits.sql`, `tests/test_photo_limits.py` (uploads as Tom through the API), `rules.test.ts` |
| Adding and changing jobs, job types, their certifications and the next number, cancelling, and marking someone else's job done need the `jobs` permission (slice 5.1; by default admin and office have it, techs don't): `jobs_caller_can_change` asks `jobs_caller_has_jobs` (person check, then `foundation_caller_can('jobs')`). A tech without it keeps "Only an admin or office staff can change jobs." / "Only the person assigned, an admin or office staff can mark this job done."; an office person with it switched off gets "You can't change jobs. Ask an admin to turn it on for you." / "You can't mark other people's jobs done. Ask an admin to turn it on for you." The assigned person's own Mark done needs no permission. Scheduling's three calls (`jobs_mark_scheduled`, `_unscheduled`, `_recalled`) accept `schedule` or `jobs` (`jobs_caller_can_book()`; overseer 2026-12-19); an office person with both off gets "You can't change the schedule. Ask an admin to turn it on for you."; Reviewed stays on the office check, `jobs_caller_is_office()` (migration `20261219213100_jobs_permissions.sql`) | `jobs_require_changer` in each trigger, `jobs_cancel`, `jobs_save_job_type`, `jobs_mark_done` | `rules.sql`, `numbers.sql`, `permissions.sql`, `tests/e2e/jobs-permissions.spec.ts` |
| A person makes every change (outside audit C2): a signed-in token with the hbs_agent mark (top level or in app_metadata) is refused, "A person has to do this." (42501), before anything changes: adding or changing jobs, job types, their certifications, the next number; cancel; mark scheduled, unscheduled, done (the assigned tech's own too), recalled; Reviewed. `jobs_caller_can_change` asks foundation's `foundation_caller_is_person()` first (signed-in tokens only; migration `20261213114500_jobs_person_check.sql`). The tablet's check-out and check-in stay as they were | `jobs_caller_can_change` (every caller above) | `person_check.sql` |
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
| Mark scheduled / unscheduled: admin or office only; scheduled only with an assignment whose person is active ("This job has no valid assignment, so it can't be scheduled."); a certification problem doesn't refuse (slice 5.2, warn not block); open only once it's gone ("Take the job off the schedule first.") | `jobs_mark_scheduled`, `jobs_mark_unscheduled` | `marks.sql` |
| Out means frozen: edit, cancel, mark scheduled (a move), unscheduled and mark done refuse while out ("This job is out on Tom Kowalczyk's tablet. Recall it first.") | trigger `jobs_rules_out` on `jobs` (app users), `jobs_open_or_scheduled`, `jobs_cancel` (migration `20261209300000_jobs_phase2.sql`) | `checkout.sql` |
| Check-out, refused in this order: another business's job; already out ("This job is already out on Tom Kowalczyk's tablet."); not scheduled ("Only a scheduled job can be taken out."); not the assigned, active person ("Only the person assigned to this job can take it out."); blank device id ("This device has no id. Reload the app and try again."). A certification problem on the assignment's day doesn't refuse (slice 5.2): the packet's `warnings` holds it ("Tom Kowalczyk's Lockout/tagout expired on Dec 12, 2026."; `[]` when none), shown on the tablet in a yellow box | `jobs_check_out`, `jobs_cert_warning` (migration `20261220120000_jobs_cert_warnings.sql`) | `checkout.sql`, `cert_warnings.sql` |
| Recall: admin or office only; a reason, not blank ("Say why you're recalling it.", scheduling's words; finding 57, migration `20261209300100_jobs_recall_reason.sql`); only an out job ("This job isn't out on a tablet."); reason trimmed | `jobs_mark_recalled` | `checkout.sql` |
| Check-in, refused (nothing saved, the work stays on the tablet): someone else's ("This work belongs to someone else. It's kept on this tablet; ask the office."); a photo not in storage ("A photo didn't upload. It will try again.", code P0002); no id, no done day, an empty note or time of 0 | `jobs_check_in` | `checkin.sql` |
| Check-in exactly once: the same id returns the first answer and changes nothing; an item id already saved is kept once | `jobs_check_in` (check-out row locked first) | `checkin.sql` |
| Check-in needs review (saved, job and check-out unchanged), every reason named: recalled ("This job was recalled on Dec 9, 2026 before this work arrived."); already checked in; done day before the check-out's shop date or after today ("The done day (Dec 20, 2026) is outside the time this job was out."); scheduling's check for the done day: nobody assigned, a turned-off person (mark done's sentences). A certification problem is not a reason (slice 5.2): it's kept in `job_checkins.warnings` ("Tom Kowalczyk's Lockout/tagout expired on Dec 19, 2026."), and on the job's `done_warnings` when applied; the answer has `warnings` only when there is one; the Field work tab shows it in a yellow box | `jobs_check_in` (migration `20261220123000_jobs_checkin_cert_warning.sql`) | `checkin.sql`, `checkin_warnings.sql` |
| Parts (Phase 3): the packet has `parts` only with the inventory add-on on; parts used land once with the check-in (inventory's exactly-once line ids); an applied check-in with no lines still lets inventory return the job's unused parts; a line inventory refuses (another business's part, or the add-on off) makes the check-in needs review, "A part on this check-in isn't in this business.", the job not done, the lines kept on `parts_used`; a line the app never sends (qty 0, part of an "each") refuses the whole check-in | `jobs_check_out`, `jobs_check_in` (migration `20261211050000_jobs_parts.sql`) | `checkin.sql` |
| Review: admin or office; needs-review only ("This check-in doesn't need review."), once ("This check-in is already reviewed."); never changes the job | `jobs_review_field_work` | `checkin.sql` |
| Mark done: scheduled first ("Schedule this job before marking it done."); a done date ("Choose the done date."), not after the shop's today ("The done date can't be in the future."); time worked ≥ 0 ("Add the time worked."); the person assigned, an admin or office ("Only the person assigned, ..."); the assigned person active on the done date ("Aaron Little isn't an active member of this business. This job can't be marked done for that day."). A certification problem on the done date doesn't refuse (slice 5.2): it's saved in `done_warnings`, every problem named ("Tom Kowalczyk's Lockout/tagout expired on Dec 12, 2026."), and shown on the done Job page in a yellow box, "Warning: …" | `jobs_mark_done` | `marks.sql`, `cert_warnings.sql` |
| At most 24 hours per person per day (E3). A day counts time from applied check-ins (by its work day, or the done day when blank) and the time worked of jobs marked done for that person that day with no applied check-in time (`jobs_day_minutes`). Mark done over 24 h is refused ("Tom Kowalczyk would have more than 24 hours on Dec 12, 2026.", `jobs_day_words`); a check-in that would go over is kept as needs review with that sentence for each day; exactly 24 h is fine (migration `20261212201500_jobs_day_limit.sql`) | `jobs_mark_done`, `jobs_check_in` | `day_limit.sql` |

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
| Jobs (`/m/jobs`): number, status, customer, site, job type, due, assigned (person, day); 50 a page ("Jobs 1–50 of 360", Previous, Next; only when there is more than one page; a search or filter starts again at the first page); if the list can't load, the error box, "Jobs already on this tablet are in My jobs." and the buttons My jobs and Try again (shell's request E5: the server unreachable while the device is online); search number/customer/machine; status filter (with "Out", and "Needs review": jobs with a check-in not yet reviewed); "My jobs" button for everyone (to `/m/jobs/tablet`: the menu has one item per module, so this is how a tech reaches the field screen); Add job | List | `JobsList.tsx` |
| Job (`/m/jobs/job/:jobId`): "Job 1361", badge, side panel (customer, site, machine, job type, certifications needed, due), Details tab; scheduled: "Assigned" (person, day, red "Problem" badge). Open: Cancel job, Edit job, Schedule. Scheduled: Cancel job (via `scheduling_cancel_job`), Take off schedule (asks), Edit job, Move, Mark done. Cancel asks ("Cancel job" / "Keep job"). **Out** (`checked_out`): badge "Out", side panel "Out: Out on Tom Kowalczyk's tablet since Dec 9, 2026" (`jobs_checkout_v1`, the shop's date) and Assigned; the only button is Recall (admin/office), which opens scheduling's `RecallDialog` (`@modules/scheduling/ui`; its words, its Reason box, `scheduling_recall`). A red "Needs review" badge beside the status while any check-in needs review | Detail | `JobPage.tsx` |
| Job page, **Field work** tab: applied time (h/min on day), notes (with the shop's date), photos (signed links from `job-photos`); each needs-review check-in apart with its red badge, its reasons and its items, and Reviewed (asks, optional note, `jobs_review_field_work`); a reviewed one shows "Reviewed on ..." and its note | Detail tab | `FieldWork.tsx` |
| Job page, **Parts** tab (Phase 3): inventory's `JobPartsTab` (its component, placed here), only when `foundation_module_is_on('inventory')`; and the side-panel fact **Invoice**: money's `JobInvoice` ("Make invoice" on a done job, or the invoice's number, badge and balance), only for Admin/office and when money is on. Both agreed by mail 2026-12-09 | Detail tab, side-panel fact | `JobPage.tsx` (`loadModuleOn` in `data.ts`) |
| Mark done (`/m/jobs/job/:jobId/done`): who is assigned for which day; done date (the shop's today by default, shown), time worked (hours, minutes), note; the database's refusal in the error box, nothing saved | Form | `MarkDone.tsx` |
| Add / Edit job (`/m/jobs/new`, `/m/jobs/job/:jobId/edit`) | Form | `JobForm.tsx` |
| Job types (`/m/jobs/types`, the setup step's screen): list, archive / bring back, first or next job number | List | `JobTypes.tsx` |
| Add / Edit job type (`/m/jobs/types/new`, `/m/jobs/types/:typeId`) | Form | `JobTypes.tsx` |

**Field screens** (tablet; seam with shell agreed by mail 2026-12-07). They read and write only
shell's offline store `@/lib/offline`, so they work with no signal; each shows the offline banner
(`OfflineBanner`, in jobs for now: "Offline · 1 job not synced", "Online · All synced",
"Online · Syncing…", Sync now).

| Screen | Layout | File in `ui/` |
| --- | --- | --- |
| My jobs (`/m/jobs/tablet`): the jobs on this tablet (badge Out / Finished / Recalled with "Recalled by the office: <reason>" / Not synced with the server's sentence), then, online, the jobs scheduled for me with Take out (`scheduling_assignment_v1`). On a phone: no Take out, and the SPEC's "Use a tablet to take a job out. On a phone, mark it done online." | List | `Tablet.tsx` |
| The job on the tablet (`/m/jobs/tablet/:checkoutId`): side panel from the packet (customer, contact, site, machine, job type, certifications needed, day, due); tabs Details, Time (hours, minutes, Add time; total), Notes (Add note), Photos (Take photo: camera or file); Finish job asks for the done day (the shop's today by default; time zone saved while online). After Finish, nothing more can be added; the store syncs. Add time refuses more than 24 hours on the shop's today for this person across the jobs on this tablet (the database's sentence, nothing added). Once checked in and gone from the tablet, the page says "Job 1354 was checked in." (or "... The office will review it."), from the store's answers. Long descriptions and notes wrap | Detail | `Tablet.tsx` |
| Slice 5.3, work orders on (`Tablet.tsx`) | My jobs lists my scheduled work orders from `scheduling_work_order_v1` (I'm the supervisor or on the crew; not out), one row each: "Job 1361 · WO 4 Rig and move · Supervisor" or "· Crew"; only the supervisor gets Take out (`takeOutWorkOrder`). A work order on the tablet shows the same line. Its screen: work order 2 and up is titled "Job 1361, work order 4" and finishes with "Finish work order" ("Finish work order 4 of job 1361?"); work order 1 keeps the job's words. Side panel adds Work order (WO n title) and Crew (names only); Details adds the work order's notes; warnings in the yellow box as before. Time: with "Time per person" on and a crew, one Hours/Minutes row per person ("Aaron Little hours"), one Add time saves the filled rows (24 hours a day checked per person), lines show the person; otherwise one row as before. Work orders off: exactly as before. | `jobs-tablet-work-orders.spec.ts` |
| The job on the tablet, **Parts** tab (Phase 3), only when the packet has `parts`: the parts on the job ("4 L on this job"), each with a "Used" box and Save (blank clears); then "Add part" (a "Part" select from the packet's list, a "Used" box). Checks as inventory: "Enter more than 0.", "SK-220 is counted in whole units.". Saved through shell's store (`setPartUsed`, `clearPartUsed`, `partsUsedOn`); after Finish read-only ("Used: 4 L") | Detail tab | `TabletParts.tsx`, rules in `rules.ts` |

Checks and words shared with the Node tests: `ui/rules.ts` (`tests/rules.test.ts` also checks
each message is word for word in the migration).

Work orders (slice 5.2, while the business's "Work orders" setting is on, the default): the Job page
gets a **Work orders** tab (No., Title, Day, Supervisor, Crew, Status, Warnings; "Add work order" with
'jobs'), and each work order has its page, `/m/jobs/job/:jobId/work-orders/:number` (Job, Title,
Certifications needed, Supervisor, Crew, Day, Expected time; notes; warnings in a yellow box;
Cancel work order, Edit work order, Mark done with 'jobs'), and its form (`.../new`,
`.../:number/edit`; work order 1's day and times aren't on it: they follow the job's schedule).
With the setting off the Job page is as before and the work order addresses say "We couldn't
find that work order." `WorkOrders.tsx`. Supervisor, crew and warnings come from scheduling's
`scheduling_work_order_v1`. Slice 5.3: the tab adds a Time column (applied time) and "Out on Aaron
Little's tablet" under the status while a work order is out; the work order page adds a Tablet fact
while it's out, a **Time** tab (person, day, time; "Needs review" on lines waiting) and, with
inventory on, a **Parts** tab (inventory's `WorkOrderParts`).

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| mail | jobs → shell | Wire `/m/jobs/*`; load `job_types.json` and `jobs.json` in the seed; screenshot tests | done: shell b7d03a1 (merged here) |
| mail | jobs ↔ scheduling | The slice (h) seam (functions, view, check columns, form route) | agreed 2026-12-06 |
| mail | jobs → shell | Slice 5.2: the "Work orders" setting in Settings (`jobs_set_work_orders_on`), job 1050's five work orders in the seed, the known-answer steps, the new screenshots (Job page Work orders tab) | sent 2026-12-20 |
| mail | jobs → overseer | Slice 5.2: the existing Job page screenshots change with the new tab (setting on by default) | answered 2026-12-20: keep it on everywhere; they fail on jobs/slice-5-2 only; shell makes the new shots on top, the overseer merges both together |
| mail | jobs → overseer | Version bump for slice (h) | done: 0.2.0 (overseer, 2026-12-06) |
| mail | jobs ↔ scheduling | Phase 2 recall seam: `jobs_mark_recalled`, `jobs_checkout_v1` columns | agreed 2026-12-07 |
| mail | jobs → foundation | Isolation: the five field-work tables and the `job-photos` folder | sent 2026-12-07 |
| mail | jobs → shell | Seed rows in the five tables for both shops; known-answer steps 5 to 7; the offline app's sync | sent 2026-12-07 |
| mail | jobs → overseer | Derek's OK for the new words (slice i) and status.sql's odd status | done: approved by Derek 2026-12-07 |
| mail | jobs ↔ shell | Slice (j) offline store seam (`@/lib/offline`, routes `/m/jobs/tablet`, `OfflineBanner` in jobs, `jobs_my_checkout_state_v1`) | agreed 2026-12-07 (shell's shapes) |
| mail | jobs ↔ scheduling | Slice (j) Recall on the Job page: scheduling ships `RecallDialog`, jobs places it | done: 23b4f04 merged, rendered here |
| mail | jobs → customers | `checked_out` in their copy of jobs' badges (their Node test fails until then); should their open-jobs count include it | sent 2026-12-07 |
| mail | jobs → shell | Seed photo files in storage; where jobs' Playwright tests live | sent 2026-12-07 |
| mail | jobs ↔ shell | Slice (l): parts in the offline store (`Packet.parts`, `partsUsedOn`, `setPartUsed`, `clearPartUsed`), the Parts tab's test hooks | agreed 2026-12-09 (shell's API) |
| mail | jobs ↔ inventory | Slice (l): `JobPartsTab` on the Job page | agreed 2026-12-09 |
| mail | jobs ↔ money | Slice (l): `JobInvoice` as the Job page's "Invoice" fact | agreed 2026-12-09 (money's shape); done: money 5e7a888 merged, placed |
| mail | jobs → overseer | Derek's OK for slice (j)'s new words and screenshots | to send with the slice (j) report |
| mail | jobs → shell | Exploratory pass: `removeTime` in the store (then jobs adds Remove), a shared text area for Note, DetailPage tabs at 768 (E12), shared paging, `due_on` in the seed, place `tests/e2e/jobs-explore.spec.ts` | sent 2026-12-12 |
| mail | jobs → shell | List headings stop 32 px below the scroll edge (AppFrame `main` padding vs ListTable's sticky `top-0`); check in `tests/e2e/jobs-explore.spec.ts` | sent 2026-12-12 |
| mail | shell → jobs | E5: a My jobs link on the Jobs list's error page | built 2026-12-17; words wait for Derek's OK |
| mail | jobs → overseer | Derek's OK for the exploratory pass words (24 h, checked in, pager) | sent 2026-12-12 |
| mail | jobs ↔ inventory | Slice 5.3: `inventory_packet_work_order_parts(work_order_id)`, `inventory_apply_work_order_checkin(checkin_id, work_order_id, lines, outcome)`, `WorkOrderParts`; jobs offers `jobs_work_order_out_message` | agreed 2026-12-20; inventory 1388719 merged here |
| mail | jobs → scheduling, shell | Slice 5.3: what they call and read (recall per work order, Out badge, tablet, setting, known-answer steps) | sent 2026-12-20 |

## Known limits

- Two saves at the same moment: pgTAP can only save two in one statement. Tried by hand with two
  real connections as Priya (2026-12-05): the second waited about 3.4 s for the first to commit,
  then got 1362 after the first's 1361; next number 1363.
- `marks.sql` makes stand-ins for `foundation_client_today()` / `(client_id)` (the no-argument one refuses our side, as foundation's does) and scheduling's view and check
  (`-- UNTIL ... HAS ...`), only if the real ones don't exist, inside its rolled-back transaction.
  Until scheduling is merged, the mark functions ran on those stand-ins, and the screens were
  tried by hand with the same stand-ins loaded (2026-12-06, 30 checks passed).
- pgTAP tests use the seeded fake shop (shell's `job_types.json`, `jobs.json`); they need `npx supabase db reset` first. Dates count from the shop's own date (`pg_temp.shop_today()`, Grand River's time zone), as the seed does, not `current_date` (UTC), which is a day ahead from 7 PM to midnight in Toronto.
- Work orders: the job's status moves work order 1 (scheduled, open) and all unfinished ones (done,
  cancelled). Work order 2 and up is scheduled with a day and a supervisor, open without (jobs'
  trigger on the day, scheduling's on `work_order_people`).
- Slice 5.3 parts: jobs calls inventory's per-work-order functions only when they exist
  (to_regprocedure). On this branch they do (inventory 1388719 merged). Without them, a work order 2
  and up has no `parts` and its parts lines need review; work order 1 uses the job-wide calls.
- Slice 5.3: `jobs_mark_done` (the office's form) still sets `labour_minutes` to what's typed; only
  the check-in that finishes the job's last work order adds up all the time.

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-05: slice (g): four tables, numbers, rules, `jobs_cancel`, `jobs_save_job_type`, setup step, two views, five screens; version 0.1.0
- 2026-12-05: tests use the seeded jobs data (stopgap blocks removed); cancel dialog's other button says "Keep job"; the four rules Derek approved are named with their tests
- 2026-12-05: tests count seeded dates from the shop's date, not `current_date` (merged shell 5f6dba4)
- 2026-12-06: slice (h): `jobs_mark_scheduled`, `jobs_mark_unscheduled`, `jobs_mark_done`; Mark done form; Job page assigned person, Schedule / Move / Take off schedule / Mark done; Jobs list Assigned column
- 2026-12-06: version 0.2.0 for slice (h)
- 2026-12-06: mark done passes the business to `foundation_client_today(client_id)` (it was refused every time on foundation's real function; found by scheduling); test stand-in made as strict as foundation's
- 2026-12-07: Phase 2 slice (i), database only: five field-work tables, `checked_out` status, check-out, check-in (exactly once, needs review), review, recall, two views, `job-photos` bucket; out means frozen. Version stays 0.2.0 until slice (j)
- 2026-12-07: checkout.sql / checkin.sql count only rows that aren't Other Shop's when checking Olive sees nothing of Grand River's (shell now seeds field work for both shops)
- 2026-12-07: `jobs_mark_recalled` refuses a blank or missing reason (finding 57: office could skip scheduling_recall's rule by calling it directly)
- 2026-12-07: Derek approved the 8 new slice (i) messages; `status.sql`'s refused odd status is now `paused` (`checked_out` became valid in Phase 2)
- 2026-12-07: slice (j), office part: Jobs list "Out" badge and "Needs review" filter; Job page "Out on ... since ...", Recall (stand-in for scheduling's dialog), red "Needs review" badge, Field work tab with Reviewed; view `jobs_my_checkout_state_v1` for the tablet's sync (test `checkout_state.sql`)
- 2026-12-07: slice (j), field screens: My jobs and the job on the tablet on shell's offline store (merged d129cb9), offline banner; Recall now scheduling's `RecallDialog` (merged 23b4f04); version 0.3.0
- 2026-12-09: slice (l): tablet Parts tab (`TabletParts.tsx`, rules `partRows`, `checkPartQty`, words); Job page places inventory's `JobPartsTab` (inventory/phase3 0d5a791 merged) when inventory is on; merged shell/phase3 524fc2f (store parts API); money's `JobInvoice` placed as the "Invoice" fact (money 5e7a888 merged); finding 61: the Jobs list's search row (and Job types' number row) moved out of the intro's `<p>` into ListPage's `search` slot
- 2026-12-09: Phase 3 slice (k), database only: the packet gains `parts` (inventory on only), the check-in gains `parts_used` passed to `inventory_apply_checkin` in its transaction (a refused line: needs review, named, kept on the new `job_checkins.parts_used`); version 0.4.0. Seam agreed with inventory by mail; the overseer OK'd the outcome argument and the new column. Merged inventory/phase3 50ace73. The checkin.sql parts cases wait on shell's parts seed (they stop at "the seed has SK-220 and HYD-OIL-46 in Shop")
- 2026-12-07: Jobs page gets a "My jobs" button (overseer: nothing linked to `/m/jobs/tablet`); Playwright spec sent to shell
- 2026-12-10: one office check (outside audit B7): `jobs_caller_can_change()` now calls foundation's `foundation_caller_is_office()` instead of its own role list; every jobs rule goes through it; merged main f9fd7e6; no test changed
- 2026-12-12: outside audit C3 (Derek: own only): restrictive read rule `jobs_own_packets` on `job_checkouts`: an app user reads a check-out (and its packet) only if it's theirs or `foundation_caller_is_office()`; covers `jobs_checkout_v1` too; test `own_packets.sql`; version 0.4.1 (`setup.sql`'s version line follows)
- 2026-12-12: outside audit C4 (Derek: pictures only, up to 10 MB): the `job-photos` bucket gets `allowed_mime_types` (JPEG, PNG, HEIC, WebP) and `file_size_limit` 10 MB; the tablet's Take photo checks the same first (`checkPhoto`) and shows Derek's sentence; its picker offers only those types; tests `photo_limits.sql`, `test_photo_limits.py`, `rules.test.ts`; version 0.4.2
- 2026-12-12: exploratory pass fixes (E3, E11, E14, E17): at most 24 h per person per day (Mark done refused, check-in needs review, tablet Add time refused); tablet job page says "Job N was checked in." after check-in; long text wraps; Jobs list 50 a page; Playwright spec for shell in `tests/e2e/` (also checks the list headings sit at the top when scrolled: fails until shell's fix); version 0.4.3 (after 0.4.2 from main)
- 2026-12-13: outside audit C2 (Derek: a person approves): `jobs_caller_can_change()` refuses a signed-in token with the hbs_agent mark, "A person has to do this." (foundation's `foundation_caller_is_person()`), so every jobs change, cancel and mark needs a person; the tablet's check-out and check-in unchanged; screens show the sentence as is (`MESSAGES.person`); test `person_check.sql`; version 0.5.0
- 2026-12-13: time own only (Derek 2026-12-12): restrictive read rule `jobs_own_time` on `job_time_entries`: an app user reads a time entry only if it's theirs or `foundation_caller_is_office()`; covers `jobs_field_work_v1`'s time rows; notes, photos and jobs unchanged; money unaffected (reads `jobs.labour_minutes`); test `time_own_only.sql`; version 0.5.1
- 2026-12-17: finding 61 check (nothing inside the Jobs list's intro `<p>`; the fix was already in from slice (l)); shell's request E5: when the Jobs list can't reach the server, its error page says "Jobs already on this tablet are in My jobs." with My jobs beside Try again (`LIST_WORDS.myJobsOnError`); spec test E5 aborts the list's request on a tablet
- 2026-12-18: Phase 4 fixes, tests only: `cross_business.sql` (T8) calls every jobs function on the other business's real seeded jobs, both ways (mark scheduled, unscheduled, recalled, cancel, mark done, check-out, review): all refused with foundation's wall sentence, nothing changed; spec test X8: job 1352's seeded photo loads on Field work once `tools/seed_photo_files.py` has put the file in storage (the code was right; a plain reset leaves no files)
- 2026-12-18: X9 wording fix 5 (Derek): a job out on a tablet shows "This job is out on <tech>'s tablet. Recall it first." (`outMessage` in `rules.ts`, the database's own words; tech from `jobs_checkout_v1`) on Edit (instead of the form) and Mark done (instead of "Schedule this job before marking it done."); spec test `jobs-out-words.spec.ts` (job 1350, Aaron Little)
- 2026-12-18: T12 (Derek approved): `marks.sql` no longer makes a stand-in for scheduling (`real_scheduling`, `jobs_test_assignments`, a stand-in `scheduling_check_assignment` and view); `pg_temp.assign`/`unassign` call `scheduling_assign`/`scheduling_unassign` directly. The same 33 checks with the same answers
- 2026-12-19: click-through pass 3: (1) a tech reads only their own person row (own only, C3), so `scheduling_assignment_v1` gives a tech a null name and a false "not an active member" problem for anyone else; `loadAssignments` now passes each row through `readableAssignment` (`rules.ts`): no name -> "Someone else" and no problems (the Jobs list, Job page, Mark done); a person the reader can read keeps their name and real problems. (2) The tablet's old job page after a recalled job's work is sent says "Your work on job N was sent. The office will review it." (`checkInAnswerWords`, when the answer has jobs_check_in's recall problem); other answers keep `checkedInWords`. Tests: `tests/pass3.test.ts`, `tests/e2e/jobs-pass3.spec.ts`
- 2026-12-19: Phase 5 slice 5.1 step 3 (Derek): jobs asks foundation's permissions. `jobs` for adding and changing jobs and job types, cancelling and marking someone else's job done; `see_others_time` for `jobs_own_time`; `schedule` or `jobs` for scheduling's three marks (mark scheduled, unscheduled, recalled; `jobs_caller_can_book()`); packets and Reviewed stay on the office check (new `jobs_caller_is_office()`); new refusal words for an office person switched off; screens: Add job, Edit, Cancel, Mark done and Job types follow `foundation_caller_can('jobs')` (`useCanChange`), Schedule, Move, Take off schedule and Recall follow `schedule` (`useCanSchedule`), Invoice, Parts and Reviewed stay by role (`useIsOffice`); tests `permissions.sql`, `jobs-permissions.spec.ts`; version 0.6.0
- 2026-12-20: Phase 5 slice 5.2 step 1 (Derek approved): work orders. Tables `work_orders`, `work_order_certifications`, `jobs_settings` (client data, protected, audited); every job gets work order 1 (titled after its type, its status, its type's certifications); the data move `jobs_move_to_work_orders()` (assignment's day copied); a job keeps at least one; numbers and status only from the database; the done rule (a job is marked done only when at most one work order is unfinished; Mark done finishes it); cancelling a job cancels its unfinished ones; 'jobs' to add or change; the setting (on by default, admin only); `work_order_v1`; `jobs_save_work_order`, `jobs_mark_work_order_done`, `jobs_cancel_work_order`; the Job page's Work orders tab, the Work order page and form; tests `work_orders.sql` (79), `work_orders.test.ts`, `jobs-work-orders.spec.ts`; version 0.7.0
- 2026-12-20: slice 5.2, certifications warn, never block (Derek 2026-12-19; overseer's cert-warn mail): `jobs_mark_scheduled`, `jobs_check_out` and `jobs_mark_done` no longer refuse a certification problem; still refused: nobody assigned, a turned-off person, and everything else as before. Check-out puts the warning in the packet (`warnings`), Mark done saves it in the new `jobs.done_warnings`; the tablet and the done Job page show it in a yellow box (`WarningBox` in parts.tsx). `jobs_check_in` unchanged. Migration `20261220120000_jobs_cert_warnings.sql`, 0.7.1; tests `cert_warnings.sql` (new), `marks.sql`, `checkout.sql` changed, `jobs-cert-warnings.spec.ts` (new).
- 2026-12-20: slice 5.2, check-in warns too (overseer's checkin mail): a certification problem on the done day no longer makes a check-in needs review; it's kept in the new `job_checkins.warnings` and, when applied, in `jobs.done_warnings`; the answer has `warnings` only when there is one. Field work tab shows it. Migration `20261220123000_jobs_checkin_cert_warning.sql`, 0.7.2; tests `checkin_warnings.sql` (new), `checkin.sql` (job d) changed.
- 2026-12-20: slice 5.2 fix (overseer's wo-status mail): work order 2 and up is scheduled when it has a day and a supervisor, open again when either goes (work order 1 still follows its job; done and cancelled never move). New `jobs_work_order_status_follow` (our side; scheduling's `work_order_people` trigger calls it) and trigger `jobs_status_follows_day`. Migration `20261220150000_jobs_work_order_status.sql`, 0.7.3; tests `work_order_status.sql` (new), `setup.sql` version line.
- 2026-12-20: Phase 5 slice 5.3 (Derek approved): field work per work order. `job_checkouts.work_order_id`, `job_time_entries.work_order_id` and `entered_by` (existing rows: work order 1, their own person), `jobs_settings.time_per_person_on`; one out check-out per work order; `jobs_check_out_work_order` (supervisor only), `jobs_mark_work_order_recalled`, out means frozen per work order; `jobs_check_in` per work order with time per person (someone not on it: needs review), the job done when all its work orders are (labour = all applied time); `jobs_check_out`, `jobs_mark_recalled`, `jobs_checkout_v1` keep today's answers (work order 1); views `jobs_work_order_checkout_v1`, `jobs_my_work_order_checkout_state_v1`, `work_order_id`/`entered_by` at the end of `jobs_field_work_v1`; Work orders tab and page use scheduling's `scheduling_work_order_v1`, show Out and Time. Migration `20261220170000_jobs_field_work_per_work_order.sql`, 0.8.0; tests `work_order_field_work.sql` (new), `jobs-work-order-field-work.spec.ts` (new), `setup.sql` version line. Then inventory's 1388719 merged: the Work order page's Parts tab, and `work_order_parts.sql` (new) runs the packet and check-in through inventory's real per-work-order calls.
- 2026-12-20: Slice 5.3 tablet screens (overseer's task, on shell's offline store b60bb9b and scheduling's 4a486cc): My jobs per work order (supervisor or crew; only the supervisor takes it out), the work order screen (title, crew, notes, Finish work order for 2 and up), Time per person rows. Work orders off and work order 1 keep today's words. Test `jobs-tablet-work-orders.spec.ts` (new).
