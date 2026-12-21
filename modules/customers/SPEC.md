# SPEC: customers, Phase 1

**Status:** approved by Derek 2026-12-05 · **Phase:** 1 · **Depends on:** foundation

SPEC.md says **what to build and how it's tested**. MODULE.md says **what is actually built
now**. The overseer compares the two. A spec changes only when Derek decides; record the change
under "Changes" with the date and why.

## Goal, in one sentence

Each business keeps its customers, each customer's sites (where the work happens) and the
equipment at each site, so a job can say exactly whose machine, where, and the shop can see each
customer's and each machine's job history.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| Three levels: customer → site → equipment. A customer has at least one site; equipment is optional | Matches the fake shop data and the plan's "Customers, sites, contacts" and "Equipment and assets at customer sites" | business plan (Draft / Planned rows); `supabase/seed/data/customers.json` |
| Equipment at sites is part of core customers, not a trades add-on | Phase 1's known-answer job names "Milk pump #2"; the plan rates equipment at sites "High" | this spec |
| Customers, sites and equipment are archived, never deleted, once a job points at them | Job history must keep pointing at real rows | this spec |
| One main contact (name, phone, email) on each customer in Phase 1; more contacts later | The fake shop has one contact per customer; enough to demo | this spec |
| Import is a CSV file with a preview of every problem before anything is saved, all or nothing | `docs/CONTRACTS.md` §9 ("Imports belong to the module whose data it is") | CONTRACTS §9 |

## In scope / not in scope

**In:**
- Customers: name, main contact, phone, email, notes, archived.
- Sites: name, street, city, province, postal code, notes, archived.
- Equipment: name, make, model, serial number, notes, archived.
- History: each customer's, site's and machine's jobs, read from `jobs`'s view once it exists.
- CSV import of customers with their sites (equipment by a second file).
- Setup step "Customers".
- Loading `supabase/seed/data/customers.json` into the fake shop (shell session).

**Not in (and where it goes instead):**
- Several contacts per customer: later.
- Customer portal, online booking, reminder texts: later (plan: Planned).
- Recurring jobs and maintenance plans at sites: later, jobs/scheduling (plan: Planned).
- Anonymizing a customer: later (plan: Proposed).
- Addresses outside Canada: not in Phase 1 (same rule as foundation's business details).

## Tables

All are client data, set up with `foundation_protect_table` and audited with `foundation_audit()`.

| Table | What one row is | Columns (type, rule) | Client data? |
| --- | --- | --- | --- |
| `customers` | A business or person the shop works for | `id`; `client_id`; `name` text, required, trimmed, unique per client ignoring case among non-archived rows; `contact_name`, `phone`, `email` text (email checked for shape); `notes`; `archived_at`; `created_at`, `updated_at` | yes |
| `customer_sites` | A place the work happens | `id`; `client_id`; `customer_id` → `customers.id`, required, same business; `name` text, required, unique within the customer; `street`, `city`, `province` (2-letter code, the same 13 as foundation), `postal_code` (A1A 1A1, tidied the same way as foundation); `notes`; `archived_at`; timestamps | yes |
| `customer_equipment` | One machine or asset at a site | `id`; `client_id`; `site_id` → `customer_sites.id`, required, same business; `name` text, required, unique within the site; `make`, `model`, `serial` text; `notes`; `archived_at`; timestamps | yes |

- Moving a machine to another site of the same customer is allowed (its history moves with it);
  to another customer is refused. A site can't move to another customer either.

## Functions and views offered to other modules

| Name | Inputs | Returns or does | Who will use it |
| --- | --- | --- | --- |
| `customers_customer_v1` (view) | | `id`, `name`, `contact_name`, `phone`, `email`, `archived` | `jobs`, `money`, `reports` |
| `customers_site_v1` (view) | | `id`, `customer_id`, `name`, `street`, `city`, `province`, `postal_code`, `archived` | `jobs`, `scheduling` (where the work is), `money` |
| `customers_equipment_v1` (view) | | `id`, `site_id`, `customer_id`, `name`, `make`, `model`, `serial`, `archived` | `jobs` |
| `customers_check_place(customer_id, site_id, equipment_id)` | ids, equipment may be null | Nothing when they fit together, are in the caller's business and aren't archived; otherwise refuses with the message from "Rules" | `jobs` (every job create and change) |
| `customers_setup_status()` | none | (`done`, `missing`) | `foundation_setup_overview()` |

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| Names are needed | Empty customer, site or equipment name | "Add a name." |
| No duplicate customers | A second active "Paris Plains Dairy" | "There's already a customer called Paris Plains Dairy." |
| A customer has a site | Saving a new customer with no site (the form adds the first site in the same save) | "Add at least one site: where the work happens." |
| Canadian addresses | Bad province or postal code | foundation's words: "Province must be a Canadian province or territory." / "Postal code looks like A1A 1A1." |
| Email looks like one | `glen@` | "Email looks like name@example.com." |
| The place fits together | A job's site isn't that customer's, or the machine isn't at that site | "That site isn't one of this customer's." / "That equipment isn't at this site." |
| Archived things take no new work | A new job for an archived customer, site or machine | "Paris Plains Dairy is archived. Bring it back first." |
| Nothing with history is deleted | Deleting a customer, site or machine that any job points at | "This has jobs, so it can't be deleted. Archive it instead." (A row with no jobs may be deleted by an Admin or office person) |
| Who can change customers | A tech adds, changes, archives or deletes | "Only an admin or office staff can change customers." |
| Machines stay with their customer | Moving equipment to another customer's site | "Equipment can only move between this customer's sites." |
| Sites stay with their customer | Moving a site to another customer (its machines would change customer with it) | "A site can't move to another customer." |
| Same business only | Any link to another business's row | "This record belongs to another business." (foundation's wall) |

## Screens

| Screen | Layout | What it must do |
| --- | --- | --- |
| Customers | List page | Name, contact, phone, number of sites, open jobs. Search by name, contact, phone, site or serial. "Add customer". Filter: show archived |
| Customer | Detail page | Name with Archived badge if archived; key facts in the side panel (contact, phone, email). Tabs: Sites (each with its equipment), Jobs (history, newest first), Notes |
| Site / equipment | Detail page | Address, equipment list; a machine's page shows its job history |
| Customer, site and equipment forms | Form | The fields above, each rule checked when leaving a field and on Save |
| Import customers | Form, then a preview list | Upload a CSV (template downloadable), preview every row with its problems, "Import N customers" only when there are none; all or nothing |

Techs see customers, sites and equipment read-only (they need the address and machine on the
job).

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** no · **After:** foundation · **Add-on:** no

| What the owner enters or imports | Saved in | Missing means (blocked feature and its message) |
| --- | --- | --- |
| At least one customer with a site, typed or imported | `customers`, `customer_sites` | New job: "Add a customer first." (jobs) |

`customers_setup_status()` says "done" when the business has at least one customer that isn't
archived and has a site. Missing: "Add your first customer, or import your customer list."

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Isolation | foundation's `isolation.sql` | Passes with the three tables in it |
| Rules | `modules/customers/db/tests/rules.sql` | Every blocked case in "Rules" is refused with its message; a tech can read but not change; archiving and bringing back work |
| Place check | `modules/customers/db/tests/place.sql` | On the seed: Paris Plains Dairy / Main barn / Milk pump #2 → fits; Main barn with Feed mixer → "That equipment isn't at this site."; another business's site → refused; archived → refused |
| Import | `modules/customers/db/tests/import.sql` (and a Playwright test) | A file with one bad row saves nothing and lists the row; a good file saves every row; importing the same file twice reports the duplicates and saves nothing |
| Setup | `modules/customers/db/tests/setup.sql` | Brand-new business: not done, with its line; after one customer with a site: done; both fake shops: done |
| Seed | `tools/check_seed.py` | Every customer, site and machine in `customers.json` loaded; counts match |
| Screens | Playwright | Customers, Customer, forms and import; light and dark, desktop and phone |

## Done when

- [ ] Three tables with row rules and audit
- [ ] Views and `customers_check_place` as above, listed in `docs/DEPENDENCIES.md`
- [ ] All rules refuse with their messages
- [ ] CSV import with preview, all or nothing
- [ ] Setup step registered and tested both ways
- [ ] Seed loads `customers.json`; `check_seed.py` passes
- [ ] Screens built; images approved by Derek
- [ ] `module_versions` shows customers `0.1.0`; full suite passes, including isolation and the
      known-answer runner

## Open questions for Derek

None right now. Answered (Derek, 2026-12-05): equipment at sites is core, for every business; one main contact per customer in Phase 1; the setup step is optional.

## Changes

- 2026-12-05: first draft (overseer), from the business plan and the fake shop data
- 2026-12-05: approved by Derek, with the overseer's recommended answers to every open question (listed above). Changes from here on need his OK and a dated line here
- 2026-12-05: rule added, "Sites stay with their customer" (Derek): the customers session found
  that moving a site would carry its machines to another customer, which "Machines stay with
  their customer" forbids. Already built and tested in `9545994`
- 2026-12-12: customer, site and equipment names are at most 100 characters (form, database, import): "Keep the name to 100 characters or fewer." A phone, when given, has 10 to 15 digits and may use + ( ) . - spaces and an extension: "Phone looks like 519-555-0123." Add customer's error box names which part: "Customer: Add a name. Site: Add a name."; import rows say Customer:, Site: or Equipment:. Long names wrap. (Derek, exploratory pass E10/E14, words approved 2026-12-12.)


## Phase 5, slice 5.1: roles and switches (approved by Derek 2026-12-19)

Full draft as approved: `oversight/SPEC_DRAFT_5_1_roles_switches.md`. After foundation's step 1 is merged, one commit, as in B7:

- Adding and changing customers, sites and equipment, and imports, ask `foundation_caller_can('customers')` in `customers_require_changer()`.
- Tests: its existing tests are unchanged and passing. Each permission is tested both ways: a tech with it on is allowed, and an office person with it off is refused at the database with a plain sentence.

## Slice 5.4: outside and client work, vendors, permits, documents, waits-for, warnings (Derek approved 2026-12-21)

The full spec is `oversight/SPEC_DRAFT_5_4_planning.md`, approved by Derek on 2026-12-21
("Approve 5.4"). It is part of this SPEC. This module's parts:
- customers owns the new `vendors` table (name, kind contractor/supplier/rental/engineer/other, contact name, phone, email, street, city, province, postal code, account number, payment terms, notes, archived_at), with `client_id`, row rules and the isolation test. Changes need `vendors`; everyone in the shop reads names; account number, payment terms and notes need `vendors`. Offers a read view for jobs (listed in DEPENDENCIES). Owns the Settings, Vendors screen (search, Add vendor, archive), hidden when work orders are off. Seed: Bayview Concrete, Lift-Rite Cranes, Northline Engineering for Grand River; one vendor for Other Shop.
