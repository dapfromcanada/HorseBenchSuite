# Slice 5.3 spec draft: field work per work order

**Approved by Derek 2026-12-20 ("Approve 5.3").** Written by the overseer on 2026-12-20 from the approved Phase 5
proposal (`oversight/PHASE5_PROPOSAL_2026-12-19.md`, slice 5.3), on top of slice 5.2 (merged
2026-12-20). Nothing here is built. Once Derek approves it, it goes into the jobs, inventory,
scheduling and shell SPECs with a dated line.

## What changes, in plain words

- **The tablet takes out a work order, not a whole job.** The supervisor takes it out, does the
  work offline, and checks it back in. Two work orders of the same job can be out on two tablets
  at once. For example, WO 4 "Rig and move" and WO 5 "Set, level, anchor" can each be out.
- **Time is recorded per person, per work order.** The supervisor types each crew member's time
  on the tablet. A new shop setting, **"Time per person"**, is on by default. When it's off, the
  tablet asks for one total time for the work order.
- **Parts are recorded per work order.** The office puts parts on a work order, and the packet
  carries only that work order's parts. At check-in, used parts come off the shelf and the rest go
  back, as today, but per work order.
- **The invoice doesn't change.** It still adds up all the time and parts on the job. Money needs no
  change.
- **Not in 5.3:**
  - Crew members on their own tablets (later). For now the supervisor enters everyone's time.
  - Outside and client work orders, vendors, permits and waits-for (5.4).
  - The "to buy" list (5.7).

## What stays exactly as today

- **Work order 1 behaves like today's job.** `jobs_check_out(job_id, device_id)` takes out work
  order 1, so every existing check-out, check-in, recall and known-answer step keeps its answer.
- **With work orders off**, the tablet and Job page look exactly as today, and no screenshot changes.
- **With inventory off**, there's no Parts tab, as today.

## Tables (add-only)

| Table | Owner | Change |
| --- | --- | --- |
| `job_checkouts` | jobs | add `work_order_id` (filled with work order 1 for every row that exists now). One `out` row per **work order** (today: per job) |
| `job_time_entries` | jobs | add `work_order_id` (existing rows → work order 1). `user_id` is now the person the time is for; add `entered_by` (the supervisor) |
| `jobs_settings` | jobs | add `time_per_person_on` (default on; only an admin changes it) |
| `inventory_moves` | inventory | add `work_order_id` for allocate, use and return (existing rows → the job's work order 1) |

## Rules

| Rule | Owner | Test |
| --- | --- | --- |
| Only the work order's **supervisor** takes it out ("Only the supervisor of this work order can take it out."). The office can change the supervisor first | jobs | pgTAP both ways |
| Still blocked, as today: another shop's work order, already out ("This work order is already out on Tom Kowalczyk's tablet."), not scheduled, a turned-off person | jobs | existing tests, plus the same per work order |
| One work order out doesn't stop another work order of the same job going out | jobs | pgTAP |
| Certification warnings travel in the packet and show on the tablet; they never stop the check-out (5.2 rule) | jobs, scheduling | pgTAP and screen test |
| **Time lines:** each line names a person on the work order (supervisor or crew), a day and minutes > 0. A line for someone not on it isn't lost: the check-in is saved as "needs review" and the office sees which line, as today | jobs | pgTAP |
| "Time per person" off: one line for the whole work order, under the supervisor | jobs | pgTAP both ways |
| **Parts:** allocating a part names a work order of that job. The packet carries that work order's parts only. Check-in uses and returns per work order, exactly once (tablet line id), as today | inventory | pgTAP |
| Moving or unscheduling a work order while it's out is refused ("This work order is out on Tom Kowalczyk's tablet. Recall it first."). Recall works per work order | scheduling, jobs | pgTAP |
| Checking in a work order with "done" marks **that work order** done. The job is done when all its work orders are done or cancelled (5.2 rule) | jobs | pgTAP |
| `jobs_job_v1.labour_minutes` still adds up every work order's time, so invoices read the same | jobs | money's tests unchanged |
| A tech sees only their own check-outs and packets; office and admin see the whole shop (rule C3, unchanged) | jobs | `own_packets.sql` |

## Screens

- **Tablet, "My work":**
  - Work orders on: a list of the tech's work orders for today, one row each, e.g. "Job 1361 ·
    WO 4 Rig and move · Supervisor". Only the supervisor sees "Take out".
  - Work orders off: today's list of jobs.
- **Tablet, work order:**
  - the title, day, crew names (names only, no phone or email), the certifications it needs and
    any warning in the yellow box;
  - **Time** tab: one row per person with a minutes box (or a single total when "Time per person"
    is off);
  - **Parts** tab: that work order's parts (inventory on);
  - Notes and Photos, as today.
- **Job page, Work orders tab:** each row shows "Out on Tom's tablet" when it's out, plus its time
  and parts totals.
- **Work order page:**
  - a **Time** list (person, day, minutes);
  - a **Parts** list;
  - a "Put parts on this work order" button (needs 'stock').
- **Schedule:** the "Out" badge sits on the work order row.
- **Settings → Work orders:** adds "Time per person" (admin only).
- New and changed tablet, Job page and Work order screenshots: **Derek approves them** (new screens).

## Fake shop

New known-answer steps continue the lathe move from steps 11 to 11b.

1. **WO 4 "Rig and move":** its supervisor takes it out and enters time for the supervisor and
   three riggers. The parts are 2 skates allocated, 1 used and 1 returned. Checked in as done.
2. **WO 5 "Set, level, anchor":** out on another tablet at the same time. Time for two people,
   anchor bolts used. Checked in as done.
3. Work orders 1 to 3 are marked done or cancelled. The job turns done, and the draft invoice's
   labour equals the sum of all the time entered.

Each step has its own expected numbers. No seed count or existing step changes.

## Tests that change

None expected: work order 1 keeps today's answers. If a module finds one that must change, it
stops and mails the overseer before changing it. A change needs `[test-change]` and Derek's OK
when the expected behaviour changes.

## Build order

1. **jobs:** the `work_order_id` columns and data fill, check-out, recall and check-in per work
   order, time lines per person, the "Time per person" setting, the views.
2. **inventory:** moves per work order, packet parts per work order, and check-in apply per work
   order.
3. **scheduling:** the "Out" badge and the "Recall it first" refusal per work order.
4. **shell:**
   - the tablet "My work" list and work order screen;
   - offline storage per check-out (already keyed by check-out);
   - the setting;
   - the known-answer steps and the screenshots.
5. **money, ai, people, customers:** nothing; they run their tests.

## Small points, suggested answers (OK or change)

| # | Point | Suggested |
| --- | --- | --- |
| 1 | Who takes a work order out | The supervisor only; the office changes the supervisor if they're away |
| 2 | Crew on their own tablets | Later. For now the supervisor enters everyone's time |
| 3 | "Time per person" setting | New, on by default for every shop; off means one total per work order |
| 4 | Time for someone not on the work order | Saved as "needs review" so nothing is lost; the office fixes it |
| 5 | A work order needing more than one day | Still one day per work order (5.2 point 4); time lines can carry another date, as today |
