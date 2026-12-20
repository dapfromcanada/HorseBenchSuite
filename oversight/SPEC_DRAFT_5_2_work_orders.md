# Slice 5.2 spec draft: work orders, crews, certifications that warn

**Approved by Derek 2026-12-20 ("Approve 5.2").** Written by the overseer on 2026-12-20 from the approved Phase 5 proposal
(`oversight/PHASE5_PROPOSAL_2026-12-19.md`, slice 5.2). Nothing here is built yet. When Derek
approves it, it goes into the jobs, scheduling, people, shell and ai SPECs with a dated line.

## What changes, in plain words

- A job holds one or more **work orders**. Every job that exists today gets one, holding today's
  person, day and time, so everything that works today keeps working.
- Each work order has a **supervisor** and a **crew**. The supervisor runs it and needs no
  certifications.
- Each work order lists the **certifications it needs**. It starts with the job type's list, and
  the office can add or remove items.
- **Certifications warn, never block.** The app warns only when nobody assigned to the work
  order (supervisor or crew) holds a needed certification that is valid on the work day.
  Today's refusal ("Tom is missing Lockout/tagout") becomes a warning, shown on the work order,
  the job, the schedule and the tablet. The record keeps who scheduled whom, and when.
- Not in 5.2: the tablet still takes out a whole job (5.3). Time and parts are still per job
  (5.3). Outside and client work orders, vendors, permits and waits-for come in 5.4.

## Tables (add-only)

| Table | Owner | Columns |
| --- | --- | --- |
| `work_orders` | jobs | `id`, `client_id`, `job_id`, `number` within the job (1, 2, 3...), `title`, `status` (`open`, `scheduled`, `done`, `cancelled`), `work_on` date, `start_time`, `expected_minutes`, `notes`, `created_by`, `created_at`. Client data, protected, audited |
| `jobs_settings` | jobs | `client_id` (one row; no row = defaults), `work_orders_on` (default on; only an admin changes it) |
| `work_order_certifications` | jobs | `work_order_id`, `kind_id` → people's `certification_kinds`; unique pair |
| `work_order_people` | scheduling | `work_order_id`, `user_id`, `role` (`supervisor` or `crew`), `assigned_by`, `assigned_at`; one supervisor at most per work order; a person once per work order |

Today's `assignments` table stays, read-only from the app's side; scheduling's functions keep
writing it for the job's first work order, so old views and tests read the same answers.

## Moving today's data

One migration step, done once:
- Each job gets work order 1, titled after its job type, with the job's status mapped, and the
  assignment's day, start time and expected minutes copied over.
- The job type's certifications are copied onto work order 1.
- The assigned person becomes its supervisor.

The 365 seed jobs, the invoice numbers and every known-answer number stay the same.

## Rules

| Rule | Owner | Test |
| --- | --- | --- |
| A job has at least one work order; the last one can't be removed (cancel the job instead) | jobs | pgTAP |
| Adding and changing work orders asks `foundation_caller_can('jobs')`; assigning people asks `'schedule'` | jobs, scheduling | both ways |
| Certification check per work order, across everyone assigned: warns, never blocks. Each problem named, as today ("Nobody on this work order holds Rigging; Tom's Lockout/tagout expired 2026-12-01") | scheduling | pgTAP and screen tests |
| A job is done when all its work orders are done or cancelled. Marking it done with a cert warning still showing is allowed, and the warning is saved with it | jobs | pgTAP |
| Still blocked, as today: another shop's person or job ("This record belongs to another business."), a turned-off person, a past day, an agent instead of a person, a job out on a tablet | scheduling, jobs | existing tests unchanged |
| Old functions keep working: `scheduling_assign(job, person, ...)` sets work order 1's supervisor; `scheduling_assignment_v1/v2` return the same rows as today | scheduling | existing tests unchanged |

## Screens

- **Work orders on or off (Derek, 2026-12-20):** a shop setting, **on by default**, so every shop in the database now uses work orders. Only an admin changes it, in Settings. The setup wizard that chooses it for a new shop is built at the very end of the project (docs/PLAN.md), not in 5.2.
- **Job page:** with work orders **off**,
  the page looks exactly as today, and no screenshot changes. With it **on**, a "Work orders" list
  appears: number, title, day, supervisor, crew count, status and warnings. There's an "Add work
  order" button (needs 'jobs').
- **Work order page** (setting on): what it needs (certifications), supervisor, crew (add and
  remove; needs 'schedule'), day and time, and the warnings in a yellow box.
- **Schedule:** shows work orders instead of jobs when the setting is on. Today's view is
  unchanged when it's off.
- **Warnings** replace today's red refusal, with the same words, starting with "Warning:" and in
  the warning colour. This changes existing screenshots and tests that show the refusal. With work orders on by default, the Job page and Schedule screenshots change too (new screens: Derek approves them).

## Tests that change (need Derek's OK, with `[test-change]`)

Every test that expects "can't assign, missing certification" changes to expect "assigned, with
a warning". That covers scheduling's `certs.sql`, the probes, the known-answer step that is
refused today, and the screenshots of the Schedule form's refusal. Derek approved the rule change
on 2026-12-19. Each module lists its changed tests in its commit for the overseer to check.

## Fake shop

(Changed 2026-12-20 by the overseer: number 1050 is already a seed job, so the example is built by new known-answer steps through the app's own functions, not added to the seed; its number is whatever comes next. No seed count, screenshot or existing step changes.)

Add the worked example's job, Acme's lathe move: job 1050, with five work orders. In 5.2 they're
all "ours", because outside and client types come in 5.4. WO 4 "Rig and move" needs Rigging; its
supervisor has none, and Tom has it, so there's no warning. WO 5 has a crew with no Rigging
holder, so it shows the warning. The known-answer test adds one step for each.

## Build order

1. jobs: `work_orders` and `work_order_certifications`, the data move, the done rule.
2. scheduling: `work_order_people`, the check across the crew as a warning, and the old functions
   kept.
3. people: nothing new. Scheduling reads its certification views as now.
4. ai: "Suggest techs" per work order, reading the new view (can follow later in 5.2).
5. shell: the setting on the Setup page, the routes, the seed for job 1050, the known-answer
   steps, and the screenshots.

## Small points, suggested answers (OK or change)

| # | Point | Suggested |
| --- | --- | --- |
| 1 | Does the supervisor count as holding a certification? | Yes, everyone assigned counts. The supervisor just doesn't *need* any |
| 2 | "Work orders" setting | On by default for every shop now (Derek, 2026-12-20). Tests also turn it off for one shop, so the "off" screens stay tested; the setup wizard comes at the very end |
| 3 | A crew member's own day | Same day as the work order for now; per-person days later |
| 4 | Several days for one work order | Later; for now one day per work order (split it into two work orders) |
| 5 | Can a tech see other work orders on the same job? | Names and status only, as in the proposal |
