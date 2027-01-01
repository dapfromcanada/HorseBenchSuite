# MODULE: manufacturing

**Version:** 0.2.1 · **Status:** slice 6.3 in main (b55780d, clean full run 89); Phase 6 audit fixes E1, E3, E6, E7, E9, E10, E11 built on branch manufacturing/audit-6 (not merged); foundation's audit rules and view list entry asked · **Last verified against code:** manufacturing/audit-6, 2027-01-01
**Owner of:** `mfg_products`, `mfg_bom_lines`, `mfg_routing_steps`, `mfg_orders`, `mfg_order_steps` · **Depends on:** foundation, inventory (parts, stock, `inventory_production_finish`), people (certifications), jobs (optional job link)

Keep this file short: two pages at most. It describes what the code does now, not plans.

## What it does, in one sentence

A shop records what a product is made of (bill of materials, up to 5 levels) and how it's made
(routing), opens a production order, sees which parts are short, and on finishing takes the parts
out of stock and adds the made product, through inventory's own function.

## Tables it owns

Migrations `db/migrations/20261231174500_manufacturing_slice_6_3.sql`,
`20270101170000_manufacturing_audit_fixes.sql` and `20270101190000_manufacturing_part_stock.sql`. All client data (`foundation_protect_table`), each
with foundation's audit trigger and a restrictive row rule `mfg_module_on` (no rows with
Manufacturing off).

| Table | What one row is | Key columns |
| --- | --- | --- |
| `mfg_products` | an inventory part this shop makes | `part_id` → `inventory_items` (unique per business), `notes`, `archived_at`, `created_by` |
| `mfg_bom_lines` | one part in a product's bill | `product_id`, `part_id` → `inventory_items`, `qty` (> 0, ≤ 3 decimals), `position` (set to the next when 0) |
| `mfg_routing_steps` | one step to make a product | `product_id`, `position`, `name` (1–60, trimmed), `setup_minutes` (whole, ≥ 0), `run_minutes_each` (≥ 0), `cert_type_id` → people's `certification_kinds` (optional) |
| `mfg_orders` | one production order | `number` (per business from 5001, set by the database), `product_id`, `qty`, `due_on`, `job_id` → `jobs` (optional), `status` planned/started/done/cancelled, `started_at`, `done_at`, `done_by`, `created_by` |
| `mfg_order_steps` | one routing step on an order (made at Start) | `order_id`, `step_id`, `person_id`, `done_at`, `warnings` (jsonb array of `{"text", "hidden"}`; app users can't select this column, only `mfg_order_steps_v1` gives it) |

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `inventory_item_v1` | inventory | part numbers and names on the screens and in `mfg_orders_v1` |
| `inventory_part_stock(client_id, item_ids)` | inventory | the material check's in stock: one business's moves of the order's parts, summed over locations (audit E3) |
| `inventory_production_finish(...)` | inventory | finishing: parts out, made part in, exactly once per order (branch inventory/production-stock, merged into this branch) |
| `inventory_items`, `jobs`, `certification_kinds` (`id`, `client_id`) | inventory, jobs, people | "is it this business's?" inside security definer helpers, filtered on the business |
| `people_missing_certifications`, `foundation_person_name_v1` | people, foundation | the certification warning on a step ("Tom isn't certified for Welding.") |
| `jobs_job_v1`, `people_certification_kind_v1` | jobs, people | job numbers and certification names on the screens |
| `foundation_caller_can('manufacturing')`, `foundation_caller_is_person()`, `foundation_module_is_on`, `foundation_client_today(client_id)` | foundation | who may plan; a person; module on; today |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `mfg_orders_v1` | `id`, `number`, `product_id`, `product_part_number`, `product_name`, `qty`, `status`, `due_on`, `job_id`, `job_number`, `started_at`, `done_at`, `created_at`, `short_parts` (planned and started only) | its screens; jobs' Job page (planned); ai later |
| `mfg_material_check(order_id)` | → `part_id`, `part_number`, `part_name`, `unit`, `needed`, `in_stock`, `short` | Order page; jobs later |
| `mfg_start_order(order_id)` → text[] | planned → started; makes the order's steps; returns "Short: <part> needs <n>, <m> in stock." per short part | Order page |
| `mfg_order_steps_v1` (runs as its owner, security barrier; own business, Manufacturing on) | `id`, `order_id`, `step_id`, `person_id`, `done_at`, `warnings` (text[]: by name for an admin, the person, or the certifications switch; else "Tom is missing a certification this step needs.") | Order page |
| `mfg_finish_order(order_id)` → text[] | started → done, all or nothing; returns "<n> of <m> steps aren't done." (or nothing) | Order page |
| `mfg_cancel_order(order_id)` | planned or started → cancelled; nothing moves | Order page |
| `mfg_mark_step_done(order_step_id)` → text[] | anyone in the business, a person; returns and keeps the warnings | Order page |
| `manufacturing_setup_status()` | → (`done`, `missing`) | `foundation_setup_overview()`; step "Products to make", not required, after foundation and inventory, `/m/manufacturing` |

## Rules it enforces

| Rule | Where | Test |
| --- | --- | --- |
| Module on: "Manufacturing isn't turned on for your business." | every trigger and function for app users | `manufacturing.sql` |
| Who plans (products, bills, routings, orders, Start, Finish, Cancel): `foundation_caller_can('manufacturing')`, else "You can't plan production. Ask an admin to turn it on for you." | `mfg_require_planner()` in the row triggers and functions | `manufacturing.sql`, `mfg_finish.sql` |
| A person, not an agent, for every change: "A person has to do this." | `mfg_require_person()` | `manufacturing.sql`, `mfg_finish.sql` |
| Anyone in the business marks a step done | `mfg_mark_step_done` | `manufacturing.sql` |
| No loops at any level: "A product can't be part of itself."; at most 5 levels: "Keep a bill to 5 levels or fewer." (one bill change at a time per business) | `mfg_bom_lines_rules` | `manufacturing.sql` |
| Quantity above 0, ≤ 3 decimals: "Enter a quantity above 0." | bill lines and orders | `manufacturing.sql` |
| Start needs a bill: "Add the parts this product is made of first." | `mfg_start_order` | `manufacturing.sql` |
| Short parts warn on Start, never block | `mfg_start_order` | `manufacturing.sql`, `mfg_material.sql` |
| Finish needs every part: "You can't finish this: <part> is short by <n>." (nothing changes) | `mfg_finish_order` (inventory checks again) | `mfg_finish.sql` |
| Certification warns, never blocks: "<First name> isn't certified for <cert>." kept on the step | `mfg_mark_step_done` | `manufacturing.sql` |
| A step's certification gap by name only for an admin, the person, or the certifications switch; others read "<First name> is missing a certification this step needs." | `mfg_order_steps_v1`, column rights on `mfg_order_steps` | `mfg_step_privacy.sql` |
| Manufacturing off: no rows from the tables or the views | `mfg_module_on` row rules, the views | `mfg_audit_fixes.sql` |
| Finish with steps not done warns, never blocks: "2 of 3 steps aren't done." (the Order page asks first, unless a part is short) | `mfg_finish_order`, `OrderPage.tsx` | `mfg_audit_fixes.sql`, `rules.test.ts` |
| Finish with the bill emptied after Start: "This order's bill has no parts." (nothing moves) | `mfg_finish_order` | `mfg_audit_fixes.sql` |
| Every change to the five tables is in the audit log, with who | `foundation_audit` triggers | `mfg_audit_fixes.sql` |
| Status only planned → started → done, or cancelled from planned or started; else "A done order can't change."; direct status writes "Use Start, Finish or Cancel to change an order's status." | `mfg_orders_rules`, the functions | `manufacturing.sql`, `mfg_finish.sql` |
| Own business only: "That part / product / job / certification / production order isn't in this business." | triggers, `mfg_order_in` | `manufacturing.sql`, `mfg_isolation.sql` |
| Archived product: "That product is archived." (new orders) | `mfg_orders_rules` | `manufacturing.sql` |
| Products are archived, orders cancelled, not deleted; a step on an order can't be removed | row triggers | `manufacturing.sql` |

Our side (no app request: migrations, the seed) skips the who-may checks but not the data checks.

## Screens

`ui/` (import `@modules/manufacturing/ui`; the shell wires `/m/manufacturing/*` → `ManufacturingRoutes`).

| Screen | Layout | File in `ui/` |
| --- | --- | --- |
| Products (`/m/manufacturing`, the setup step's screen) | list | `ProductsList.tsx` |
| Add product | form | `ProductForm.tsx` |
| Product (bill with levels, routing with Move up / Move down, orders, New order, Archive) | detail | `ProductPage.tsx` |
| Production orders (status filter, short flag) | list | `OrdersList.tsx` |
| New production order | form | `OrderForm.tsx` |
| Production order (material check, steps with Done buttons and warnings, Start, Finish, Cancel, job link) | detail | `OrderPage.tsx` |

`rules.ts` holds every database sentence word for word (`tests/rules.test.ts` checks them against the migration).

## Tests

- `db/tests/manufacturing.sql` (93): every rule above, numbers (highest so far + 1; a shop with no orders starts at 5001), the setup step, version, grants
- `db/tests/mfg_material.sql` (6): a 3-level bill for 4, stock over two locations, shorts, repeated parts, the view's short flag, start warnings
- `db/tests/mfg_finish.sql` (18): refused while short with nothing moved, who may finish, finish moves stock exactly once through inventory, the right amounts
- `db/tests/mfg_isolation.sql` (84): Grand River and Other Shop both ways, admins and techs, tables, the view and production moves
- `db/tests/mfg_step_privacy.sql` (10): Tom's Weld gap on 5002 by name for Tom and Dana, hidden for Marcus, no warnings column from the table, anon none
- `db/tests/mfg_audit_fixes.sql` (12): E3 the material check's source (asks inventory_part_stock for its own business, no inventory_item_v1), E6 off and on, E7 5002 finishes with the warning, E9 the emptied bill, E11 the triggers and Dana's deletes in the audit log
- `tests/rules.test.ts` (node, 9): sentences, quantities, levels on screen, filters, moving steps, steps not done

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| `manufacturing` permission | manufacturing → foundation | "Plan production", admin and office on, tech off | done: foundation 6c5e254, in main |
| seed and known answer | manufacturing → shell | Grand River's Pump cart PC-1, manufacturing on, the route, e2e, known-answer step 18 | done: shell 3aaf750, in main |
| isolation prefix | manufacturing → overseer/foundation | isolation.sql ties `mfg_` tables to manufacturing; a refusal counts as seeing nothing | done: foundation 5455b45 and its anon fix, in main |
| `inventory_part_stock(client_id, item_ids)` | manufacturing → inventory | stock of one business's parts, so the material check filters by business itself (audit E3; mail 2027-01-01) | done: inventory edcaf02 (branch inventory/on-hand-for-parts, merged into this branch) |
| audit rules for the five `mfg_` tables | manufacturing → foundation | `foundation_audit_rule` entries (`mfg_order_steps` under 'certifications'); until then admins only read these audit rows, and foundation's `audit_permissions.sql` "every audited table has a rule" fails (audit E11; mail 2027-01-01) | asked; overseer says coming |
| `mfg_order_steps_v1` on view_isolation's "filters itself" list | manufacturing → foundation | the view runs as its owner to hide a certification's name (mail 2027-01-01) | asked |

## Known limits

- A made product with no bill lines is taken from stock as a plain part.
- Changing a bill after an order started changes that order's material check (it is live).

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-31: slice 6.3: the five tables, rules, material check, Start, Finish (through inventory's `inventory_production_finish`), Cancel, Mark step done, `mfg_orders_v1`, `manufacturing_setup_status()` and the setup step, module marked built, version 0.1.0; the six screens
- 2026-12-31: the setup check is named `manufacturing_setup_status()` (CONTRACTS.md section 9), so foundation's setup list finds it; it was `mfg_setup_status()`, and the step showed "This step isn't ready yet."
- 2027-01-01: Phase 6 audit fixes, version 0.2.0: a step's certification gap by name only for an admin, the person or the certifications switch (`mfg_order_steps_v1`, E1); no rows with Manufacturing off (E6); Finish warns "<n> of <m> steps aren't done." and the Order page asks first (E7); an emptied bill says "This order's bill has no parts." (E9); open requests marked done (E10); audit triggers on the five tables (E11)
- 2027-01-01: version 0.2.1: the material check reads inventory's `inventory_part_stock(client, parts)`, so every read names the business (E3); the misplaced stock comment above `mfg_order_in` corrected
