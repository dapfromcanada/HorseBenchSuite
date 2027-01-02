# SPEC: manufacturing, Phase 6 (slice 6.3)

**Status:** approved by the overseer 2026-12-31, under Derek's go-ahead of that morning ("answer all
the questions yourself for now"); Derek can change any of it later · **Phase:** 6 · **Depends on:**
foundation, inventory (parts and stock; required: "Turn off Manufacturing first."), people
(certifications), jobs (optional link), shell (routes)

SPEC.md says **what to build and how it's tested**. MODULE.md says **what is actually built
now**. The overseer compares the two. A spec changes only when Derek decides; record the change
under "Changes" with the date and why.

## Goal, in one sentence

A small job shop records what a product is made of (bill of materials) and how it's made (routing),
opens a production order for a quantity, sees which parts are short, and on finishing it takes the
parts out of stock and adds the made product to stock.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| Manufacturing is an add-on in Phase 6; it needs inventory on | Derek 2026-12-01, 2026-12-19; foundation's rule | `docs/PLAN.md`, foundation tests |
| First kind of manufacturing: small job shops and assembly (make to order, a few levels) | the plan's open question; closest to the fake shop's work | overseer 2026-12-31 |
| Certifications on a routing step warn, never block | Derek's rule (2026-12-19, 2026-12-24); the plan's "only certified operators can start it" is replaced by a warning | root `CLAUDE.md` |
| Stock changes go through inventory's own functions | one owner per table | `docs/CONTRACTS.md` |
| Short parts warn, never block starting; finishing needs the stock, with no "finish anyway" | a warning helps planning; stock below zero would be a wrong number | overseer 2026-12-31 |
| Lots and serials, preventive maintenance, quality checks and the Gantt wait for later slices | keep 6.3 small | overseer 2026-12-31 |

## In scope / not in scope

**In:** products (an inventory part marked "made here"), BOM lines (part, quantity; a line may be
another made product, up to 5 levels, no loops), routing steps (name, order, set-up and run minutes,
certification needed), production orders (product, quantity, due date, optional job link, status
planned → started → done or cancelled), the material check, finishing (stock out and in), the screens,
the setup step, the fake shop's example product.

**Not in (and where it goes instead):** lots and serials (6.5), preventive maintenance and downtime
(later; may share the trades add-on's plans), inspections and non-conformance (later), capacity on
the Gantt (later, with scheduling), buying what's short (inventory's existing buy list can take it
later), station scans on operations (stations 6.2 already records scans on work orders; operations later).

## Tables

| Table | What one row is | Columns (type, rule) | Client data? |
| --- | --- | --- | --- |
| `mfg_products` | an inventory part this shop makes | `id`, `client_id`, `part_id` (inventory part, unique per business), `notes`, `archived_at`, `created_by`, `created_at`, `updated_at` | yes |
| `mfg_bom_lines` | one part in a product's bill | `id`, `client_id`, `product_id`, `part_id`, `qty` numeric > 0 (≤ 3 decimals), `position`; no loops, at most 5 levels | yes |
| `mfg_routing_steps` | one step to make the product | `id`, `client_id`, `product_id`, `position`, `name` 1–60, `setup_minutes` ≥ 0, `run_minutes_each` ≥ 0, `cert_type_id` (people's certification type, optional) | yes |
| `mfg_orders` | one production order | `id`, `client_id`, `number` (per business, from 5001), `product_id`, `qty` > 0, `due_on`, `job_id` (optional), `status` ('planned', 'started', 'done', 'cancelled'), `started_at`, `done_at`, `done_by`, `created_by`, `created_at`, `updated_at` | yes |
| `mfg_order_steps` | one routing step on an order | `id`, `client_id`, `order_id`, `step_id`, `person_id` (who did it, optional), `done_at`, `warnings` jsonb | yes |

## Functions and views offered to other modules

| Name | Inputs | Returns or does | Who will use it |
| --- | --- | --- | --- |
| `mfg_material_check(order_id)` | an order | each part needed for the whole quantity (BOM exploded through all levels), in stock, short | the order page; jobs later |
| `mfg_finish_order(order_id)` | an order | all or nothing: inventory takes every needed part out and adds the made quantity in, through inventory's stock functions; status done | the order page |
| `mfg_orders_v1` | — | the business's orders (number, product, qty, status, due, job) | jobs' Job page (a job's production orders; planned, not built yet: overseer, 2027-01-01, audit E10), ai catalog later |
| `manufacturing_setup_status()` | — | 'done' when the business has a product with at least one BOM line and one routing step | foundation's setup list |

Inventory adds (by request, its own functions): take parts out and add a part in for a production
order, all or nothing, logged with the order number.

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| Module on | Manufacturing off | "Manufacturing isn't turned on for your business." |
| Who plans | products, BOMs, routings, orders: admin or the `manufacturing` switch (on for admin and office, off for techs) | "You can't plan production. Ask an admin to turn it on for you." |
| Who records steps | marking a step done: anyone in the business with the module on | — |
| No loops | a BOM line that makes a product part of itself, at any level | the same product: "A product can't be part of itself."; a loop through another product: "<part> already uses <product>, so it can't go in <product>'s bill." (overseer, 2027-01-02, explore D2) |
| Levels | more than 5 levels | "Keep a bill to 5 levels or fewer." |
| Quantity | qty ≤ 0, or more than 3 decimals | "Enter a quantity above 0." |
| Product needs a bill | starting an order for a product with no BOM lines | "Add the parts this product is made of first." |
| Short parts (warn) | starting with parts short | allowed, with "Short: <part> needs <n>, <m> in stock." for each |
| Finish needs stock | finishing while any part is short | "You can't finish this: <part> is short by <n> <unit>.", naming every short part (nothing changes) (unit and list: overseer, 2027-01-02, explore D3) |
| Bill locked while started (block) | adding, changing or removing a bill line of a product that a started order uses, at any level | "Order <n> is started. Finish or cancel it before changing this bill." (nothing changes). Block and say why: a silent change makes Finish take the wrong stock (overseer, 2027-01-02, explore W4) |
| Shared shortage (warn) | open (planned or started) orders together need more of a part than is in stock | each order's material check warns "Other open orders also need <part>: <total> <unit> in all, <m> <unit> in stock." Never blocks (overseer, 2027-01-02, explore W5) |
| Certification (warn, never block) | the person marking a step done lacks its certification | allowed, kept on the step: "<First name> isn't certified for <cert>." |
| Order status | changes outside planned → started → done, or cancelling a done order | "A done order can't change." |
| Own business only | another business's part, product, order, job or person | not found |
| Archived product | a new order for an archived product | "That product is archived." |

## Screens

| Screen | Layout | What it must do |
| --- | --- | --- |
| Products (`/m/manufacturing`) | list | product, parts in its bill, steps, open orders; Add product (pick an inventory part) |
| Product page | detail | the bill (add, change, remove lines, shows levels), the routing (add, reorder, remove steps), New order |
| Production orders | list | number, product, qty, due, status, short parts flag; filters by status |
| Order page | detail | material check table, steps with Done buttons and warnings, Start, Finish, Cancel; link to the job if any |

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** no · **After:** foundation, inventory · **Add-on:** yes

| What the owner enters or imports | Saved in | Missing means (blocked feature and its message) |
| --- | --- | --- |
| a product with its bill and routing | `mfg_products`, `mfg_bom_lines`, `mfg_routing_steps` | orders can't start: "Add the parts this product is made of first." |

`manufacturing_setup_status()` says "done" when: the business has a product that isn't archived with at least
one BOM line and one routing step.

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Every rule above | `db/tests/manufacturing.sql` | each block, warning and message as listed |
| Explode and check | `db/tests/mfg_material.sql` | a 3-level bill gives the right totals for qty 4; shorts are right |
| Finish | `db/tests/mfg_finish.sql` | finishing moves stock exactly once, all or nothing; a short part changes nothing |
| Isolation | `db/tests/mfg_isolation.sql` and foundation's isolation test | Other Shop sees none of Grand River's products, bills, orders or stock moves, and the reverse |
| Screens | e2e spec (shell places it) | Dana adds a product, its bill and steps, opens an order, sees a short part, Tom marks a step with his warning; finishing is refused while short |
| Known answer | `tests/known_answer/` new step | the fake shop's "Pump cart PC-1" order for 2 explodes to the seeded parts, finishes, and stock goes down and up by the right amounts |

The fake shop gets one product, "Pump cart PC-1" (2 levels: a frame sub-assembly and wheels), its
routing (Cut, Weld with a welding certification, Assemble), and enough stock to make 2.

## Done when

- [ ] Every test above passes, and the full suite and the isolation test pass
- [ ] MODULE.md describes what's built; DEPENDENCIES.md lists the functions and views and readers
- [ ] Inventory's stock functions for production are merged with this

## Open questions for Derek

1. Which kind of manufacturing matters most to your first customers? (6.3 assumes small job shops
   and assembly.)

## Changes

- 2026-12-31: first version, approved by the overseer under Derek's go-ahead of 2026-12-31.
- 2026-12-31 (overseer): the setup check is `manufacturing_setup_status()`, as CONTRACTS §9 names it (`<module>_setup_status()`); the spec said `mfg_setup_status()` by mistake, so foundation's setup list showed the step as not ready.
