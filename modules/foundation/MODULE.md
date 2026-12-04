# MODULE: foundation

**Version:** 0.0.1 · **Status:** Phase 0, slices (a) and (c) part 1 built, plus "Admin" words, the email side door closed, the lock-out of inactive businesses and the `invite-user` Edge Function (slice c part 2) · **Last verified against code:** foundation/phase0, 2026-12-04 commit
**Owner of:** `clients`, `users`, `roles`, `plans`, `module_versions`, `audit_log` · **Depends on:** Supabase Auth (`auth.users`, `auth.uid()`)

Keep this file short: two pages at most. It describes what the code does now, not plans.
Plans go in GitHub issues. Update it on every commit that changes this module.

## What it does, in one sentence

Holds each business (`clients`) and the people who sign in to it (`users`), walls every
business's rows off from every other business's in the database itself, and keeps an add-only
audit log of changes to businesses and users.

## Tables it owns

All from `db/migrations/20261201120000_client_wall.sql` (role name changed in `20261203100000_admin_words.sql`).

| Table | What one row is | Key columns |
| --- | --- | --- |
| `clients` | One business | `id` uuid; `name`; `time_zone` (a real zone, default `America/Toronto`); `currency` (3 capitals, default `CAD`); `plan_code` → `plans`; `status` `active`/`suspended`/`closed`; `created_at`. No business-details columns yet (slice d) |
| `users` | One person who can sign in | `id` = `auth.users.id`; `client_id` → `clients`; `full_name`; `email` (unique, any case); `role` → `roles`; `status` `active`/`invited`/`disabled` (default `invited`); `created_at` |
| `roles` | One role | `code` key: `owner`, `office`, `tech`; `name` (`owner` is shown as **Admin**; the code stays `owner`); `description` |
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
| `foundation_current_client_id()` | none → uuid | Every row rule. Empty when nobody is signed in, the user has no `users` row, the user is `disabled`, or **the business isn't `active`** (suspended or closed: locked out at the wall, sessions already open included; nothing deleted). `invited` users get their client. Two primary-key lookups (`users`, `clients`) |
| `foundation_my_status()` | none → text | The app shell, after sign-in, to pick the message when the row rules hide everything: `active` (may use the app; person `active` or `invited`, business active), `disabled` (person turned off; checked first), `client_not_active` (business suspended or closed), null (not signed in or no `users` row). Says nothing about any other business. `authenticated` and `service_role` only |
| `foundation_protect_table(table)` | a table with `client_id uuid not null` | Every module's migration, once per client-data table. Turns row rules on and forced (read, add, change, delete: own client only; policies `foundation_client_read/add/change/remove`), adds trigger `_foundation_client_id` (fires before other BEFORE triggers), revokes TRUNCATE from the app roles. Safe to run twice. Migrations only (no API execute) |
| `foundation_audit()` | trigger | Attach `after insert or update or delete ... for each row`. Writes one `audit_log` row per real change (an update that changes nothing writes none). On `clients`, `client_id` is the row's `id`. If the setting `hbs.audit_reason` is set in the transaction, `changes` also gets `"reason"` (the undo helpers set it to "undone: ...") |
| `foundation_create_client_rows(client_name, time_zone, plan_code, owner_auth_id, owner_email, owner_full_name)` → uuid | our side only (`service_role`, `postgres`); app users: "New businesses are set up by HorseBenchSuite." | backoffice create-client script. Makes the `clients` row (`active`; `time_zone` null → `America/Toronto`) and the owner's `users` row (`owner`, `invited`); returns the new client id. Refuses: no Auth user ("There is no sign-in for this person."), email not the Auth user's, any case ("The email doesn't match this person's sign-in."), person already in a business ("This person already belongs to a business."), plus the table rules (plan, zone, blank name). **Does not turn on the core modules yet**: a marked `SLICE (d)` place in the function waits for `modules`/`client_modules` |
| `foundation_add_invited_user(client_id, auth_id, email, full_name, role)` → void | our side only, same refusal | `invite-user` Edge Function (part 2). Adds a `users` row (`invited`). Refuses: no such business ("There is no such business."), business not `active` ("This business's account is not active. Contact HorseBenchSuite."), and the same person checks as above |
| `foundation_client_is_owner(auth_id)` → table (`is_owner`, `client_id`) | `service_role` only (app roles: permission denied) | `invite-user` Edge Function. One row: (true, their client) for an active owner of an active business, else (false, null) |
| `foundation_undo_create_client(client_id)` → void | `service_role` only | Create-client undo. Deletes the business's `users` rows, then the `clients` row. Refuses ("Can't undo: ...") if any person isn't an invited owner, anyone has signed in, or any other `public` table with `client_id` has rows for it; "Nothing to undo: there is no such business." |
| `foundation_undo_invited_user(auth_id)` → void | `service_role` only | Invite undo. Deletes the `users` row. Refuses if not `invited`, signed in, rows point at the person (any foreign key to `users.id`), or they are the business's only admin (undo the business instead); "Nothing to undo: this person isn't in a business." |
| `foundation_is_our_side()`, `foundation_auth_facts(auth_id)`, `foundation_check_new_person`, `foundation_rows_pointing_at_user` | internal | Helpers for the functions above; `foundation_auth_facts` reads `auth.users` (email, signed in yet) for `service_role` |
| `foundation_caller_is_owner()` | none → boolean | Internal to the owner rules; true if the signed-in user is an active owner |
| `foundation_is_time_zone(text)` | zone name → boolean | The `clients.time_zone` check |

Not offered yet: the views `foundation_client_v1`, `foundation_user_v1`, `foundation_business_v1`
and the slice (d) functions.

**Edge Function `invite-user`** (`functions/invite-user/index.ts`, copied to
`supabase/functions/` by `sync_modules.py`; plain `fetch`, no packages). The app calls
`POST /functions/v1/invite-user` with the signed-in person's token and
`{email, full_name, role}` (`owner`/`office`/`tech`). Gateway JWT check left on.

- **Caller:** `GET /auth/v1/user` with their token, then `foundation_client_is_owner`. Only an
  active admin of an active business; the business is theirs (a `client_id` in the body is ignored).
- **Steps:** (1a) Auth admin **create user** (`user_metadata.full_name`). Auth's unique email
  makes this the one atomic check: if the email has ANY Auth user (another business's pending
  invitee, our own, one with no `users` row, or another admin inviting it this same moment) it
  fails and the function stops, touching nothing. (1b) Auth invite for that new user only (link
  `redirect_to` = `<HBS_APP_URL>/set-password?kind=invite`); the answer's id must match. (2)
  `foundation_add_invited_user`. (3) hosted only: `backoffice_directory_write('add_login',
  {client_id, email})`. A failed step undoes the done ones in the order below (the directory
  login is last, so it is never there to remove); **only the Auth user created in step 1a is
  ever deleted**; an existing one is never re-invited, changed or deleted. Undo itself failing:
  HTTP 500 with `left_behind` (`users row`, `Auth user`). Raw Auth or database messages go to the
  server log (`invite-user: ...`), never into an answer.
- **Two admins, same new email, same moment:** both creates race on Auth's unique email key;
  one wins, the other gets an error (500 from Auth). On any failed create the function asks Auth
  whether the email has a sign-in now (admin list, filtered, exact match; if that lookup fails it
  assumes yes); if so, the neutral refusal. The loser made nothing, so it undoes nothing.
- **Settings** (server only, never from the request; hosted: `supabase secrets set`; locally:
  `npx supabase functions serve --env-file <file>`; blanks in `functions/invite-user/.env.example`):
  `HBS_MODE` = `hosted` | `self-hosted`, `HBS_APP_URL` = the app's http(s) address, no path.
  Missing or wrong: every call refused, nothing done. Also uses Supabase's own
  `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`.
- **Answers** (JSON `{ok, step, error}`; success `{ok: true, user_id, email, role, mode}`):

| Case | HTTP | `step` | `error` |
| --- | --- | --- | --- |
| No key and no token | 401 | (gateway) | `Missing authorization header` (Supabase's words, `code` `UNAUTHORIZED_NO_AUTH_HEADER`) |
| Public key only, office, tech, disabled admin, admin of a business not active | 403 | `caller` | Only an admin can invite people. |
| Bad email / empty name / unknown role / not JSON | 400 | `input` | Enter a valid email address. / Enter the person's full name. / Choose a role: Admin, Office or Tech. / Send the email, full name and role as JSON. |
| Email has any sign-in: this business, another, or none (same answer, so no probing) | 409 | `auth_invite` | This email can't be invited. Contact HorseBenchSuite if this is wrong. |
| A step failed, undone | 502 | `auth_invite` / `add_user` / `directory` | The invite couldn't be sent (step 1: Auth invite). / The person couldn't be added (step 2: add the person). / The sign-in couldn't be added to the directory (step 3: directory). |
| Settings missing | 500 | `settings` | Inviting isn't set up on this server. |

**Order callers must use** (`users.id` points at `auth.users` with no cascade):

| Job | Steps | Undo, in this order |
| --- | --- | --- |
| Create a business | Auth invite owner → `foundation_create_client_rows` → directory: add client and login | directory: remove → `foundation_undo_create_client` → Auth: delete user |
| Invite a person | Auth invite → `foundation_add_invited_user` → directory: add login | directory: remove → `foundation_undo_invited_user` → Auth: delete user |

Undo refusals use error code `P0001` (PostgREST answers 400), the person checks `22023`/`23505`/`P0002`.
Undo leaves the audit rows: the inserts and then deletes marked `"reason": "undone: ..."`.

**Invited → active:** trigger `foundation_activate_invited_user` on `auth.users`, after an update
that changes `encrypted_password` to a different, non-empty value (the person chose their
password; `20261204100000_activate_on_chosen_password.sql`). Before 2026-12-04 it was "empty →
set" only; Auth's admin "create user" (used by `invite-user`) stores a random hash nobody knows,
so that never fired for those people. Writing the same hash back, or clearing it, doesn't count. Only an
`invited` row changes; `disabled` stays `disabled`. Not `last_sign_in_at`: following the invite
link alone signs the person in, and email scanners follow links too.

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
| Only an active admin (`owner` code) changes business settings, roles, user status, other people's rows, or removes a user: "Only an admin can change this." Anyone may change their own `full_name` | `foundation_clients_rules`, `foundation_users_rules` | `roles.sql` |
| App users (owners too) can't change `clients.plan_code`, `status`, `id`, `created_at` or `users.id`, `email`, `created_at`: "Only HorseBenchSuite can change this." | same triggers | `roles.sql` |
| App users can't add a `users` row: "New people are added with an invite." | `foundation_users_rules` | `roles.sql` |
| At least one active admin, our side included: "This business needs at least one admin." (an invited admin doesn't count; one change at a time per business) | `foundation_users_rules` | `roles.sql` |
| Audit log add-only for everyone: "The audit log can't be changed." on edit, delete or truncate; app users can't add rows: "The audit log is written by the database only." | `foundation_audit_log_guard` | `audit.sql` |
| Changes to `clients` and `users` are audited | trigger `foundation_audit` on both | `audit.sql` |
| `roles`, `plans`, `module_versions` read-only | revoked writes; RLS on, select only | `roles.sql`, `isolation.sql` |
| A business that isn't `active` is locked out: its people read 0 rows and every write is refused; our side and other businesses unaffected; back to `active` gives everything back | `foundation_current_client_id()` | `lockout.sql` |
| No side door for the sign-in email: a signed-in person's own change-email request to Supabase Auth is refused and nothing is left pending; our side's Auth admin change still works | trigger `foundation_refuse_own_email_change` on `auth.users`: refuses any write that puts a value in `email_change` (where Auth keeps a person's own request; an admin change sets `email` directly). The migration also cleared any change already pending | `modules/foundation/tests/test_email_side_door.py` (real Auth API) |
| People see "Admin", never "owner" | role name; every raised message | `words.sql` |
| Only our side creates a business or adds a person: "New businesses are set up by HorseBenchSuite." | `foundation_create_client_rows`, `foundation_add_invited_user` (role check); undo and owner helpers not executable by app roles | `create_client.sql` |
| Undo is all or nothing and never removes a person or business in use | undo helpers | `create_client.sql` |
| An invited person becomes active when they set their first password; disabled never does | trigger `foundation_activate_invited_user` on `auth.users` | `create_client.sql` |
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
- `create_client.sql`: every helper refused for anonymous, owner, office and tech; the service
  key creates a business and invited people; each refusal; `foundation_client_is_owner` cases;
  invited → active (and not on a link alone, not for disabled); undo leaves nothing but marked
  audit rows; each undo refusal; Auth user can't go before its `users` row.

- `lockout.sql`: a business suspended, then closed: its tech and admin (already signed in)
  read 0 rows from every client table and every write is refused; the other business and our
  side are unaffected; back to `active`, every row is back; `foundation_my_status()` cases.
- `words.sql`: the `owner` role is shown as Admin; no foundation message says "owner".

Outside pgTAP, through the real Supabase Auth API on the local stack (needs the seeded fake
shop and `HBS_TEST_PASSWORD`): `python -m unittest discover -s modules/foundation/tests -v`.
`test_email_side_door.py`: an admin, an office user and a tech each try to change their own
email: refused, nothing pending, the emailed link changes nothing, the old email signs in; our
side's admin change works.
`test_invite_user.py` (no `HBS_TEST_PASSWORD` needed; random passwords): runs the real function
with `npx supabase functions serve --env-file <temp file>` in hosted mode, self-hosted mode and
with no settings. An admin's invite: row in the admin's business, directory login (hosted
only), the email in the mail catcher with the right `redirect_to`, the link → set password →
`active` → signs in. Refusals as in the table above. A forced failure at each step leaves no
Auth user, `users` row or directory login: the TEST adds a temporary trigger (as `postgres`,
docker exec into the local database) refusing one throwaway email on `auth.users`,
`public.users` or `directory.logins`, and drops it after; the function has no failure switch.
Never touching someone else's sign-in: another business's pending invitee, our own pending
invitee, and an Auth user with no `users` row are each refused with the neutral answer, and the
Auth user (id, `invited_at`, metadata), its row and its mail are unchanged; two admins inviting
the same new email at once (3 rounds): one 200, one neutral 409, one Auth user, one row. No
answer has a `detail`. Takes a few minutes (three server starts).
`db/tests/invite_password.sql` (pgTAP): invited → active when a random hash is replaced by a
chosen one; not on following the link, the same hash written back, or a cleared hash;
disabled and active unchanged.

Last run, on the seeded database (2026-12-04): `npx supabase test db` 343 passed (all modules); `modules/foundation/tests` 22 tests OK (2 side door, 20 invite-user).

## Screens

None yet.

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |

## Known limits

- A refused save is only in the server log, not `audit_log` (it's rolled back with the save).
- Deleting or undoing a business leaves its `audit_log` rows (they can't be deleted).
- `users.id` points at `auth.users` with no cascade: an Auth user with a `users` row can't be
  deleted until the row is.
- `foundation_create_client_rows` doesn't turn on core modules yet (slice d).
- Nothing checks `plans.max_people` when people are added.
- `invite-user`: if step 2 or 3 fails, the invite email is already sent; its link is dead after
  the undo. The refusal for an email with a sign-in still differs from success (by design: the
  admin has to know the invite didn't go), but it no longer says where the email is. Our side's
  create-client script still uses Auth's plain invite, which re-sends to an unconfirmed user
  (backoffice's script must check first). Nothing checks `plans.max_people` yet.

## Deploy notes

- `invite-user`: set `HBS_MODE` and `HBS_APP_URL` with `supabase secrets set`. Hosted Supabase
  Auth must list `<HBS_APP_URL>/**` in its redirect URLs, or it quietly sends invited people to
  its Site URL instead of the Set password screen. Keep the gateway's JWT check on (the default).
- Email side door: Supabase Auth still emails "Confirm your new email address" (to the old and
  the new address) before the save is refused; the link is dead ("Email link is invalid or has
  expired"). The person gets HTTP 500 `unexpected_failure`, "Error sending email change email",
  not our message. If a future Supabase Auth keeps the request somewhere other than
  `auth.users.email_change`, the trigger stops working; `test_email_side_door.py` would fail.

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-01: slice (a), the client wall: `clients`, `users`, `roles`, `plans`,
  `module_versions`, `audit_log`; `foundation_current_client_id`, `foundation_protect_table`,
  `foundation_audit`; owner-only, last-owner and add-only rules; `isolation.sql`, `roles.sql`,
  `audit.sql` (138 passed)
- 2026-12-02: slice (c) part 1: `foundation_create_client_rows`, `foundation_add_invited_user`,
  `foundation_client_is_owner`, undo helpers, invited → active trigger on `auth.users`,
  audit "reason"; `create_client.sql` (212 passed in all)
- 2026-12-03: "Admin" in every word people see (code stays `owner`); email side door closed
  (trigger on `auth.users`, Auth API test); a business that isn't active is locked out at the
  wall; `foundation_my_status()`; `lockout.sql`, `words.sql` (270 passed)
- 2026-12-04: `invite-user` Edge Function (hosted and self-hosted modes, settings `HBS_MODE`,
  `HBS_APP_URL`), all or nothing with undo; `tests/test_invite_user.py` (20 tests, forced failure at
  each step by a test-only trigger)
- 2026-12-04: `invite-user` never re-sends, changes or deletes a sign-in it didn't create
  (finding #40): create the Auth user first (atomic), invite only that one, undo only that one;
  neutral refusal "This email can't be invited. ..."; raw messages to the server log only
  (finding #41). Invited → active on any chosen password (new migration); `invite_password.sql`
