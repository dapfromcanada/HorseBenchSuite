# Slice 5.7 spec draft: the "to buy" list per work order

**Approved by Derek 2026-12-23 ("Approve 5.7"), with the suggested small points.** Written by the overseer on 2026-12-23 from the
approved Phase 5 proposal (`oversight/PHASE5_PROPOSAL_2026-12-19.md`):
- inventory gets "a simple 'to buy' list per work order (requested, ordered, received). Full
  purchase orders later";
- "parts still to buy" is a planning warning that **warns, never blocks**;
- slice 5.1 reserved the permission `buy` for this slice.

It builds on slices 5.1 to 5.6 (all merged, main 816924f). Once Derek approves it, it goes into the
inventory, jobs, foundation and shell SPECs with a dated line.

## What changes, in plain words

- **Each work order gets a "To buy" list.** One line per thing to get, for example "Anchor bolt
  5/8 in, 8" or "Shims, 1 pack". A line is either a part from the parts list or plain words for
  something that isn't in the list.
- **Each line moves through three steps:** **Requested** → **Ordered** (optionally from a
  vendor, the supplier) → **Received**. A line can also be **Cancelled** before it's received.
- **Who does what:**
  - anyone on the work order (supervisor or crew), or anyone with `jobs`, can
    **request** a line. A tech in the field can say "we need shims";
  - people with the new `buy` permission mark lines **ordered**, **received** or **cancelled**.
- **Receiving a part from the parts list puts it in stock and on the work order** in one step:
  it's received into a location you pick and held for that work order, the same as Receive and
  "Hold for this work order" today. A plain-words line is just marked received.
- **Warns, never blocks.** While a work order has lines not yet received, it shows a warning,
  for example "2 things still to buy: Anchor bolt 5/8 in (ordered), Shims (requested)." It shows
  where the other planning warnings show: the work order, the job, the schedule and the tablet.
  It goes away when every line is received or cancelled. Nothing is ever refused because of it.
- **One "To buy" page for the buyer:** every open line in the shop, across all jobs, grouped by
  vendor, so one call to a supplier covers everything.
- **Not in 5.7:**
  - purchase orders, vendor bills and paying vendors (later, with purchasing);
  - receiving a new cost price into the part (the part's cost stays as it is);
  - AI suggesting what to buy, and Ask reading the list (later).

## What stays exactly as today

- **Receive, Count, hold, use and return parts:** exactly as today. A received to-buy line just
  makes the same receive and hold moves, so stock numbers follow today's arithmetic.
- **No existing job gets a to-buy line**, except the few the seed adds (below). Every existing
  test and known-answer step stays the same.
- **With work orders off (5.2):** every job still has work order 1, so the list shows on the Job
  page as a "To buy" tab.
- **With the inventory add-on off:** the list, the To buy page, the menu item and the warning
  don't show at all. No empty tabs.

## Tables (add-only)

| Table | Owner | Change |
| --- | --- | --- |
| `inventory_buy_lines` | inventory | **New:** `client_id`, `work_order_id` → `work_orders`, `item_id` (a part, optional) or `description` (plain words; one of the two is required), `qty` (> 0), `unit` (from the part, or typed), `vendor_id` (optional, from customers' vendors), `needed_by` (optional date), `note`, `status` ('requested', 'ordered', 'received', 'cancelled'), `requested_by`/`_at`, `ordered_by`/`_at`, `received_by`/`_at`, `received_location_id`, `receive_move_id` (the receive move it made, for parts), `cancelled_by`/`_at` |

Every new table has `client_id` and row rules, and goes in the client isolation test.

**New view:** `inventory_buy_v1`, with one row per line: work order, job, number, part or
description, quantity, vendor, status, who and when. It's for jobs' warnings and the screens.

**New permission:** `buy`, "Order and receive parts on the to-buy list". Defaults: admin always,
office on, tech off.

## Rules

| Rule | Owner | Test |
| --- | --- | --- |
| Request a line: the work order's supervisor or crew, or `jobs`, in the caller's own shop ("Only the people on this work order can ask for parts.") | inventory | pgTAP both ways |
| Not on a done or cancelled work order ("This work order is done. Parts can't be added now.", today's words) | inventory | pgTAP |
| Quantity above 0. A part or plain words, not neither ("Pick a part or type what's needed.") | inventory | pgTAP |
| Ordered, received and cancelled need `buy` (5.1 words: "You can't order parts. Ask an admin to turn it on for you.") | inventory | pgTAP |
| Steps only go forward: requested → ordered → received. Cancel only before received ("This line was already received. Use Count to fix stock.") | inventory | pgTAP |
| Receiving a part from the list needs a location. It makes a `receive` move of the quantity and holds it for the work order, in one save: all or nothing | inventory | pgTAP, known answer |
| **Fewer arrived than ordered:** receive asks how many came. The rest stays as an ordered line of its own | inventory | pgTAP |
| The warning, never a block: one per work order with lines not received or cancelled, kind `to_buy`, in `jobs_work_order_warnings_v1` and the tablet packet | jobs (reads `inventory_buy_v1`) | `planning.sql` |
| A vendor on a line must be in the caller's own shop (customers' check) | inventory | pgTAP, isolation test |
| An agent can request a line. A person marks it ordered or received | inventory | pgTAP |

## Screens

- **Work order page, "To buy" tab** (inventory's piece, placed by jobs): lines with Part or
  description, Qty, Vendor, Needed by, and Status. Buttons:
  - **Add** for anyone who may request;
  - **Mark ordered** (pick a vendor), **Mark received** (location and how many came) and
    **Cancel**, only with `buy`.
- **Job page:** the work order's warning, as today's planning warnings (yellow box, in words).
- **Inventory → To buy** (new menu item, with `buy`): every open line in the shop, grouped by
  vendor, then "No vendor yet". Each row links to its work order.
- **Tablet:** the warning shows in the packet like the other planning warnings. There's no
  ordering on the tablet.
- **Settings → Permissions:** the new "Order and receive parts" row.
- The overseer approves the screenshots (Derek, 2026-12-21).

## Fake shop

- **The seed** (shell):
  - one open Grand River job's work order gets two lines: a part, ordered from a supplier
    vendor, and a plain-words line that's still requested;
  - Other Shop gets one line, for the isolation test;
  - if the seed has no supplier vendor, shell adds one.
- **New known-answer step 14g** continues job 1050, work order 5 "Set, level, anchor":
  1. Marcus (on the crew) requests "Shims, 1 pack" and a part, anchor bolts × 8. The work order
     warns "2 things still to buy".
  2. Tom (a tech who isn't on the work order) can't request a line.
  3. Priya (office, `buy`) marks the bolts ordered, then received into the main location. On
     hand stays the same (as today, a hold takes parts out of on hand), held for work order 5
     goes up by 8, the total in the shop goes up by 8, and the warning now names only the shims.
  4. Priya cancels the shims, and the warning is gone.
  5. An Other Shop person sees none of it.
- No existing step's answer changes.

## Tests that change

None expected. The new warning kind shows only where a line exists. If a module finds a test that
must change (for example a count of warnings on a seeded work order), it stops and mails the
overseer first. A change needs `[test-change]`, and Derek's OK when the expected behaviour
changes.

## Build order

1. **foundation:** the `buy` permission and its defaults (Permissions shows it from the list).
2. **inventory:**
   - the table, view and functions (request, order, receive, cancel);
   - the To buy tab piece and the To buy page.
3. **jobs:**
   - place the tab on the Work order page (and on the Job page with work orders off);
   - add the `to_buy` warning kind to `jobs_work_order_warnings_v1` and the packet.
4. **scheduling:** check that its warning marks show the new kind. Change it only if they don't.
5. **shell:**
   - the seed and known-answer step 14g;
   - the Inventory → To buy menu item and route;
   - the screenshots.
6. **customers, money, people, ai:** nothing; they run their tests.

## Small points, suggested answers (OK or change)

| # | Point | Suggested |
| --- | --- | --- |
| 1 | Who can ask for something to buy | The people on the work order, and planners (`jobs`). Ordering and receiving need `buy` |
| 2 | Does receiving put the part in stock? | Yes, and it's held for that work order in the same step. Plain-words lines are only marked received |
| 3 | Fewer arrived than ordered | The rest stays as its own ordered line |
| 4 | Undo a receive | No. Fix stock with Count, as today |
| 5 | A received part's price changes the part's cost | No, cost stays as it is. Later, with purchasing |
| 6 | Where the warning shows | Work order, job, schedule and tablet, like the other planning warnings. It never blocks |
| 7 | Inventory add-on off | The list, page, menu item and warning all hide |
| 8 | Default for `buy` | Admin always, office on, tech off. An admin can turn it on for a tech |

## Clarified after approval

- 2026-12-23 (overseer, from inventory's question): step 14g's stock line follows today's arithmetic, as the spec already says: on hand stays the same, held for work order 5 +8, total in the shop +8. `plan_work_orders` was never added in 5.2, so "planners" means `jobs`, as the 5.4 spec was clarified on 2026-12-21. Same people allowed.
- 2026-12-23 (overseer, from shell's question): step 14g can't continue job 1050's work order 5, because 14f has already marked it done (a done work order refuses new lines, by this spec's own rule) and nobody is on it. 14g makes its own open job instead (Acme, Machine move), work order 1 "Set, level, anchor", Aaron supervisor, Marcus crew, then steps 1 to 5 as written. No existing answer changes.
