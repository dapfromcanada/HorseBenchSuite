# Slice 5.8 spec draft: parts past the shelf, and Move stock

**Approved by Derek 2026-12-23 ("Approve all three"), with the suggested small points.** Written by the overseer on 2026-12-23 from Derek's
answers 7 and 8 and their follow-ups (`oversight/PHASE5_PROPOSAL_NINE_ANSWERS_2026-12-22.md`,
parts A and D; `docs/DECISIONS.md` 2026-12-21 and 2026-12-22):
- "More parts than the shelf holds": let it through and flag "Count this part";
- "A truck is just another stock location";
- Move stock out of a short location: "Go through and flag it".

It builds on 5.1 to 5.7. Once Derek approves it, it goes into the inventory and shell SPECs with a
dated line.

## What changes, in plain words

- **No more "not enough on the shelf" refusals.** Today, putting parts on a job or work order
  from the office, or recording parts used online, is refused when the location is short: "Only
  2 of SK-220 are in Shop." From now on it's **saved**, the location may go below zero, and the
  part is flagged **Count this part**, the same as the tablet does today.
- **The person sees it right away:** "Saved. Count this part: Shop now shows -2 of SK-220."
- **The flag stays** on the Parts list and the Part page until someone **counts** that part at
  that location. Only a count clears it.
- **Move stock**, a new button on the Part page, for people with `stock`: part, from, to, how
  many, and an optional note. A truck is just a location ("Truck 2"), so this is how parts go
  onto and off a truck.
  - It's saved as one move in the history ("Moved 4 from Shop to Truck 2"), stored as two rows
    with the same move id: out of one location and into the other.
  - **Moving more than the "from" location holds** is saved and flagged, by the same rule.
- **Not in 5.8:**
  - parts going onto a job straight from a truck on the tablet (the tablet still uses the work
    order's location);
  - moving several parts in one go (one part per move);
  - a truck tied to a person.

## What stays refused (not about the shelf)

- Returning more than is on the job or work order ("Only 1 of SK-220 is on this job.").
- Using more than is held for a work order ("Only 2 of WO-SK are on this work order.").
- Anything on a done or cancelled work order, or one that's out on a tablet (today's words).
- Moving to the same location ("Pick a different location to move to."), or 0 or fewer.
- Everything else about parts: who may change stock (`stock`), archived parts, the client wall.

## Tables (add-only)

| Table | Owner | Change |
| --- | --- | --- |
| `inventory_moves` | inventory | add kinds `move_out` and `move_in` to the list (nothing renamed); add `transfer_id` (uuid, optional), the same on both rows of one move |
| `inventory_item_v1` | inventory | the "Count this part" warning now comes from any location that went below zero since its last count, not only from tablet work. New columns only at the end, if any |

**The arithmetic:** on hand at a location = receive + return + count change + move_in − allocate
− (use past the allocation) − move_out. The total in the shop doesn't change on a move.

## Rules

| Rule | Owner | Test |
| --- | --- | --- |
| Allocate, and online use, past what the location holds: saved, location below zero, flag shown; the answer carries the sentence "Saved. Count this part: Shop now shows -2 of SK-220." | inventory | pgTAP (stock.sql, slice_5_3.sql lines that expected the refusal now expect "saved and flagged") |
| The flag shows on the Parts list and the Part page for every location that went below zero since its last count, and clears only when that part is counted there | inventory | pgTAP, screen test |
| Move stock needs `stock`, a part that isn't archived, two different locations in the caller's own shop, and an amount above 0 | inventory | pgTAP both ways, isolation test |
| A move is all or nothing: both rows or neither, with one `transfer_id` | inventory | pgTAP |
| Moving more than the "from" location holds: saved and flagged, as above | inventory | pgTAP |
| Returning more than is held, and using more than a work order holds: still refused, today's words | inventory | existing tests unchanged |
| An agent can't move stock; a person does it | inventory | pgTAP |

## Screens

- **Hold parts and Use parts (Job and Work order pages):** no refusal for a short shelf. After
  saving, the sentence shows in a yellow box (in words, not colour alone).
- **Part page:**
  - a **Move stock** button, with `stock`: part (fixed), From, To, How many, Note (optional);
  - the History shows "Moved 4 from Shop to Truck 2" as one line;
  - the On hand tab shows each location, below-zero ones with the flag.
- **Parts list:** the flag, as today's tablet flag.
- **Settings → Locations:** no change; trucks are added like any other location.
- The overseer approves the screenshots.

## Fake shop

- **The seed:** Grand River gets a location "Truck 2" with a few parts moved onto it. One part
  is left below zero at Shop, so the flag shows in the screenshots.
- **New known-answer step 15:**
  1. Priya moves 4 × SK-220 from Shop to Truck 2. Shop goes down by 4 and Truck 2 up by 4; the
     shop's total is the same.
  2. Priya holds 3 more SK-220 for a work order than Shop has. It's saved, Shop shows −1, and
     SK-220 is flagged.
  3. Priya counts SK-220 at Shop, and the flag clears.
  4. Tom (tech, no `stock`) can't move stock, and an Other Shop person sees none of it.

## Tests that change (your yes needed: they expect today's refusal)

- **inventory:** the stock.sql and slice_5_3.sql lines that expect "Only 2 of SK-220 are in
  Shop." (allocate, and online use past the shelf) now expect "saved, below zero, flagged".
  Inventory lists the exact lines before changing them, with `[test-change]`.
- **shell:** any screen test that shows the refusal. Shell lists them first.
- Nothing else is expected to change.

## Build order

1. **inventory:** the move kinds, `transfer_id`, the shelf rule, the flag, Move stock, and the
   screens.
2. **shell:** the seed, known-answer step 15, and the screenshots.
3. **everyone else:** nothing; they run their tests.

## Small points, suggested answers (OK or change)

| # | Point | Suggested |
| --- | --- | --- |
| 1 | Who can move stock | `stock`, like Receive and Count |
| 2 | One part per move, or many | One. Many at once comes later |
| 3 | What clears the flag | Only a count at that location. Receiving or moving parts in doesn't |
| 4 | A truck as its own kind of location | No. A truck is a location with a name; nothing else |
| 5 | Tablet parts straight from a truck | Later |
