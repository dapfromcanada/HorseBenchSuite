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
| clients | foundation | all (`foundation_client_v1`, planned); the app shell reads its own row directly until then |
| users | foundation | all (`foundation_user_v1`, planned); row rules call `foundation_current_client_id()` |
| roles | foundation | all (read-only, same for everyone) |
| plans | foundation | backoffice (create-client script checks the plan code; billing, later); read-only to the app |
| module_versions | foundation | backoffice |
| audit_log | foundation | owners of each business (own rows only); written only by `foundation_audit()` |
| modules, client_modules (planned, Phase 0) | foundation | all modules (register in `modules`; check `foundation_module_is_on`); the app shell (`foundation_my_modules()`); backoffice (turns add-ons on and off) |
| setup_steps (planned, Phase 0) | foundation | all modules add their row through `foundation_register_setup_step`; the app shell reads it through `foundation_setup_overview()` |
| directory.clients, directory.logins, directory.default_address | backoffice | nobody directly (no app role, not even service_role); written only by `backoffice_directory_write`; the app reads only through `directory_lookup`. Hosted only: a self-hosted copy has the empty schema and never calls it |
| directory.hash_key | backoffice | nobody: read only inside the directory's own functions |
| _add tables as they are created_ | | |

## Views

| View | Owner | Columns promised | Used by |
| --- | --- | --- | --- |
| _add views as they are created_ | | | |

## Database functions other modules may call

| Function | Owner | What it does | Called by |
| --- | --- | --- | --- |
| `foundation_current_client_id()` | foundation | The signed-in user's client (empty if none or disabled) | every row rule |
| `foundation_protect_table(table)` | foundation | Row rules on and forced, fill-in trigger, no TRUNCATE for app roles | every module's migration, once per client-data table |
| `foundation_audit()` | foundation | Trigger: one `audit_log` row per change | any module that wants a table audited |
| `foundation_create_client_rows(client_name, time_zone, plan_code, owner_auth_id, owner_email, owner_full_name)` | foundation | Our side only: new business + invited owner, returns client id | backoffice create-client script |
| `foundation_undo_create_client(client_id)` | foundation | Our side only: undo a just-created business | backoffice create-client script |
| `foundation_is_time_zone(zone)` | foundation | true if Postgres knows the time zone name | backoffice create-client script (checks the input before anything is made) |
| `foundation_add_invited_user(client_id, auth_id, email, full_name, role)` | foundation | Our side only: add an invited person | foundation `invite-user` Edge Function |
| `foundation_undo_invited_user(auth_id)` | foundation | Our side only: undo a just-added invite | foundation `invite-user` Edge Function |
| `foundation_my_status()` | foundation | The signed-in person: `active`, `disabled`, `client_not_active` (or null) | the app shell (`apps/web/src/lib/session.tsx`), after every sign-in and reload, both modes: `disabled` and `client_not_active` sign out with their messages |
| `foundation_client_is_owner(auth_id)` | foundation | Our side only: (is active owner, client id) | foundation `invite-user` Edge Function |
| `backoffice_directory_write(action, args jsonb)` | backoffice | Our side only (service_role): the one directory writer; actions in `modules/backoffice/MODULE.md` | backoffice create-client script (hosted mode); foundation `invite-user` (hosted only); `tools/set_local_directory.py` after each local `db reset` (default address, fake shops; holds the local public key, so never in the seed or Git) |
| Edge Function `invite-user` (`POST /functions/v1/invite-user`, `{email, full_name, role}`) | foundation | An active admin invites a person to their own business: Auth invite → `foundation_add_invited_user` → hosted only `backoffice_directory_write('add_login')`, all or nothing. Settings `HBS_MODE`, `HBS_APP_URL` (answers in `modules/foundation/MODULE.md`) | the app shell's invite screen (planned), with the signed-in admin's token |
| `directory_lookup(email)` | backoffice | Anyone: (api_url, public_key, status) for the email's business, or the default address | the app shell (hosted mode only): Sign in, Forgot password, every reload (the saved session's email) and every invite or reset link (the email in the link's token); `tools/check_seed.py` |
