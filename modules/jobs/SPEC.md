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
- 2026-12-06: Phase 2 part drafted below (overseer). **Not approved yet**; nothing in it is built
  until Derek approves it
- 2026-12-07: Phase 2 part approved by Derek, with the recommended answers to Q1 to Q4.
  Changes from here on need his OK and a dated line here
- 2026-12-07: eight rule rows added after "Every photo arrived" with their words, found by the
  jobs session in slice (i) (Derek approved); plus the recall-reason row (finding 57). Test
  `jobs_status` 30's "odd" status changes from `checked_out` (now valid) to `paused` (Derek agreed
  the expected answer was wrong)

---

# Phase 2: field work (check-out, offline work, check-in) · approved 2026-12-07

**Status:** approved by Derek 2026-12-07 · **Depends on:** Phase 1 of
jobs, `scheduling` (the check and recall), `people` (through scheduling), `foundation`
(`foundation_client_today`), shell (the offline app). Phase 1 above stays as it is.

## Goal, in one sentence

A certified tech takes a scheduled job onto a tablet, does the work with no signal (time, notes,
photos, "finished"), and when the tablet is back online the work lands on the job exactly once;
nothing typed on the tablet is ever lost, and nothing marks a job done that the check would refuse.

## Decisions this part is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| A check-out is a **packet** (JSON) of just that job's facts, sent to the device; check-in sends the work back and is saved in **one transaction** | Business plan, Field work: "Check-out packet (JSON) to the tablet; offline work; check-in sync in one transaction" (Decided) | business plan |
| **Phones are online-only** (no check-out); check-out is for tablets | Business plan, Field work (Decided) | business plan |
| Check-out runs the certification check **for the assignment's day**, and check-in runs it again **for the done day**; neither can be skipped | Root `CLAUDE.md` worst bug #2; `modules/jobs/CLAUDE.md` ("can't be checked out to a tech without the certifications") | jobs `CLAUDE.md` |
| **Work from the tablet is never thrown away.** If it can't be applied (recalled job, a failed check, a done day outside the check-out), it is saved as "needs review", named, and the job is not changed | `docs/DECISIONS.md` 2026-12-01 ("rejected offline work stays on the device, flagged, never lost"); jobs `CLAUDE.md` | DECISIONS, jobs `CLAUDE.md`; **Q1, Q2 below** |
| **Exactly once**: every item made on the tablet (the check-in, each time entry, note, photo) carries an id made on the tablet; sending the same check-in twice changes nothing the second time | Known answer step 7 ("on the job exactly once"); a tablet may lose signal halfway through a sync and send again | known answer SPEC |
| Each check-in is checked against **this business and this person**: another business's `client_id`, or a person other than the one who checked out, is refused and stays on the tablet, flagged | `docs/DECISIONS.md` 2026-12-01 (client_id rejected, never fixed) | DECISIONS |
| Photos go to file storage under the business's own folder, behind the same wall as the tables | Root `CLAUDE.md` worst bug #1 | this part |
| Parts used come with `inventory` in Phase 3, not here | Phase 3 owns parts and stock; **Q3 below** (known answer) | PLAN; **Q3** |

## In scope / not in scope

**In:** check-out of a scheduled job by its assigned person; the packet; offline time entries,
notes and photos; "Finish job" with a done day; check-in (online again) that marks the job done
when every check passes; "needs review" work and the office's review; the office seeing who has
which job out; the archived packet for audit; recall's effect on jobs (scheduling starts it).

**Not in (and where it goes):** parts used and stock: Phase 3 (inventory). Checklists, customer
sign-off, PDF report: later (plan: Draft / Planned). Several techs on one job, part-way syncs
("save progress to the office" without finishing): later. Device management and the field-kit
tablet setup: later (plan: Field kit). Phones: online only, as in Phase 1.

## Tables (all client data, `foundation_protect_table`, audited)

| Table | What one row is | Columns (type, rule) |
| --- | --- | --- |
| `job_checkouts` | One job taken onto one device | `id`; `client_id`; `job_id`; `user_id` (who took it); `device_id` text (made by the device, stored in its browser); `work_on` (the assignment's day at check-out); `packet` jsonb (exactly what was sent, kept for audit); `state` (`out`, `checked_in`, `recalled`); `checked_out_at`, `checked_in_at`, `recalled_at`, `recalled_by`, `recall_reason`. **At most one `out` row per job** |
| `job_checkins` | One check-in received from a device | `id` (made on the device: the exactly-once key); `client_id`; `checkout_id`; `received_at`; `outcome` (`applied`, `needs_review`); `problems` text[] (plain-words reasons, empty when applied); `done_on`; `reviewed_by`, `reviewed_at`, `review_note` |
| `job_time_entries` | Time worked, entered on the tablet | `id` (made on the device); `client_id`; `job_id`; `checkin_id`; `user_id`; `work_on` date; `minutes` int > 0 |
| `job_notes` | A note written on the tablet | `id` (device); `client_id`; `job_id`; `checkin_id`; `user_id`; `body` text, required; `written_at` |
| `job_photos` | A photo taken on the tablet | `id` (device); `client_id`; `job_id`; `checkin_id`; `user_id`; `storage_path` (`<client_id>/<job_id>/<id>.jpg`); `taken_at`; `caption` optional |

`jobs.status` gains `checked_out` (between `scheduled` and `done`). Rows from a `needs_review`
check-in are kept but **don't count on the job** (time, notes, photos shown under "Needs review")
until the office reviews them.

## Functions and views

| Name | Does | Who uses it |
| --- | --- | --- |
| `jobs_check_out(job_id, device_id)` | Refuses unless: the caller is the job's assigned, active person; the job is `scheduled`; `scheduling_check_assignment(job_id, work_on)` finds no problem; no other `out` check-out. Then saves the check-out, moves the job to `checked_out`, returns the packet | the tablet |
| `jobs_check_in(checkin jsonb)` | One transaction. Same check-in id again: returns the first answer, changes nothing. Otherwise saves the check-in and every item, then **applies** it (job `done`, `done_on`, minutes summed, `done_by` the tech) only if all of these hold, else saves it as `needs_review` naming each failure: the check-out is still `out` (not recalled); the `client_id` and person match the check-out; the done day is between the check-out day and today (the shop's date); `scheduling_check_assignment(job_id, done_on)` finds no problem; every photo listed is in storage | the tablet's sync |
| `jobs_review_field_work(checkin_id, note)` | Office marks a `needs_review` check-in reviewed, with a note. **It never changes the job's status**: to finish the job, the office uses the normal Schedule / Mark done, which run their own checks | the Job page |
| `jobs_mark_recalled(job_id, reason)` | Called only by scheduling's recall: the `out` check-out becomes `recalled`, the job goes back to `scheduled` | `scheduling` |
| `jobs_field_work_v1` (view) | Per job: applied time entries, notes, photos (and needs-review ones, marked) | the Job page; later `money`, `reports` |
| `jobs_checkout_v1` (view) | Who has which job out, since when, on which device | Job page, Jobs list, scheduling |

Storage: one bucket `job-photos`; a person can read and write only under their own business's
folder; app users can't delete. The isolation test covers it.

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| Only the assigned person checks out | Another tech, or the office | "Only the person assigned to this job can take it out." |
| Only a scheduled job | Open, done, cancelled, or already out | "Only a scheduled job can be taken out." / "This job is already out on Tom Kowalczyk's tablet." |
| Certified for the work day | The check finds a problem | scheduling's sentence: "Tom Kowalczyk can't do this job on Dec 15, 2026: Lockout/tagout expired on Dec 12, 2026." |
| Phones don't check out | Check-out from a phone (the app checks this; the database can't tell a phone from a tablet, so it is a screen rule, not a safety rule) | "Use a tablet to take a job out. On a phone, mark it done online." |
| A checked-out job stays put | Schedule move, take off schedule, cancel, edit, Mark done online while `out` | "This job is out on Tom Kowalczyk's tablet. Recall it first." |
| Check-in from the right person and business | Different person or business | Not applied, kept on the tablet, flagged: "This work belongs to someone else. It's kept on this tablet; ask the office." |
| Done day inside the check-out | Before the check-out day or after today | Saved, needs review: "The done day (Dec 20, 2026) is outside the time this job was out." |
| Certified on the done day | Check fails for `done_on` | Saved, needs review, with mark done's sentence ("…Lockout/tagout expired on Dec 12, 2026. This job can't be marked done for that day.") |
| Recalled before it synced | Check-out is `recalled` | Saved, needs review: "This job was recalled on Dec 9, 2026 before this work arrived." |
| Every photo arrived | A listed photo isn't in storage | Whole check-in refused (nothing saved, all kept on the tablet): "A photo didn't upload. It will try again." |
| Field work only through check-in | Any direct app write to the five tables | "Field work is saved only by taking a job out and checking it in." |
| A device id | Check-out with a blank device id | "This device has no id. Reload the app and try again." |
| A check-in id | Check-in without an id | "This check-in has no id. Update the app and try again." |
| Real time and notes | Time entry of 0 minutes or less; an empty note (whole check-in refused) | "Each time entry needs more than 0 minutes." / "A note can't be empty." |
| Checked in once | A second, different check-in for a check-out already applied | Saved, needs review: "This job was already checked in before this work arrived." |
| Review only what needs it, once | Review of an applied check-in; review twice | "This check-in doesn't need review." / "This check-in is already reviewed." |
| A recall reason, at the source too | `jobs_mark_recalled` with a blank reason (finding 57) | scheduling's "Say why you're recalling it." |

## The tablet (built by shell, screens by jobs)

- **Field screens** (jobs' `ui/`): "My jobs" (assigned to me, with Take out); the job on the
  tablet (details from the packet; Add time, Add note, Take photo, Finish job with the done day,
  today by default); the offline banner always showing sync state ("Offline · 1 job not synced").
- **The offline app** (shell, `apps/web`): installs as an app (PWA), opens with no signal, keeps
  packets and unsynced work on the device (IndexedDB), syncs on its own when back online
  (photos first, then `jobs_check_in`), and deletes local copies **only after** the server's
  answer is saved. Signing out with unsynced work is refused: "1 job isn't synced yet. Connect
  to the internet first."
- Photos are shrunk on the tablet before saving (long side 2000 px, JPEG).

## Screens (office)

| Screen | Layout | What it must do |
| --- | --- | --- |
| Job page additions | Detail page | "Out on Tom Kowalczyk's tablet since …"; a Field work tab (time, notes, photos); a red "Needs review" badge and the reasons, with Reviewed (note) |
| Jobs list | List page | Status `checked_out` badge ("Out"); filter "Needs review" |

## Tests

| Test | File | Passes when |
| --- | --- | --- |
| Isolation | foundation's `isolation.sql` + a storage check | The five tables and the photo folder: each fake shop sees only its own |
| Check-out | `modules/jobs/db/tests/checkout.sql` | Tom checks out a scheduled job certified for its day; Jordan (not assigned) refused; a job whose cert lapses before its day refused with the sentence; a second check-out refused |
| Check-in | `modules/jobs/db/tests/checkin.sql` | Applied: job `done`, minutes summed, note and photo once; the same check-in sent twice: nothing doubled; each needs-review case above saved, job unchanged, reason named; another business's check-in refused |
| Offline | Playwright `apps/web/tests/offline.spec.ts` | With the network cut: take out, add 3.5 h, a note and a photo, finish; reload with no network: still there; network back: synced once; local copies gone only after the answer |
| Known answer | steps 5, 6, 7 (see **Q3**) | 5: `checked_out`; 6: saved on device, not synced; 7: `done`, 3.5 h, 1 photo, the note, exactly once |
| Screens | Playwright | Field screens (tablet, light/dark, Shop floor skin), Job page additions |

## Done when (Phase 2)

- [ ] Tables, storage folder and functions above, with row rules, audit and isolation
- [ ] Every rule refuses or flags with its message; nothing typed on a tablet is lost
- [ ] The offline test passes with the network cut; sync is exactly once
- [ ] Known-answer steps 5 to 7 real for their Phase 2 parts (Q3)
- [ ] Screens built; images approved by Derek; `module_versions` jobs `0.3.0`; full suite passes

## Open questions for Derek (Phase 2)

None right now. Answered (Derek, 2026-12-07): the recommended answer to each of Q1 to Q4
below.


- **Q1. Work that arrives after a recall** (business plan: Proposed). *Recommended:* keep it, flag
  it "needs review", don't change the job; the office reads it and marks it reviewed. The office
  never "merges" it into a job automatically.
- **Q2. A failed check or a wrong done day at check-in.** *Recommended:* same as Q1: the work is
  saved and flagged, the job is not marked done; the office reschedules and marks done the normal
  way. (Refusing outright would leave the work stuck on the tablet.)
- **Q3. Parts in the known-answer steps 5 to 7.** Parts come with inventory in Phase 3.
  *Recommended:* split the parts checks into their own lines (5p, 6p, 7p, inventory, Phase 3),
  so steps 5 to 7 can be real now. No expected answer changes; only which phase checks it.
- **Q4. Which devices may check out.** *Recommended for Phase 2:* any tablet-sized touch device
  the tech is signed in on; a proper "registered tablets" list comes with the field kit later.

---

# Phase 3: parts on the tablet · approved 2026-12-09

**Status:** approved by Derek 2026-12-09 · **Depends on:** Phase 2 above; `inventory` Phase 3 (its SPEC
holds the parts rules). Phase 1 and Phase 2 above stay as they are.

## What changes in jobs

- **The packet** gains `parts`: the job's allocated parts and the business's parts list, from
  `inventory_packet_parts(job_id)`, only when the inventory add-on is on.
- **The check-in** gains `parts_used`: `[{id, item_id, qty}]` (ids made on the tablet).
  `jobs_check_in` passes them to `inventory_apply_checkin(checkin_id, job_id, lines)` **inside its
  one transaction**, with the check-in's outcome (applied or needs review). If inventory refuses
  a line (another business's part, inventory off), the whole check-in is saved as needs review
  naming it ("A part on this check-in isn't in this business."), never lost.
- **The tablet job page** gains a "Parts" tab (jobs' screen, inventory's data from the packet):
  the allocated parts with "Used" and a qty, and "Add part" from the parts list; all offline,
  through shell's offline store (which carries `parts_used` like time entries).
- **The office Job page** shows inventory's "Parts" tab and money's "Make invoice" piece (each
  module's own component, placed by jobs, as with scheduling's Recall).

## Tests

| Test | File | Passes when |
| --- | --- | --- |
| Check-in with parts | `modules/jobs/db/tests/checkin.sql` (added cases) | Parts used land once with the check-in; same check-in twice: nothing doubled; a refused part line makes the check-in needs review, nothing lost |
| Offline with parts | `apps/web/tests/offline.spec.ts` (shell, added steps) | With the network cut: mark SK-220 × 1 and oil × 4 L used; network back: both on the job once |

## Done when (Phase 3)

- [ ] Packet and check-in carry parts; one transaction; `module_versions` jobs `0.4.0`
- [ ] Known-answer steps 5p to 7p pass with inventory's part
- [ ] Screens: tablet Parts tab approved by Derek; full suite passes

## Changes (Phase 3)

- 2026-12-09: Phase 3 part drafted (overseer).
- 2026-12-09: approved by Derek, with the inventory and money specs.
- 2026-12-12: a tech reads only their own tablet packets (the packet of a job checked out to them) in the database too, not just on screen; office and admin still see everyone (Derek, outside audit C3: "Yes, own only"). Tested as Tom: other people's rows are 0.
- 2026-12-12: job photos are pictures only (JPEG, PNG, HEIC, WebP), at most 10 MB each, set on the `job-photos` bucket itself; anything else is refused with "Only photos can be added (JPEG, PNG, HEIC or WebP), up to 10 MB." (Derek, outside audit C4).
- 2026-12-12: a tech reads every job in their business, with its notes and photos (shop work); a tech reads only their own time entries (office and admin read all). Checked in the database; tests as Tom (own time only), Marcus, Priya (all). (Derek, audit C3 follow-up: "Jobs yes, time own only".)


## Phase 5, slice 5.1: roles and switches (approved by Derek 2026-12-19)

Full draft as approved: `oversight/SPEC_DRAFT_5_1_roles_switches.md`. After foundation's step 1 is merged, one commit, as in B7:

- Adding and changing jobs and job types, and marking someone else's job done, ask `foundation_caller_can('jobs')`. The time read rule `jobs_own_time` asks `foundation_caller_can('see_others_time')` (own time always). Packets and the person check stay on the office check.
- Tests: its existing tests are unchanged and passing. Each permission is tested both ways: a tech with it on is allowed, and an office person with it off is refused at the database with a plain sentence.

- Clarified 2026-12-19 (overseer, inside Derek's approved meaning of 'schedule': assign people, move and recall work): `jobs_mark_scheduled`, `jobs_mark_unscheduled` and `jobs_mark_recalled`, which scheduling calls when it assigns, moves or recalls, accept `foundation_caller_can('schedule')` **or** `foundation_caller_can('jobs')`. `jobs_cancel` stays on `jobs` only. Tests both ways for each.

## Slice 5.2: work orders (Derek approved 2026-12-20)

The full spec is `oversight/SPEC_DRAFT_5_2_work_orders.md`, approved by Derek on 2026-12-20
("Approve 5.2"). It is part of this SPEC. This module's parts:
- jobs owns `work_orders`, `work_order_certifications` and `jobs_settings` (`work_orders_on`, default on, admin only). It moves today's data (one work order per job, holding the job type's certifications), applies the rule that a job keeps at least one work order, and marks a job done when all its work orders are done or cancelled; a certification warning doesn't stop it. It owns the Job page's Work orders list and the Work order page. Adding and changing work orders asks 'jobs'.

## Slice 5.3: field work per work order (Derek approved 2026-12-20)

The full spec is `oversight/SPEC_DRAFT_5_3_field_work.md`, approved by Derek on 2026-12-20
("Approve 5.3"). It is part of this SPEC. This module's parts:
- jobs adds `work_order_id` to `job_checkouts` and `job_time_entries` (existing rows → work order 1), `entered_by` on time entries, and `jobs_settings.time_per_person_on` (default on, admin only). Check-out, recall and check-in work per work order; only its supervisor takes it out; two work orders of one job can be out at once. `jobs_check_out(job_id, device_id)` keeps taking out work order 1 with today's answers. Time lines name a person on the work order (otherwise the check-in is saved as needs review); with the setting off, one total under the supervisor. Checking in done marks that work order done. `jobs_job_v1.labour_minutes` still sums the whole job. Owns the tablet's work-order packet, and the Time list on the Work order page.

## Slice 5.4: outside and client work, vendors, permits, documents, waits-for, warnings (Derek approved 2026-12-21)

The full spec is `oversight/SPEC_DRAFT_5_4_planning.md`, approved by Derek on 2026-12-21
("Approve 5.4"). It is part of this SPEC. This module's parts:
- jobs adds `work_orders.kind` (ours/outside/client, default ours), `vendor_id`, `vendor_cost_cents`, `vendor_quote_good_until`; new tables `work_order_waits_for`, `job_permits`, `job_permit_work_orders`, `work_order_documents` (PDF/JPG/PNG, 20 MB, shop storage folder). Outside and client work orders have no crew, tablet or time and are marked done by the office (`jobs`). Waits-for in the same job only, no self or loops (refused). Warnings, never blocks: waits-for not done, permit not approved or not valid on the day, vendor quote past good-until, outside with no vendor; one view `jobs_work_order_warnings_v1` including 5.2 certification warnings; no dismissing. Vendor cost shown with `see_cost`. Packet carries documents and warnings. Owns the Work order page (kind, vendor, waits-for, documents, warnings), the Job page Permits tab and the tablet Documents tab. Invoice unchanged.
- Clarified 2026-12-21 (overseer): 5.4's changes ask `jobs`, the permission work orders use since 5.2 (`plan_work_orders` was never added). No change in who may do what.

## Slice 5.5: quotes and change orders (Derek approved 2026-12-21)

The full spec is `oversight/SPEC_DRAFT_5_5_quotes.md`, approved by Derek on 2026-12-21
("Approve 5.5"), with the suggested small points. It is part of this SPEC. This module's parts:
- jobs adds `jobs.quote_id` (blank for every existing job) and `work_orders.change_order_id`, and one function money calls to make a job with its work orders from an accepted quote, and to add an accepted change order's work orders (open, no day), checked with customers' check as every new job is. The job page shows the quote number and agreed total only with `quotes`; the work order page shows "From CO-n". With "Quotes required" on, the Jobs page offers "New quote" in place of "New job"; the database still allows a job without a quote. Minor version bump.

## Slice 5.6: billing (Derek approved 2026-12-22)

The full spec is `oversight/SPEC_DRAFT_5_6_billing.md`, approved by Derek on 2026-12-22
("Approve 5.6"), with the suggested small points. It is part of this SPEC. This module's parts:
- jobs places money's Billing piece and Quoted vs actual tab on the Job page, and money's outside piece on the Work order page (outside work orders only); it gives money a read of logged minutes per work order if the current view isn't enough. No new rules of its own. Patch version bump if code changes.

## Slice 5.7: the to-buy list (Derek approved 2026-12-23)

The full spec is `oversight/SPEC_DRAFT_5_7_to_buy.md`, approved by Derek on 2026-12-23
("Approve 5.7"), with the suggested small points. It is part of this SPEC. This module's parts:
- jobs places inventory's To buy tab on the Work order page (and on the Job page with work orders off), and adds the `to_buy` warning kind to `jobs_work_order_warnings_v1` and the tablet packet, read from `inventory_buy_v1`. Warns, never blocks. Patch version bump.

## Slice 5.9: techs see names, overlap warning (Derek approved 2026-12-23)

The full spec is `oversight/SPEC_DRAFT_5_9_names_and_overlap.md`, approved by Derek on 2026-12-23 ("Approve all three"), with the suggested small points. It is part of this SPEC. This module's parts:
- jobs shows names from `foundation_person_name_v1` where it showed "Someone else", and passes scheduling's `overlap` warning kind through `jobs_work_order_warnings_v1` and the packet.

## Explore fix #15 (Derek decided 2026-12-29)

- With "Quotes required" on, a person who can add jobs (admin or office) but whose **Quotes** switch is Off gets "Add job" on the Jobs page (the page's existing button words), so work can still come in without a quote. A person with **Quotes** gets "New quote" in its place, as slice 5.5 says. (The pass found this person got no button at all; that is the fix.) Tested by a screen test: with Quotes required on and Priya's Quotes switch turned Off by Dana, Priya sees "Add job" and no "New quote"; Dana sees "New quote"; a tech still sees neither.

## Explore fix #16 (Derek decided 2026-12-30)

- A work order that waits for another gets a warning, never a block, when it is **booked to start before the one it waits for is booked to end**: an earlier day, or the same day with a start time before the other's end time. Today the waits-for warning only shows once the work order is out or done. The warning names the other work order and its booked end, in the page's usual words for work orders and times. If either one has no day, or the same day with no times, there's no booking warning (the existing "isn't done yet" warning still covers it once work starts). The other work order being done or cancelled clears it. Shown wherever `jobs_work_order_warnings_v1` shows (Work order page, Job page, tablet packet); inside the shop's own business only. Times come from scheduling's bookings through a view listed in `docs/DEPENDENCIES.md`.
- Tested by pgTAP (earlier day warns; same day overlapping times warn; WO2 starting at or after WO1's end doesn't; no day or no times doesn't; WO1 done clears it; Other Shop sees none of Grand River's) and a screen test on seed job 1347 (WO1 9:00 to 12:00, WO2 10:00 the same day shows the warning).
- Clarified 2026-12-30 (overseer, after run 75): one waits-for warning per waited-for work order. Once this work order is out or done, the existing "isn't done yet" warning shows and the booking warning doesn't. The fake shop's grinder move (job 1363, all work orders 8:00 AM to 12:00 PM on Jan 20, 2027) shows the booking warning on WO 2 (for WO 1) and WO 5 (for WO 4); the known-answer test's steps 13a and 13b expect them.

## Explore fix #17 (Derek decided 2026-12-30)

- When a job is made from an accepted quote, each quote line of kind **permit** also becomes a permit on the new job's Permits tab, in the same all-or-nothing step: what = the line's description, cost = qty times unit price (in cents, rounded), status **needed** (not approved), made by the person who made the job. A permit line that sits under an expected work order is also tied to the work order made from it. Nothing else changes: the permit is a reminder like any other and warns, never blocks. No permit lines, no permits. Change orders are not part of this fix.
- jobs owns this: a new function that money's Make job calls (add-only; `jobs_make_job_from_quote` keeps its signature), callable only from money's Make job, inside the caller's own business.
- Tested by pgTAP (a quote with two permit lines, one under a planned work order, makes two needed permits with the right words and cost, and the second tied to its work order; a quote without permit lines makes none; a failed Make job leaves no permit behind; Other Shop's Make job never touches Grand River's jobs; the new function can't be called directly by a signed-in person) and a screen test (make a job from an accepted quote with a permit line, then the job's Permits tab shows it as needed).