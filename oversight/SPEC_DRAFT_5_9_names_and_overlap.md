# Slice 5.9 spec draft: techs see names, and the overlapping-times warning

**Approved by Derek 2026-12-23 ("Approve all three"), with the suggested small points.** Written by the overseer on 2026-12-23 from Derek's
answers 9 and 6 (`oversight/PHASE5_PROPOSAL_NINE_ANSWERS_2026-12-22.md`, parts B and E):
- a tech sees other people's names on jobs, **names only**;
- one person on two work orders the same day: **warn only when the times overlap**.

It builds on 5.1 to 5.8. Once Derek approves it, it goes into the foundation, jobs, scheduling
and shell SPECs with a dated line.

## What changes, in plain words

- **Names, not "Someone else".** Today a tech sees "Someone else" on the Jobs list and schedule
  for work that isn't theirs. From now on they see the person's name, for example "Sofia
  Reyes". **Only the name:** email, phone, role and status stay hidden from techs, as today.
- **Overlap warning.** When one person is on two work orders the same day, and both have a start
  time and an expected time that overlap, scheduling warns: "Sofia Duarte is also on WO 1347-2
  from 9:00 to 11:00."
  - It **warns, never blocks**, like every planning warning.
  - It shows after saving, on both work orders, on the Schedule list and on the tablet.
  - No start time or no expected time on either one: no warning (nothing to compare).
  - Back-to-back is fine: 9:00 to 11:00 and 11:00 to 13:00 don't overlap.
- **Not in 5.9:**
  - travel time between sites;
  - a warning for a long day with no overlap (the 24-hour time limit stays as today).

## What stays exactly as today

- A tech still can't read anyone's email, phone, role or status. Foundation's `own_only.sql`
  keeps proving it.
- Office and admin see what they see today.
- The client wall: names come only from the signed-in person's own shop.
- Suggest techs (ai) already avoids overlaps and doesn't change.

## Tables and views (add-only)

| Piece | Owner | Change |
| --- | --- | --- |
| `foundation_person_name_v1` | foundation | **New view:** `user_id`, `full_name`, for people in the signed-in person's own shop, and nothing else. Behind the client wall; in the isolation test and the every-view check |
| `jobs_work_order_warnings_v1` | jobs | carries scheduling's new `overlap` kind, as it carries certification warnings today |
| scheduling's warnings | scheduling | new kind `overlap`, worked out live from the crew, day, start time and expected time per work order |

## Rules

| Rule | Owner | Test |
| --- | --- | --- |
| The names view gives id and full name only, own shop only; a tech reads it, an Other Shop person sees none of Grand River's names | foundation | pgTAP, isolation test, every-view check |
| A tech still can't read anyone else's `users` row (email, role, status) | foundation | `own_only.sql`, unchanged |
| Jobs list, Job page and schedule show the name where they showed "Someone else" | jobs, scheduling | screen tests |
| Overlap: same person, same day, both with start and expected time, and the times overlap (end of one after the start of the other). Back-to-back is not an overlap | scheduling | pgTAP |
| The warning names the other work order, its number and its times, on both work orders | scheduling | pgTAP |
| Warns, never blocks: the save goes through | scheduling | pgTAP |
| A cancelled or done work order doesn't count | scheduling | pgTAP |

## Screens

- **Jobs list, Job page, Schedule list (tech):** names in place of "Someone else".
- **Work order form and page, Schedule list:** the overlap warning in the yellow box, with the
  other planning warnings.
- **Tablet:** the warning in the packet, with the others.
- The overseer approves the screenshots.

## Fake shop

- **The seed:** one Grand River person gets two work orders on one day whose times overlap, so
  the warning shows in the screenshots.
- **New known-answer step 16:**
  1. Marcus (tech) reads the Jobs list and sees Sofia's name on her job, and no email.
  2. Priya puts Sofia on two work orders on one day, 9:00 for 2 hours and 10:00 for 1 hour. Both
     are saved, and both show the overlap warning.
  3. Priya moves the second to 11:00, and the warning is gone.
  4. An Other Shop person sees none of Grand River's names.

## Tests that change (your yes needed: they expect "Someone else")

- **jobs:** `pass3.test.ts` lines 19 and 20, and `e2e/jobs-pass3.spec.ts` lines 40 and 49: "Someone
  else" becomes the person's name.
- **people:** `db/tests/rules.sql` mentions "Someone else"; people checks it first and changes
  it only if it's about this rule.
- **shell:** any screenshot that shows "Someone else" to a tech. Shell lists them first.
- Each with `[test-change]`. Foundation's `own_only.sql` doesn't change; it gets new lines for
  the view.

## Build order

1. **foundation:** the names view, its tests, and the every-view check.
2. **jobs** and **scheduling**, side by side:
   - jobs shows names, and passes on the `overlap` kind;
   - scheduling adds the overlap warning and shows names on the schedule.
3. **shell:** the seed, known-answer step 16, and the screenshots.
4. **everyone else:** nothing; they run their tests.

## Small points, suggested answers (OK or change)

| # | Point | Suggested |
| --- | --- | --- |
| 1 | What a tech sees of other people | Full name only |
| 2 | Back-to-back work orders | Not an overlap |
| 3 | No start time on one of them | No warning |
| 4 | Done or cancelled work orders | Don't count |
| 5 | Travel time between sites | Later |
