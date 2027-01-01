# MODULE: inventory

**Version:** 0.8.1 · **Status:** slice (k) database; slice (l) Parts screens built, images waiting for Derek; shop-facing name "Parts"; slice 5.1 permissions; slice 5.3 parts per work order; slice 5.7 to-buy list; slice 5.8 parts past the shelf and Move stock; audit D9 fixes; audit D3 a person for every change; explore-phase5 fixes and not-found page; explore2 #2 cost kept when hidden; slice 6.3 production stock moves · **Last verified against code:** see the latest inventory commit on `inventory/slice-5-8`
**Owner of:** `inventory_items`, `inventory_locations`, `inventory_moves`, `inventory_settings`, `inventory_buy_lines` · **Depends on:** foundation, jobs (its `jobs` and `job_checkins` rows, `jobs_out_message`), scheduling (who is on a work order), customers (vendors) · **Add-on:** yes (Grand River on, Other Shop off)

Keep this file short: two pages at most. It describes what the code does now, not plans.

## What it does, in one sentence

Keeps the shop's parts and stock by location as moves (receive, count, allocate, use, return),
puts parts on a job, sends them out in the check-out packet, and at check-in applies the parts the
tablet marked used exactly once and puts the rest back on the shelf.

## Tables it owns

| Table | What one row is | Key columns |
| --- | --- | --- |
| `inventory_items` | A part | `part_number` (unique per business, any case), `name`, `category`, `unit` (each, L, m, kg), `cost_cents`, `price_cents`, `currency` (CAD), `barcode` (unique per business when set), `reorder_level`, `archived` |
| `inventory_locations` | A place stock is kept | `name` (unique per business, any case), `archived` |
| `inventory_moves` | One stock movement, never changed or deleted | `id` (the tablet's line id for tablet uses), `item_id`, `kind`, `qty` (> 0; a count is the signed change, ≠ 0), `location_id`, `job_id` (allocate/use/return), `checkin_id` (from a check-in), `price_cents` (use: the price that day), `reason` (count: required; "From check-in" on an automatic allocate), `needs_review` (a kept line that moved no stock), `by_user_id`, `at`, `work_order_id` (5.3), `transfer_id` (5.8: the same on both rows of one Move stock; kinds `move_out`/`move_in` only), `entry_no` (5.8: the order saved in, for the running on hand), `production_order_id`, `production_order_no` (6.3: manufacturing's order id and number, no foreign key; kinds `make_out`/`make_in` only, both set) |

| `inventory_settings` | The business's Parts settings (one row at most; no row = all off) | `techs_see_prices` (default off; only an admin changes it) |
| `inventory_buy_lines` | One thing to buy for a work order (slice 5.7) | `work_order_id`, `item_id` (a part) or `description` (plain words), `qty` (> 0), `unit`, `vendor_id`, `needed_by`, `note`, `status` (requested, ordered, received, cancelled), who and when for each step, `received_location_id`, `receive_move_id`. Written only through the four functions (trigger `inventory_buy_rules`: "Use the To buy list to change it." to app users; every id on a row is the row's business) |

All five: `foundation_protect_table`, audited (`foundation_audit`); the first four have triggers `inventory_rules`.

**Prices and techs (column rights):** no app user (anon, authenticated) may select `cost_cents` or
`price_cents` from `inventory_items`, or `price_cents` from `inventory_moves` (permission denied);
every other column is granted by name, so a column added later must be granted too. The rows
stay readable, so the row rules and the isolation wall behave as before. The numbers reach
people only through the three views, by role: office and admin get both; a tech gets the sale
price only when the switch is on, and never the cost. Our side (postgres, service_role, the
security definer functions) sees everything.

**The arithmetic** (needs-review lines left out): on hand at a location = receive + return + count
+ move_in + make_in − allocate − move_out − make_out (6.3: a production order's parts out, the made part in; a Move stock leaves the shop's total the same); allocated to a job = allocate − return − use. A use always comes out of an
allocation: anything used beyond it is first allocated automatically.

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `public.jobs` (id, client_id, status), inside its security definer functions, filtered on the caller's business, `for share` | jobs | own business's job; done / cancelled / checked_out (as scheduling's functions do) |
| `jobs_out_message(job_id)` | jobs | "This job is out on Tom Kowalczyk's tablet. Recall it first." |
| `job_checkins.id` (foreign key from `inventory_moves.checkin_id`) | jobs | the check-in a tablet line came with |
| `work_order_v1` (id, job_id, number, status); `work_orders.id` (foreign key from `inventory_moves.work_order_id`) | jobs | slice 5.3: which job a work order is on, work order 1 of a job, done / cancelled |
| `jobs_work_order_out_message(work_order_id)`, when it exists (looked up by name) | jobs | slice 5.3: "out means frozen" per work order (asked of jobs by mail 2026-12-20) |
| `foundation_module_is_on`, `foundation_current_client_id`, `users` (the caller's role) | foundation | the add-on, the business, office or not |
| `jobs_job_v1` (id, number, status) | jobs | Part page: job numbers in "Allocated to jobs" and History |
| `foundation_user_v1` (id, full_name), `foundation_client_v1` (time_zone) | foundation | Part page History: who, and the shop's day |
| `parseCsv` in `modules/customers/ui/csv.ts` (code, not data) | customers | Import parts reads spreadsheets the same way as Import customers |
| `scheduling_work_order_people_v1` (work_order_id, user_id) | scheduling | slice 5.7: who may ask for something to buy (the work order's supervisor or crew) |
| `customers_vendor_v1` (id, name, archived), `customers_check_vendor(client_id, vendor_id)`; `vendors.id` (foreign key) | customers | slice 5.7: a line's vendor, of the caller's own business |
| `foundation_caller_can('buy')`, `foundation_caller_is_person()` | foundation | slice 5.7: order, receive and cancel |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `inventory_item_v1` (runs as its owner, security barrier; own business; `cost_cents` office only, `price_cents` by the switch, else null) | `id`, `part_number`, `name`, `category`, `unit`, `cost_cents`, `price_cents`, `currency`, `barcode`, `reorder_level`, `archived`, `location_id`, `location_name`, `on_hand`, `allocated`, `low`, `warning` ("Count this part: stock went below zero." when that location went below zero at any point since the part's last count there; slice 5.8) (one row per part per location with moves, or one with null location) | screens (slice l), shell's check_seed, money, reports |
| `inventory_job_parts_v1` (runs as its owner, security barrier; own business; `price_cents` by the switch) | `job_id`, `move_id`, `kind`, `item_id`, `part_number`, `name`, `unit`, `qty`, `price_cents` (use only), `currency`, `location_id`, `location_name`, `checkin_id`, `needs_review`, `at`, `work_order_id` (slice 5.3; the whole job still) | money (part lines: `kind = 'use' and not needs_review`), the Job page, reports |
| `inventory_move_v1` (runs as its owner, security barrier; own business; `price_cents` by the switch) | `id`, `item_id`, `kind`, `qty`, `location_id`, `job_id`, `price_cents`, `reason`, `needs_review`, `by_user_id`, `at`, `work_order_id`, `transfer_id` (5.8), `production_order_id`, `production_order_no` (6.3) | Part page History |
| `inventory_techs_see_prices()` → boolean | the techs' shop default for `see_sale_prices` (foundation's `client_role_permissions`, else off); anyone in it | Parts setup screen |
| `inventory_check_stock()` | raises "You can't change stock. Ask an admin to turn it on for you." unless `foundation_caller_can('stock')` (anyone switched off, a tech by default included: explore-phase5 #21), then "A person has to do this." for an agent (D3) | the moves rule; `inventory_office_job` (allocate, return, use) |
| `inventory_caller_sees_prices()` / `inventory_caller_sees_cost()` → boolean | for the signed-in person: `foundation_caller_can('see_sale_prices')` / `('see_cost')` | the views; screens may ask |
| `inventory_set_techs_see_prices(see boolean)` → boolean | admin only; add-on on; also sets the techs' shop default for `see_sale_prices` (trigger `inventory_settings_to_permissions`, through `foundation_set_role_permission`; app writes only) | Parts setup screen (the switch) |
| `inventory_allocate(job_id, item_id, qty, location_id)` → move id | stock; location null = the job's location; on work order 1 | Job page (slice l); known answer 5p |
| `inventory_allocate_work_order(work_order_id, item_id, qty, location_id)` → move id, `inventory_return_work_order(work_order_id, item_id, qty)`, `inventory_use_work_order(work_order_id, lines)` | stock; as the job-level ones for one work order; refused while the job or work order is out; allocate refused when the job or work order is done or cancelled, use when either is cancelled (audit D9) | Work order page (`WorkOrderParts`) |
| `inventory_return(job_id, item_id, qty)` | office | Job page |
| `inventory_use(job_id, lines [{item_id, qty, location_id?}])` | stock; allocation first, then the location (may go below zero: saved and flagged, slice 5.8); refused on a cancelled job (audit D9) | Job page |
| `inventory_move_stock(item_id, from_location_id, to_location_id, qty, note)` → text | slice 5.8: stock, a person, Parts on; one part between two locations of the business; both rows or neither; returns the shelf sentence for From, or null | Part page (Move stock) |
| `inventory_shelf_words(item_id, location_id default null)` → text | slice 5.8: "Saved. Count this part: Shop now shows -2 of SK-220." when that location is below zero (no location: every one below zero), else null; Parts on | Job page, Work order page (after Add part, Record used, Put parts) |
| `inventory_packet_work_order_parts(work_order_id)` → jsonb, `inventory_apply_work_order_checkin(checkin_id, work_order_id, lines, outcome)` → void | as the two below, for one work order (its own allocated parts; uses and returns its own); app roles can't execute them | jobs' per-work-order check-out and check-in (slice 5.3) |
| `inventory_packet_parts(job_id)` (work order 1's parts) → `{allocated: [{item_id, part_number, name, unit, qty}], list: [{item_id, part_number, name, unit, category, barcode}]}` | no costs or prices; app roles can't execute it | `jobs_check_out` (only when the add-on is on) |
| `inventory_apply_checkin(checkin_id, job_id, lines [{id, item_id, qty}], outcome)` → void | checks every line before saving any; raises 42501 (another business's part/job/line id, or lines with the add-on off: jobs makes the check-in needs review) or 22023/23514 (the whole check-in refused); app roles can't execute it | `jobs_check_in` only, in a savepoint, after saving the check-in row |
| `inventory_production_finish(order_id, order_no, lines [{item_id, qty}], made_item_id, made_qty, to_location_id default null)` → void | slice 6.3: one production order's stock, all or nothing: each line's part out (`make_out`, from the locations holding the most first, never below zero), the made part in (`make_in`, to `to_location_id` or else the first active location by name, then id: the same default as `inventory_job_location`); every row has the order's id and number, reason "Production order <n>", the person. Refused: Parts off; an agent ("A person has to do this."); the order already took stock ("A done order can't change."); another business's part or location ("That part isn't in this business."); a bad amount ("Enter more than 0.", "<part> is counted in whole units."); a part short over all its locations: "You can't finish this: <part> is short by <n>." (first by part number; nothing changes). No stock switch: manufacturing checks who may finish. App and service roles can't execute it | manufacturing's `mfg_finish_order` only |
| `inventory_import(rows jsonb, save boolean)` → (`line`, `part_number`, `name`, `problems`) | office, add-on; preview (save false) or all-or-nothing save; opening stock as `receive` moves | Import parts screen |
| `inventory_buy_v1` (security invoker; row rules) | one row per to-buy line: work order (id, number, title), job (id, number), part or `what`, `qty`, `unit`, vendor (id, name), `needed_by`, `note`, `status`, who and when for each step, received location, receive move | jobs (the `to_buy` warning, slice 5.7), the To buy tab and page |
| `inventory_buy_request(work_order_id, item_id, description, qty, unit, needed_by, note)` → id; `inventory_buy_order(line_id, vendor_id)`; `inventory_buy_receive(line_id, location_id, qty)`; `inventory_buy_cancel(line_id)`; `inventory_buy_can_request(work_order_id)` → boolean | request: on the work order or `jobs`, add-on on, work order open or scheduled, an agent too; the others: `buy` and a person; steps only forward; receive of a part: location, a receive move and a hold for the work order in one save (refused while out, and for an archived part: audit D9; an archived location is taken, as Receive takes it; more than the line is taken and all of it held); qty null = all, fewer leaves the rest as an ordered line | the To buy tab and page; known answer 14g |
| `inventory_setup_status()` | (`done`, `missing`) | `foundation_setup_overview()`; setup step "Parts" (required, add-on, after foundation, `/m/inventory/setup`) |

The three views are security barriers (migration 20261212194000; `view_barrier.sql`): a caller's own filter function never sees another business's rows. **Any function that runs as the database (security definer) and reads these views sees every business's rows** (the views show everything to our side): it must check the business first, as `money_draft_from_job` does.

## Rules it enforces

| Rule | Where | Test |
| --- | --- | --- |
| Only when turned on: "Parts isn't turned on for this business." | `inventory_require_on` in every function and row trigger | addon.sql |
| Own business: "That part isn't in this business." | functions; moves trigger (item, location, job) | stock.sql, checkin.sql |
| Stock needs the `stock` switch: "You can't change stock. Ask an admin to turn it on for you." (explore-phase5 #21); a direct allocate/use/return move from the app: "Only the office can change stock."; parts and locations keep the office check and "Only the office can change stock." | functions; the three triggers | stock.sql |
| Slice 5.1: receive, count, allocate, return and use ask `stock`; sale prices `see_sale_prices`; cost `see_cost`. A tech switched on may; an office person switched off gets "You can't change stock. Ask an admin to turn it on for you." or no number. Parts, locations, import and the price switch stay office/admin | `inventory_check_stock`; moves rule; `inventory_office_job`; `inventory_caller_sees_*`; screens: `useCanStock` (Part page Count/Receive, job Parts tab buttons) | slice_5_1.sql, slice_5_1.test.ts |
| Cost and price at most 999,999.99: "Enter an amount up to 999,999.99." (22003, everyone); the import lists it as "Cost: …" / "Price: …" on the line | trigger `inventory_rules_money` on items; `inventory_import` (amounts read by `inventory_import_cents`); the form checks first (`MAX_MONEY_CENTS`) | money_limit.sql; explore.test.ts |
| "Enter more than 0." / "SK-220 is counted in whole units." | functions; moves trigger | stock.sql, checkin.sql |
| Slice 5.8: a short shelf is saved, not refused (allocate, online use, work order allocate and use): the location may go below zero; the screen shows "Saved. Count this part: Shop now shows -2 of SK-220." Returning more than is held stays refused | `inventory_check_on_hand` (now refuses nothing), item row locked; `inventory_shelf_words` | stock.sql, slice_5_3.sql, shelf_and_move.sql |
| Slice 5.8: the flag stays on a location from the moment it goes below zero until that part is counted there (receiving or moving parts in doesn't clear it) | `inventory_item_v1` (running on hand by `entry_no`) | shelf_and_move.sql |
| Slice 5.8: Move stock needs Parts on, `stock` (today's words), a person ("A person has to do this."), the business's part and both locations ("That part isn't in this business."), a part not archived, two different locations ("Pick a different location to move to."), more than 0 in whole units for each; more than From holds is saved and flagged; both rows or neither ("A move needs both halves: out of one location and into another.", at commit, our side too); app users can't write a move row | `inventory_move_stock`; constraint trigger `inventory_moves_transfer_whole`; checks on `inventory_moves`; moves rule | shelf_and_move.sql |
| Out means frozen (allocate, return, use) | `inventory_office_job` | stock.sql |
| "This job is done. Parts can't be added now." / "This job is cancelled. Parts can't be added now." | `inventory_allocate` | stock.sql |
| "Only 1 of SK-220 is on this job." | `inventory_return` | stock.sql |
| "Part number SK-220 is already used." / "Barcode … is already used." | items trigger + unique indexes | stock.sql |
| "Say why the count changed." | moves trigger + check | stock.sql |
| Exactly once (tablet line id) | `inventory_apply_checkin` | checkin.sql |
| Tablet work never lost (Q3): applied past zero, `warning` "Count this part: stock went below zero." | `inventory_apply_checkin`; `inventory_item_v1` | checkin.sql |
| Unused parts back on the shelf at an applied check-in (Q2) | `inventory_apply_checkin` | checkin.sql |
| Slice 5.3: every job move is on a work order of its own job ("That work order isn't on this job."); without one, work order 1. The job-level functions mean work order 1; the per-work-order ones count, pack, use and return that work order's parts only ("Only 2 of WO-SK are on this work order.", "This work order is done. Parts can't be added now.") | trigger `inventory_rules_work_order`; `inventory_office_work_order`; `inventory_checkin_work_order` | slice_5_3.sql, slice_5_3.test.ts |
| No edits to history (update/delete refused for everyone) | moves trigger | stock.sql |
| "SK-220 has history. Archive it instead." (items, locations) | items/locations triggers | stock.sql |
| "There's already a location called Van 1." (same name, any case, archived too); "SK-220 is archived. Bring it back first." (Receive, Count or edit of an archived part by app users; Bring back allowed; our side and the database's own moves not stopped) | triggers `inventory_rules_name` (locations), `inventory_rules_archived` (items, moves); migration 20261218200100 | phase4_words.sql |
| "Add a stock location first." | moves trigger; `inventory_pick_location`; setup; import | setup.sql, import.sql |
| Techs see no prices with the switch off, never the cost; "Only an admin can change this." / "Choose on or off." | column rights; the three views; settings trigger; `inventory_set_techs_see_prices` | prices.sql |
| A person makes every change (audit D3, Derek 2026-12-24; was money only since 2026-12-13): a token with the agent mark (`foundation_caller_is_person()` false) gets "A person has to do this." (42501) for any change to a part or a location (add, edit, archive, bring back, saved import), the "techs see prices" switch, and all stock: Receive, Count, allocate, return and use (job and work order), Move stock, to-buy order, receive and cancel. Still open to an agent on purpose: a to-buy request (a proposal a person orders and receives) and the import preview (saves nothing); our side is not affected; the office, stock and name sentences come first | triggers `inventory_rules_person` on items, locations and settings; `inventory_check_stock()` (migrations 20261213200100, 20261224130000) | person_check.sql, person_everywhere.sql |
| Import: preview first, all or nothing; duplicates (in the business or the file) listed; same file twice saves nothing | `inventory_import` | import.sql |
| To buy (slice 5.7): request by the people on the work order or `jobs` ("Only the people on this work order can ask for parts."); not on a done or cancelled work order; a part or words ("Pick a part or type what's needed."), more than 0; order, receive, cancel need `buy` ("You can't order parts. Ask an admin to turn it on for you.") and a person; steps only forward ("This line was already received. Use Count to fix stock.", "This line was cancelled."); a part needs a location ("Choose a location."); receive and hold in one save; fewer than ordered: the rest stays ordered; own shop's vendor | `inventory_buy_*`, trigger `inventory_buy_rules` | buy.sql, slice_5_7.test.ts |
| Explore2 #2: a person who can't see part cost (`see_cost` Off) never changes it: on any app save of a part their cost is ignored (an update keeps the old cost, a new part gets 0), and the import ignores their Cost column (not checked); seeds (our side) untouched | trigger `inventory_rules_cost` (`inventory_items_cost_rules`); `inventory_import` | explore2_cost.sql, explore2_import_cost.sql |

## Screens

In `ui/` (React; the shell mounts `InventoryRoutes` at `/m/inventory/*`). Every word a shop sees
says "Parts". Checks and words in `ui/rules.ts` (tests: `node --test modules/inventory/tests/rules.test.ts`);
type-check `npx tsc -p ../../modules/inventory/ui/tsconfig.check.json` from `apps/web`; lint
`apps/web/node_modules/.bin/eslint -c apps/web/eslint.config.js modules/inventory/ui`.

| Screen | Where | What it does |
| --- | --- | --- |
| Parts (List) | `/m/inventory` | Search by part number, name or barcode: each word may be in any of the three, never the category (Derek, 2026-12-09: "seal kit" finds 4 in the seed, SEAL-ORK included) (a scan + Enter opens the one exact match); Category; Show archived; badges "Count this part" when any location is flagged (explore-phase5 #7), Out (on hand ≤ 0) and Low (above 0, at or below the reorder level); on hand and allocated added up over locations; price (no Price column when the database gives none: a tech with the switch off); Add part (Admin, office) |
| Part (Detail) | `/m/inventory/part/:partId` | Facts (name, category, unit, on hand, reorder level, cost and price when the database gives them, barcode); tabs On hand (per location, "Count this part" next to each flagged location (5.8), the warning, jobs holding it) and History (every move, newest first; one Move stock is one line, "Moved 4 from Shop to Truck 2"); Archive (asks), Edit, Move stock (stock, not archived; 5.8), Count, Receive; after a move that took From below zero, the sentence in a yellow box | An archived part shows only Bring back (no question); Edit, Count and Receive come back with it (`partActions`).
| Add / Edit part (Form) | `/m/inventory/new`, `…/part/:partId/edit` | The 8 fields; checked on screen, then by the database. Anyone who can't change stock (a tech) gets "Only the office can change stock." above the part's values, read only, with Cancel and no Save. Someone whose "See part cost" is Off gets no Cost field, and the save leaves cost out (explore2 #2) |
| Receive / Count (Dialog) | on Part | Location and quantity; Count takes what is on the shelf, saves the change, needs a reason; same as on hand: "That's what's on hand already. Nothing to change.", except at a location flagged "Count this part", where it is saved as a count of 0 (no reason needed) and clears the flag; after a count the Part page shows "Counted. 18 at Shop; the flag is cleared." (or "Counted. 18 at Shop.") (explore-phase5 #8) |
| Move stock (Dialog, `MoveStockDialog`) | on Part | Slice 5.8: From (with what is on hand there), To, How many, Note (optional); "Move" saves through `inventory_move_stock` |
| Part page History, production rows | on Part | Slice 6.3: "Used to make" (minus) and "Made" (plus), with "Production order 5001" in the Job column and the note left empty |
| Import parts | `/m/inventory/import` | Download template; choose a CSV (read with customers' `parseCsv`); every row checked by `inventory_import(rows, false)`, problems in the database's words; "Import N parts" only when none; all or nothing. Someone whose "See part cost" is Off has the Cost column ignored (not checked; new parts get 0), and the preview and result say "Costs were left out because you can't see part cost." (explore2 #2) |
| Stock locations | `/m/inventory/setup` (the setup step's screen) | Lists locations; adds one ("Shop" filled in while there are none); refreshes the setup list; below it, for Admin and office, the switch "Techs can see part prices" (`techs-see-prices`, in `parts-price-switch`): the admin changes it, the office sees it greyed with "Only an admin can change this." |
| `JobPartsTab` | jobs' Job page, tab "Parts" (jobs places it) | One line per part: allocated, used (at the price that day; no price for a tech with the switch off), returned, on the job; needs-review lines apart; Add part (open, scheduled), Return, Record used (open, scheduled, done); nothing while out or cancelled; after Add part or Record used took a location below zero, the sentence in a yellow box (5.8) |
| `ToBuyTab` | jobs' Work order page, tab "To buy" (jobs places it; also on the Job page with work orders off) | Lines: Part or description, Qty, Vendor, Needed by, Status; Add (people on the work order, planners; open or scheduled); Mark ordered (vendor), Mark received (location for a part, how many came; blank = all), Cancel: only with `buy`; after Mark received: "Received 3 of BRG-22212." (explore-phase5 #18) |
| To buy | `/m/inventory/buy` (shell's menu item Inventory -> To buy, with `buy`) | Every open line, grouped by vendor A to Z, then "No vendor yet"; each row links to its work order; the same three buttons; "Show received" adds received lines under "Received"; after Mark received: "Received 3 of BRG-22212." (explore-phase5 #18) |
| Unknown address | anything else under `/m/inventory/` | Shell's shared `NotFound`: "We couldn't find that page." with a link Home; the address stays as typed (explore-phase5 #19; before, it jumped to the Parts list with no message) |
| `WorkOrderParts` | jobs' Work order page, its Parts section (jobs places it; not yet placed) | One line per part on that work order: allocated, used, returned, on the work order; needs-review lines apart; "Put parts on this work order" (stock; open or scheduled; not while out); after it took a location below zero, the sentence in a yellow box (5.8) |

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| Seam: packet parts and check-in hook | jobs ↔ inventory | jobs' proposal, agreed: `mail\jobs\2026-12-09-inventory-agreed-parts-seam.md` | agreed 2026-12-09 |
| Seam: `inventory_job_parts_v1` | inventory → money | `mail\money\2026-12-09-inventory-seam-job-parts-view.md` | agreed by money 2026-12-09 |
| Seed | shell ↔ inventory | shell's proposal, agreed: `mail\shell\2026-12-09-inventory-agreed-seed.md` | agreed 2026-12-09 |
| Isolation test | foundation ↔ inventory | `mail\foundation\2026-12-09-inventory-fits-isolation.md` | no clash; foundation runs it on shell's branch |
| Production stock (slice 6.3) | inventory → manufacturing | `inventory_production_finish` for `mfg_finish_order`; "made here" stays manufacturing's (`mfg_products.part_id`), no inventory column: `mail\manufacturing\2026-12-31-inventory-production-stock.md` | offered 2026-12-31 |
| Details the SPEC doesn't name (signed counts, `needs_review`, `warning`, auto-allocate, 4th argument, cancelled-job and barcode sentences) | inventory → overseer (Derek's OK) | `mail\overseer\2026-12-09-inventory-seams-and-questions.md` | approved 2026-12-09 |
| Seam: `JobPartsTab` on the Job page | jobs ↔ inventory | `mail\jobs\2026-12-09-inventory-parts-tab-agreed.md` | agreed 2026-12-09 |
| Work order Parts tab: quiet refresh after a save (explore-phase5 #6) | inventory -> jobs | `mail\jobs\2026-12-27-inventory-parts-tab-refresh.md`: pass `onChanged={refresh}`, not `reload`, to `WorkOrderParts`, so the tab and its "Count this part" sentence stay | sent 2026-12-27 |
| Seam: routes and the menu word | shell ↔ inventory | `mail\shell\2026-12-09-inventory-menu-routes.md` | sent 2026-12-09 |
| "Turn on Inventory first." becomes "Turn on Parts first." (the module's name) | inventory → foundation | `mail\foundation\2026-12-09-inventory-name-parts.md`; foundation's modules.sql line 169 and shell's setup.spec.ts expect "Inventory" until changed | waiting |

| `audit_log` keeps old and new part prices; a tech could read them | inventory → foundation | `mail\foundation\2026-12-10-inventory-audit-log-prices.md`; fixed in foundation `829533a` (not merged here): prices.sql test 11 fails until it is, passes with it | fixed, waiting for merge |
| Seed rows for `inventory_settings` (both fake shops, off), for the isolation test | inventory → shell | `mail\shell\2026-12-10-inventory-settings-seed-rows.md`; foundation's isolation tests 405 and 451 fail until then | sent 2026-12-10 |
| The `buy` permission (slice 5.7) | foundation → inventory | foundation's 5.7 commit eafce97, merged into `inventory/slice-5-7`; buy.sql runs against the real permission | done |
| Seed to-buy lines (slice 5.7): Grand River and Other Shop rows | inventory → shell | the spec's Fake shop; foundation's isolation test (2 checks: rows for Grand River, rows for a fake shop) fails until then | shell, slice 5.7 |
| setup.sql version line 0.4.0 -> 0.5.0 | inventory → overseer | approved 2026-12-23 (mail 2026-12-23-overseer-5-7-answers) | done |

## Building details settled (overseer, 2026-12-09)

Signed count change (0 refused); `needs_review` column; `warning` column; automatic allocate
("From check-in") for a tablet part beyond its allocation; online use not below zero; direct
allocate/use/return refused for app users. `inventory_apply_checkin` returns void and raises
(jobs' design, agreed by mail); the overseer has been told this differs from its point 5.
The cancelled-job, barcode and history sentences: approved by Derek 2026-12-09 (docs/DECISIONS.md).

## Known limits

- Locations can be added, not renamed or archived, on screen (not in the SPEC's Screens table).
- Every image with the menu changes: it says "Parts", not "Inventory".
- A location name already used gets the general "We couldn't save the location. Try again." (the
  database has no sentence for it).
- `JobPartsTab` is seen running only once jobs places it on the Job page.
- `ToBuyTab` and the To buy page are seen running only once jobs places the tab and shell adds the menu item and route.
- A check-in with one part of another business saves none of its lines here (all or nothing);
  jobs keeps the lines as sent on its own check-in row and saves it as needs review.

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-09: slice (k): tables, functions, views, setup step, tests (stock, addon, checkin, setup); module_versions 0.1.0
- 2026-12-09: checkin.sql's overdraw case checks wherever the use lands (the seed's Shop sorts first), not only Test shelf
- 2026-12-09: slice (l): the Parts screens (`ui/`), `JobPartsTab` for jobs, rules tests; the module is registered as "Parts" (migration 20261209600000); setup.sql checks the name
- 2026-12-09: slice (l): Import parts (`inventory_import`, migration 20261209600100; import.sql; screen `/m/inventory/import`)
- 2026-12-09: search kept as is by Derek's decision (each word in number, name or barcode; not category); test 67879fe
- 2026-12-10: part prices and techs (Derek): `inventory_settings` and the admin switch, column rights on items and moves, the views run as owner and hide numbers by role, `inventory_move_v1` (Part page History), the moves rule reads only unit and number (migration 20261210500000; prices.sql; import.sql reads prices through the view); screens hide the price column when none comes
- 2026-12-10: prices.sql follows the seed's inventory_settings rows: Otto's check counts only other businesses' rows, Olive updates her seeded row (the rule is unchanged)
- 2026-12-10: one office check (Derek, audit B7): `inventory_caller_is_office()` and `inventory_caller_is_admin()` now ask foundation's `foundation_caller_is_office/admin()`; cost and price in the views too. The switch's own tech check stays (migration 20261212160100)
- 2026-12-12: audit C1: the three owner-run views are security barriers (migration 20261212194000; new test `view_barrier.sql`, failed 6 of 7 before); audit C9: module_versions inventory 0.2.0 (setup.sql expects it)
- 2026-12-12: click-through E7, E8, E14: cost and price limit 999,999.99 with a plain sentence on the form, in the database and in the import (migration 20261212200700, money_limit.sql); every save, Add part included, runs once even when clicked twice at once (`OneAtATime`); the part form is read only for a tech; module_versions inventory 0.2.1; tests explore.test.ts. Every save guard sits above any early return (React hook order).
- 2026-12-12: the money limit migration renamed 20261212200000 -> 20261212200700 (it clashed with money's 20261212200000; content unchanged)
- 2026-12-13: audit C2 (Derek 2026-12-12): a person changes part costs and prices and the "techs see prices" switch; an agent's token gets "A person has to do this." (migration 20261213200100, triggers `inventory_rules_person`; new test person_check.sql, failed 9 of 20 before); module_versions inventory 0.2.2 (0.2.1 is the E7 money limit)
- 2026-12-18: Phase 4 words (Derek X9): a duplicate location says "There's already a location called Van 1."; an archived part offers Bring back and no Edit, Count or Receive, and the database refuses those until it is back (migration 20261218200100; tests phase4_words.sql, phase4_words.test.ts). An empty location name already said "Enter a name." (checked, no change). module_versions inventory 0.2.3 (migration 20261218200200; Derek approved the bump and the archived-part sentence, DECISIONS 2026-12-18)
- 2026-12-19: Phase 5 slice 5.1 (Derek): receive, count and putting parts on any job ask `foundation_caller_can('stock')`, sale prices `see_sale_prices`, cost `see_cost`; "Techs can see part prices" is the techs' shop default for `see_sale_prices` (both ways; existing values copied once); new refusal "You can't change stock. Ask an admin to turn it on for you." (office switched off). Screens: Part page Count/Receive and the job Parts tab buttons follow stock (`useCanStock`). Migration 20261219184400; tests slice_5_1.sql (failed 17 of 28 before), slice_5_1.test.ts. module_versions inventory 0.3.0
- 2026-12-20: slice 5.3 (Derek): parts per work order. `inventory_moves.work_order_id` (existing job moves -> work order 1); per-work-order allocate, return, use, packet parts and check-in; the job-level functions mean work order 1 (today's answers); `inventory_job_parts_v1` and `inventory_move_v1` gain `work_order_id` (the job view still covers the whole job); `WorkOrderParts` for jobs' Work order page. Migration 20261220173000; tests slice_5_3.sql (failed before: no column), slice_5_3.test.ts. module_versions inventory 0.4.0
- 2026-12-23: slice 5.7 (Derek): the to-buy list per work order. `inventory_buy_lines`, `inventory_buy_v1`, request / order / receive / cancel (receiving a part makes a receive move and holds it for the work order in one save; fewer than ordered leaves the rest as its own ordered line), `inventory_buy_can_request`; `ToBuyTab` for jobs' Work order page and the To buy page (`/m/inventory/buy`). Request asks `jobs` for planners (`plan_work_orders` was never added). Migration 20261223150500; tests buy.sql (failed before: no table), slice_5_7.test.ts. module_versions inventory 0.5.0
- 2026-12-23: slice 5.8 (Derek): parts past the shelf, and Move stock. A short shelf is saved and flagged, not refused (`inventory_check_on_hand` refuses nothing); the flag (`inventory_item_v1.warning`) stays until a count at that location; `inventory_moves` gains kinds `move_out`/`move_in`, `transfer_id` and `entry_no` (both readable by app users, as the other columns); `inventory_move_stock` and `inventory_shelf_words`; `inventory_move_v1` gains `transfer_id`. Screens: Move stock on the Part page, one History line per move, "Count this part" per location, the sentence after Add part, Record used, Put parts and Move stock. Migration 20261223181000; tests shelf_and_move.sql, slice_5_8.test.ts; stock.sql and slice_5_3.sql short-shelf lines now expect saved and flagged (overseer's check). module_versions inventory 0.6.0
- 2026-12-24: audit D9 (outside audit): `inventory_use_work_order` refuses a cancelled work order or cancelled job, `inventory_use` a cancelled job (same sentences as allocating; done still takes Record used); `inventory_buy_receive` refuses an archived part ("SK-220 is archived. Bring it back first.": the archived trigger only stops app users, and the function runs as its owner). No new words. Migration 20261224120000; test audit_d9.sql (failed 9 of 14 before). module_versions inventory 0.6.1
- 2026-12-24: audit D3 (Derek: "All changes AI makes need to be OK'd by us"; replaces the 2026-12-18 stock exception): every change needs a person. `inventory_check_stock()` asks for a person after the stock question, so Receive, Count, allocate, return and use (job and work order) refuse an agent; parts and locations refuse any agent change (trigger `inventory_rules_person`, now on locations too). Left open: a to-buy request and the import preview. No new words. Migration 20261224130000; new test person_everywhere.sql (failed 23 of 38 before); person_check.sql lines 56-61 now expect refusals (overseer approved). module_versions inventory 0.7.0
- 2026-12-27: explore-phase5 fixes (overseer): #7 the Parts list shows "Count this part" for a flagged part (rules `listBadges`); #8 a count that matches on hand at a flagged location is saved as a count of 0 with no reason and clears the flag (moves rule and the table checks `inventory_moves_qty`, `inventory_moves_count_reason` allow it), then "Counted. 18 at Shop; the flag is cleared."; #18 To buy shows "Received 3 of BRG-22212." after Mark received, and the page has "Show received"; #21 a tech without `stock` gets "You can't change stock. Ask an admin to turn it on for you." (as an office person switched off). #6 (the Work order page going back to Details after Put parts) is jobs' `reload`: request sent to jobs. Migration 20261227120100; tests explore_phase5.sql, explore_phase5.test.ts; 11 lines of stock.sql, slice_5_1.sql, slice_5_3.sql, shelf_and_move.sql take the switch sentence, stock.sql line 80-82 now expects a count of 0 saved. module_versions inventory 0.7.1
- 2026-12-27: explore-phase5 #19 (shell's request): an unknown address under `/m/inventory/` shows shell's `NotFound` page instead of jumping to the Parts list. Screen test `tests/e2e/inventory-not-found.spec.ts` (inventory's staging, for shell to place in apps/web/tests)
- 2026-12-31: second exploratory pass #2 (overseer): with "See part cost" Off, saving a part wiped its cost to $0 (the form sent the hidden empty Cost as 0). Now the Part form has no Cost field for them and leaves cost out of the save (`checkPart(input, seesCost)`, `loadSeesCost`), and the database keeps the cost on any app save by such a person (trigger `inventory_rules_cost`; a new part gets 0). The import does the same: the Cost column is ignored and not checked for them, and the screen says "Costs were left out because you can't see part cost." (approved; rules `importCostNote`). Migration 20261231160500; tests explore2_cost.sql (7/3 on main before), explore2_cost.test.ts, explore2_import_cost.sql (8/2 before), explore2_import_cost.test.ts. module_versions inventory 0.7.2
- 2026-12-31: slice 6.3 (overseer, manufacturing's SPEC): stock moves for production orders. Kinds `make_out`/`make_in`, columns `production_order_id`, `production_order_no`; on hand counts them; `inventory_production_finish` for manufacturing's `mfg_finish_order` only; `inventory_move_v1` gains the two columns at the end; Part page History shows "Used to make" / "Made" and the order. Migration 20261231163100; tests production_stock.sql (test first, bace8d1), production_stock.test.ts. module_versions inventory 0.8.0
- 2026-12-31: made part's location (overseer, shell's known-answer step 18): with no location named, `inventory_production_finish` took the oldest location by created_at, id; the seed's Shop and Truck 2 share a created_at, so the made part landed at random. Now the first active location by name, then id (`inventory_job_location`, inventory's one default; the import uses the same order). No other inventory function picks by created_at. Migration 20261231213000; test production_location.sql (6/6 failing before, 8bc90b4). module_versions inventory 0.8.1
