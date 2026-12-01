# SPEC: foundation, Phase 0

**Status:** draft, waiting on Derek's review · **Phase:** 0 · **Depends on:** nothing

SPEC.md says what to build and how it's tested. MODULE.md says what is actually built now.

## Goal, in one sentence

We create each business's account, its people sign in and reset their password, every client's data is walled off from
every other client's by the database itself, and the fake test shop is loaded so every later
module is built and tested on the same known data.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| Login is Supabase Auth: email and password, with a password-reset email | Built in, tested by many; no passwords handled by our code | Derek, 2026-12-01 |
| One client per database for now | Simplest start | Derek, 2026-12-01; `docs/DECISIONS.md` |
| **Only approved:** no public "Create account". We create each business; its owner gets an invite email and sets a password. Paid sign-up (pay or card first) comes later, in `backoffice` | Free open sign-up could cost real money (AI use, databases, storage, email) and invites bots; each client also needs its database set up | Derek, 2026-12-01; `docs/DECISIONS.md` |
| `client_id` and row rules on every client-data table from day one | Pod databases (several solo clients) then need no rework; the isolation test is real from the start | Derek, 2026-12-01; `docs/CONTRACTS.md` §1 |
| Fake test shop "Grand River Machine & Repair", plus "Other Shop" for the isolation test | One known set of data for every test | Derek, 2026-12-01 |
| The database fills in `client_id`. A row sent with another client's `client_id` is **rejected**, not quietly fixed | A wrong value means a bug in the app; hiding it is worse than an error | This spec [inference]: Derek to confirm |
| Seed dates are set relative to the day the seed loads ("expires in 7 days"), not fixed dates | A fixed date goes stale: "expiring next week" would be expired a week later | This spec [inference] |
| Test passwords come from `HBS_TEST_PASSWORD` in `.env` (gitignored), never from a file in Git | Root `CLAUDE.md`: no passwords in Git | This spec |

## In scope / not in scope

**In:** the tables below, the `client_id` helper and row rules, creating a business (our side
only) and inviting its owner, sign-in, sign-out, password reset, the client isolation test, the fake test shop's clients and users, and the data
files for the rest of the shop.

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
| `clients` | One business using HorseBenchSuite | `id` uuid key; `name` text, required; `time_zone` text, required, a real zone name, default `America/Toronto`; `currency` text, 3 capital letters, default `CAD`; `plan_code` → `plans`; `status` `active` / `suspended` / `closed`; `created_at` | Yes. It is the client: a user sees only the row where `id` is their client |
| `users` | One person who can sign in | `id` uuid key = the Supabase Auth user; `client_id` → `clients`, required; `full_name` text, required; `email` text, required; `role` → `roles`; `status` `active` / `invited` / `disabled`; `created_at` | Yes |
| `roles` | One role a user can have | `code` text key (`owner`, `office`, `tech`); `name`; `description` | No: the same list for everyone, read-only to the app |
| `plans` | One price plan | `code` text key (`solo`, `team_5`, `team_10`); `name`; `price_cents` integer; `currency`; `max_people` integer | No: read-only to the app |
| `module_versions` | One module's version in this database | `module` text key; `version` text (`0.1.0`); `updated_at` | No: written only by migrations |
| `audit_log` | One change to a watched row | `id` bigint key; `client_id`; `at`; `actor_user_id`; `table_name`; `row_id`; `action` (`insert` / `update` / `delete`); `changes` jsonb (old and new values) | Yes. **Add-only:** nobody can edit or delete a row through the app |

Plan prices match `docs/DECISIONS.md`: solo 2500, team_5 5000, team_10 7500 cents CAD.

## Functions offered to other modules

| Name | Inputs | Does | Who will use it |
| --- | --- | --- | --- |
| `foundation_current_client_id()` | none | The signed-in user's client. Empty when nobody is signed in or the user has no `users` row, so row rules match nothing | Every row rule |
| `foundation_protect_table(table)` | a table with a `client_id` column | Turns on row rules for it (read, add, change, delete: own client only, also for the table owner), adds the trigger that fills in `client_id` and blocks changing it | Every module's migration, once per client-data table. **The only way** to set up row rules, so they're the same everywhere |
| `foundation_audit()` | trigger | Writes one `audit_log` row per change | Any module that wants a table audited |
| `foundation_create_client(client_name, time_zone, plan_code, owner_email, owner_full_name)` | **our side only** (service key); refused for anyone signed in through the app | Creates the client, sends the Supabase invite email to the owner, and adds their `users` row as `owner`, `invited` | `backoffice` (later); the known-answer test runner on the local database |
| `foundation_invite_user(email, full_name, role)` | owner only | Sends the Supabase invite email and adds the `users` row (`invited`) in the owner's client | `people` invite screen (Phase 1) |
| `foundation_client_v1` (view) | | `id`, `name`, `time_zone`, `currency`, `status` of the signed-in user's client | All modules |
| `foundation_user_v1` (view) | | `id`, `client_id`, `full_name`, `email`, `role`, `status` of users in the signed-in user's client | All modules |

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| A user sees and changes only their own client's rows | Client A's user reads, changes or deletes a client B row | Nothing returned; zero rows changed |
| `client_id` is filled in by the database | Adding a row with another client's `client_id` | "This record belongs to another business." |
| `client_id` never changes | Changing `client_id` on an existing row | "A record can't be moved to another business." |
| Not signed in = no client data | Anonymous read of any client table | Nothing returned |
| Signed in but no client = no client data | A Supabase user with no `users` row | Nothing returned |
| Only our side creates a business | Anyone signed in (any role, any client) or not signed in calls `foundation_create_client` | Refused: "New businesses are set up by HorseBenchSuite." |
| Only an owner changes roles, user status or client settings | An `office` or `tech` user tries it | "Only an owner can change this." |
| A client always has at least one active owner | Removing or disabling the last owner | "This business needs at least one owner." |
| A disabled user can't sign in or read | Disabled user's session | Signed out: "This account is turned off. Ask your owner." |
| The audit log is add-only | Any edit or delete of an `audit_log` row through the app | Refused |
| Every client-data table is protected | A table in `public` with no `client_id`, or without row rules on, that isn't on the "not client data" list (`roles`, `plans`, `module_versions`) | Isolation test fails, naming the table |
| The web app never holds the service key | `service_role` key anywhere in `apps/` or `modules/*/ui/` | Check fails, naming the file |

## Screens (in the app shell, `apps/web/`)

All are **Form** layout (`GUI_Standards.md` §3). No screen says who has an account.

| Screen | Must do |
| --- | --- |
| Sign in | Email, password, "Sign in". Wrong email or password: "Email or password is wrong." Link to "Forgot password?" No "Create account" link |
| Forgot password | Email, "Send reset link". Always says: "If that email has an account, we sent a reset link." |
| Set password | From an invite email or a reset email. New password twice (10 characters or more), "Save password". Then signed in. Reset link older than 1 hour: "This link has expired. Ask for a new one." Invite link expired: "This invite has expired. Ask your owner to send a new one." |
| Home (placeholder) | After sign-in: business name, your name, your role, "Sign out". Real dashboard later |

Locally, Supabase's built-in mail catcher receives every email, so nothing is ever sent for real.

## The fake test shop

Loaded by `supabase/seed/` (overseer's files). Every person and business is made up. Emails use
the `.test` domain, which can never reach a real inbox.

**Client 1: Grand River Machine & Repair.** Machine shop and field repair, time zone
`America/Toronto`, CAD, plan `team_10`, shop labour rate $110.00/h.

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
enough rows in every table for the isolation test to try to read.

**Where it lives:** `supabase/seed/` loads both clients and their users in Phase 0. The rest
(certifications, customers, parts, jobs) is kept as data files in `supabase/seed/data/`; each
module's own seed step loads them when its tables exist. Changing expected results needs a note
saying why.

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Client isolation | `modules/foundation/db/tests/isolation.sql` (pgTAP) | Signed in as Grand River, for **every** table in `public` with a `client_id` (found automatically, so later modules' tables are covered without editing the test): reading Other Shop rows returns 0; changing or deleting them affects 0 rows; adding a row with Other Shop's `client_id` is refused. And the same the other way round. `clients` checked the same way on `id` |
| Every table protected | same file | Every table in `public` is either on the "not client data" list or has `client_id`, row rules on and forced, and the fill-in trigger |
| Anonymous and no-client users | same file | 0 rows from every client table |
| Owner-only and last-owner rules | `modules/foundation/db/tests/roles.sql` | Each blocked case in "Rules" is blocked with its message |
| Audit log add-only | `modules/foundation/db/tests/audit.sql` | Edits and deletes refused; a role change writes one row |
| Only our side creates a business | `modules/foundation/db/tests/create_client.sql` | Anonymous, owner, office and tech calls are all refused; a service-key call creates the client and an invited owner |
| Create, invite, set password, sign in, reset | known-answer test step 1 (`tests/known_answer/SPEC.md`) | Through the real Supabase API, with the mail catcher |
| No service key in the web app | a check in `tools/` | Finds none |
| Types up to date | `tools/check_types.sh` | Passes |

## Done when

- [ ] All migrations run on a fresh local database (`npx supabase db reset`)
- [ ] All pgTAP tests above pass: "N passed, 0 failed"
- [ ] The seed loads both clients and all 10 users; the data files are in place
- [ ] Creating a business, accepting the owner invite, sign in, sign out and reset work on the
      local stack; there is no public "Create account" page
- [ ] The known-answer test runs end to end with stubs (see `tests/known_answer/SPEC.md`)
- [ ] `module_versions` shows `foundation` `0.1.0`
- [ ] `MODULE.md` describes what was built; `docs/DEPENDENCIES.md` lists the tables and views

## Open questions for Derek

1. **What is "the directory"** in `docs/PLAN.md`? My guess [inference]: the list that tells the
   app which database a client's users sign in to, needed once there are pods and one database
   per team client. With one database for now, Phase 0 would use a single setting instead.
2. **Reject or fix a wrong `client_id`?** This spec rejects it with an error (see Decisions).

## Changes

- 2026-12-01: first draft
- 2026-12-01: only approved accounts (Derek): no public sign-up; `foundation_create_client`
  (our side only) replaces `foundation_sign_up_client`; "Create account" screen removed;
  "Set password" covers invite and reset links
