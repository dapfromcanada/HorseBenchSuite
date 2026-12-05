# DEPENDENCIES.md: who owns what, who reads what

Read this before changing any table or view. If your change touches a row in the "Read by"
column, the modules named there must be checked, or a request opened, before you commit.

Keep it current: a commit that adds a table, a view or a new reader updates this file.

## Modules

| Module | What it covers |
| --- | --- |
| foundation | Clients, users, roles, plans, module versions, modules turned on, setup steps, audit log |
| customers | Customers, sites, contacts, customer assets |
| people | Staff, training matrix, certifications, timesheets |
| scheduling | Calendar, assignments, recalls |
| jobs | Generic jobs, job types, templates, forms, photos, field check-out and check-in |
| inventory | Items, stock by location, allocations, returns, purchase orders, suppliers |
| money | Quotes, invoices, payments, accounting sync |
| reports | Dashboards, AI reports, saved views |
| ai | AI proxy, metering, agents, agent log |
| manuals | Manuals, chunks, AI search and chat |
| stations | Devices, device keys, scan records, machine cycles |
| manufacturing | Bills of materials, routings, production orders, lots and serials, quality |
| backoffice | The directory, provisioning (create-client script), update rollout, billing (our side, not client data) |

## Tables

| Table | Owner | Read by (through which view) |
| --- | --- | --- |
| clients | foundation | all (`foundation_client_v1`); business details: `money`, `reports` (`foundation_business_v1`); the app shell reads its own row directly (name, status); foundation's Business details screen writes the details; `tests/known_answer/run.py` (steps 1, 2 and 9, signed in, through the row rules; step 1 saves details the screen's way) |
| users | foundation | all (`foundation_user_v1`); row rules call `foundation_current_client_id()` |
| roles | foundation | all (read-only, same for everyone) |
| plans | foundation | backoffice (create-client script checks the plan code; billing, later); read-only to the app |
| module_versions | foundation | backoffice |
| audit_log | foundation | owners of each business (own rows only); written only by `foundation_audit()` |
| modules, client_modules | foundation | all modules (each updates its row with `foundation_register_module`; checks `foundation_module_is_on`); the app shell (`foundation_my_modules()`); backoffice (turns add-ons on and off with `foundation_turn_module_on/_off`); the seed (fake shops' modules, through `foundation_turn_module_on`); `tools/check_seed.py` (reads `modules`, `client_modules` with the local service key) |
| setup_steps | foundation | all modules add their row through `foundation_register_setup_step`; the app shell reads it through `foundation_setup_overview()` |
| directory.clients, directory.logins, directory.default_address | backoffice | nobody directly (no app role, not even service_role); written only by `backoffice_directory_write`; the app reads only through `directory_lookup`. Hosted only: a self-hosted copy has the empty schema and never calls it |
| directory.hash_key | backoffice | nobody: read only inside the directory's own functions |
| certification_kinds, person_certifications | people | scheduling, jobs (planned) through `people_certification_v1`, `people_certification_kind_v1` and `people_missing_certifications`; people's own screens directly |
| people_settings | people | `people_setup_status()` (the setup list); people's Certifications screen |
| customers, customer_sites, customer_equipment | customers | jobs, money, reports, scheduling (`customers_customer_v1`, `customers_site_v1`, `customers_equipment_v1`); jobs' rows point at them by id (foreign keys), which blocks deleting them; customers' own screens read and write them directly (row rules); `tools/check_seed.py` and the seed (shell) load `supabase/seed/data/customers.json` |
| _add tables as they are created_ | | |

## Views

| View | Owner | Columns promised | Used by |
| --- | --- | --- | --- |
| `foundation_client_v1` | foundation | `id`, `name`, `time_zone`, `currency`, `status` (the signed-in person's business only) | all modules |
| `foundation_business_v1` | foundation | `legal_name`, `street`, `city`, `province`, `postal_code`, `country`, `phone`, `tax_number`, `tax_registered` (own business only) | `money` (invoices, tax rates), `reports` |
| `foundation_user_v1` | foundation | `id`, `client_id`, `full_name`, `email`, `role`, `status` (own business's people only) | all modules |
| `people_certification_v1` | people | `user_id`, `kind_id`, `kind_name`, `issued_on`, `expires_on`, `archived` (own business only) | `jobs` (who can do a job type), `scheduling` (the "who can do this job" picker), `reports` (planned) |
| `people_certification_kind_v1` | people | `id`, `name`, `archived` (own business only) | `jobs` (a job type's required certifications, planned) |
| `customers_customer_v1` | customers | `id`, `name`, `contact_name`, `phone`, `email`, `archived` (own business only) | `jobs`, `money`, `reports` |
| `customers_site_v1` | customers | `id`, `customer_id`, `name`, `street`, `city`, `province`, `postal_code`, `archived` | `jobs`, `scheduling`, `money` |
| `customers_equipment_v1` | customers | `id`, `site_id`, `customer_id`, `name`, `make`, `model`, `serial`, `archived` | `jobs` |
| _add views as they are created_ | | | |

## Database functions other modules may call

| Function | Owner | What it does | Called by |
| --- | --- | --- | --- |
| `foundation_current_client_id()` | foundation | The signed-in user's client (empty if none or disabled) | every row rule |
| `foundation_protect_table(table)` | foundation | Row rules on and forced, fill-in trigger, no TRUNCATE for app roles | every module's migration, once per client-data table |
| `foundation_audit()` | foundation | Trigger: one `audit_log` row per change | any module that wants a table audited |
| `foundation_create_client_rows(client_name, time_zone, plan_code, owner_auth_id, owner_email, owner_full_name)` | foundation | Our side only: new business + invited owner + the core modules on, returns client id | backoffice create-client script |
| `foundation_undo_create_client(client_id)` | foundation | Our side only: undo a just-created business | backoffice create-client script |
| `foundation_is_time_zone(zone)` | foundation | true if Postgres knows the time zone name | backoffice create-client script (checks the input before anything is made) |
| `foundation_add_invited_user(client_id, auth_id, email, full_name, role)` | foundation | Our side only: add an invited person | foundation `invite-user` Edge Function |
| `foundation_undo_invited_user(auth_id)` | foundation | Our side only: undo a just-added invite | foundation `invite-user` Edge Function |
| `foundation_my_status()` | foundation | The signed-in person: `active`, `disabled`, `client_not_active` (or null) | the app shell (`apps/web/src/lib/session.tsx`), after every sign-in and reload, both modes: `disabled` and `client_not_active` sign out with their messages |
| `foundation_my_modules()` | foundation | Modules on for the signed-in person's business (core always): `code`, `name`, `core` | the app shell (`apps/web/src/lib/session.tsx`, after sign-in): the menu (`src/components/app/menu.ts`: one item per row, its `name` and order; no fixed list) and each module's page `/m/<code>` |
| `foundation_module_is_on(module)` | foundation | true/false for the signed-in person's business | every module's database functions, before new work |
| `foundation_turn_module_on(client_id, module)` / `foundation_turn_module_off(client_id, module)` | foundation | Our side only: turn an add-on on (checks `requires`) or off (data kept; core refused) | backoffice (later); the seed; tests |
| `foundation_register_module(code, name, core, requires)` | foundation | Migrations only: add or update a module's row | every module's first migration |
| `foundation_register_setup_step(module, title, required, after, screen, add_on)` | foundation | Migrations only: add or update a module's setup step | every module's migration (CONTRACTS §9) |
| `foundation_setup_status()` | foundation | Foundation's own check: (`done`, `missing`) | `foundation_setup_overview()`; the setup list; `tests/known_answer/run.py` step 1 (as the new owner, before and after saving business details) |
| `foundation_setup_overview()` | foundation | The setup list in order, each step with its `<module>_setup_status()` and `can_start` | the app shell (`session.tsx`, after sign-in and after each Business details save): Home's "Finish setting up" (any required step not `done`) and the Setup list (`src/pages/SetupList.tsx`) |
| `foundation_client_is_owner(auth_id)` | foundation | Our side only: (is active owner, client id) | foundation `invite-user` Edge Function |
| `people_missing_certifications(user_id, kind_ids, on_day)` | people | One row per problem (`kind_id`, `kind_name`, `problem` missing/expired/not_yet_valid/archived/not_active, `expires_on`) for that person on the day of the work; no rows = certified. Refused with no one signed in or a null day | `scheduling` (every assign and reschedule), `jobs` (before done, later check-out), planned |
| `people_setup_status()` | people | People's setup check: (`done`, `missing`) | `foundation_setup_overview()` |
| `backoffice_directory_write(action, args jsonb)` | backoffice | Our side only (service_role): the one directory writer; actions in `modules/backoffice/MODULE.md` | backoffice create-client script (hosted mode); foundation `invite-user` (hosted only); `tools/set_local_directory.py` after each local `db reset` (default address, fake shops; holds the local public key, so never in the seed or Git); `tests/known_answer/run.py` step 1 calls it signed in as Grand River's owner, to prove the app is refused |
| Edge Function `invite-user` (`POST /functions/v1/invite-user`, `{email, full_name, role}`) | foundation | An active admin invites a person to their own business: Auth invite → `foundation_add_invited_user` → hosted only `backoffice_directory_write('add_login')`, all or nothing. Settings `HBS_MODE`, `HBS_APP_URL` (answers in `modules/foundation/MODULE.md`) | the app shell's invite screen (planned), with the signed-in admin's token |
| `directory_lookup(email)` | backoffice | Anyone: (api_url, public_key, status) for the email's business, or the default address | the app shell (hosted mode only): Sign in, Forgot password, every reload (the saved session's email) and every invite or reset link (the email in the link's token); `tools/check_seed.py`; `tests/known_answer/run.py` (before every sign-in, as the app does) |
| `customers_check_place(customer_id, site_id, equipment_id)` | customers | Nothing when they fit together, are the caller's business's and aren't archived; otherwise refuses with the spec's message ("That site isn't one of this customer's.", "That equipment isn't at this site.", "X is archived. Bring it back first.", "This record belongs to another business.", "Choose a customer." / "Choose a site.") | jobs (every job create and change) |
| `customers_setup_status()` | customers | (`done`, `missing`) for the signed-in business: an active customer with an active site | `foundation_setup_overview()` |
| `customers_add_customer(...)`, `customers_delete(what, id)`, `customers_import(rows, save)`, `customers_import_equipment(rows, save)` | customers | A new customer with its first site; delete with no job history; the CSV imports (preview, all or nothing) | customers' own screens only |
