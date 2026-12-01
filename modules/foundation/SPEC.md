# SPEC: foundation, Phase 0

**Status:** approved by Derek 2026-12-01 · **Phase:** 0 · **Depends on:** nothing

SPEC.md says what to build and how it's tested. MODULE.md says what is actually built now.

## Goal, in one sentence

We create each business's account and record where it lives in the directory, its people sign
in and reset their password, every client's data is walled off from every other client's by the
database itself, and the fake test shop is loaded so every later module is built and tested on
the same known data.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| Login is Supabase Auth: email and password, with a password-reset email | Built in, tested by many; no passwords handled by our code | Derek, 2026-12-01 |
| One client per database for now | Simplest start | Derek, 2026-12-01; `docs/DECISIONS.md` |
| **Only approved:** no public "Create account". We create each business; its owner gets an invite email and sets a password. Paid sign-up (pay or card first) comes later, in `backoffice` | Free open sign-up could cost real money (AI use, databases, storage, email) and invites bots; each client also needs its database set up | Derek, 2026-12-01; `docs/DECISIONS.md` |
| **The directory:** a small list on our side, separate from every client's database, saying where each client lives. At sign-in the app asks it where the user's company lives, then connects there. Built in Phase 0, tiny, so pods and moving clients need no changes later | One place for sign-in, releases, billing and moving clients; no client business data in it | Derek, 2026-12-01; `docs/DECISIONS.md` |
| `client_id` and row rules on every client-data table from day one | Pod databases (several solo clients) then need no rework; the isolation test is real from the start | Derek, 2026-12-01; `docs/CONTRACTS.md` §1 |
| Fake test shop "Grand River Machine & Repair", plus "Other Shop" for the isolation test | One known set of data for every test | Derek, 2026-12-01 |
| The database fills in `client_id`. A row sent with another client's `client_id` is **rejected**, never quietly fixed | It only happens through a bug or tampering. Quietly fixing it would file one business's work into another's (e.g. offline work synced after a different business signs in on the same tablet): worst bug #1, silently. A rejected record is kept and flagged on the device, never lost | Derek, 2026-12-01; `docs/DECISIONS.md` |
| Seed dates are set relative to the day the seed loads ("expires in 7 days"), not fixed dates | A fixed date goes stale: "expiring next week" would be expired a week later | This spec [inference] |
| Test passwords come from `HBS_TEST_PASSWORD` in `.env` (gitignored), never from a file in Git | Root `CLAUDE.md`: no passwords in Git | This spec |

## In scope / not in scope

**In:** the tables below, the directory and its sign-in lookup, the `client_id` helper and row
rules, creating a business (our side only) and inviting its owner, sign-in, sign-out, password
reset, which modules each business has turned on, foundation's setup step (business details)
and the setup list every module joins, the
client isolation test, the fake test shop's clients and users, and the data files for the rest of
the shop.

**Not in (and where it goes instead):**
- Staff details, certifications, timesheets: `people` (Phase 1). Foundation only holds the login
  user and their role.
- Customers, parts, jobs: `customers`, `inventory`, `jobs`. Phase 0 writes their fake-shop data
  as data files only; each module loads them when its tables exist.
- Inviting staff from a screen: `people`, Phase 1. Phase 0 has the database function only.
- Menus, layout, routing: the app shell in `apps/web/` (overseer). The login screens live there
  too; this spec sets how they must behave.
- Billing, provisioning and paid sign-up: `backoffice`, later. It will call
  `foundation_create_client` once a business has paid.
- A public "Create account" page: not built. Added later only with payment first.

## Tables

All in the `public` schema. Times are `timestamptz` (UTC). Money is integer cents plus a currency.

| Table | One row is | Columns (type, rule) | Client data? |
| --- | --- | --- | --- |
| `clients` | One business using HorseBenchSuite | `id` uuid key; `name` text, required; `time_zone` text, required, a real zone name, default `America/Toronto`; `currency` text, 3 capital letters, default `CAD`; `plan_code` → `plans`; `status` `active` / `suspended` / `closed`; `created_at`. **Business details** (filled in during setup, empty until then): `legal_name` text; `street`, `city` text; `province` text, a Canadian province or territory code (`ON`, `AB`, ...); `postal_code` text, Canadian format (`A1A 1A1`); `country` text, default `CA`; `phone` text; `tax_number` text, GST/HST format `123456789RT0001`; `tax_registered` boolean (false = not registered for GST/HST, so no tax number); `setup_done_at` | Yes. It is the client: a user sees only the row where `id` is their client |
| `users` | One person who can sign in | `id` uuid key = the Supabase Auth user; `client_id` → `clients`, required; `full_name` text, required; `email` text, required; `role` → `roles`; `status` `active` / `invited` / `disabled`; `created_at` | Yes |
| `roles` | One role a user can have | `code` text key (`owner`, `office`, `tech`); `name`; `description` | No: the same list for everyone, read-only to the app |
| `plans` | One price plan | `code` text key (`solo`, `team_5`, `team_10`); `name`; `price_cents` integer; `currency`; `max_people` integer | No: read-only to the app |
| `module_versions` | One module's version in this database | `module` text key; `version` text (`0.1.0`); `updated_at` | No: written only by migrations |
| `modules` | One module that exists in HorseBenchSuite | `code` text key (`jobs`, `money`, ...); `name` text; `core` boolean (always on for every business); `requires` text[] (modules that must be on first, e.g. `manufacturing` requires `inventory`) | No: the same list for everyone; written only by migrations through `foundation_register_module` |
| `client_modules` | One module turned on (or off) for one business | `client_id`; `module` → `modules`; `is_on` boolean; `turned_on_at`; `turned_off_at`; key (`client_id`, `module`) | Yes |
| `setup_steps` | One module's setup step (`docs/CONTRACTS.md` §9) | `module` text key; `title` text; `required` boolean; `after` text[] (modules whose setup comes first); `screen` text (the route of its setup screen); `add_on` boolean | No: the same list for every client in the database; written only by migrations through `foundation_register_setup_step` |
| `audit_log` | One change to a watched row | `id` bigint key; `client_id`; `at`; `actor_user_id`; `table_name`; `row_id`; `action` (`insert` / `update` / `delete`); `changes` jsonb (old and new values) | Yes. **Add-only:** nobody can edit or delete a row through the app |

Plan prices match `docs/DECISIONS.md`: solo 2500, team_5 5000, team_10 7500 cents CAD.

## Modules turned on per business

Nothing is installed. Every database has every module's tables (`docs/CONTRACTS.md` §1);
turning a module on for a business means it sees that module's screens, gets its setup step,
and is billed for it. A module that's off just has empty tables for that business.

- **Core modules are always on** and can't be turned off: `foundation`, `customers`, `people`,
  `jobs`, `scheduling`, `money` (Derek, 2026-12-01). They cover what every business does: a
  customer calls, someone does the work at a set time, and the business gets paid. The rest are
  add-ons: `inventory`, `reports`, `ai`, `manuals`, `stations`, `manufacturing`, and any
  trade-specific quote builders. `backoffice` is our side only, so it's neither.
- **Turning on an add-on is our side only** (`backoffice`, with the service key), because add-ons
  are paid [inference]. The owner asks; we turn it on. Turning on checks `requires`: a module
  whose required modules are off is refused, naming them.
- **Turning off hides it and blocks new work, but deletes nothing.** Turned back on later, all
  its data is still there.
- **The screens ask the database.** After sign-in the app shell calls
  `foundation_my_modules()` and builds the menu, home screen and setup list from it. A module
  that's off shows no menu item and no setup step.
- **Hiding a screen is not the protection.** Each module's database functions also check
  `foundation_module_is_on(module)` and refuse new work when it's off, so a hidden screen
  can't be got around by calling the database directly.

## The directory

A small list on our side that records where each client lives. It holds **no client business
data**: only addresses, plan details and the public keys apps need to connect. The powerful
admin (service) keys **never** go in it.

**Where it lives.** On the real system: its own Supabase project, separate from every client's
database. On the local stack in Phase 0: its own schema, `directory`, that no app user can read
or change directly; the only way in is the lookup function below. The app always goes through
that lookup, so moving the directory to its own project later changes one address, not the app.

| Table | One row is | Columns (type, rule) |
| --- | --- | --- |
| `directory.clients` | One client and where it lives | `client_id` uuid key (the same id as in its database); `name` text; `api_url` text (its Supabase address); `public_key` text (the public "anon" key only); `plan_code` text; `placement` `own` / `pod`; `pod_name` text (empty unless `pod`); `app_version` text; `status` `active` / `suspended` / `closed` / `moving`; `updated_at` |
| `directory.logins` | One sign-in email and its client | `email_hash` text key (a keyed hash of the lower-case email, not the email itself); `client_id` → `directory.clients` |

Why hashed emails [inference]: to answer "where does this user's company live?" the directory
has to know which emails belong to which client. Storing a keyed hash instead of the email keeps
the directory free of personal data while still finding the client.

| Function | Who may call it | Does |
| --- | --- | --- |
| `directory_lookup(email)` | anyone, before sign-in | Returns `api_url` and `public_key` for that email's client. An unknown email gets the same kind of answer (a default address), so the lookup never reveals who has an account. Limited to a few calls a minute per address |
| `directory_add_client(...)` / `directory_add_login(email, client_id)` / `directory_remove_login(email)` | our side only (service key) | Keep the lists current. `foundation_create_client` and `foundation_invite_user` call them, so every new owner or staff email is found at sign-in |

**Sign-in, step by step:** the user types email and password → the app calls
`directory_lookup(email)` → connects to the returned address → signs in with Supabase Auth
there. Password reset uses the same lookup first. A `suspended` or `closed` client: sign-in
stops with "This business's account is not active. Contact HorseBenchSuite."

**In Phase 0** there is one local database, so every row points to the same local address. The
rows are still real, so the fake shops sign in through the lookup like a real client would.

## Functions offered to other modules

| Name | Inputs | Does | Who will use it |
| --- | --- | --- | --- |
| `foundation_current_client_id()` | none | The signed-in user's client. Empty when nobody is signed in or the user has no `users` row, so row rules match nothing | Every row rule |
| `foundation_protect_table(table)` | a table with a `client_id` column | Turns on row rules for it (read, add, change, delete: own client only, also for the table owner), adds the trigger that fills in `client_id` and blocks changing it | Every module's migration, once per client-data table. **The only way** to set up row rules, so they're the same everywhere |
| `foundation_audit()` | trigger | Writes one `audit_log` row per change | Any module that wants a table audited |
| `foundation_create_client(client_name, time_zone, plan_code, owner_email, owner_full_name)` | **our side only** (service key); refused for anyone signed in through the app | Creates the client, adds its directory row, sends the Supabase invite email to the owner, and adds their `users` row as `owner`, `invited`, and their directory login | `backoffice` (later); the known-answer test runner on the local database |
| `foundation_invite_user(email, full_name, role)` | owner only | Sends the Supabase invite email, adds the `users` row (`invited`) in the owner's client, and adds the directory login | `people` invite screen (Phase 1) |
| `foundation_register_module(code, name, core, requires)` | migrations only | Adds or updates the module's row in `modules`. Refused for anyone using the app | Every module's first migration |
| `foundation_my_modules()` | none | The modules turned on for the signed-in user's business (core ones always), with name | The app shell: menus, home screen, setup list |
| `foundation_module_is_on(module)` | a module code | True or false for the signed-in user's business | Every module's database functions, before doing new work |
| `foundation_turn_module_on(client_id, module)` / `foundation_turn_module_off(client_id, module)` | **our side only** (service key) | Turns an add-on on (after checking `requires`) or off (data kept). Refused for core modules being turned off | `backoffice` (later); the test runner locally |
| `foundation_register_setup_step(module, title, required, after, screen, add_on)` | migrations only | Adds or updates the module's row in `setup_steps`. Refused for anyone using the app | Every module's migration (`docs/CONTRACTS.md` §9) |
| `foundation_setup_status()` | none | Foundation's own check: done or not, plus what's missing ("Add your business address") | The setup list |
| `foundation_setup_overview()` | none | Every step in `setup_steps` in order, each with its module's `<module>_setup_status()` result and whether it can start yet (all its `after` steps done). Modules not turned on for this business (`client_modules`) are left out | The app shell's setup screens |
| `foundation_client_v1` (view) | | `id`, `name`, `time_zone`, `currency`, `status` of the signed-in user's client | All modules |
| `foundation_business_v1` (view) | | `legal_name`, `street`, `city`, `province`, `postal_code`, `country`, `phone`, `tax_number`, `tax_registered` of the signed-in user's client | `money` (invoices, tax rates), `reports` |
| `foundation_user_v1` (view) | | `id`, `client_id`, `full_name`, `email`, `role`, `status` of users in the signed-in user's client | All modules |

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| A user sees and changes only their own client's rows | Client A's user reads, changes or deletes a client B row | Nothing returned; zero rows changed |
| `client_id` is filled in by the database | Adding a row with another client's `client_id` | Refused, nothing saved: "This record belongs to another business." The refusal is written to the database server log as a security warning (who, which table, which client), because a refused save can't also save an `audit_log` row [inference]. Offline work stays on the device, flagged (`jobs`, Phase 2) |
| An app working correctly never sends `client_id` | Adding a row with no `client_id` | Not blocked: the database fills in the signed-in user's client |
| `client_id` never changes | Changing `client_id` on an existing row | "A record can't be moved to another business." |
| Not signed in = no client data | Anonymous read of any client table | Nothing returned |
| Signed in but no client = no client data | A Supabase user with no `users` row | Nothing returned |
| Only our side creates a business | Anyone signed in (any role, any client) or not signed in calls `foundation_create_client` | Refused: "New businesses are set up by HorseBenchSuite." |
| Only an owner changes roles, user status or client settings | An `office` or `tech` user tries it | "Only an owner can change this." |
| A client always has at least one active owner | Removing or disabling the last owner | "This business needs at least one owner." |
| A disabled user can't sign in or read | Disabled user's session | Signed out: "This account is turned off. Ask your owner." |
| The audit log is add-only | Any edit or delete of an `audit_log` row through the app | Refused |
| Business details are real values | A province that isn't a Canadian code, a postal code not in `A1A 1A1` form, a tax number not in `123456789RT0001` form, or `tax_registered` true with no tax number | "Province must be a Canadian province or territory." / "Postal code looks like A1A 1A1." / "GST/HST number looks like 123456789RT0001." / "Enter your GST/HST number, or tick 'Not registered for GST/HST'." |
| Only our side turns modules on or off | Anyone using the app calls `foundation_turn_module_on`/`_off` or writes `client_modules` | Refused: "Add-ons are turned on by HorseBenchSuite. Ask us to add it." |
| A module needs its required modules | Turning on `manufacturing` while `inventory` is off | Refused: "Turn on Inventory first." |
| Core modules stay on | Turning off a core module | Refused: "Core modules can't be turned off." |
| A module that's off does no new work | A module's function called for a business that has it off | Refused: "<Module name> isn't turned on for your business." |
| Turning off deletes nothing | Turning a module off | All its rows stay; turning it back on shows them again |
| Only migrations add setup steps | Anyone using the app calls `foundation_register_setup_step` or writes `setup_steps` | Refused |
| Every client-data table is protected | A table in `public` with no `client_id`, or without row rules on, that isn't on the "not client data" list (`roles`, `plans`, `module_versions`, `modules`, `setup_steps`) | Isolation test fails, naming the table |
| Nobody using the app reads or changes the directory directly | Any signed-in or anonymous read or write of `directory.*` | Refused |
| The directory never holds an admin key | A `public_key` value whose key role is anything but the public "anon" role | Refused when saved; test fails, naming the client |
| The lookup never reveals who has an account | Lookup of an unknown email | Same shape of answer as a known one, no error |
| Sign-in only for active clients | Sign-in for a `suspended`, `closed` or `moving` client | "This business's account is not active. Contact HorseBenchSuite." |
| The web app never holds the service key | `service_role` key anywhere in `apps/` or `modules/*/ui/` | Check fails, naming the file |

## Screens (in the app shell, `apps/web/`)

All are **Form** layout (`GUI_Standards.md` §3). No screen says who has an account.

| Screen | Must do |
| --- | --- |
| Sign in | Email, password, "Sign in". Wrong email or password: "Email or password is wrong." Link to "Forgot password?" No "Create account" link |
| Forgot password | Email, "Send reset link". Always says: "If that email has an account, we sent a reset link." |
| Set password | From an invite email or a reset email. New password twice (10 characters or more), "Save password". Then signed in. Reset link older than 1 hour: "This link has expired. Ask for a new one." Invite link expired: "This invite has expired. Ask your owner to send a new one." |
| Menu | Built after sign-in from `foundation_my_modules()`: one item per module that's on, nothing for modules that are off. Never a fixed list in the app |
| Home (placeholder) | After sign-in: business name, your name, your role, "Sign out". While setup isn't finished, an owner sees "Finish setting up" with a link to the setup list; others see "Your owner is still setting up the business." Real dashboard later |
| Setup list | Owner only. Every step from `foundation_setup_overview()` in order: title, done or what's missing, and "Start" only when the steps before it are done. Opens each module's own setup screen |

**Foundation's own screen** (in `modules/foundation/ui/`, per `docs/CONTRACTS.md` §9):

| Screen | Layout | Must do |
| --- | --- | --- |
| Business details | Form | Owner only. Legal name, street, city, province (list of Canadian provinces and territories), postal code, phone, GST/HST number or a "Not registered for GST/HST" tick box. Each field checked when the owner leaves it, with the messages under "Rules". "Save business details". The same screen changes them later |

Locally, Supabase's built-in mail catcher receives every email, so nothing is ever sent for real.

## The fake test shop

Loaded by `supabase/seed/` (overseer's files). Every person and business is made up. Emails use
the `.test` domain, which can never reach a real inbox.

**Client 1: Grand River Machine & Repair.** Machine shop and field repair, time zone
`America/Toronto`, CAD, plan `team_10`, shop labour rate $110.00/h. Business details (setup
done): legal name "Grand River Machine & Repair Ltd.", 120 Riverbend Rd, Cambridge, `ON`,
N1R 0A1, phone 519-555-0142, GST/HST number 123456789RT0001 (made up), registered. Modules on:
the core ones plus the add-ons `inventory` and `reports`.

**8 staff** (users now; certifications are a data file until `people` exists):

| Name | Role | Certifications |
| --- | --- | --- |
| Dana Whitfield | owner | CNC lathe, CNC mill |
| Priya Raman | office | none |
| Marcus Bell | tech | CNC lathe, CNC mill, Lockout/tagout |
| Sofia Duarte | tech | Welding, Lockout/tagout, Forklift |
| Tom Kowalczyk | tech | Hydraulics repair, Lockout/tagout (**expires in 7 days**) |
| Aaron Little | tech | Manual machining, Forklift |
| Mei Chen | tech | CNC mill, Welding, CNC lathe (**expired 30 days ago**) |
| Jordan Price | tech (apprentice) | none |

So the tests have: someone certified, someone expiring next week, someone expired, and someone
with nothing. (The expired one is extra to what Derek listed; it tests "expired" separately from
"expiring".)

**5 customers**, each with 1 or 2 sites and 2 to 4 pieces of equipment: Brant Valley Pumps,
Paris Plains Dairy, Cambridge Conveyor Co., Fergus Feed & Grain, Caledonia Aggregate.

**40 parts**: bearings, seals and seal kits, hydraulic fittings and oil, belts, cutting inserts,
welding wire, fasteners. Each has a part number, cost and price in cents, and stock on hand.
Three are at zero stock and five are below their reorder level.

**A year of jobs**: 360 jobs over the 365 days before the seed date, made by a script with a fixed
random seed so every load gives the same jobs. Most are done and invoiced; about 20 are open or
scheduled ahead; 10 are cancelled. Job numbers are unique per client.

**Client 2: Other Shop.** Owner "Olive Other", tech "Otto Other", 1 customer, 3 parts, 5 jobs:
enough rows in every table for the isolation test to try to read. Business details (setup done):
"Other Shop Inc.", 8 Sample Ave, Red Deer, `AB`, T4N 0A1, phone 403-555-0199, GST number
987654321RT0001 (made up), registered. In Alberta on purpose, so later tax tests have a second
province (5% GST rather than 13% HST). Modules on: the core ones only, so tests have a business
where add-ons are off.

**Where it lives:** `supabase/seed/` loads both clients, their users, and their directory rows
(both `own` database, `active`, pointing at the local address) in Phase 0. The rest
(certifications, customers, parts, jobs) is kept as data files in `supabase/seed/data/`; each
module's own seed step loads them when its tables exist. Changing expected results needs a note
saying why.

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** yes · **After:** nothing (it's first) · **Add-on:** no

| What the owner enters | Saved in | Missing means (blocked feature and its message) |
| --- | --- | --- |
| Legal name, street, city, province, postal code, phone | `clients` | Other modules' setup steps can't start: "Add your business details first." |
| GST/HST number, or "Not registered for GST/HST" | `clients` | `money` (Phase 3) can't make invoices: "Add your GST/HST number in Business details first." |

`foundation_setup_status()` says "done" when legal name, street, city, province, postal code and
phone are all filled in and valid, and either `tax_registered` is false or `tax_number` is filled
in and valid. Then `setup_done_at` is set. Tax **rates** are not here: they belong to `money`'s
setup step, worked out from the province and the customer (Phase 3).

Why "not registered" is allowed [inference: confirm with an accountant]: very small businesses
in Canada don't have to register for GST/HST, and then they have no number and charge no tax.

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Client isolation | `modules/foundation/db/tests/isolation.sql` (pgTAP) | Signed in as Grand River, for **every** table in `public` with a `client_id` (found automatically, so later modules' tables are covered without editing the test): reading Other Shop rows returns 0; changing or deleting them affects 0 rows; adding a row with Other Shop's `client_id` is refused with "This record belongs to another business." and nothing is saved (never saved under Grand River instead); adding a row with no `client_id` saves it under Grand River. And the same the other way round. `clients` checked the same way on `id` |
| Every table protected | same file | Every table in `public` is either on the "not client data" list or has `client_id`, row rules on and forced, and the fill-in trigger |
| Anonymous and no-client users | same file | 0 rows from every client table |
| Owner-only and last-owner rules | `modules/foundation/db/tests/roles.sql` | Each blocked case in "Rules" is blocked with its message |
| Setup step | `modules/foundation/db/tests/setup.sql` | A brand-new client's `foundation_setup_status()` says "not done" and lists every missing field; Grand River's and Other Shop's say "done". Each bad value in "Rules" is refused with its message; "registered" with no number is refused. Only an owner can save business details. `foundation_register_setup_step` and writes to `setup_steps` are refused for app users. `foundation_setup_overview()` lists foundation first and won't let a step start before its `after` steps are done |
| Modules per business | `modules/foundation/db/tests/modules.sql` | Grand River's `foundation_my_modules()` lists the six core modules plus inventory and reports; Other Shop's lists the core ones only. App users can't turn modules on or off. Turning on a module whose `requires` are off is refused, naming them. Core modules can't be turned off. A turned-off module's rows are still there after turning it back on. `foundation_module_is_on` is false for an add-on that's off |
| Audit log add-only | `modules/foundation/db/tests/audit.sql` | Edits and deletes refused; a role change writes one row |
| Only our side creates a business | `modules/foundation/db/tests/create_client.sql` | Anonymous, owner, office and tech calls are all refused; a service-key call creates the client and an invited owner |
| Directory locked down | `modules/foundation/db/tests/directory.sql` | Anonymous and signed-in users can't read or change `directory.*`; a non-public key is refused; a lookup of a known and an unknown email give the same shape of answer; creating a business and inviting a user add their login rows |
| Create, invite, set password, sign in, reset | known-answer test step 1 (`tests/known_answer/SPEC.md`) | Through the real Supabase API and the directory lookup, with the mail catcher |
| No service key in the web app | a check in `tools/` | Finds none |
| Types up to date | `tools/check_types.sh` | Passes |

## Done when

- [ ] All migrations run on a fresh local database (`npx supabase db reset`)
- [ ] All pgTAP tests above pass: "N passed, 0 failed"
- [ ] The seed loads both clients (with business details, setup done), all 10 users and both
      directory rows; the data files are in place
- [ ] Every module is registered in `modules`; each business's menu comes from
      `foundation_my_modules()`, with no fixed list in the app
- [ ] Foundation's setup step is registered in `setup_steps`; the owner of a new business is
      sent to "Business details" and can finish it
- [ ] Every sign-in goes through `directory_lookup`; the app has no database address built in
      except the directory's own
- [ ] Creating a business, accepting the owner invite, sign in, sign out and reset work on the
      local stack; there is no public "Create account" page
- [ ] The known-answer test runs end to end with stubs (see `tests/known_answer/SPEC.md`)
- [ ] `module_versions` shows `foundation` `0.1.0`
- [ ] `MODULE.md` describes what was built; `docs/DEPENDENCIES.md` lists the tables and views

## Open questions for Derek

None right now. Answered: only approved accounts, the directory, rejecting a wrong
`client_id`, business details as the setup step, modules turned on per business, and the core
list (foundation, customers, people, jobs, scheduling, money).

## Changes

- 2026-12-01: first draft
- 2026-12-01: only approved accounts (Derek): no public sign-up; `foundation_create_client`
  (our side only) replaces `foundation_sign_up_client`; "Create account" screen removed;
  "Set password" covers invite and reset links
- 2026-12-01: the directory (Derek): a small list on our side of where each client lives, used
  at every sign-in; `directory` schema locally, its own project later; emails stored as keyed
  hashes; no admin keys ever
- 2026-12-01: a wrong `client_id` is rejected, never fixed (Derek); the refusal goes to the
  server log; a row with no `client_id` is filled in as normal
- 2026-12-01: setup step (Derek; `docs/CONTRACTS.md` §9): business details on `clients`
  (address, province, phone, GST/HST number or "not registered"); `setup_steps` table,
  `foundation_register_setup_step`, `foundation_setup_status`, `foundation_setup_overview`;
  "Business details" and "Setup list" screens; fake shops get business details, Other Shop in
  Alberta
- 2026-12-01: modules turned on per business (Derek): `modules` and `client_modules` tables;
  core always on; add-ons turned on by our side only, checking `requires`; off hides and blocks
  but deletes nothing; the menu is built from `foundation_my_modules()`; module functions check
  `foundation_module_is_on`
- 2026-12-01: core list confirmed (Derek): foundation, customers, people, jobs, scheduling and
  money; Grand River's add-ons are inventory and reports
- 2026-12-01: approved by Derek. Changes from here on need his OK and a dated line here
