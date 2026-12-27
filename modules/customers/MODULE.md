| mail `shell/2026-12-27-customers-explore-spec.md` | customers → shell | place `modules/customers/tests/e2e/customers-explore.spec.ts` in apps/web/tests (no block inside a <p> on Customers and Vendors) | open |
| mail `shell/2026-12-21-customers-seed-vendors.md` | customers → shell | seed vendors (3 Grand River, 1 Other Shop) and check_seed's count; the isolation test needs both shops' rows; the Settings menu entry for `VENDORS_ROUTE` (shown when `vendorsShown()`) and the screenshots | open |
# MODULE: customers

**Version:** 0.4.0 · **Status:** Phase 1 built (slice f), merged (2110c4f) · **Last verified against code:** see the latest commit on `customers/div-in-p`
**Owner of:** `customers`, `customer_sites`, `customer_equipment`, `vendors` · **Depends on:** foundation

Keep this file short: two pages at most. It describes what the code does now, not plans.

## What it does, in one sentence

Each business keeps its customers, each customer's sites and the equipment at each site, and
`customers_check_place()` tells jobs whether a customer, site and machine fit together.

## Tables it owns

All client data: `foundation_protect_table`, `foundation_audit()` (every change in `audit_log`).

| Table | What one row is | Key columns |
| --- | --- | --- |
| `customers` | A business or person the shop works for | `name` (unique per business ignoring case among non-archived), `contact_name`, `phone`, `email`, `notes`, `archived_at` |
| `customer_sites` | A place the work happens | `customer_id`, `name` (unique per customer, non-archived), `street`, `city`, `province`, `postal_code`, `notes`, `archived_at` |
| `vendors` | An outside business the shop hires (slice 5.4): concrete, crane rental, engineer | `name` (unique per business ignoring case, non-archived), `kind` (contractor, supplier, rental, engineer, other), contact, phone, email, address, `account_number`, `payment_terms`, `notes` (these three closed to app users at the column level), `archived_at` |
| `customer_equipment` | One machine at a site | `site_id`, `name` (unique per site, non-archived), `make`, `model`, `serial`, `notes`, `archived_at` |

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `foundation_current_client_id()`, `foundation_protect_table`, `foundation_audit()` | foundation | the wall, audit |
| `foundation_provinces()` | foundation | the 13 province codes (site addresses) |
| `foundation_register_module`, `foundation_register_setup_step` | foundation | module row (core), setup step "Customers" |
| `foundation_caller_can('customers')` | foundation | who may change: the person's switch, else the shop's default for their role, else Admin and office yes, tech no (Phase 5 slice 5.1). The screens ask it too, to show or hide buttons |
| `foundation_caller_can('vendors')` | foundation | who may change vendors and read their account details (slice 5.4: Admin and office yes, tech no) |
| `jobs_work_orders_on()` | jobs | the Vendors screen hides itself when work orders are off (5.4 spec) |
| `foundation_caller_is_person()` | foundation | every change needs a person, not an agent (audit C2) |
| Any table with a foreign key to our rows (found from the catalog) | jobs | "has jobs": refuse delete |
| `jobs_job_v1` | jobs | open jobs per customer (`customers_open_jobs_v1`), the Jobs tabs on Customer, Site and Equipment |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `customers_customer_v1` | `id`, `name`, `contact_name`, `phone`, `email`, `archived` | jobs, money, reports |
| `customers_site_v1` | `id`, `customer_id`, `name`, `street`, `city`, `province`, `postal_code`, `archived` | jobs, scheduling, money |
| `customers_equipment_v1` | `id`, `site_id`, `customer_id`, `name`, `make`, `model`, `serial`, `archived` | jobs |
| `customers_check_place(customer_id, site_id, equipment_id)` | equipment may be null; returns nothing or refuses | jobs (every job create and change) |
| `customers_vendor_v1` | `id`, `name`, `kind`, `contact_name`, `phone`, `email`, `archived` (security invoker: own business) | jobs (outside work orders, 5.4) |
| `customers_check_vendor(client_id, vendor_id)` | vendor may be null; refuses "That vendor isn't in your business." or "X is archived. Bring it back first." | jobs (work order vendor, 5.4) |
| `customers_vendor_private()` | `id`, `account_number`, `payment_terms`, `notes`: own business, only with `vendors`; none otherwise | customers' Vendors screen |
| `customers_setup_status()` | (`done`, `missing`) | `foundation_setup_overview()` |
| `customers_open_jobs_v1` | `customer_id`, `open_jobs` (status `open`, `scheduled` or `checked_out`; no row = 0) | customers' own list |
| `customers_add_customer(...)`, `customers_delete(what, id)`, `customers_import(rows, save)`, `customers_import_equipment(rows, save)` | | customers' own screens |

## Rules it enforces

All in the database (triggers `customers_rules`, constraint trigger `customers_needs_site`,
functions); the screens check the same with the same words first.

| Rule | Where | Test |
| --- | --- | --- |
| "Add a name." (customer, site, equipment) | `customers_rules` triggers | `db/tests/rules.sql` |
| "There's already a customer called X." (sites, equipment: same idea per customer / site) | triggers + partial unique indexes | rules.sql, import.sql |
| "Add at least one site: where the work happens." | `customers_needs_site` (deferred: checked at the end of the save), `customers_delete('site')` | rules.sql |
| Province / postal code (foundation's words), tidied like foundation | `customers_sites_rules` | rules.sql, `tests/rules.test.ts` |
| "Email looks like name@example.com." | `customers_customers_rules` | rules.sql |
| "Keep the name to 100 characters or fewer." (customer, site, equipment; trimmed first) | `customers_rules_limits` triggers, import previews | `db/tests/limits.sql`, `tests/limits.test.ts` |
| "Phone looks like 519-555-0123." (empty, or 10 to 15 digits, + ( ) - . spaces, optional "ext 22" / "x22") | `customers_rules_limits` on customers, import preview | limits.sql, limits.test.ts |
| Add customer's error box says which record: "Customer: Add a name. Site: Add a name." (one-record forms: no label) | `Forms.tsx` via `saveProblems` | limits.test.ts |
| Place fits; archived takes no new work; "Choose a customer." / "Choose a site." | `customers_check_place` | `db/tests/place.sql` |
| "This has jobs, so it can't be deleted. Archive it instead." | delete triggers, `customers_delete` | rules.sql (a stand-in table, and a no-jobs customer the test makes, since every seeded one has jobs) |
| "A person has to do this." (a token with the `hbs_agent` mark): every add, change, archive, delete and import (preview too) of customers, sites and equipment; reading stays allowed | `customers_require_changer()`, checked first | `db/tests/person_check.sql` |
| "You can't change customers. Ask an admin to turn it on for you." (an office person with "customers" switched off); a tech switched on may change | `customers_require_changer()` through `customers_caller_can_change()` = `foundation_caller_can('customers')` | `db/tests/permission.sql`, `tests/rules.test.ts` |
| Vendors: changes need `vendors`: "You can't change vendors. Ask an admin to turn it on for you." (anyone without it, techs included); a person, not an agent; "Vendors can't be deleted. Archive it instead."; "Pick a kind: contractor, supplier, rental, engineer or other."; "There's already a vendor called X."; name, phone, email, province, postal code as customers' | `customers_vendors_rules` trigger | `db/tests/vendors.sql`, `tests/vendors.test.ts` |
| Vendors: everyone in the shop reads names; account number, payment terms and notes only through `customers_vendor_private()` with `vendors` | column rights, `customers_vendor_private` | vendors.sql |
| "That vendor isn't in your business." | `customers_check_vendor` | vendors.sql |
| "Equipment can only move between this customer's sites." | `customers_equipment_rules` | rules.sql |
| "A site can't move to another customer." (SPEC "Sites stay with their customer", kept by Derek 2026-12-05) | `customers_sites_rules` | rules.sql ("a site can't move to another customer") |
| "This record belongs to another business." | foundation's wall + parent checks in the triggers, `customers_check_place` | rules.sql, place.sql, foundation's isolation.sql |
| Setup step done: an active customer with an active site | `customers_setup_status()` | `db/tests/setup.sql` |
| Open jobs = `open` + `scheduled` + `checked_out` (out on a tablet), own business only; Jobs tabs on the seed's known counts | `customers_open_jobs_v1` (security invoker over `jobs_job_v1`) | `db/tests/open_jobs.sql`, `tests/rules.test.ts` |
| Import: preview every problem, all or nothing, max 2000 rows | `customers_import`, `customers_import_equipment` | `db/tests/import.sql` |

## Screens

All in `ui/`, exported by `ui/index.ts` as `customersRoutes` (the shell adds the routes).
Screens use the shell's DetailPage, SearchRow, ConfirmDialog and StatusBadge (Archived is tone `neutral`) from `apps/web/src/components/app/`; `ui/parts.tsx` keeps only `Note`.

| Screen | Layout | File in `ui/` |
| --- | --- | --- |
| Customers (`/customers`, also the setup step): name, status, contact, phone, sites, open jobs | List page | `CustomersList.tsx` |
| Customer, Site, Equipment (Jobs tab: number linking to jobs' Job page, status badge as jobs shows it, incl. "Out", job type, where, done or due date; newest first) | Detail page | `Details.tsx` |
| Customer (with first site), site, equipment forms | Form | `Forms.tsx` |
| Vendors (`/settings/vendors`; slice 5.4): search, Show archived, kind, contact, phone, and account number and payment terms with `vendors`; Add vendor; a tech reads names only; hidden (a note) when work orders are off | List page | `Vendors.tsx` |
| Add vendor, Edit vendor (`/settings/vendors/new`, `/settings/vendors/:vendorId`) with Archive vendor / Bring back | Form | `Vendors.tsx` |
| Import customers (two files, templates downloadable) | Form, then a preview list | `ImportCustomers.tsx`, `csv.ts` |

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| mail `foundation/2026-12-05-customers-tests-assume-no-modules.md` | customers → foundation | `lockout.sql` 5 and `setup.sql` 43, 49 fail once any module adds a client table or setup step | done (bcd0fb0) |
| mail `shell/2026-12-05-customers-screens-and-seed.md` | customers → shell | routes, seed rows, shared components, screenshot and import Playwright tests | done (00fc11c) |
| mail `shell/2026-12-12-customers-long-names-wrap.md` | customers → shell | DetailPage title, ListCard title and fact values wrap long words; a Playwright overflow test for a 100-character name | open |

## Known limits

- The list loads every customer, site and serial of the business and searches in the browser.
  Fine for hundreds of customers; paging comes when a shop needs it.
- The pgTAP tests use the seeded fake-shop customers (`supabase/seed/data/customers.json`).
- foundation's `isolation.sql` has no rows of ours for its two test businesses, so its
  read/change/delete checks are empty for our tables; `rules.sql` checks Other Shop against Grand
  River's rows instead.

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-05: Phase 1 (slice f): three tables, rules, views, place check, setup step, import, screens; version 0.1.0
- 2026-12-05: screens switched to shell's shared DetailPage, SearchRow, ConfirmDialog; Archived badge is `neutral`; tests use the seed (stopgap loaders removed)
- 2026-12-05: delete tests use rows the test makes (seeded rows now have jobs); site rule now in the SPEC
- 2026-12-05: open jobs column (`customers_open_jobs_v1`) and real Jobs tabs from `jobs_job_v1` (finding #52)
- 2026-12-07: a checked-out job ("Out") counts as open; "Out" badge in the Jobs tabs (jobs' Phase 2 mail)
- 2026-12-07: open_jobs.sql counts Cambridge's out jobs before taking one more out (the field-work seed already has 1351 out)
- 2026-12-12: `customers_caller_can_change()` now calls `foundation_caller_is_office()` instead of its own role list (audit B7)
- 2026-12-12: names at most 100 characters and a phone check (screens, tables, import preview); Add customer's error box says Customer: / Site:; long names wrap in the list, cards and links (exploratory pass E10, E14)
- 2026-12-17: a person must make every change (`foundation_caller_is_person()` in `customers_require_changer()`, audit C2); version 0.2.0
- 2026-12-19: who may change asks `foundation_caller_can('customers')` (Phase 5 slice 5.1); an office person switched off gets "You can't change customers. Ask an admin to turn it on for you."; screens show buttons by the same answer; version 0.3.0
- 2026-12-21: vendors (Phase 5 slice 5.4): `vendors` table, rules, `customers_vendor_v1`, `customers_check_vendor`, `customers_vendor_private`, the Vendors screen and form; version 0.4.0
- 2026-12-27: Customers and Vendors lists pass their search row as ListPage's `search`, not `intro` (a <p>): no more React "<div> cannot be a descendant of <p>" (exploratory pass #14); browser test in `tests/e2e/`
