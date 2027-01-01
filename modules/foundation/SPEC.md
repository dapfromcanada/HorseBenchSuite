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
- Billing, provisioning and paid sign-up: `backoffice`, later. Its create-client script (Phase 0,
  see "Creating a business") is what paid sign-up will run once a business has paid.
- The directory's tables and writer: owned by `backoffice` (see "The directory").
- A public "Create account" page: not built. Added later only with payment first.

## Tables

All in the `public` schema. Times are `timestamptz` (UTC). Money is integer cents plus a currency.

| Table | One row is | Columns (type, rule) | Client data? |
| --- | --- | --- | --- |
| `clients` | One business using HorseBenchSuite | `id` uuid key; `name` text, required; `time_zone` text, required, a real zone name, default `America/Toronto`; `currency` text, 3 capital letters, default `CAD`; `plan_code` → `plans`; `status` `active` / `suspended` / `closed`; `created_at`. **Business details** (filled in during setup, empty until then): `legal_name` text; `street`, `city` text; `province` text, a Canadian province or territory code (`ON`, `AB`, ...); `postal_code` text, Canadian format (`A1A 1A1`); `country` text, default `CA`; `phone` text; `tax_number` text, GST/HST format `123456789RT0001`; `tax_registered` boolean (false = not registered for GST/HST, so no tax number); `setup_done_at` | Yes. It is the client: a user sees only the row where `id` is their client |
| `users` | One person who can sign in | `id` uuid key = the Supabase Auth user; `client_id` → `clients`, required; `full_name` text, required; `email` text, required; `role` → `roles`; `status` `active` / `invited` / `disabled`; `created_at` | Yes |
| `roles` | One role a user can have | `code` text key (`owner`, `office`, `tech`); `name`; `description`. **People see "Admin" for the `owner` code** (Derek, 2026-12-02): `name` is `Admin`, and every word on a screen or in a message says admin. The code stays `owner` and people never see it | No: the same list for everyone, read-only to the app |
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
| `directory_lookup(email)` | anyone, before sign-in | Returns `api_url` and `public_key` for that email's client. An unknown email gets the same kind of answer (a default address), so the lookup never reveals who has an account. **No call limit in Phase 0** (local only, nobody outside can reach it); before going live an Edge Function goes in front of it to limit calls per address (open, logged in `oversight/AUDIT_LOG.md`) |
| `backoffice_directory_write(action, ...)` | `backoffice` code only (service key), **even locally** | **The only thing that ever writes the directory.** Actions: add client, change a client's status or address, add login, remove login. Everything else that needs a directory change (creating a business, inviting a user) calls it. Locally it is an SQL function; once the directory has its own project it becomes that project's endpoint, and nothing that calls it changes |

**Sign-in, step by step:** the user types email and password → the app calls
`directory_lookup(email)` → connects to the returned address → signs in with Supabase Auth
there. Password reset uses the same lookup first. A `suspended`, `closed` or `moving` client: sign-in
stops with "This business's account is not active. Contact HorseBenchSuite."

**In Phase 0** there is one local database, so every row points to the same local address. The
rows are still real, so the fake shops sign in through the lookup like a real client would.

**Two modes (Derek, 2026-12-02): hosted and self-hosted.** The code is free to run yourself, so
the directory is used only when we host. The app's settings file decides:

- **Hosted (no database address in the settings):** every sign-in and reset goes through
  `directory_lookup`, as above.
- **Self-hosted (a database address and public key in the settings):** the app connects straight
  there and never calls the directory. A self-hosted copy has one database and needs no
  directory tables or rows.

The client wall is the same in both: every business is kept apart in its database. The settings
are filled in once at install, never on a screen. A build for our hosting must have the address
empty: a check fails a hosted build that has one, so nobody is ever sent to one fixed database by
mistake.

**Owner: `backoffice`.** The directory is our-side data, not client data, so `backoffice` owns
its tables and its one writer (`modules/backoffice/db/`). It is described here because sign-in
depends on it; `backoffice`'s own SPEC.md will carry it once written.

## Creating a business and inviting people

Sending an invite email needs the Supabase Auth admin tools, which only run on a server with the
service key. A database function can't do it. So each of these is a small program that does
the Auth step, then calls SQL helpers for the database part:

| What | Built as | Where | Steps |
| --- | --- | --- | --- |
| Create a business | **Backoffice Python script** (our side, never in the app; `docs/CONTRACTS.md` §6 exit codes and `--json`) | `modules/backoffice/service/create_client.py` | 1. Auth admin: invite the owner's email. 2. `foundation_create_client_rows(...)`. 3. `backoffice_directory_write`: add the client and the owner's login. **All or nothing:** if any step fails, it undoes the steps already done and exits 2, naming the step |
| Invite a staff member | **Supabase Edge Function** `invite-user` (called by the app with the owner's sign-in) | `modules/foundation/functions/invite-user/` | 1. Check the caller is signed in and an active owner (`foundation_client_is_owner`); otherwise refuse: "Only an admin can invite people." 2. Auth admin: invite the email. 3. `foundation_add_invited_user(...)`. 4. `backoffice_directory_write`: add the login (hosted only). All or nothing, as above |

**Self-hosted: the first business (Derek, 2026-12-02).** A self-hoster makes their business and
first owner by running the same create-client script once on their own computer, in
self-hosted mode: it does steps 1 and 2 and skips step 3 (no directory). It needs their own
database's service key, which they own; the key is read from their environment and never goes
into the app or Git. There is no "create your business" screen in the app in either mode. After
that, inviting staff works the same way, and `invite-user` skips step 4 when the server's
settings say there is no directory. One script, one set of helpers, so a business is always made
the same way.

Edge Functions live in the module's own folder, like its `db/` files. `tools/sync_modules.py`
must copy `modules/<module>/functions/<name>/` to `supabase/functions/<name>/` (overseer's
tooling change, done before slice (b) below).

## Functions offered to other modules

| Name | Inputs | Does | Who will use it |
| --- | --- | --- | --- |
| `foundation_current_client_id()` | none | The signed-in user's client. Empty when nobody is signed in or the user has no `users` row, so row rules match nothing | Every row rule |
| `foundation_protect_table(table)` | a table with a `client_id` column | Turns on row rules for it (read, add, change, delete: own client only, also for the table owner), adds the trigger that fills in `client_id` and blocks changing it | Every module's migration, once per client-data table. **The only way** to set up row rules, so they're the same everywhere |
| `foundation_audit()` | trigger | Writes one `audit_log` row per change | Any module that wants a table audited |
| `foundation_create_client_rows(client_name, time_zone, plan_code, owner_auth_id, owner_email, owner_full_name)` | **our side only** (service key); refused for anyone signed in through the app | SQL helper: creates the `clients` row, the owner's `users` row (`owner`, `invited`) and turns on the core modules. Sends no email (see "Creating a business" above) | `backoffice`'s create-client script |
| `foundation_add_invited_user(client_id, auth_id, email, full_name, role)` | **our side only** (service key) | SQL helper: adds the `users` row (`invited`). Sends no email | The `invite-user` Edge Function |
| `foundation_client_is_owner(auth_id)` | **our side only** (service key) | SQL helper: true if that user is an active owner, with their `client_id` | The `invite-user` Edge Function |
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
| Only our side creates a business | Anyone signed in (any role, any client) or not signed in calls `foundation_create_client_rows` or `backoffice_directory_write` | Refused: "New businesses are set up by HorseBenchSuite." |
| Only our side adds an invited person | Anyone signed in (any role, any client) or not signed in calls `foundation_add_invited_user` | Refused: "Only an admin can add people, by sending an invite." |
| Only an owner invites | A non-owner (or nobody) calls the `invite-user` Edge Function | Refused: "Only an admin can invite people." |
| Creating or inviting is all or nothing | Any step of the create-client script or `invite-user` fails | Every step already done is undone; nothing half-made is left (no client without an owner, no login without a user) |
| Only an owner changes roles, user status or client settings | An `office` or `tech` user tries it | "Only an admin can change this." |
| A client always has at least one active owner | Removing or disabling the last owner, **our side included** | "This business needs at least one admin." |
| Only our side changes a business's plan or account status | Anyone using the app, owners too, changes `clients.plan_code`, `status`, `id` or `created_at` | "Only HorseBenchSuite can change this." |
| A sign-in email changes only on our side | Anyone using the app changes `users.email`, `id` or `created_at` (it must keep matching Supabase Auth and the directory) | "Only HorseBenchSuite can change this." |
| No side door for the sign-in email (Derek, 2026-12-02; outside audit A1) | Anyone signed in, any role, asks Supabase Auth to change their own email (`auth.updateUser({ email })`) | Refused, and nothing is left pending: the sign-in email, `users.email` and the directory never change. A change made by our side (service key, Auth admin) still works and keeps all three in step |
| People join only by invite | Anyone using the app adds a `users` row directly | "New people are added with an invite." |
| Anyone may change their own name; only owners change other people | A non-owner changes another person's row, or anyone's role or status | "Only an admin can change this." |
| A disabled user can't sign in or read | Disabled user's session | Signed out: "This account is turned off. Ask your admin." |
| The audit log is add-only | Any edit or delete of an `audit_log` row, **our side included**; any row added through the app | "The audit log can't be changed." / "The audit log is written by the database only." |
| Business details are real values | A province that isn't a Canadian code, a postal code not in `A1A 1A1` form, a tax number not in `123456789RT0001` form, or `tax_registered` true with no tax number | "Province must be a Canadian province or territory." / "Postal code looks like A1A 1A1." / "GST/HST number looks like 123456789RT0001." / "Enter your GST/HST number, or tick 'Not registered for GST/HST'." |
| Only our side turns modules on or off | Anyone using the app calls `foundation_turn_module_on`/`_off` or writes `client_modules` | Refused: "Add-ons are turned on by HorseBenchSuite. Ask us to add it." |
| A module needs its required modules | Turning on `manufacturing` while `inventory` is off | Refused: "Turn on Parts first." |
| Core modules stay on | Turning off a core module | Refused: "Core modules can't be turned off." |
| A module that's off does no new work | A module's function called for a business that has it off | Refused: "<Module name> isn't turned on for your business." |
| Turning off deletes nothing | Turning a module off | All its rows stay; turning it back on shows them again |
| Only migrations add setup steps | Anyone using the app calls `foundation_register_setup_step` or writes `setup_steps` | Refused |
| Every client-data table is protected | A table in `public` with no `client_id`, or without row rules on, that isn't on the "not client data" list (`roles`, `plans`, `module_versions`, `modules`, `setup_steps`) | Isolation test fails, naming the table |
| Nobody using the app reads or changes the directory directly | Any signed-in or anonymous read or write of `directory.*` | Refused |
| The directory never holds an admin key | A `public_key` value whose key role is anything but the public "anon" role | Refused when saved; test fails, naming the client |
| The lookup never reveals who has an account | Lookup of an unknown email | Same shape of answer as a known one, no error |
| Sign-in only for active clients | Sign-in for a `suspended`, `closed` or `moving` client | "This business's account is not active. Contact HorseBenchSuite." |
| A business that isn't active is locked out at the wall (Derek, 2026-12-02; outside audit A4) | Anyone in a business whose `clients.status` isn't `active` reads or writes anything, in either mode, including someone already signed in when it was suspended | The wall gives them no client, so every client table shows 0 rows and every write is refused. The app signs them out with "This business's account is not active. Contact HorseBenchSuite." (not the "turned off" message, so the app needs a way to tell the two apart: finding #24). Nothing is deleted: setting the business back to `active` gives everything back at once. Our side is not locked out |
| The web app never holds the service key | `service_role` key anywhere in `apps/` or `modules/*/ui/` | Check fails, naming the file |

## Screens (in the app shell, `apps/web/`)

All are **Form** layout (`GUI_Standards.md` §3). No screen says who has an account.

| Screen | Must do |
| --- | --- |
| Sign in | Email, password, "Sign in". Wrong email or password: "Email or password is wrong." Link to "Forgot password?" No "Create account" link |
| Forgot password | Email, "Send reset link". Always says: "If that email has an account, we sent a reset link." |
| Set password | From an invite email or a reset email. New password twice (10 characters or more), "Save password". Then signed in. Reset link older than 1 hour: "This link has expired. Ask for a new one." Invite link expired: "This invite has expired. Ask your admin to send a new one." |
| Menu | Built after sign-in from `foundation_my_modules()`: one item per module that's on, nothing for modules that are off. Never a fixed list in the app. Foundation itself gets no menu item: it is the behind-the-scenes part, and its Business details screen is reached from the Setup list |
| Home (placeholder) | After sign-in: business name, your name, your role, "Sign out". While setup isn't finished, an owner sees "Finish setting up" with a link to the setup list; others see "Your admin is still setting up the business." Real dashboard later |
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
| A business that isn't active is locked out | the isolation tests (pgTAP), plus a Playwright test for the message | A Grand River user reads their rows; set Grand River `suspended`: the same user reads 0 rows and every write is refused, and the other client is unaffected; set it `active` again: the rows are all back. Same for `closed`. In the app, a suspended business's user sees "This business's account is not active. Contact HorseBenchSuite." |
| Owner-only and last-owner rules | `modules/foundation/db/tests/roles.sql` | Each blocked case in "Rules" is blocked with its message |
| Setup step | `modules/foundation/db/tests/setup.sql` | A brand-new client's `foundation_setup_status()` says "not done" and lists every missing field; Grand River's and Other Shop's say "done". Each bad value in "Rules" is refused with its message; "registered" with no number is refused. Only an owner can save business details. `foundation_register_setup_step` and writes to `setup_steps` are refused for app users. `foundation_setup_overview()` lists foundation first and won't let a step start before its `after` steps are done |
| Modules per business | `modules/foundation/db/tests/modules.sql` | Grand River's `foundation_my_modules()` lists the six core modules plus inventory and reports; Other Shop's lists the core ones only. App users can't turn modules on or off. Turning on a module whose `requires` are off is refused, naming them. Core modules can't be turned off. A turned-off module's rows are still there after turning it back on. `foundation_module_is_on` is false for an add-on that's off |
| Audit log add-only | `modules/foundation/db/tests/audit.sql` | Edits and deletes refused; a role change writes one row |
| Only our side creates a business | `modules/foundation/db/tests/create_client.sql` | Anonymous, owner, office and tech calls to `foundation_create_client_rows` and `foundation_add_invited_user` are all refused; a service-key call creates the client, an invited owner and the core modules |
| No side door for the sign-in email | a test through the real Supabase Auth API on the local stack (foundation's choice of where), **written first and seen to fail** | An owner, an office user and a tech each call `auth.updateUser({ email })`: refused, and afterwards Auth shows no pending change and the old email still signs in. Our side's Auth admin change still works |
| Create-client script | `modules/backoffice/service/tests/` (Python) | Creates a business end to end on the local stack; made to fail at each step in turn, it leaves nothing behind and exits 2 naming the step |
| `invite-user` Edge Function | `modules/foundation/functions/invite-user/` tests | An owner's invite works; an office user, a tech and nobody are refused with "Only an admin can invite people."; a failure at each step leaves nothing behind |
| Directory locked down | `modules/backoffice/db/tests/directory.sql` | Anonymous and signed-in users can't read or change `directory.*`; a non-public key is refused; a lookup of a known and an unknown email give the same shape of answer; creating a business and inviting a user add their login rows |
| Create, invite, set password, sign in, reset | known-answer test step 1 (`tests/known_answer/SPEC.md`) | Through the real Supabase API and the directory lookup, with the mail catcher |
| No service key in the web app | a check in `tools/` | Finds none |
| Hosted and self-hosted sign-in | Playwright, `apps/web/tests/` | With no address in the settings, sign-in calls `directory_lookup` first; with an address, it connects straight there and never calls the lookup; a hosted build with an address set fails the check |
| Types up to date | `tools/check_types.sh` | Passes |

## Build order

Built in five slices. **Each slice ends with: all tests pass ("N passed, 0 failed"), a commit,
and `oversight/STATUS.md` updated.** A slice doesn't start until the one before it is done.

Who builds what: **foundation session** = folder `.agent-copies\foundation\` with marker
`foundation`; **backoffice session** = `.agent-copies\backoffice\` with marker `backoffice`;
**shell session** = `.agent-copies\shell\` with no marker, for the files the overseer owns (`apps/web/`, `supabase/seed/`,
`tests/known_answer/`, `tools/`). The overseer (this repo's root session) checks each slice and
doesn't build.

| Slice | What | Who | Done when |
| --- | --- | --- | --- |
| Before (a) | `npx supabase init` and `start` on the local stack; Docker running | shell session | `npx supabase status` shows the local stack running |
| **(a)** | `foundation_current_client_id`, `foundation_protect_table`, the fill-in trigger; `clients`, `users`, `roles`, `plans`, `module_versions`, `audit_log`; the isolation, roles and audit tests | foundation session | pgTAP passes, including the isolation test |
| (a), second half | The seed: both fake shops' clients and 10 users (auth users locally), business details, data files for the rest | shell session | `npx supabase db reset` loads it; the isolation test runs on it |
| **(b)** | App shell (Vite, React, Tailwind, shadcn/ui), Sign in, Forgot password, Set password, Home placeholder, signing in straight to the local database | shell session | A seeded user signs in, out and resets a password with the mail catcher; screenshot tests pass |
| (b), tooling | `tools/sync_modules.py` also copies `modules/<m>/functions/` to `supabase/functions/` | shell session | Its own tests pass |
| **(c)** | The directory: tables, `backoffice_directory_write`, `directory_lookup` (no call limit yet) | backoffice session | `directory.sql` passes |
| (c), continued | Create-client script; `foundation_create_client_rows`, `foundation_add_invited_user`, `foundation_client_is_owner`; `invite-user` Edge Function; sign-in switched to go through `directory_lookup` | backoffice session (script), foundation session (helpers, Edge Function), shell session (sign-in) | Their tests pass, including "all or nothing" |
| **(d)** | `modules`, `client_modules`, `setup_steps` and their functions; "Business details" screen (foundation); Menu and Setup list (shell) | foundation session, then shell session | `modules.sql` and `setup.sql` pass; the menu comes from `foundation_my_modules()` |
| **(e)** | The known-answer runner (`tests/known_answer/`) with steps 1, 2, 9 real and the rest stubs | shell session | It exits 1 with only the expected stub warnings; the checks in its SPEC pass |

## Menu per person (approved by Derek 2026-12-10)

Derek, 2026-12-10: an admin chooses what each person sees in the menu, starting from their
role's defaults. Example: someone building machines on the shop floor doesn't need service
reports.

**The menu is tidiness, not a lock.** Hiding an item never gives or takes away data; the
database rules still decide what a person can see (a tech gets no invoices even if Money were
shown). The one data switch is inventory's "Techs can see part prices".

**Role defaults** (fixed; the same in every business for now):

| Module | Admin | Office | Tech |
| --- | --- | --- | --- |
| Customers, Jobs, People, Scheduling, Parts | shown, always | shown | shown |
| Money | shown, always | shown | not offered (the database shows a tech no invoices) |
| A module not built yet (Reports today) | hidden for everyone until built | | |

- **An admin's own menu can't be changed**: always everything that's on and built, so no admin
  can lock themselves out.
- **Per person**: the admin turns items on or off for one office person or tech; "Back to role
  defaults" clears their choices. A module that's off for the business never shows, whatever
  the choice.
- **Table** `person_menu` (foundation's): `client_id`, `user_id`, `module_code`, `shown` bool,
  `unique (client_id, user_id, module_code)`; only differences from the role default are
  stored; client data, `foundation_protect_table`, audited.
- **Functions**: `foundation_my_modules()` gains `in_menu` bool for the signed-in person (role
  default, then their choice, then "not built" and "off" hide it). New
  `foundation_set_person_menu(user_id, module_code, shown)` and
  `foundation_reset_person_menu(user_id)`, admin only, same business only.
  `foundation_person_menu(user_id)` lists each module with its default and choice, for the admin
  screen.
- **Where the admin sets it**: a "Menu" section on people's Person page (people's screen,
  foundation's functions): one checkbox per module, the role default marked, "Back to role
  defaults". Admins' and Money-for-tech rows shown but not changeable, with the reason.
- **The menu** (shell): built only from `in_menu`; shell's named Money-for-tech exception is
  replaced by the role default.

| Rule | Blocked case | Message |
| --- | --- | --- |
| Only an admin sets someone's menu | Office or tech calls the set or reset function | "Only an admin can change this." |
| An admin's menu stays whole | Setting a choice for an admin | "An admin always sees everything." |
| Money isn't offered to a tech | Showing Money for a tech | "Money is only for the office." |
| Same business only | A person or module from another business | "That person isn't in this business." |

| Test | File | Passes when |
| --- | --- | --- |
| Menu per person | `modules/foundation/db/tests/person_menu.sql` | Defaults per role; a choice changes only that person's `in_menu`; reset clears it; off or unbuilt modules never shown; the four refusals; Other Shop can't read or set Grand River's |
| Menu on screen | `apps/web/tests/` (shell) | Admin hides Scheduling for Tom: Tom's menu has no Scheduling, his schedule data still loads where linked; back to defaults: it returns. Reports in no one's menu |

## One "is this person office?" check (added 2026-12-10, Derek, outside audit B7)

Six modules each wrote their own `role in ('owner', 'office')`. A new role added to one and not
the others would make one module say a wrong OK. So:

- `foundation_caller_is_office()` returns true when the signed-in person is an active admin
  (`owner`) or office person in their business, false otherwise (techs, anonymous, inactive,
  the service key). `foundation_caller_is_admin()` the same for admins only, if a module needs it.
- Every module's row rules and functions use these instead of their own role list. Foundation
  builds them first; each module then switches over in its own commit, with its tests unchanged
  and passing.

| Test | File | Passes when |
| --- | --- | --- |
| Office check | `modules/foundation/db/tests/roles.sql` | Dana (admin) and Priya (office) true; Tom (tech), anonymous, an inactive person and the service key false |
| No private copies | `tools/` check (overseer) | No migration after the switch contains `role in ('owner'` outside foundation |


## A person approves: one "is this a person?" check (added 2026-12-12, Derek, outside audit C2)

Contract §5: agents propose; people approve anything touching money, customers, schedules or
certifications. Until now only approving an invoice checked for a person. Derek, 2026-12-12:
**every** change to money, customers, schedules and certifications needs a real person, checked
in the database.

| Name | Returns | Rule |
| --- | --- | --- |
| `foundation_caller_is_person()` | boolean | True only for a signed-in person (`authenticated`, a user id) whose token does **not** carry the agent mark (`hbs_agent: true`, top level or in `app_metadata`). False for agents, anonymous callers and our side. Same test as money's `money_caller_is_person()`, which then calls this one |

Each module requires it in every function and row rule that changes:

| Module | Changes that need a person |
| --- | --- |
| money | every change: settings, draft, lines, approve, void, payments |
| customers | add, change, archive, delete, import customers, sites and contacts |
| scheduling | assign, unassign, cancel, recall |
| jobs | create, change, cancel, mark scheduled, unscheduled or done |
| people | add, change or remove certifications and certification kinds, and the "We don't track certifications" choice |
| inventory | changes to cost and sell prices and the "techs see prices" switch (money) |

An agent that tries gets: "A person has to do this. The suggestion was saved for review." (until
Phase 4 has a suggestions list, the first sentence alone: "A person has to do this.").
Reading stays allowed; agents never see what the person couldn't (Phase 4 rule).

Tests: each module adds, for each change above, one test as Priya with the agent mark (refused,
with the message) and one as Priya without it (allowed). Foundation tests the function itself:
person, agent mark at top level, agent mark in `app_metadata`, anonymous, our side.

## Done when

- [ ] All migrations run on a fresh local database (`npx supabase db reset`)
- [ ] All pgTAP tests above pass: "N passed, 0 failed"
- [ ] The seed loads both clients (with business details, setup done), all 10 users and both
      directory rows; the data files are in place
- [ ] Every module is registered in `modules`; each business's menu comes from
      `foundation_my_modules()`, with no fixed list in the app
- [ ] Foundation's setup step is registered in `setup_steps`; the owner of a new business is
      sent to "Business details" and can finish it
- [ ] Hosted mode: every sign-in goes through `directory_lookup`; self-hosted mode (an address in
      the settings) connects straight there and never calls the directory; both tested
- [ ] A hosted build has no database address built in except the directory's own
- [ ] Self-hosted mode: the create-client script makes a business and owner with no directory
      step, and `invite-user` skips the directory; both tested on the local stack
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
- 2026-12-01: review changes (Derek's OK): creating a business is a backoffice Python script and
  inviting is the `invite-user` Edge Function, each calling SQL helpers, all or nothing; the
  directory is owned by `backoffice` and written only by `backoffice_directory_write`, even
  locally; no lookup call limit in Phase 0 (open, logged); build order in five slices
- 2026-12-01: agent folders moved inside the main folder, `.agent-copies\<name>\` (Derek)
- 2026-12-01: rules the foundation agent added in slice (a), accepted by Derek: owners can't
  change their plan or account status; sign-in emails change only on our side; people join only
  by invite; anyone may change their own name, only owners change others; the audit log and the
  last-owner rule also bind our side
- 2026-12-02: two modes (Derek): self-hosting is allowed, so the directory is used only when we host. An address in the app's settings means self-hosted: sign in straight there, no directory. A hosted build must have no address set (checked)
- 2026-12-02: self-hosted first business (Derek): the self-hoster runs the same create-client
  script once in self-hosted mode (no directory step), with their own service key from their
  environment; no in-app "create business" screen; `invite-user` skips the directory when there
  is none
- 2026-12-02: "Owner" becomes "Admin" in every word people see (Derek): role name, screens and
  messages ("Only an admin can change this.", "This business needs at least one admin.", "Ask
  your admin."). The role code stays `owner`; nothing in the database is renamed
- 2026-12-02: no side door for the sign-in email (Derek; outside audit A1): a signed-in person's
  own change-email request to Supabase Auth is refused and leaves nothing pending; only our side
  changes a sign-in email. Test written first
- 2026-12-02: a business that isn't active is locked out at the wall (Derek; outside audit A4),
  in both modes and for people already signed in; data kept; the app shows the "not active"
  message, not the "turned off" one
- 2026-12-03: matching what backoffice built (merged with Derek's OK): the directory test lives in
  `modules/backoffice/db/tests/directory.sql`; the writer also has `remove_client` (for the
  create-client undo) and `set_default` (the unknown-email address, kept in the database, not Git)
- 2026-12-04: matching what shell built (merged with Derek's OK): `moving` stops sign-in like
  `suspended` and `closed` (the rules table already said so); Forgot password for a business
  that isn't active sends no email and shows the usual words, so it reveals nothing
- 2026-12-05: no "Foundation" menu item (Derek): it isn't something a shop works in, and on a
  phone it took one of the four bottom spots. Foundation stays on for every business; only its
  menu item goes
- 2026-12-09: the shop-facing name of `inventory` is "Parts" (Derek, docs/DECISIONS.md 2026-12-09), so the required-module message reads "Turn on Parts first." The module code stays `inventory`.
- 2026-12-10: "Menu per person" drafted (overseer) from Derek's decision: admin sets each person's menu, starting from role defaults. Waiting for Derek's OK.
- 2026-12-10: "Menu per person" approved by Derek.
- 2026-12-10: one shared office check, `foundation_caller_is_office()` (Derek, outside audit B7).
- 2026-12-12: one "is this a person?" check, `foundation_caller_is_person()`, required for every money, customer, schedule and certification change (Derek, outside audit C2).
- 2026-12-12: a tech reads only their own person record (email, phone) and their own menu choices (`foundation_person_menu` rows) in the database too, not just on screen; office and admin still see everyone (Derek, outside audit C3: "Yes, own only"). Tested as Tom: other people's rows are 0.
- 2026-12-17: the people row of "A person approves" also covers the "We don't track certifications" choice (Derek).
- 2026-12-27: `foundation_add_invited_user` refuses with its own sentence, "Only an admin can add people, by sending an invite." (explore-phase5 #22; wording, approved by the overseer under Derek's wording rule).


## Phase 5, slice 5.1: roles and switches (approved by Derek 2026-12-19)

Full draft as approved: `oversight/SPEC_DRAFT_5_1_roles_switches.md`. Foundation builds step 1.

### Goal, in one sentence

Each person keeps a basic role (admin, office, tech), and an admin can turn single permissions on
or off for one person, so a tech can buy parts or an office person can be kept out of billing,
without changing what anyone else can do.

### The promise that keeps this safe

**With nobody's switches touched, everyone can do exactly what they can today.** The built-in
defaults copy today's rules, so every existing test passes unchanged. Only a switch an admin
flips changes anything.

### The permission list (fixed; an unknown name is an error, never a yes)

| Permission | What it lets a person do | Admin | Office | Tech |
| --- | --- | --- | --- | --- |
| `customers` | Add and change customers, sites, equipment; import | on | on | off |
| `jobs` | Add and change jobs and job types; mark someone else's job done | on | on | off |
| `schedule` | Assign people, move and recall work | on | on | off |
| `stock` | Receive stock, count stock, put parts on any job | on | on | off |
| `billing` | Invoices and payments: make, approve, void, record paid | on | on | off |
| `certifications` | See and record other people's certifications (never your own: unchanged; seeing them needs it since 2026-12-24, Derek's D5 answer, label reworded by the overseer) | on | on | off |
| `see_others_time` | Read other people's time entries | on | on | off |
| `see_sale_prices` | See part sale prices | on | on | shop setting (today's "Techs can see part prices") |
| `see_cost` | See part cost | on | on | off |
| `ai_approve` | Approve or skip AI suggestions | on | on | off |

Later slices add their own permissions the same way: `plan_work_orders` and `see_all_work_orders`
(5.2), `own_parts` (5.3), `quotes` and `approve_quotes` (5.5), `buy` (5.7), `manuals` (6.1: Add and
archive manuals; on for admin and office, off for techs).

**Stays admin only, never a switch:** roles, switches, inviting and turning people off, the
menu for others, money and AI settings, AI usage for everyone. An admin always has every
permission, so a shop can never lock itself out.

### Three layers, first match wins

1. **The person's switch:** on, off, or "use the default".
2. **The shop's default for the role:** an admin may change it, for example "techs see sale prices".
3. **The built-in default:** the table above.

### Database (foundation)

- `foundation_permissions`: the fixed list (code, plain label, built-in office and tech defaults). A read-only view over a fixed list, changed by migration only (2026-12-19: a view, not a table, so the isolation test stays unchanged). The on/off column is `is_on`.
- `client_role_permissions` (client_id, role, permission, on): shop defaults.
- `person_permissions` (client_id, user_id, permission, on): one person's switches.
- `foundation_caller_can(permission)`: true or false for the signed-in person. It's false for a tech without it, for anyone inactive or in an inactive business, for nobody signed in, and for the service key. An unknown permission name raises an error.
- `foundation_set_person_permission(user_id, permission, on or null)` and `foundation_set_role_permission(role, permission, on or null)`: admin only, own business only. Each change goes in the audit log with who and when.
- Both new tables join the isolation test.
- `foundation_caller_is_office()` keeps working until every module has switched over.

**Then each module switches over in its own commit, as in B7:** its "is office?" wrapper (`customers_require_changer`, the jobs, scheduling, inventory, money and people office checks, and ai's approve check) asks `foundation_caller_can('<permission>')` instead. Its old tests stay unchanged and passing, and new tests run both ways. Inventory's "Techs can see part prices" setting becomes the shop default for `see_sale_prices`, with the same value.

### Tests: how "done" is checked

| Test | Passes when |
| --- | --- |
| Defaults copy today | With no switches set, every existing pgTAP, Playwright, probe and known-answer test passes unchanged |
| Each permission both ways, in each module | A tech with the permission on is allowed; an office person with it off is refused, at the database, with a plain sentence |
| First match wins | A person's switch beats the shop default, which beats the built-in default |
| Admin always | An admin is allowed every permission, whatever the switches say; an admin can't switch off their own admin |
| Refusals | An unknown permission name errors; inactive people, nobody signed in and the service key get false |
| Only admins switch | Office and tech can't set switches or shop defaults; every change has an audit row |
| Client wall | Other Shop's admin can't read or set Grand River's switches; isolation covers both new tables |
| Invite limit | One under the limit is allowed; at the limit it's refused |
| No private copies | The overseer's check finds no module asking for a role or `is_office` where a permission belongs |
| Screens | Permissions tab, Settings Permissions and Invite in light and dark, desktop, tablet and phone; screenshots approved |

The Settings, Permissions screen is foundation's, on a shell route. Version: foundation 0.x minor bump.

## Slice 5.4: outside and client work, vendors, permits, documents, waits-for, warnings (Derek approved 2026-12-21)

The full spec is `oversight/SPEC_DRAFT_5_4_planning.md`, approved by Derek on 2026-12-21
("Approve 5.4"). It is part of this SPEC. This module's parts:
- foundation adds the `vendors` permission to the fixed list (admin on, office on, tech off), with its plain label, and the both-ways tests. Minor version bump.

## Slice 5.5: quotes and change orders (Derek approved 2026-12-21)

The full spec is `oversight/SPEC_DRAFT_5_5_quotes.md`, approved by Derek on 2026-12-21
("Approve 5.5"), with the suggested small points. It is part of this SPEC. This module's parts:
- foundation adds the `quotes` permission ("Write quotes and change orders": admin on, office on, tech off) and `approve_quotes` ("Approve quotes to send": admin on, office off, tech off) to the fixed list, with the both-ways tests. Minor version bump.

## Slice 5.7: the to-buy list (Derek approved 2026-12-23)

The full spec is `oversight/SPEC_DRAFT_5_7_to_buy.md`, approved by Derek on 2026-12-23
("Approve 5.7"), with the suggested small points. It is part of this SPEC. This module's parts:
- foundation adds the permission `buy` ("Order and receive parts on the to-buy list") to the fixed list: admin always, office on, tech off. Patch version bump.

## Slice 5.9: techs see names (Derek approved 2026-12-23)

The full spec is `oversight/SPEC_DRAFT_5_9_names_and_overlap.md`, approved by Derek on 2026-12-23 ("Approve all three"), with the suggested small points. It is part of this SPEC. This module's parts:
- foundation offers `foundation_person_name_v1` (user_id, full_name, own shop only), in the isolation test and the every-view check; `own_only.sql` stays as it is.

## Slice 5.10: over the limit, Cancel invite (Derek approved 2026-12-23)

The full spec is `oversight/SPEC_DRAFT_5_10_people_screens.md`, approved by Derek on 2026-12-23 ("Approve all three"), with the suggested small points. It is part of this SPEC. This module's parts:
- invite and Turn back on past the plan's limit are saved and write a `foundation_plan_overages` row (our side only); Cancel invite for an admin while the person is invited and never signed in; invite-user changes to match.

## Slice 6.2: a scan station's one write (overseer 2026-12-31, under Derek's go-ahead; follows the stations SPEC constraint Derek decided)

The wall (`foundation_client_id_guard`) refuses rows from the web when nobody is signed in. One narrow exception, for `stations_scan` only. After that function has checked the device key (the hash matches, the key isn't revoked) and the rate limit, it names the key's shop through a foundation function that nobody on the web can call. The guard then accepts a row only if all of these hold:
1. nobody is signed in (a signed-in person's own shop always wins);
2. the row is for exactly the named shop;
3. it is a new row in `scans` (no other table, no update, no delete);
4. it is written by our own database function, not by the caller;
5. the shop was named only after the key and the rate limit were checked;
6. the naming lasts for that one call only.
Tests first: each of the six broken on its own is refused, and a forged `client_id` is refused. Migration and version 0.17.0.
