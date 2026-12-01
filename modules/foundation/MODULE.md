# MODULE: foundation

**Version:** 0.0.1 · **Status:** Phase 0, slice (a) built (the client wall) · **Last verified against code:** foundation/phase0, slice (a) commit (2026-12-01)
**Owner of:** `clients`, `users`, `roles`, `plans`, `module_versions`, `audit_log` · **Depends on:** Supabase Auth (`auth.users`, `auth.uid()`)

Keep this file short: two pages at most. It describes what the code does now, not plans.
Plans go in GitHub issues. Update it on every commit that changes this module.

## What it does, in one sentence

Holds each business (`clients`) and the people who sign in to it (`users`), walls every
business's rows off from every other business's in the database itself, and keeps an add-only
audit log of changes to businesses and users.

## Tables it owns

All from `db/migrations/20261201120000_client_wall.sql`.

| Table | What one row is | Key columns |
| --- | --- | --- |
| `clients` | One business | `id` uuid; `name`; `time_zone` (a real zone, default `America/Toronto`); `currency` (3 capitals, default `CAD`); `plan_code` → `plans`; `status` `active`/`suspended`/`closed`; `created_at`. No business-details columns yet (slice d) |
| `users` | One person who can sign in | `id` = `auth.users.id`; `client_id` → `clients`; `full_name`; `email` (unique, any case); `role` → `roles`; `status` `active`/`invited`/`disabled` (default `invited`); `created_at` |
| `roles` | One role | `code` key: `owner`, `office`, `tech`; `name`; `description` |
| `plans` | One price plan | `code` key: `solo` 2500, `team_5` 5000, `team_10` 7500 cents CAD; `max_people` 1, 5, 10 |
| `module_versions` | One module's version here | `module` key; `version`; `updated_at`. Holds `foundation` `0.0.1` |
| `audit_log` | One change to a watched row | `id` bigint; `client_id` (no foreign key: history outlives the row); `at`; `actor_user_id`; `table_name`; `row_id`; `action`; `changes` jsonb `{old, new}` |

`roles`, `plans`, `module_versions`: same for everyone, readable by all, no writes by `anon`,
`authenticated` or `service_role` (written by migrations only).

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `auth.users`, `auth.uid()` | Supabase Auth | `users.id` points at the Auth user; `auth.uid()` is who's signed in |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `foundation_current_client_id()` | none → uuid | Every row rule. Empty when nobody is signed in, the user has no `users` row, or the user is `disabled`. `invited` users get their client |
| `foundation_protect_table(table)` | a table with `client_id uuid not null` | Every module's migration, once per client-data table. Turns row rules on and forced (read, add, change, delete: own client only; policies `foundation_client_read/add/change/remove`), adds trigger `_foundation_client_id` (fires before other BEFORE triggers), revokes TRUNCATE from the app roles. Safe to run twice. Migrations only (no API execute) |
| `foundation_audit()` | trigger | Attach `after insert or update or delete ... for each row`. Writes one `audit_log` row per real change (an update that changes nothing writes none). On `clients`, `client_id` is the row's `id` |
| `foundation_caller_is_owner()` | none → boolean | Internal to the owner rules; true if the signed-in user is an active owner |
| `foundation_is_time_zone(text)` | zone name → boolean | The `clients.time_zone` check |

Not offered yet: the views `foundation_client_v1`, `foundation_user_v1`, `foundation_business_v1`
and the slice (c) and (d) functions.

## Rules it enforces

"App user" = a request with database role `anon` or `authenticated`. Our side = `service_role`
or `postgres` (migrations, seed).

| Rule | Where (constraint, function, screen) | Test |
| --- | --- | --- |
| A user sees and changes only their own business's rows | Policies from `foundation_protect_table`; `clients` policies on `id` | `isolation.sql` |
| `client_id` filled in when empty | `foundation_client_id_guard` (trigger `_foundation_client_id`) | `isolation.sql` |
| Another business's `client_id` refused: "This record belongs to another business." plus a `SECURITY:` warning in the server log (user, role, table, own and sent client). Also refused for an app user with no business. Our side (no signed-in user) may set any `client_id` | same trigger | `isolation.sql` |
| `client_id` never changes, our side included: "A record can't be moved to another business." (also logged) | same trigger | `isolation.sql` |
| Not signed in, no `users` row, or disabled: no client data | `foundation_current_client_id()` | `isolation.sql`, `roles.sql` |
| App users can't add or delete a business: "New businesses are set up by HorseBenchSuite." on add; delete matches no rows | `foundation_clients_rules`; no add/delete policy | `isolation.sql` |
| Only an active owner changes business settings, roles, user status, other people's rows, or removes a user: "Only an owner can change this." Anyone may change their own `full_name` | `foundation_clients_rules`, `foundation_users_rules` | `roles.sql` |
| App users (owners too) can't change `clients.plan_code`, `status`, `id`, `created_at` or `users.id`, `email`, `created_at`: "Only HorseBenchSuite can change this." | same triggers | `roles.sql` |
| App users can't add a `users` row: "New people are added with an invite." | `foundation_users_rules` | `roles.sql` |
| At least one active owner, our side included: "This business needs at least one owner." (an invited owner doesn't count; one change at a time per business) | `foundation_users_rules` | `roles.sql` |
| Audit log add-only for everyone: "The audit log can't be changed." on edit, delete or truncate; app users can't add rows: "The audit log is written by the database only." | `foundation_audit_log_guard` | `audit.sql` |
| Changes to `clients` and `users` are audited | trigger `foundation_audit` on both | `audit.sql` |
| `roles`, `plans`, `module_versions` read-only | revoked writes; RLS on, select only | `roles.sql`, `isolation.sql` |
| Every `public` table is protected or on the "not client data" list (`roles`, `plans`, `module_versions`, `modules`, `setup_steps`) | — | `isolation.sql` |

## Tests

`db/tests/` (pgTAP; each makes its own businesses and rolls back, no seed needed):

- `isolation.sql`: finds every `public` table with `client_id` itself, plus a scratch
  `isolation_probe` table protected inside the test. For A→B, A's tech→B and B→A: read,
  change, delete 0 rows, add with the other's `client_id` refused; row counts unchanged;
  anonymous, no-`users`-row and disabled users read 0 rows; fill-in and no-move checks; every
  table protected. Notes (doesn't fail) a client table with no rows for both test businesses.
- `roles.sql`: fixed lists, `foundation_current_client_id()` cases, owner-only and last-owner rules.
- `audit.sql`: what gets written, add-only for app users and our side.

Last run: 138 passed, 0 failed.

## Screens

None yet.

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |

## Known limits

- A refused save is only in the server log, not `audit_log` (it's rolled back with the save).
- Deleting a business leaves its `audit_log` rows (they can't be deleted). Matters for slice
  (c)'s "all or nothing" undo.
- `users.id` points at `auth.users` with no cascade: an Auth user with a `users` row can't be
  deleted until the row is.

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-01: slice (a), the client wall: `clients`, `users`, `roles`, `plans`,
  `module_versions`, `audit_log`; `foundation_current_client_id`, `foundation_protect_table`,
  `foundation_audit`; owner-only, last-owner and add-only rules; `isolation.sql`, `roles.sql`,
  `audit.sql` (138 passed)
