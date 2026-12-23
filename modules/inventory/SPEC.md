# SPEC: inventory, Phase 3

**Status:** approved by Derek 2026-12-09 · **Phase:** 3 · **Depends on:** foundation, jobs
(Phase 2: the check-out packet and check-in), scheduling (through jobs) · **Add-on:** yes

SPEC.md says **what to build and how it's tested**. MODULE.md says **what is actually built
now**. The overseer compares the two. A spec changes only when Derek decides; record the change
under "Changes" with the date and why.

## Goal, in one sentence

The shop knows what parts it has and where; the office puts parts on a job, they go out on the
tablet with it, the tech marks what was used (with no signal), and at check-in the parts land on
the job exactly once, stock goes down by what was used, and what wasn't used goes back on the shelf.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| Inventory is an **add-on**: turned on per business; off means its functions refuse new work and its screens are hidden, nothing deleted | Core and add-ons list (Grand River has it on, Other Shop off) | `docs/DECISIONS.md` 2026-12-01; `supabase/seed/data/clients.json` |
| **Stock by location**; allocation, returns, receiving | Business plan, Inventory: "Stock by location; allocation, returns, receiving" (Decided / Draft) | business plan |
| Stock is kept as **moves** (receive, allocate, use, return, count), never as a number typed over; on hand = the sum of moves | Business plan, Open data models: "Odoo stock moves and locations"; one history to audit and to rebuild from | business plan |
| Quantities can be parts of a unit for items sold by length or volume (4 L of oil); items counted "each" are whole numbers | Known answer step 5p (hydraulic oil × 4 L); `parts.json` units each, L, m | known answer SPEC; seed |
| Money in **integer cents** with a currency column | `docs/CONTRACTS.md` §7 | CONTRACTS |
| Parts used on the tablet follow jobs' rules: **exactly once** (ids made on the tablet), and work from the tablet is **never thrown away** (needs review instead) | Jobs Phase 2 (approved 2026-12-07) | jobs SPEC |
| Each part keeps its **sell price**; the price on the day of use is saved with the use, so a later price change doesn't change a finished job | `money` makes invoices from parts used (known answer step 8: seal kit 6450, oil 925/L) | known answer SPEC |

## In scope / not in scope

**In:** parts (items) with number, name, category, unit, cost, sell price, barcode, reorder level;
stock locations (the seed has one, "Shop"); receiving stock; counting (adjusting with a reason);
parts on a job (allocated from a location before check-out); the parts going out in the check-out
packet; parts used marked on the tablet offline and applied at check-in exactly once; unused
parts returned to stock; parts used recorded online by the office (for jobs done without a
tablet); a "low stock" view; the setup step.

**Not in (and where it goes):** purchase orders, suppliers, price lists, reorder drafts (plan:
Planned; a later Phase 3 slice or the AI phase's reorder agent). Truck stock per tech (Planned:
later; locations make room for it). Barcode scanners beyond typing into search (keyboard-wedge
scanners already type; nothing more needed now). Lot and serial tracking (manufacturing add-on).
Invoicing parts: `money`.

## Tables (all client data, `foundation_protect_table`, audited)

| Table | What one row is | Columns (type, rule) |
| --- | --- | --- |
| `inventory_items` | One part the shop stocks or sells | `id`; `client_id`; `part_number` text, required, **unique per business**; `name` required; `category`; `unit` (`each`, `L`, `m`, `kg`); `cost_cents` int ≥ 0; `price_cents` int ≥ 0; `currency` (`CAD`); `barcode` text, unique per business when set; `reorder_level` numeric ≥ 0; `archived` bool |
| `inventory_locations` | A place stock is kept | `id`; `client_id`; `name` required, unique per business ("Shop"); `archived` |
| `inventory_moves` | One movement of stock | `id` (made on the tablet for uses from the tablet: the exactly-once key); `client_id`; `item_id`; `kind` (`receive`, `count`, `allocate`, `use`, `return`); `qty` numeric > 0; `location_id`; `job_id` (for allocate, use, return); `checkin_id` (for uses from the tablet); `price_cents` (for `use`: the sell price that day); `reason` (for `count`); `by_user_id`; `at` |

On hand at a location = receive + return − allocate − (use not from an allocation) ± count.
Allocated to a job = allocate − return − use. Rows are never edited; a mistake is put right by a
new move.

## Functions and views offered to other modules

| Name | Inputs | Returns or does | Who will use it |
| --- | --- | --- | --- |
| `inventory_allocate(job_id, item_id, qty, location_id)` | office | Puts parts on a job from a location; refused if the job is out, done or cancelled, or the location hasn't that many | the Job page (inventory's Parts piece) |
| `inventory_return(job_id, item_id, qty)` | office | Puts allocated parts back on the shelf | the Job page |
| `inventory_use(job_id, lines jsonb)` | office | Records parts used on a job done online (no tablet): from its allocation first, then from the location | the Job page |
| `inventory_apply_checkin(checkin_id, job_id, lines jsonb)` | **called only by `jobs_check_in`, inside its transaction** | Saves each line once (same line id again changes nothing); when the check-in is applied: uses from the allocation, the rest from the job's location, then returns what's left of the allocation; when it needs review: keeps the lines, moves no stock | `jobs` |
| `inventory_packet_parts(job_id)` | `jobs_check_out` | The job's allocated parts and the business's active parts list (number, name, unit; no costs) for the packet | `jobs` |
| `inventory_item_v1` (view) | | Items with on hand per location and a `low` flag (on hand ≤ reorder level) | screens, `money`, `reports` |
| `inventory_job_parts_v1` (view) | | Per job: allocated, used (with the price that day), returned; needs-review lines marked | the Job page; `money` (invoice lines); `reports` |
| `inventory_setup_status()` | | Done / not done, with what's missing | the app shell's setup list |

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| Only when turned on | Any inventory function for a business without the add-on | "Parts isn't turned on for this business." |
| Own business only | An item, location or job of another business | "That part isn't in this business." (no hint it exists) |
| Office does stock | A tech allocating, receiving, counting or editing parts | "Only the office can change stock." |
| Real quantities | qty 0 or less; a part of a unit for an `each` item | "Enter more than 0." / "SK-220 is counted in whole units." |
| Can't give what isn't there | Allocating more than on hand at that location | "Only 2 of SK-220 are in Shop." |
| Out means frozen | Allocating or returning while the job is out on a tablet | "This job is out on Tom Kowalczyk's tablet. Recall it first." |
| Only open work | Allocating to a done or cancelled job | "This job is done. Parts can't be added now." |
| Can't return what wasn't given | Returning more than is allocated | "Only 1 of SK-220 is on this job." |
| One part number each | A second item with the same part number (or barcode) | "Part number SK-220 is already used." |
| A count needs a reason | Count with no reason | "Say why the count changed." |
| Exactly once | The same tablet line id sent again | (no message: nothing changes, the first answer stands) |
| Tablet work never lost (**Q3**) | A tablet line for a part with too little stock left | Saved and applied; stock may go below zero and the part shows "Count this part: stock went below zero." Never refused |
| No edits to history | Updating or deleting a move | Refused by the database (no message on screen; screens never offer it) |
| Archive, don't delete | Deleting an item or location with moves | "SK-220 has history. Archive it instead." |

## Screens

| Screen | Layout | What it must do |
| --- | --- | --- |
| Parts | List page | Search by number, name or barcode (a scanner types into it); category filter; "Low" and "Out" badges; on hand; Add part |
| Part | Detail page | Details; on hand per location; allocated to jobs; history of moves; Receive, Count, Edit, Archive |
| Part form | Form | Number, name, category, unit, cost, price, barcode, reorder level |
| Receive / Count | Dialog | Qty and location; Count also needs a reason |
| Job page piece | Tab "Parts" on jobs' Job page | Allocated, used (with price), returned; Add part, Return, Record used (job not out); needs-review lines shown apart |
| Tablet piece | jobs' tablet job page, tab "Parts" (jobs builds it from the packet) | Allocated parts with "Used" and qty; "Add part" from the packet's parts list; all offline |

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** yes, when turned on · **After:** foundation · **Add-on:** yes

| What the owner enters or imports | Saved in | Missing means (blocked feature and its message) |
| --- | --- | --- |
| At least one stock location (the screen offers "Shop") | `inventory_locations` | Allocating and receiving: "Add a stock location first." |
| Parts (by hand, or an import with preview, all or nothing) | `inventory_items` | Nothing blocked; the list is empty |

`inventory_setup_status()` says "done" when: the add-on is on and the business has at least one
active location.

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Isolation | foundation's `isolation.sql` | The three tables: each fake shop sees only its own |
| Stock | `modules/inventory/db/tests/stock.sql` | Receive, count, allocate, return move on hand exactly; every rule above refuses with its message; history can't be edited |
| Add-on off | `modules/inventory/db/tests/addon.sql` | Other Shop (inventory off): every function refused with the sentence |
| Check-in | `modules/inventory/db/tests/checkin.sql` | Applied: used once, unused returned, price saved; same lines twice: nothing doubled; needs review: lines kept, stock unchanged; more used than on hand: applied and flagged |
| Setup | `modules/inventory/db/tests/setup.sql` | Not done for a new business with the add-on; done for Grand River |
| Known answer | steps 5p, 6p, 7p | 5p: SK-220 × 1 and HYD-OIL-46 × 4 allocated, Shop on hand down by those; 6p: both marked used on the tablet, not synced; 7p: both on the job exactly once at 6450 and 925 |
| Screens | Playwright | Parts, Part, Part form, Job page Parts tab, tablet Parts tab; light and dark, desktop, tablet, phone |

## Part prices and techs (added 2026-12-10, Derek)

- **A switch per business: "Techs can see part prices".** Stored in a new `inventory_settings`
  table (one row per business: `client_id` unique, `techs_see_prices` bool, **off** by default,
  timestamps; client data, `foundation_protect_table`, audited). Only an admin changes it, on the
  Parts setup screen. Office and admin always see prices.
- **Off: a tech gets no sale price and no cost anywhere.** Not just hidden on screen: every
  table, view and function a tech can read (`inventory_items`, `inventory_item_v1`,
  `inventory_job_parts_v1`, `inventory_packet_parts`, and any other) gives a tech no
  `price_cents` and no `cost_cents` (null, or no column). The Parts list, Part page, Job page
  Parts tab and tablet Parts tab show no price column for a tech.
- **On: a tech sees sale prices** where the office does. **Cost is never shown to a tech**,
  whether the switch is on or off.
- Saving parts used from the tablet still records the day's price (from the database, not the
  tablet), so invoices are unchanged either way.

| Rule | Blocked case | Message |
| --- | --- | --- |
| Only an admin changes the switch | Office or tech turns it on or off | "Only an admin can change this." |

| Test | File | Passes when |
| --- | --- | --- |
| Prices hidden from techs | `modules/inventory/db/tests/prices.sql` | Switch off: Tom gets no price or cost from every table, view and function; Priya gets both. Switch on: Tom gets price, never cost. Office can't change the switch; admin can. Other Shop's switch is its own |
| Prices on screen | `apps/web/tests/` (shell) | As Tom, switch off: no price column on Parts, Part, tablet Parts tab; switch on: prices shown |

## Done when

- [ ] Tables, functions and views above, with row rules, audit and isolation
- [ ] Every rule refuses (or, for the tablet, flags) with its message
- [ ] Known-answer steps 5p, 6p, 7p real and passing
- [ ] Seed: Grand River's 40 parts from `parts.json` in "Shop", stock as listed; parts on the
      seeded out jobs; Other Shop has inventory off
- [ ] Screens built; images approved by Derek; `module_versions` inventory `0.1.0`; full suite passes

## Open questions for Derek

None right now. Answered (Derek, 2026-12-09): the recommended answer to each question below.

1. **Parts not used** (Q2). *Recommended:* at check-in, parts on the job that weren't marked used
   go back on the shelf by themselves (a `return` move). *Other choice:* they stay on the job
   until the office returns them by hand.
2. **A tech uses a part that wasn't put on the job, or more than the shop has** (Q3).
   *Recommended:* the tablet can add any part from the shop's list; at check-in it's taken from
   stock even if that goes below zero, and the part is flagged "Count this part". A part really
   used is never refused, because refusing loses true work. *Other choice:* such lines go to
   "needs review" for the office.

## Changes

- 2026-12-09: first draft (overseer), from the business plan (Inventory rows), known-answer steps
  5p to 7p and `parts.json`.
- 2026-12-09: approved by Derek, with the recommended answers to Q2 and Q3 (unused parts go
  back on the shelf at check-in; a part really used is recorded even past zero stock and flagged).
- 2026-12-10: part prices and techs (Derek): a per-business admin switch "Techs can see part prices", off by default; when off a tech gets no price or cost from the database at all; cost is never shown to a tech. Section "Part prices and techs".
- 2026-12-12: a part's cost and price are at most 999,999.99 (form, database, import): "Enter an amount up to 999,999.99." One Add part dialog makes one allocation, however many clicks. A tech sees Edit part read-only, with no Save. (Derek, exploratory pass E7/E8/E14, words approved 2026-12-12.)


## Phase 5, slice 5.1: roles and switches (approved by Derek 2026-12-19)

Full draft as approved: `oversight/SPEC_DRAFT_5_1_roles_switches.md`. After foundation's step 1 is merged, one commit, as in B7:

- Receiving, counting and putting parts on any job ask `foundation_caller_can('stock')`. Sale prices ask `see_sale_prices` and cost asks `see_cost`. The business's "Techs can see part prices" setting becomes the shop default for `see_sale_prices` for techs, with the same value. Its screen moves to Settings, Permissions, or links there. Admin-only price settings stay admin.
- Tests: its existing tests are unchanged and passing. Each permission is tested both ways: a tech with it on is allowed, and an office person with it off is refused at the database with a plain sentence.

## Slice 5.3: field work per work order (Derek approved 2026-12-20)

The full spec is `oversight/SPEC_DRAFT_5_3_field_work.md`, approved by Derek on 2026-12-20
("Approve 5.3"). It is part of this SPEC. This module's parts:
- inventory adds `work_order_id` to `inventory_moves` (allocate, use, return; existing rows → the job's work order 1). Allocating names a work order of that job; the packet carries that work order's parts only; check-in uses and returns per work order, exactly once. The old job-level functions keep today's answers for work order 1. `inventory_job_parts_v1` still covers the whole job, so invoices read the same. Owns the Parts list and "Put parts on this work order" (needs 'stock') on the Work order page.

## Slice 5.7: the to-buy list (Derek approved 2026-12-23)

The full spec is `oversight/SPEC_DRAFT_5_7_to_buy.md`, approved by Derek on 2026-12-23
("Approve 5.7"), with the suggested small points. It is part of this SPEC. This module's parts:
- inventory owns `inventory_buy_lines` and `inventory_buy_v1`, the request, order, receive (all-or-nothing receive and hold for the work order; fewer than ordered leaves the rest as its own ordered line) and cancel functions, and every rule in the spec's Rules table with pgTAP tests; the To buy tab piece for jobs to place and the Inventory → To buy page; everything hides with the inventory add-on off.

## Slice 5.8: parts past the shelf, and Move stock (Derek approved 2026-12-23)

The full spec is `oversight/SPEC_DRAFT_5_8_shelf_and_move_stock.md`, approved by Derek on 2026-12-23 ("Approve all three"), with the suggested small points. It is part of this SPEC. This module's parts:
- a short shelf no longer refuses allocate or online use: saved, below zero, flagged "Count this part" until a count at that location; Move stock (`stock`, one part, two different locations, all-or-nothing pair of rows with one `transfer_id`, kinds `move_out`/`move_in`), also saved and flagged when short. Returning or using more than is held stays refused.
