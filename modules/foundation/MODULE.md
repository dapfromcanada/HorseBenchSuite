# MODULE: foundation

**Version:** 0.17.2 · **Status:** Phase 0 finished: slices (a), (c) and (d), then `foundation_client_today`, plus "Admin" words, the email side door closed, the lock-out of inactive businesses and the `invite-user` Edge Function · **Last verified against code:** foundation/station-keys-audit, 2027-01-01 (audit rows follow permissions, then every change needs a person, then certification audit rows, then saved certification warnings, then the add-a-person words, then the manuals, stations and manufacturing permissions, then a scan station's own scans, then the Phase 6 audit rules, station keys last)
**Owner of:** `clients`, `users`, `roles`, `plans`, `module_versions`, `audit_log`, `modules`, `client_modules`, `setup_steps`, `person_menu`, `client_role_permissions`, `person_permissions` · **Depends on:** Supabase Auth (`auth.users`, `auth.uid()`)

Keep this file short: two pages at most. It describes what the code does now, not plans.
Plans go in GitHub issues. Update it on every commit that changes this module.

## What it does, in one sentence

Holds each business (`clients`) and the people who sign in to it (`users`), walls every
business's rows off from every other business's in the database itself, and keeps an add-only
audit log of changes to businesses and users. Says which modules each business has on, and
runs foundation's setup step (business details) and the setup list every module joins.

## Tables it owns

From `db/migrations/20261201120000_client_wall.sql` (role name changed in `20261203100000_admin_words.sql`); business details, `modules`, `client_modules`, `setup_steps` from `20261205100000_modules_and_setup.sql`.

| Table | What one row is | Key columns |
| --- | --- | --- |
| `clients` | One business | `id` uuid; `name`; `time_zone` (a real zone, default `America/Toronto`); `currency` (3 capitals, default `CAD`); `plan_code` → `plans`; `status` `active`/`suspended`/`closed`; `created_at`. **Business details** (empty until setup): `legal_name`, `street`, `city`, `province` (one of the 13 codes), `postal_code` (`A1A 1A1`), `country` (always `CA`), `phone`, `tax_number` (`123456789RT0001`), `tax_registered` (null = not chosen yet), `setup_done_at` (set by the database) |
| `users` | One person who can sign in | `id` = `auth.users.id`; `client_id` → `clients`; `full_name`; `email` (unique, any case); `role` → `roles`; `status` `active`/`invited`/`disabled` (default `invited`); `created_at`. **Read:** a person reads their own row; office and admin read everyone in their business (restrictive `foundation_users_own_or_office`, 2026-12-12, C3) |
| `roles` | One role | `code` key: `owner`, `office`, `tech`; `name` (`owner` is shown as **Admin**; the code stays `owner`); `description` |
| `plans` | One price plan | `code` key: `solo` 2500, `team_5` 5000, `team_10` 7500 cents CAD; `max_people` 1, 5, 10 |
| `module_versions` | One module's version here | `module` key; `version`; `updated_at`. Holds `foundation` `0.17.2` (the last by `20270101201500_audit_station_keys.sql`; before it 0.1.0 by `20261206100000_version_0_1_0.sql`, 0.2.0 by `20261208100000_client_today.sql`, 0.3.0 by `20261212050000_audit_log_office_only.sql`, 0.4.0 by `20261212100000_person_menu.sql`, 0.5.0 by `20261212150000_caller_is_office.sql`, 0.6.0 by `20261213100000_caller_is_person.sql`, 0.7.0 by `20261213110000_own_only.sql`, 0.8.0 by `20261217150000_one_admin_check.sql`, 0.9.0 by `20261219150000_roles_and_switches.sql`, 0.10.0 by `20261221020000_vendors_permission.sql`, 0.11.0 by `20261222010000_quotes_permissions.sql`, 0.11.1 by `20261223010000_buy_permission.sql`, 0.12.0 by `20261223030000_person_name_view.sql`, 0.13.0 by `20261223040000_plan_overages.sql`, 0.14.0 by `20261223050000_our_side_from_request.sql`, 0.14.1 by `20261223060000_overage_claim.sql`, 0.14.2 by `20261224010000_audit_log_permissions.sql`, 0.14.3 by `20261224020000_person_only.sql`, 0.14.4 by `20261224160000_audit_certifications.sql`, 0.14.5 by `20261224180000_audit_cert_warnings.sql`, 0.14.6 by `20261227100100_add_person_words.sql`, 0.15.0 by `20261231141252_manuals_permission.sql`, 0.16.0 by `20261231141352_stations_manufacturing.sql`, 0.17.0 by `20261231185900_device_write.sql`, 0.17.1 by `20270101152500_audit_phase6.sql`) |
| `foundation_plan_overages` | One row each time a save left a shop over its plan (slice 5.10, `20261223040000_plan_overages.sql`): an invite or Turn back on | `id`, `client_id`, `person_id` (who was invited or turned back on), `people_count`, `plan_max_people`, `by_user_id` (the admin; null from the 5-argument add), `at`, `emailed_at` (null until backoffice emails us), `email_claimed_at` (since 0.14.1: when a backoffice run claimed the row with `foundation_claim_overages`; null when written). No foreign keys to `users` (the record outlives the person and never blocks Cancel invite). Protected client table (`foundation_protect_table`) **plus a restrictive rule allowing nothing to `anon` and `authenticated`**: no shop reads, adds, changes or deletes a row, its own included. Written only by `foundation_record_plan_overage` (inside the invite and Turn back on saves). `service_role` reads it and may set `emailed_at` and `email_claimed_at` only |
| `modules` | One module that exists | `code` key; `name`; `core`; `requires` text[]; `built` (default false: off until its owner calls `foundation_mark_module_built`; true for foundation, customers, people, jobs, scheduling, money, inventory and ai (ai's `20261217190000_ai_built.sql`), and manufacturing, stations and manuals, each marked by its own migration; Reports false). Not client data: read by all, written only by migrations through `foundation_register_module` (never changes `built`) and `foundation_mark_module_built` |
| `person_menu` | One person's menu choice that differs from their role default | key (`client_id` → `clients`, `user_id` → `users`, both **on delete cascade** like `client_modules`; `module_code` → `modules`); `shown`. Client data (`foundation_protect_table`), audited. App users write it only through the functions (trigger `foundation_person_menu_rules`). **Read:** own rows; office and admin read all (`foundation_person_menu_own_or_office`, C3) |
| `client_role_permissions` | The shop's default for one role and one permission (slice 5.1) | key (`client_id` → `clients` on delete cascade, `role` → `roles`, only `office` or `tech`, `permission` (a code in `foundation_permissions`)); `is_on`. No row: the built-in default. Client data, audited. App users write only through `foundation_set_role_permission` (trigger `foundation_permission_rules`). **Read:** everyone in the business |
| `person_permissions` | One person's switch for one permission (slice 5.1) | key (`client_id` → `clients`, `user_id` → `users`, both on delete cascade; `permission`); `is_on`. No row: use the default. Never for an admin. Client data, audited. App users write only through `foundation_set_person_permission`. **Read:** own rows; office and admin read all (`foundation_person_permissions_own_or_office`) |
| `client_modules` | One module on (or off) for one business | key (`client_id` → `clients`, **on delete cascade**: our side deleting a business takes its switches with it; `module` → `modules`); `is_on`; `turned_on_at`; `turned_off_at`. Client data (`foundation_protect_table`); written by our side only |
| `setup_steps` | One module's setup step | `module` key → `modules`; `title`; `required`; `after` text[]; `screen` (route); `add_on`. Not client data: read by all, migrations only |
| `audit_log` | One change to a watched row | `id` bigint; `client_id` (no foreign key: history outlives the row); `at`; `actor_user_id`; `table_name`; `row_id`; `action`; `changes` jsonb `{old, new}`, whole rows, except an `account_number` (since 0.14.2), written as `(hidden)` or `(hidden, changed)` |

**The module list.** Foundation's migration registers every module the spec names, so the menu
and tests have real rows now (only `foundation` exists as code): core `foundation`, `customers`,
`people`, `jobs`, `scheduling`, `money`; add-ons `inventory`, `reports`, `ai`, `manuals`,
`stations`, `manufacturing` (requires `inventory`). `backoffice` is our side only and isn't one.
Each module updates its own row later with `foundation_register_module` in its own migration.
Foundation's step: "Business details", required, first, route `/setup/business-details`.

`roles`, `plans`, `module_versions`, `modules`, `setup_steps`: same for everyone, readable by all, no writes by `anon`,
`authenticated` or `service_role` (written by migrations only).

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `auth.users`, `auth.uid()` | Supabase Auth | `users.id` points at the Auth user; `auth.uid()` is who's signed in |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `foundation_current_client_id()` | none → uuid | Every row rule. Empty when nobody is signed in, the user has no `users` row, the user is `disabled`, or **the business isn't `active`** (suspended or closed: locked out at the wall, sessions already open included; nothing deleted). `invited` users get their client. Two primary-key lookups (`users`, `clients`) |
| `foundation_caller_is_person()` | none → boolean | **A person approves** (Derek 2026-12-12, outside audit C2): true only for a signed-in person: `authenticated` in the token, a user id, and no agent mark (`hbs_agent: true` at the top level or in `app_metadata`). False for agents, anonymous callers and our side (service key, postgres with no token). Same test as money's `money_caller_is_person()`. Every change to money, customers, schedules and certifications requires it (each module switches over in its own commit). Not security definer; callable by anon, authenticated, service_role |
| `foundation_person_admin_client()` | none → uuid | Since 0.14.3, internal (no app role can run it): the caller's business if they are an active admin (else "Only an admin can change this.") and a person (else "A person has to do this."). The six functions an admin changes people with start with it; the reading ones still use `foundation_menu_admin_client()`, so an admin's agent may read |
| `foundation_caller_is_office()` / `foundation_caller_is_admin()` | none → boolean | **The one role list** (Derek 2026-12-10, outside audit B7): every module's row rules and functions use these instead of their own `role in ('owner', 'office')`. True only for an **active** admin (`owner`) or office person (admin only, for `_admin`) of an active business; false for techs, nobody signed in, no `users` row, invited or disabled people, a business that isn't active, and the service key. Security definer. Foundation's `audit_log` read rule and the menu's admin check use them |
| `foundation_current_role()` | none → text | The signed-in person's role code (`owner`, `office`, `tech`), or null: nobody signed in, no `users` row, disabled, or a business that isn't active. Security definer (reads `users` past its row rules). The `audit_log` read rule; any module's rule that depends on the role |
| `foundation_my_modules()` | none → `code`, `name`, `core`, `in_menu` | The app shell's menu. Every module on for the business (core first, then by name), as before; `in_menu`: false for Foundation and modules not built; admin true for the rest; office true unless hidden for them; tech true unless hidden. **Money follows the `billing` permission** (slice 5.1, 2026-12-19): shown when the caller may bill (`foundation_caller_can('billing')`) and their own choice doesn't hide it, for any role; with the default switches that is office yes, tech no, as before. An invited person can't bill yet, so has no Money. Customers and Scheduling don't follow `customers`/`schedule` (techs read them without those). Nobody signed in, disabled, or business not active: no rows |
| `foundation_set_person_menu(user_id, module_code, shown)` / `foundation_reset_person_menu(user_id)` | admin only, same business | People's Menu section. A choice equal to the role default (or null) stores nothing; reset removes all of a person's choices. A choice for a module that's off or not built is stored but never shown. Refusals: "Only an admin can change this." (office, tech, nobody signed in), "That person isn't in this business.", "An admin always sees everything.", "Money is only for the office.", "There is no such module." (unknown code, or Foundation) |
| `foundation_person_menu(user_id)` | admin only, same business → `module_code`, `name`, `role_default`, `choice` (null: none), `shown`, `changeable`, `reason` (people's shape, overseer 2026-12-10) | People's Menu section: each module on and built for the business (no Foundation); an admin's rows and a tech's Money row can't be changed, with the reason (the two refusal sentences) |
| `foundation_mark_module_built(code)` | migrations only | A module's migration, in the slice whose screens make it usable (Reports when it's built). Unknown code: "There is no such module." |
| `foundation_my_status()` | none → text | The app shell, after sign-in, to pick the message when the row rules hide everything: `active` (may use the app; person `active` or `invited`, business active), `disabled` (person turned off; checked first), `client_not_active` (business suspended or closed), null (not signed in or no `users` row). Says nothing about any other business. `authenticated` and `service_role` only |
| `foundation_protect_table(table)` | a table with `client_id uuid not null` | Every module's migration, once per client-data table. Turns row rules on and forced (read, add, change, delete: own client only; policies `foundation_client_read/add/change/remove`), adds trigger `_foundation_client_id` (fires before other BEFORE triggers), revokes TRUNCATE from the app roles. Safe to run twice. Migrations only (no API execute) |
| `foundation_audit()` | trigger | Attach `after insert or update or delete ... for each row`. Writes one `audit_log` row per real change (an update that changes nothing writes none). On `clients`, `client_id` is the row's `id`. If the setting `hbs.audit_reason` is set in the transaction, `changes` also gets `"reason"` (the undo helpers set it to "undone: ...") |
| `foundation_audit_rule(table_name)` | text → text | Since 0.14.2: what a table's audit rows need, for `audit_log`'s read rule: `office`, `billing`, `quotes`, `see_cost`, `vendors`, `see_others_time`, `certifications` (since 0.14.4), `jobs_or_schedule`, `stations` (since 0.17.1), or null (not listed: admins only). **A newly audited table must be added here**; `audit_permissions.sql` fails until it is. Callable by anon, authenticated, service_role |
| `foundation_create_client_rows(client_name, time_zone, plan_code, owner_auth_id, owner_email, owner_full_name)` → uuid | our side only (`service_role`, `postgres`); app users: "New businesses are set up by HorseBenchSuite." | backoffice create-client script. Makes the `clients` row (`active`; `time_zone` null → `America/Toronto`), the owner's `users` row (`owner`, `invited`) and turns on the six core modules (`client_modules`); returns the new client id. Refuses: no Auth user ("There is no sign-in for this person."), email not the Auth user's, any case ("The email doesn't match this person's sign-in."), person already in a business ("This person already belongs to a business."), plus the table rules (plan, zone, blank name) |
| `foundation_add_invited_user(client_id, auth_id, email, full_name, role)` → void | our side only, app users: "Only an admin can add people, by sending an invite." | `invite-user` Edge Function (part 2). Adds a `users` row (`invited`). Refuses: no such business ("There is no such business."), business not `active` ("This business's account is not active. Contact HorseBenchSuite."), and the same person checks as above |
| `foundation_add_invited_user_within_plan(client_id, auth_id, email, full_name, role)` → void | `service_role` only | `invite-user` step 2 since slice 5.1: takes the business's people lock, then `foundation_add_invited_user`; since slice 5.10 it no longer refuses at the plan's limit: if the save leaves the shop over its plan, it writes a `foundation_plan_overages` row (by nobody). Kept for our side's tools; `invite-user` uses the 6-argument form. The plain one stays unlimited for our side's own use (backoffice, tests; HorseBenchSuite may add past a plan) |
| `foundation_add_invited_user_within_plan(client_id, auth_id, email, full_name, role, by_user_id)` | `service_role` only | `invite-user` step 2 since slice 5.10: the same, and the overage row names `by_user_id` (the inviting admin) |
| `foundation_plan_over_sentence(client_id default null)` | `authenticated` (admin only, own shop: anything else 42501 "Only an admin can change this.") and `service_role` (names the shop) | Slice 5.10. Null within the plan; else "You now have 11 people; your plan covers 10. We'll contact you about your plan." `invite-user` puts it in its answer as `over_plan`; people calls it after Turn back on. A security definer: the caller is told apart by the request's claims (a signed-in person is always held to their own shop), not `foundation_is_our_side()` |
| `foundation_cancel_invite_refusal(client_id, user_id)` | `service_role` only | Slice 5.10, `invite-user`'s Cancel invite. Null when the person is in this shop, still invited, never signed in and has no data; else "That person isn't in this business." / "Only a person who is still invited can have the invite cancelled." / "{full name} has signed in. To change the email, contact us." / "{full name} already has work or records here, so the invite can't be cancelled. Turn them off instead." |
| `foundation_undo_plan_overage(person_id)` | `service_role` only | Slice 5.10. Removes the person's not-yet-emailed overage rows: `invite-user`'s undo when an invite fails after step 2 (design point B). Cancel invite doesn't call it: the shop did go over |
| `foundation_claim_overages(p_limit)` → setof `foundation_plan_overages` | `service_role` only (revoked from public, anon, authenticated) | Since 0.14.1 (backoffice's request): claims up to `p_limit` unsent rows, oldest first (`at`, `id`), that are unclaimed or whose claim is older than 10 minutes; stamps `email_claimed_at` and returns them. `FOR UPDATE SKIP LOCKED`, so a second run at the same moment gets other rows instead of waiting and taking the same ones. `p_limit` outside 1-500 (or null): 22023 "Claim between 1 and 500 rows." Security invoker |
| `foundation_record_plan_overage(client_id, person_id, by_user_id)` | `service_role` (and the functions above) | Slice 5.10, internal: writes the overage row if the shop is now over its plan |
| `foundation_plan_refusal(client_id)` → text | `service_role` only | Null when there's room for one more; else "Your plan allows 10 people. Contact us to add more." (`plans.max_people`; "1 person" for one). **A seat is a person who is `active` or `invited`; `disabled` holds none.** No such business: null |
| `foundation_person_in_business(client_id, user_id)` → table (`email`, `full_name`, `status`) | `service_role` only | `invite-user`'s Send invite again. Nothing for another business's person or nobody |
| `foundation_set_person_role(user_id, role)` → void | admin only, own business; `authenticated`, `service_role` (not anon) | People's Person page, Change role (slice 5.1). `owner`/`office`/`tech`; the same role again changes nothing. Audited (actor = the admin). Refusals: "Only an admin can change this." (office, tech, service key), "That person isn't in this business.", "There is no such role." (P0002, unknown or null), "This business needs at least one admin." (23514) |
| `foundation_set_person_status(user_id, status)` → text | same | Person page, Turn off (`disabled`) and Turn back on (`active`). Returns the status now: back on is `active` if the person has chosen a password, else `invited` (they can be sent the invite again); already on: unchanged. Turning back on takes a seat: past the plan it is saved and writes an overage row by the admin (slice 5.10; before that, refused). Audited. Refusals as above, plus "There is no such status." (P0002: anything but `active`/`disabled`). Turning off someone with scheduled work is allowed |
| `foundation_lock_people(client_id)` | internal (`service_role`) | One people change at a time per business: the same advisory lock as the at-least-one-admin rule |
| `foundation_client_is_owner(auth_id)` → table (`is_owner`, `client_id`) | `service_role` only (app roles: permission denied) | `invite-user` Edge Function. One row: (true, their client) for an active owner of an active business, else (false, null). **Kept separate from `foundation_caller_is_admin()` on purpose** (C10): it runs on our side with no signed-in person, takes the id as an argument and also returns the business id |
| `foundation_undo_create_client(client_id)` → void | `service_role` only | Create-client undo. Deletes the business's `client_modules` rows, `users` rows, then the `clients` row. Refuses ("Can't undo: ...") if any person isn't an invited owner, anyone has signed in, or any other `public` table with `client_id` has rows for it; "Nothing to undo: there is no such business." |
| `foundation_undo_invited_user(auth_id)` → void | `service_role` only | Invite undo. Deletes the `users` row. Refuses if not `invited`, signed in, rows point at the person (any foreign key to `users.id`), or they are the business's only admin (undo the business instead); "Nothing to undo: this person isn't in a business." |
| `foundation_write_for_device(client_id)` | internal: no API role can run it | Since 0.17.0. Only for stations' `stations_scan` (security definer), after it has checked the device key and the rate limit: names the key's business, and `foundation_client_id_guard` then takes **one** new `public.scans` row for exactly that business, in that same call, when nobody is signed in. Call it right before the insert |
| `foundation_request_is_app()` | `anon`, `authenticated`, `service_role` (the guards run as the caller) | Since 0.14.0. True for an app request: `current_user` anon or authenticated, or a `request.jwt.claims` role other than `service_role` (unknown role or no role: app, fail closed). Stays true inside security definer functions, where `current_user` is the owner. No claims (migrations, seed, Auth's own triggers) and the service key: false |`foundation_auth_facts(auth_id)`, `foundation_check_new_person`, `foundation_rows_pointing_at_user` | internal | Helpers for the functions above; `foundation_is_our_side()` is `service_role` or `postgres` **and not** an app request (since 0.14.0; before, any security definer function counted as our side); `foundation_auth_facts` reads `auth.users` (email, signed in yet) for `service_role` |
| `foundation_caller_is_owner()` | none → boolean | Internal to the owner rules (`foundation_clients_rules`, `foundation_users_rules`). Since 0.8.0 a thin wrapper: `select foundation_caller_is_admin()` (one admin check, audit C10) |
| `foundation_is_time_zone(text)` | zone name → boolean | The `clients.time_zone` check |

| `foundation_permissions` (view) | `code`, `label`, `sort_order`, `office_default`, `tech_default`, `add_on` (since 0.15.0: the add-on the permission belongs to, or null) | The fixed list (slice 5.1), 17 rows: `customers`, `vendors` (slice 5.4, "Add and change vendors"), `jobs`, `schedule`, `stock`, `buy` (slice 5.7, "Order and receive parts on the to-buy list"), `billing`, `quotes` (slice 5.5, "Write quotes and change orders"), `approve_quotes` (slice 5.5, "Approve quotes to send", office off), `certifications`, `see_others_time`, `see_sale_prices`, `see_cost` ("See costs (parts, permits, outside work)"), `ai_approve`, `manuals` (slice 6.1, "Add and archive manuals", add-on `manuals`), `stations` (slice 6.2, "Manage stations, keys and badges", add-on `stations`), `manufacturing` (slice 6.3, "Plan production", add-on `manufacturing`); office on, tech off for all (`see_sale_prices` tech off until inventory makes its setting the shop default). A `security_invoker` view over a fixed list, not a table, so isolation.sql stays unchanged; changed by migrations only (`create or replace view`). Read by all |
| `foundation_caller_can(permission)` | code → boolean | **Slice 5.1: every module's office wrapper switches to it**, in its own commit. Unknown or null name: P0002 "There is no such permission." (for everyone, first). False for nobody signed in, no `users` row, invited or disabled people, a business that isn't active, the service key. An active admin: always true. Else first match wins: the person's switch, the shop's default for the role, the built-in default. Not security definer (reads only the caller's own rows); callable by anon, authenticated, service_role |
| `foundation_set_person_permission(user_id, permission, is_on)` / `foundation_set_role_permission(role, permission, is_on)` | admin only, own business; `authenticated`, `service_role` (not anon) | People's Permissions tab; Settings, Permissions. `is_on` null removes the switch ("use the default"); the same value twice changes nothing. Audited. Refusals: "Only an admin can change this." (office, tech, service key), "That person isn't in this business.", "An admin always has every permission." (an admin's switch, or the role `owner`), "There is no such permission.", "There is no such role." |
| `foundation_person_permissions(user_id)` | → `permission`, `label`, `role_default`, `choice` (null: default), `allowed`, `changeable`, `reason` | People's Permissions tab, in list order. A permission whose `add_on` is off for the business is left out (since 0.15.0: `manuals`, `stations`, `manufacturing`); `foundation_caller_can` doesn't look at the add-on. The person themself, or admin and office of the same business; else "Only an admin or the office can see other people's permissions." / "That person isn't in this business." An admin's rows: all allowed, not changeable, reason "An admin always has every permission." `authenticated`, `service_role` |
| `foundation_module_is_on(module)` | code → boolean | Every module's database functions, before new work. Core: true; add-on: its `client_modules` row is on; unknown module or nobody signed in: false |
| `foundation_client_today()`, `foundation_client_today(client_id)` | → date | Today in the business's own time zone (`clients.time_zone`); use instead of `current_date` (UTC). Scheduling, jobs. No argument: the signed-in person's business; anonymous, no `users` row, disabled or locked out: 42501 "Sign in to your business first."; our side: 22023 (has no business, must name one). With `client_id`: app users their own only (42501 "This record belongs to another business."); our side (service key, postgres) any; unknown or null: P0002. **Chosen for our side: refuse the no-argument form, offer the `client_id` form**, so nothing guesses a zone. **Inside a trigger or any `security definer` function, always use the `client_id` form:** a trigger passes `new.client_id`; a definer function passes the business it already has, e.g. `foundation_client_today(foundation_current_client_id())` (that still reads the signed-in person from the request, so it works there). The no-argument form refuses inside a definer function with 22023, because the function runs as its owner (postgres), which counts as our side. Jobs' `jobs_mark_done` hit this (finding #55); checked 2026-12-06 with a throwaway probe: no-argument form 22023, `client_id` form gives Dana her shop's date. Stable, `search_path` empty, security invoker |
| `foundation_turn_module_on(client_id, module)` / `_off` | our side only; app users (who may call it): "Add-ons are turned on by HorseBenchSuite. Ask us to add it." | backoffice (later), tests, the seed. On: needs every required add-on on ("Turn on <module name> first.", the name from `modules.name`: "Turn on Parts first." once inventory registers as Parts); already on: nothing changes. Off: core refused ("Core modules can't be turned off."); refused while an on module needs it ("Turn off Manufacturing first.", **a rule foundation added**: needs Derek's OK for the spec); only the switch changes, no data. Unknown business or module: "There is no such business." / "There is no such module." (`P0002`) |
| `foundation_register_module(code, name, core, requires)` | migrations only (not `anon`, `authenticated`, `service_role`) | Every module's first migration. Adds or updates the row; a required module must exist (`23503`) |
| `foundation_register_setup_step(module, title, required, after, screen, add_on)` | migrations only | Every module's migration (CONTRACTS §9). Adds or updates the row; the module and each `after` module must exist (`23503`) |
| `foundation_setup_status()` | none → one row (`done`, `missing` text[]) | The setup list. Signed-in business's details: done when all are filled in (values are checked on save); `missing` in screen order: "Add your legal business name.", "Add your street address.", "Add your city.", "Choose your province or territory.", "Add your postal code.", "Add your phone number.", "Add your GST/HST number, or tick 'Not registered for GST/HST'." No row if nobody is signed in |
| `foundation_setup_overview()` | none → table (`step_no`, `module`, `title`, `required`, `after`, `screen`, `add_on`, `done`, `missing`, `can_start`) | The app shell's setup list. Steps whose module is on, ordered so each comes after its `after` steps (ties by title); each with its module's `<module>_setup_status()` (none yet: not done, "This step isn't ready yet."); `can_start` when every `after` step in the list is done. An `after` module that's off or has no step holds nothing up; steps in an `after` loop come last and can't start |
| `foundation_client_v1` (view) | `id`, `name`, `time_zone`, `currency`, `status` | All modules. Signed-in person's business only (`security_invoker`, row rules); read-only; `authenticated`, `service_role` |
| `foundation_business_v1` (view) | `legal_name`, `street`, `city`, `province`, `postal_code`, `country`, `phone`, `tax_number`, `tax_registered` | `money`, `reports`. Same rules |
| `foundation_user_v1` (view) | `id`, `client_id`, `full_name`, `email`, `role`, `status` | All modules. People in the signed-in person's business. Same rules |
| `foundation_person_name_v1` (view) | `user_id`, `full_name` | jobs, scheduling (slice 5.9). Names only, for every person in the signed-in person's own shop, a tech included. Runs as its owner (a tech reads only their own `users` row) and filters on `foundation_current_client_id()` itself; security barrier; select for `authenticated` and `service_role`, nothing for `anon`; with no signed-in person it shows nothing |
| `foundation_provinces()`, `foundation_details_missing(clients)` | internal | The 13 province codes and names; the missing list for one row |

**Edge Function `invite-user`** (`functions/invite-user/index.ts`, copied to
`supabase/functions/` by `sync_modules.py`; plain `fetch`, no packages). The app calls
`POST /functions/v1/invite-user` with the signed-in person's token and
`{email, full_name, role}` (`owner`/`office`/`tech`), or `{resend: true, user_id}` for Send invite again (slice 5.1). Gateway JWT check left on.

- **People limit (slice 5.10; slice 5.1 refused at the limit):** nothing is refused for the plan. Step 2 is the 6-argument `foundation_add_invited_user_within_plan` (`by_user_id` the caller), which under the business's lock writes the overage row when the shop goes over. After step 3, `foundation_plan_over_sentence`: when it is the over-the-plan sentence, the answer carries it as `over_plan`; within the plan there is no `over_plan`. If that call fails the invite still stands (logged). An undo after step 2 first calls `foundation_undo_plan_overage`.
- **Cancel invite (slice 5.10):** `{ "cancel": true, "user_id" }`; caller checked as below. Bad id: 400 "Choose the person whose invite to cancel." `foundation_cancel_invite_refusal`: "That person isn't in this business." 404 (another business's person and nobody alike), any other sentence 409, step `cancel`. Then our side's undo in its order: directory `remove_login` (hosted; already missing is fine), `foundation_undo_invited_user` (checks again; on failure the directory login is put back), delete the Auth user. Answer `{ok: true, cancelled: true, user_id}`; the email can be invited again. Failures: 502 "The invite couldn't be cancelled." (500 with `left_behind` if a piece couldn't be put back or removed). The overage row stays.
- **Send invite again:** caller checked as below; `foundation_person_in_business` for the caller's business (another business's person and nobody: the same 404). Only `invited` people. Auth invite again (works while they haven't followed a link); if Auth says 422 (they followed the link but never chose a password), a set-password (recovery) email instead, same `redirect_to`. Nothing in the database changes. Answer `{ok: true, resent: true, user_id, email, how: "invite" | "recovery"}`.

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
| At the plan's people limit (before anything is made, or lost to another admin in step 2, undone) | 409 | `limit` | Your plan allows 10 people. Contact us to add more. (the plan's number; "1 person") |
| The limit check itself failed | 502 | `limit` | The invite couldn't be sent (checking the plan's limit). |
| Resend: `user_id` not an id | 400 | `input` | Choose the person to send the invite to again. |
| Resend: another business's person, or nobody | 404 | `resend` | That person isn't in this business. |
| Resend: the person is active or turned off | 409 | `resend` | Only a person who is still invited can get the invite again. |
| Resend: Auth says too soon | 429 | `resend` | An invite was just sent. Wait a minute, then try again. |
| Resend: the email couldn't be sent | 502 | `resend` | The invite couldn't be sent again. |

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
| A scan station (nobody signed in) adds a scan for its own key's business and nothing else: not signed in, exactly the business named, a new row in `scans`, written by our own function, one call, one row; anything else is refused as before (0.17.0) | `foundation_client_id_guard`, `foundation_write_for_device` | `device_write.sql` |
| Another business's `client_id` refused: "This record belongs to another business." plus a `SECURITY:` warning in the server log (user, role, table, own and sent client). Also refused for an app user with no business. Our side (no signed-in user) may set any `client_id` | same trigger | `isolation.sql` |
| `client_id` never changes, our side included: "A record can't be moved to another business." (also logged) | same trigger | `isolation.sql` |
| Not signed in, no `users` row, or disabled: no client data | `foundation_current_client_id()` | `isolation.sql`, `roles.sql` |
| App users can't add or delete a business: "New businesses are set up by HorseBenchSuite." on add; delete matches no rows | `foundation_clients_rules`; no add/delete policy | `isolation.sql` |
| Only an active admin (`owner` code) changes business settings, roles, user status, other people's rows, or removes a user: "Only an admin can change this." Anyone may change their own `full_name`. Since 0.14.0 these app rules also apply inside security definer functions run for an app user, and the row must be in the caller's own business: "This record belongs to another business." | `foundation_clients_rules`, `foundation_users_rules` | `roles.sql`, `our_side.sql` |
| App users (owners too) can't change `clients.plan_code`, `status`, `id`, `created_at` or `users.id`, `email`, `created_at`: "Only HorseBenchSuite can change this." | same triggers | `roles.sql` |
| App users can't add a `users` row: "New people are added with an invite." | `foundation_users_rules` | `roles.sql` |
| At least one active admin, our side included: "This business needs at least one admin." (an invited admin doesn't count; one change at a time per business) | `foundation_users_rules` | `roles.sql` |
| Audit log add-only for everyone: "The audit log can't be changed." on edit, delete or truncate; app users can't add rows: "The audit log is written by the database only." Since 0.14.0 that includes a security definer function run for an app user; only `foundation_audit` (a trigger, `pg_trigger_depth() > 1`) adds rows for an app request (and `foundation_client_id_guard` lets that row through when the person just turned themself off) | `foundation_audit_log_guard` | `audit.sql`, `our_side.sql` |
| Only admins and office read `audit_log`; a tech reads no audit rows (they hold part costs and prices, invoice totals, payments); nobody reads another business's | restrictive read policy `foundation_audit_office_only` (`foundation_caller_is_office()`) with the own-business rule | `audit_readers.sql` |
| An office person reads an audit row only with the permission its table needs (invoices, payments, outside billing and costs `billing`; quotes and change orders `quotes`; vendors `vendors`; vendor costs `see_cost`; time entries `see_others_time`, one's own included; people's certifications, saved warnings that name someone and a production order's steps `certifications`, or the row is about the caller (since 0.14.5; by `user_id` or `person_id`); badges and station keys `stations`; permits, their costs and work order documents `jobs` or `schedule`). A row of any table that holds `cost_cents` or `actual_cost_cents` also needs `see_cost`, one that holds `price_cents` also `see_sale_prices`: the whole row is hidden, not just the number. An admin reads them all | restrictive read policy `foundation_audit_by_permission` with `foundation_audit_rule` | `audit_permissions.sql`, `audit_certifications.sql`, `audit_cert_warnings.sql`, `audit_phase6.sql`, `audit_station_keys.sql` |
| An `account_number` or a `key_hash` (since 0.17.1) of any table is never kept in `audit_log`, only that it was set, changed or cleared; a row that holds one anyway (an account number written before 0.14.2) is read by no app user, admins included | `foundation_audit()`, `foundation_audit_by_permission` | `audit_permissions.sql`, `audit_phase6.sql` |
| Every change needs a person (audit D3, Derek 2026-12-24): a token with the agent mark, an admin's included, changes no role, permission, status, menu, business details or name, and can't invite, send an invite again or cancel one: "A person has to do this." Our side is not affected; an agent may still read | `foundation_person_admin_client()` in `foundation_set_person_permission`, `foundation_set_role_permission`, `foundation_set_person_role`, `foundation_set_person_status`, `foundation_set_person_menu`, `foundation_reset_person_menu`; trigger `foundation_z_person_only` (`foundation_person_only()`) on `clients`, `users`, `client_modules`, `person_menu`, `person_permissions`, `client_role_permissions`; `invite-user` asks `foundation_caller_is_person` with the caller's token | `agent_changes.sql`, `test_invite_user.py` |
| Menu per person (tidiness, not a lock): role defaults; an admin's menu stays whole ("An admin always sees everything."); Money never for a tech ("Money is only for the office." (a tech without `billing`) / "Money needs the invoices and payments permission." (an office person without it); Money can be shown to anyone who has `billing`); only an admin sets or resets ("Only an admin can change this."); same business only ("That person isn't in this business."); off and unbuilt modules and Foundation never in a menu | `foundation_my_modules()`, the set/reset/list functions, trigger `foundation_person_menu_rules` (for every writer, our side too) | `person_menu.sql` |
| The plan's people limit (slice 5.10): an admin's invite and Turn back on past `plans.max_people` people (active or invited; turned-off people hold no seat) are saved, and each such save writes one `foundation_plan_overages` row; the admin is told "You now have 11 people; your plan covers 10. We'll contact you about your plan." Under one lock per business | `foundation_add_invited_user_within_plan`, `foundation_set_person_status`, `foundation_plan_over_sentence`, `invite-user` | `people_actions.sql`, `plan_overages.sql`, `test_invite_user.py` |
| No shop reads, adds, changes or deletes an overage row, its own included | `foundation_plan_overages` row rules (restrictive deny for app users) | `plan_overages.sql`, `isolation.sql` |
| Cancel invite: admin only, own shop, person still invited, never signed in, no data; removes the person, the sign-in and the directory login | `invite-user`, `foundation_cancel_invite_refusal`, `foundation_undo_invited_user` | `plan_overages.sql`, `test_invite_user.py` |
| Changes to `clients` and `users` are audited | trigger `foundation_audit` on both | `audit.sql` |
| `roles`, `plans`, `module_versions` read-only | revoked writes; RLS on, select only | `roles.sql`, `isolation.sql` |
| A business that isn't `active` is locked out: its people read 0 rows and every write is refused; our side and other businesses unaffected; back to `active` gives everything back | `foundation_current_client_id()` | `lockout.sql` |
| No side door for the sign-in email: a signed-in person's own change-email request to Supabase Auth is refused and nothing is left pending; our side's Auth admin change still works | trigger `foundation_refuse_own_email_change` on `auth.users`: refuses any write that puts a value in `email_change` (where Auth keeps a person's own request; an admin change sets `email` directly). The migration also cleared any change already pending | `modules/foundation/tests/test_email_side_door.py` (real Auth API) |
| People see "Admin", never "owner" | role name; every raised message | `words.sql` |
| Only our side creates a business ("New businesses are set up by HorseBenchSuite.") or adds a person (since 0.14.6 "Only an admin can add people, by sending an invite.") | `foundation_create_client_rows`, `foundation_add_invited_user` (role check); undo and owner helpers not executable by app roles | `create_client.sql` |
| Undo is all or nothing and never removes a person or business in use | undo helpers | `create_client.sql` |
| An invited person becomes active when they set their first password; disabled never does | trigger `foundation_activate_invited_user` on `auth.users` | `create_client.sql` |
| Business details are real values, for everyone (the seed too): "Province must be a Canadian province or territory." / "Postal code looks like A1A 1A1." (Canada Post letters: no D F I O Q U, no W Z first) / "GST/HST number looks like 123456789RT0001." / "Enter your GST/HST number, or tick 'Not registered for GST/HST'." (registered, no number) / "Leave the GST/HST number empty when you're not registered for GST/HST." (**added by foundation**: needs Derek's OK for the spec). Saved tidied: trimmed, blank = empty, capitals, postal space added, GST/HST spaces removed. `setup_done_at` set by the database when complete, emptied when something required is cleared; the app can't set it. Only an admin saves them (the `clients` admin rule) | trigger `foundation_clients_rules_details` (after `foundation_clients_rules`) | `setup.sql` |
| Only our side turns modules on or off; app users can't write `client_modules` at all: "Add-ons are turned on by HorseBenchSuite. Ask us to add it." (another business's `client_id` gets the wall's message first). For our side too: core can't be off, requires checked both ways | trigger `foundation_client_modules_rules`; the turn functions | `modules.sql` |
| Turning off deletes nothing; turned back on, the rows are there | only `is_on` and the times change | `modules.sql` |
| Only migrations add modules or setup steps (the service key can't either) | register functions; writes revoked from `anon`, `authenticated`, `service_role` | `modules.sql`, `setup.sql` |
| Every `public` table is protected or on the "not client data" list (`roles`, `plans`, `module_versions`, `modules`, `setup_steps`) | — | `isolation.sql` |
| Files: every storage bucket is private; people read, list, change, add and move files only under `<own client_id>/`; app users delete no `job-photos` file (bucket and its rules are jobs') | checked only: foundation adds no storage rules | `isolation.sql` |

## Tests

`db/tests/` (pgTAP; each makes its own businesses and rolls back, no seed needed):

- `admin_check.sql`: `foundation_caller_is_owner()` and `foundation_caller_is_admin()` agree for an admin, another business's admin, office, tech, an admin of a suspended business, a disabled admin and nobody; the wrapper's body only calls `foundation_caller_is_admin()`; `foundation_client_is_owner` stays closed to signed-in people
- `view_isolation.sql` (audit C11): every `public` view is `security_invoker`, or on the short "filters itself" list (`foundation_person_name_v1`, `inventory_item_v1`, `inventory_job_parts_v1`, `inventory_move_v1`); for each listed view, Priya, Tom, Olive and Otto see some of their own business's rows and none of the other's (Other Shop gets inventory rows inside the test). Once the stations module is there, `stations_scans_v1`, `stations_work_order_scans_v1` and `stations_live_v1` are on the list too, with Stations turned on and scans made for both shops; once `mfg_order_steps_v1` is there it is too, with Manufacturing turned on and a production order made for both
- `definer_anon.sql` (audit T4): every security-definer function in `public` is closed to anon, apart from a named list of 13 open on purpose (each gives anon nothing: null, false or a refusal, checked for foundation's ones). `stations_scan` (slice 6.2) joins the list once it exists, with exactly its five inputs; then a made-up key must get `bad_key`, nothing more, and add no scan
- `isolation_ai_rows.sql` (audit T11): every ai client table (`ai_...`, `agent_log`) has seed rows for Grand River and for Other Shop, though AI is off for Other Shop
- `people_actions.sql` (slice 5.1 step 2, 66 tests, uses the seed): the limit (8 of 9 allowed; since 5.10, 10 of 9 saved, invited, one overage row (the person is taken out again); a turned-off person frees a seat; "1 person"; our-side only); the within-plan add keeps the plain add's checks; the resend lookup (own business only, service key only); Change role (office, tech, other business, anon, service key refused; unknown/null role; works, audited with Dana as actor, same role adds no row; at least one admin); Turn off / back on (refusals; `invited` and unknown statuses refused; back on is `active` with a password, `invited` without; at the limit saved since 5.10; at least one admin); grants. Mutations: counting turned-off people as seats, and no limit on Turn back on, each fail it
- `permissions.sql` (slice 5.1, 76 tests, uses the seed): the fixed list; with no switches Dana and Priya can do all 10 and Tom none (as today); unknown or null names error; nobody signed in, the service key, postgres, a disabled or invited office person and a suspended business's admin get false; only admins set switches (not office, tech, service key, direct writes); first match wins (person, then shop, then built-in), null resets; admin always (even with a stored switch); each change has an audit row by Dana; Other Shop's admin can't read or set Grand River's; the person list; `foundation_caller_is_office()` unchanged. Mutations: layers swapped and "unknown = false" each fail it
- `tests/role_permissions.test.ts` (node): the Settings, Permissions form rules (choices, what gets saved); `tests/role_permissions_add_on.test.ts`: an add-on's permission shows there only while the add-on is on
- `tests/leave_guard.test.ts` (node, audit X8): which link clicks ask before leaving a form with unsaved changes
- `isolation.sql`: finds every `public` table with `client_id` itself, plus a scratch
  `isolation_probe` table protected inside the test. For A→B, A's tech→B and B→A: read,
  change, delete 0 rows, add with the other's `client_id` refused; row counts unchanged;
  anonymous, no-`users`-row and disabled users read 0 rows; fill-in and no-move checks; every
  table protected. Then the same wall checks with the seed's fake shops (Grand River's admin
  and tech against Other Shop, and back), which have rows in every client table: **a client
  table with no rows for a fake shop fails, naming the table and the shop**, so every module's tables
  are checked with real rows. Exception: a shop with the table's add-on off (the table is named
  `<module>_...`, e.g. Other Shop has `inventory` off) needs no rows; the wall checks still prove it
  can't read or write the other shop's. Every client table needs rows for at least one fake shop.
  Needs the seed (a new client table needs seed rows for each shop that has its module on).
  **File storage:** every bucket in `storage.buckets` must be private, and `job-photos` must exist.
  The test puts its own file in every bucket for each fake shop and one outside any business folder.
  For each shop's admin and tech: reads (and lists), changes, deletes none outside its own folder;
  can't add under the other folder or outside any folder; can't move its own file into the other
  folder; file counts unchanged. Anonymous, no-`users`-row and disabled users see and add no files.
  `job-photos`: reads own files, adds in its own folder, deletes nothing, admins included. Deletes
  set `storage.allow_delete_query` as the Storage API does (anyone can set it, so it isn't a wall).
- `roles.sql`: fixed lists, `foundation_current_client_id()` cases, `foundation_caller_is_person()` (a person; the
  agent mark at the top level and in `app_metadata`; the mark set to false; anonymous; no user id; the service key;
  postgres), `foundation_caller_is_office()` and `_admin()`
  (Dana, Priya, Tom from the seed; D's active admin, office, tech, invited admin, disabled tech; no `users` row;
  a suspended business; nobody; the service key), owner-only and last-owner rules.
- `audit.sql`: what gets written, add-only for app users and our side.
- `our_side.sql` (0.14.0, 54 tests, uses the seed): `foundation_request_is_app()` for postgres, the service key, app claims, an unknown role and claims with no role; `foundation_is_our_side()` false for Tom and Olive inside a security definer test function, true for postgres and the service key there; `foundation_client_today` from a definer: another business refused, own business and the no-argument form work; through a definer function Tom can't add a person, change a role or his email, Olive can't change a Grand River person or rename Grand River, can't change the plan or her modules or add a business, can change Otto and her own business; the audit log refuses Tom's inserts (direct and from a definer) and Olive's direct inserts naming her shop, Grand River or no shop; an audit row written from inside a trigger for Olive can name her own shop but never Grand River; Dana's `foundation_set_person_role` and `foundation_set_person_status` still work and are logged; turned-off Tom can't add a row naming Grand River; app users can't run `foundation_add_invited_user_within_plan` (5 or 6 arguments)
- `person_menu.sql` (needs the seed; clears the seed's choices for the people it uses): the table, row rules,
- `menu_permissions.sql` (slice 5.1, 36 tests, uses the seed): with the seed's switches every active person's menu equals the old rule's; Tom (tech) with `billing` on sees Money and his own choice still hides it; techs' shop default on: Marcus sees it, Other Shop's Otto doesn't; Priya (office) with `billing` off doesn't, can't be shown it (admin or our side), with the new reason; office shop default off; an admin always; Customers and Scheduling don't follow their permissions; an invited office person has no Money; the two helpers are internal. Mutation: the old tech rule fails 7 tests
- `vendors_permission.sql` (slice 5.4, 26 tests, uses the seed): `vendors` is on the list ("Add and change vendors", office on, tech off, right after customers; 11 in all); version 0.10.0; Dana and Priya can, Tom, Marcus and Otto can't; Tom with the switch on can, Marcus still can't; Priya with it off can't, back to default can; audit rows by Dana; techs' shop default on lets Marcus in, not Other Shop's Otto; office default off shuts Priya out; an admin always; Priya (office) and Olive (other shop's admin) can't set it; a person's list shows it between customers and jobs. Mutation: office off, tech on fails 8 tests
- `quotes_permissions.sql` (slice 5.5, 33 tests, uses the seed): `quotes` ("Write quotes and change orders", office on, tech off) and `approve_quotes` ("Approve quotes to send", office off, tech off) on the list right after billing; 13 in all; version 0.11.0; Dana and Olive have both, Priya writes but can't approve, Tom, Marcus and Otto neither; Priya's approve switch on lets her approve; Tom's quotes switch on lets him write but not approve; Priya's quotes switch off shuts her out and leaves her approve switch; back to defaults; office default for approve on, for quotes off; techs' default for quotes on lets Marcus in, not Other Shop's Otto; an admin always; Priya and Olive (other shop) can't set them; audit rows; a person's list shows both between billing and certifications. Mutation: office on for approve_quotes fails 3 tests
- `buy_permission.sql` (slice 5.7, 24 tests, uses the seed): `buy` ("Order and receive parts on the to-buy list", office on, tech off) on the list right after stock; version 0.11.1; Dana, Priya and Olive can, Tom, Marcus and Otto can't; Tom with the switch on can, Marcus still can't; Priya with it off can't, back to default can; audit rows by Dana; techs' shop default on lets Marcus in, not Other Shop's Otto; office default off shuts Priya out; an admin always; Priya and Olive (other shop) can't set it; a person's list shows it between stock and billing. It doesn't count the whole list
- `manuals_permission.sql` (slice 6.1, 24 tests, uses the seed, turns Manuals on and off itself): `manuals` ("Add and archive manuals", office on, tech off) is on the list, with `stations` and `manufacturing` the only ones with an add-on; defaults for all six people; a person's list shows it only while their own business has Manuals on; Tom with the switch on can, Marcus still can't; Priya with it off can't, back to default can; audit rows by Dana; techs' shop default stays in its shop; Priya and Olive (other shop) can't set it for Grand River; turning the add-on off and on keeps Tom's switch
- `stations_permission.sql` and `manufacturing_permission.sql` (slices 6.2 and 6.3, 25 tests each, use the seed): the same checks for `stations` ("Manage stations, keys and badges") and `manufacturing` ("Plan production"), plus: Manuals on doesn't show them
- `plan_overages.sql` (slice 5.10, 57 tests, uses the seed and a test plan): the table's columns; within the plan no row and no sentence; past it the invite is saved and one row (person, count, plan, by the admin, not emailed); the 5-argument add records too, by nobody; one row per save; the sentence for our side and for Dana, refused for another shop and for Priya; Turn off writes no row; Turn back on past the plan writes one by Dana, within the plan none; Dana, Olive, Priya and Tom read 0 rows (Other Shop has its own row); Dana and Olive can't insert, Dana's update and delete reach nothing; a visitor reads 0 and can't insert; our side reads all and marks one emailed; `foundation_undo_plan_overage` removes a not-emailed row and keeps an emailed one; the Cancel invite check both ways (can; signed in; active; has data; another shop; nobody); our side's undo removes the person; grants; version
- `overage_claim.sql` (0.14.1, 27 tests, uses the seed): `email_claimed_at` (timestamptz, no default); the service key may set it and nothing else new; an admin reads no rows and, like anon, can't run `foundation_claim_overages` (only the service key can); a claim of 1 takes the oldest unsent, unclaimed row; the next takes the rest oldest first, skipping a row claimed 5 minutes ago and a sent row and retaking one claimed 11 minutes ago; a third returns nothing; stamps, and claiming doesn't mark a row sent; returns setof the table; uses FOR UPDATE SKIP LOCKED; limits 0, 501 and null refused; version. `test_overage_claim.py`: a claim through PostgREST with the service key, made while another connection holds its claim open, gets the next row at once; two PostgREST claims released together get different rows; the anon key can't claim
- `person_name.sql` (slice 5.9, 27 tests, uses the seed): `foundation_person_name_v1` has only `user_id` and `full_name` and is a security barrier; Tom, Marcus, Priya (Grand River) and Olive, Otto (Other Shop) each see every name in their own shop and none of the other's; the names are the people's own full names (Sofia, Priya); Tom still reads only his own `users` and `foundation_user_v1` row; no email, role or status to ask for; Tom can't change a name through it; Otto's own filter function is never shown a Grand River name; anon has no select; postgres with no signed-in person sees none; a turned-off person (Tom) and everyone in a suspended or closed shop read no names; version 0.12.0
  audit, the functions exist; role defaults for Dana, Priya, Tom, Olive, Otto (Reports and Foundation never);
  a choice changes only that person; a choice equal to the default stores nothing; reset; the admin list;
  the four refusals and "There is no such module."; direct writes refused for app users; the table's rules
  hold for our side; Other Shop can't read, set or reset Grand River's.
- `own_only.sql` (needs the seed): Tom, Marcus, Jordan and Otto (techs) read only their own `users` row (email),
  `foundation_user_v1` row and `person_menu` rows; Tom's own choice still shapes his menu; Priya, Dana and Olive read
  everyone in their own business and nothing of the other; both rules are restrictive and use `foundation_caller_is_office()`.
- `audit_permissions.sql` (0.14.2, uses the seed): Priya reads every row by default; each permission off by itself, then all off, she reads none of its rows and no row with a cost, price, amount or total, but still jobs and customers; Dana reads all, Tom none (even with `billing` on); account numbers set, changed and cleared are never kept; an older row holding one is hidden from Dana too; an unlisted table is admins only; every audited table has a rule; Olive reads none of Grand River's
- `agent_changes.sql` (0.14.3, uses the seed): 13 changes with Dana's agent-marked token (mark at the top level, then in `app_metadata`) are refused and nothing changes; Dana herself makes all 13; Tom's agent can't change his name; an admin's agent may read menus, permissions and the plan sentence; the service key still works; every changing function signed-in people can run is on the list, and the four that are our side's refuse; the six tables have the trigger. `test_invite_user.py`: an agent-marked admin token can't invite, resend or cancel (both modes)
- `audit_certifications.sql` (0.14.4, 13 tests, uses the seed): Priya reads the audit rows about people's certifications by default, none with `certifications` off, all again with it on, and always the kinds and what a work order needs; Dana reads all, Tom none, Olive none of Grand River's; a permit cost's audit row needs `see_cost`, and `jobs` or `schedule`
- `audit_cert_warnings.sql` (0.14.5, 15 tests, uses the seed): keeping a `job_cert_warnings` row writes one audit row; Dana reads it, Priya only with `certifications` on or when it names her (before and after the change), Tom (tech) none, Olive none; the same for certifications; time entries unchanged
- `audit_readers.sql` (needs the seed): the seed left part, invoice and payment audit rows; Tom, Marcus and
  Otto (techs) read 0 audit rows; Priya (office) and Dana and Olive (admins) read their own business's and
  none of the other's; `foundation_current_role()` cases.
- `create_client.sql`: every helper refused for anonymous, owner, office and tech; the service
  key creates a business and invited people; each refusal; `foundation_client_is_owner` cases;
  invited → active (and not on a link alone, not for disabled); undo leaves nothing but marked
  audit rows; each undo refusal; Auth user can't go before its `users` row.

- `lockout.sql`: a business suspended, then closed: its tech and admin (already signed in)
  read 0 rows from every client table and every write is refused; the other business and our
  side are unaffected; back to `active`, every row is back; `foundation_my_status()` cases.
  Before the lock-out it checks only the tables where our side sees rows for the business (always
  foundation's own), so other modules' client tables with no rows for it don't break it.
- `words.sql`: the `owner` role is shown as Admin; no foundation message says "owner".
- `client_today.sql`: both forms exist, stable, empty `search_path`, return a date; Grand River's
  admin and Other Shop's tech get their own shop's date (worked out by hand); two test businesses
  in Kiritimati (UTC+14) and Pago Pago (UTC-11) get their own dates, and one of them always differs
  from UTC's; another business refused; anonymous, no `users` row, disabled, suspended refused;
  our side gets any named business, refused with no argument, unknown or null business.
- `modules.sql`: the module list; Grand River's `foundation_my_modules()` = 6 core + inventory,
  reports and ai (9), Other Shop's = core only (from the seed); `foundation_module_is_on`; app users and the service key can't register
  modules; app users can't turn modules on or off or write `client_modules`; requires, core and
  "needed by" refusals; off and back on keeps the rows; a new business gets exactly the core
  modules and the undo removes them.
- `setup.sql`: fake shops "done" (details from the seed); a
  brand-new business lists every missing field; each bad value refused with its message;
  tidying; only an admin saves; another business's row untouched; `setup_done_at` the
  database's; `setup_steps` and its register function refused for app users and the service
  key; the overview's order, `can_start`, modules off left out (comparing only the foundation
  and inventory steps, so core modules' own steps don't break it); the three views.

`isolation.sql` and `lockout.sql` turn on a module for each of their businesses, so
`client_modules` has rows to check.

`tests/business_details.test.ts` (`node --test modules/foundation/tests/business_details.test.ts`):
the screen's field checks, tidying, and that every message is word for word the migration's.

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
answer has a `detail`. Slice 5.1: the people limit (Grand River on a test-only plan with room for
one more: one invite 200, the next 409 `limit` with the plan's sentence, nothing made, no email);
Send invite again (a second invite email; after the link is followed, a set-password email to the
same page; that link sets a password → `active` → refused); its refusals (office, tech, another
business's admin and person, an active or turned-off person, a bad id; no email). Each test's
people are removed right after it (Grand River has 8 of 10 seats). Takes a few minutes (three
server starts).
`db/tests/invite_password.sql` (pgTAP): invited → active when a random hash is replaced by a
chosen one; not on following the link, the same hash written back, or a cleared hash;
disabled and active unchanged.

Last run: see the newest line under Changes.

## Screens

`ui/` (imported by the shell as `@modules/foundation/ui`): `BusinessDetails` (component, prop
`onSaved?: () => void`) and `BUSINESS_DETAILS_ROUTE` = `/setup/business-details` (same as
`setup_steps.screen`). Form layout. Admin only (others see "Only an admin can change business
details. Ask your admin."). Legal name, Street address, City, Province or territory (list of
the 13), Postal code, Phone, GST/HST number, "Not registered for GST/HST" tick box (disables
the number). Each field checked on leaving and again on Save with the spec's words
(`ui/businessDetailsRules.ts`); on Save, an error box with "Copy details" lists every problem;
a database refusal shows its own message. "Save business details" (disabled and "Saving…"
while saving); "Saved." only after the database returns the row. Loading, load-failed ("Try
again") states. Closing the tab with unsaved changes asks first (in-app leaving: the shell's
router). The province list and tick box are the shared `SelectField` and `CheckboxField`
(`@/components/app/ChoiceFields`). The shell wires the route, menu and Setup list.
The app bundles module screens because shell's Vite config has `resolve.dedupe` and its
`tsconfig.app.json` has `paths` for the app's packages; a new package a screen needs goes in both. Type-check and lint of `ui/` pass with the app's settings.

`RolePermissions` and `ROLE_PERMISSIONS_ROUTE` = `/settings/permissions` (foundation's suggestion; the shell decides): **Settings, Permissions** (slice 5.1). Form layout, admin only (others see "Only an admin can change permissions. Ask your admin."). Under a line saying what the page is for, each permission's label with two choices, Office and Tech: "Default (on)" or "Default (off)" (the built-in default), On, Off (`ui/rolePermissionsRules.ts`). "Save permissions" sends only the changed choices through `foundation_set_role_permission`, then reads the shop defaults back: "Saved." only when they match. A refusal shows the database's own sentence. Leaving with unsaved changes asks first (`useAskBeforeLeaving`). Type-check passes with the app's settings (checked with a scratch tsconfig: the shell doesn't import it yet).

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| seed rows | foundation → shell | The fake shops' business details and module rows (mail 2026-12-04) | done (shell a8bc336) |
| app wiring | foundation → shell | Vite `resolve.dedupe`, route, Setup list, move `SelectField`/`CheckboxField` (mail 2026-12-04) | done (shell a8bc336) |
| permissions route | foundation → shell | Settings, Permissions route, menu entry and screenshots for `RolePermissions` (mail 2026-12-19) | open |
| invite limit, Send invite again | people → foundation | `invite-user` refuses past `plans.max_people`; resend for invited people (mail 2026-12-19) | done (branch foundation/slice-5-1) |
| role and status functions | people → foundation | `foundation_set_person_role`, `foundation_set_person_status` (mail 2026-12-19) | done (branch foundation/slice-5-1); DEPENDENCIES.md lines asked of the overseer |
| permission seed | shell → foundation | 4 seed rows equal to the defaults, for isolation.sql (overseer 2026-12-19) | columns sent; shell seeds |
| techs read audit rows | inventory → foundation | `audit_log` showed techs part costs and prices (and money figures) (mail 2026-12-10) | done: only admin and office read it |

## Known limits

- A refused save is only in the server log, not `audit_log` (it's rolled back with the save).
- Deleting or undoing a business leaves its `audit_log` rows (they can't be deleted).
- `users.id` points at `auth.users` with no cascade: an Auth user with a `users` row can't be
  deleted until the row is.
- The people limit covers an admin's invite and Turn back on. Our side's `foundation_add_invited_user` and the create-client script don't check it (on purpose: HorseBenchSuite may add past a plan).
- `invite-user`: if step 2 or 3 fails, the invite email is already sent; its link is dead after
  the undo. The refusal for an email with a sign-in still differs from success (by design: the
  admin has to know the invite didn't go), but it no longer says where the email is. Our side's
  create-client script still uses Auth's plain invite, which re-sends to an unconfirmed user
  (backoffice's script must check first).

- Turning modules on or off isn't audited yet (`client_modules` has no audit trigger).
- Nothing checks the plan when an add-on is turned on (billing is backoffice's, later).
- The phone number is only checked for being filled in.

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
- 2026-12-05: slice (d): business details on `clients` (checked, tidied, `setup_done_at` by the
  database); `modules` (every module registered), `client_modules`, `setup_steps`; my_modules,
  module_is_on, turn on/off, register module/step, setup_status, setup_overview; the three views;
  new businesses get the core modules; Business details screen in `ui/`; `modules.sql`,
  `setup.sql`, `business_details.test.ts`
- 2026-12-05: Phase 0 wrap-up: `module_versions` foundation 0.1.0 (new migration; `roles.sql` now
  expects 0.1.0); seed-stopgap lines out of `modules.sql`/`setup.sql`; Business details uses the
  shared `ChoiceFields`, `ui/fields.tsx` deleted (pgTAP 485 passed, 0 failed; Playwright 62 passed)
- 2026-12-05: `lockout.sql` test 5 and `setup.sql` tests 43, 49 no longer assume foundation is the
  only module (people's and customers' requests); same meaning, each still fails when its rule is broken
- 2026-12-05: `isolation.sql` also runs the wall checks with the seed's fake shops and fails on a
  client table with no rows for both (finding #48). It found one: the seed has no `people_settings`
  rows, so pgTAP shows 1 failure until the seed has them
- 2026-12-06: `foundation_client_today()` and `foundation_client_today(client_id)`: the shop's date in its
  own time zone, for scheduling and jobs (finding #54); `client_today.sql`; version 0.2.0 (`roles.sql` expects it)
- 2026-12-06: docs only: inside a trigger or `security definer` function use
  `foundation_client_today(client_id)`; the no-argument form refuses there (finding #55)
- 2026-12-07: `isolation.sql` covers file storage (slice (i)): every bucket private, each shop's
  folder walled off, `job-photos` exists and app users can't delete from it
- 2026-12-09: `isolation.sql`: a fake shop with a table's add-on off needs no rows in it (Other Shop,
  `inventory`); every table still needs rows for each shop with the module on, and for one shop at least
- 2026-12-09: `modules.sql` expects "Turn on Parts first." (Derek, DECISIONS 2026-12-09: the shop-facing
  name is Parts; inventory re-registers its name in slice (l))
- 2026-12-10: only admins and office read `audit_log`; techs read none (inventory's request, overseer
  2026-12-10; Derek's part-price rule); `foundation_current_role()`; `audit_readers.sql`; version 0.3.0
- 2026-12-10: Menu per person (Derek, 2026-12-10): `person_menu`, `in_menu` in `foundation_my_modules()`, the set,
  reset and list functions, `modules.built` and `foundation_mark_module_built` (accepted by the overseer);
  `person_menu.sql`; version 0.4.0
- 2026-12-10: `foundation_person_menu` columns as people asked: `module_code` (was `code`), `changeable` (was
  `can_change`)
- 2026-12-10: `foundation_caller_is_office()` and `foundation_caller_is_admin()`, the one role list (Derek, outside
  audit B7); `audit_log`'s rule and the menu's admin check use them; version 0.5.0
- 2026-12-12: `foundation_caller_is_person()`, the one "is this a person?" check (Derek, outside audit C2);
  version 0.6.0
- 2026-12-12: own only for techs (Derek, outside audit C3): restrictive read rules `foundation_users_own_or_office`
  and `foundation_person_menu_own_or_office`: a person reads their own `users` row and `person_menu` rows; office and
  admin (`foundation_caller_is_office()`) read everyone in their business. Test `own_only.sql`. Version 0.7.0
- 2026-12-12: `isolation.sql` covers ai (slice m): `ai_settings` and `agent_log` named as client tables;
  `ai_model_prices` and `ai_catalog` on the not-client-data list, with no app rights at all, reading included
- 2026-12-12: `modules.sql` and `person_menu.sql` expect Grand River's 9 modules (AI on in the seed; Derek,
  DECISIONS 2026-12-12)
- 2026-12-17: one admin check (Derek, outside audit C10): `foundation_caller_is_owner()` now just calls
  `foundation_caller_is_admin()`; `foundation_client_is_owner(auth_id)` stays separate (our side, no JWT). Test
  `admin_check.sql`. Version 0.8.0
- 2026-12-17: view isolation (Derek, outside audit C11): test `view_isolation.sql`, the view sweep and the
  "filters itself" list. No code change
- 2026-12-18: Business details asks before a menu link leaves unsaved changes, not only on closing the tab
  (audit X8; `ui/leaveGuard.ts`, `ui/leaveGuardRules.ts`). Tests `definer_anon.sql` (T4), `isolation_ai_rows.sql`
  (T11), `leave_guard.test.ts`. Three stale lines fixed (ai built; one `foundation_my_modules()` row; 9 modules)
- 2026-12-19: roles and switches (Phase 5 slice 5.1, step 1): `foundation_permissions` (view), `client_role_permissions`, `person_permissions`, `foundation_caller_can`, the two set functions, `foundation_person_permissions`, the Settings, Permissions screen. Tests `permissions.sql`, `role_permissions.test.ts`. Version 0.9.0
- 2026-12-19: people's slice 5.1 step 2 asks (Phase 5 slice 5.1): the plan's people limit (`foundation_plan_refusal`, `foundation_add_invited_user_within_plan`; active and invited people count, turned-off people don't), `invite-user` refuses at the limit (409 `limit`) and does Send invite again (`{resend: true, user_id}`; `foundation_person_in_business`), `foundation_set_person_role`, `foundation_set_person_status` (back on: active with a password, else invited; limit applies). Version stays 0.9.0 (same unmerged slice). Tests `people_actions.sql` 65 pass; `test_invite_user.py` 36 pass (new limit and resend tests; each test's people now removed right after it); full pgTAP 4074 with only the 6 isolation checks waiting on shell's seed rows; Playwright 337, node, probes, known answer 16/0 all pass [measured].
- 2026-12-19: the menu follows permissions (slice 5.1, shell's request approved by the overseer): Money shows for a person with `billing`, not for office (`20261219183000_menu_follows_billing.sql`: `foundation_my_modules`, `foundation_person_menu`, `foundation_set_person_menu`, the `person_menu` rule; internal `foundation_person_can`, `foundation_money_refusal`). Customers and Scheduling unchanged (see the migration). New sentence "Money needs the invoices and payments permission." Tests `menu_permissions.sql` 36 pass; `person_menu.sql`, `permissions.sql`, `definer_anon.sql` unchanged and pass [measured]. Version stays 0.9.0.
- 2026-12-21: the `vendors` permission (Phase 5 slice 5.4): `20261221020000_vendors_permission.sql` adds it to `foundation_permissions` ("Add and change vendors", office on, tech off, sort order 15). No function changes. Version 0.10.0. New test `vendors_permission.sql` (26); `permissions.sql` tests 1, 69, 72, 74 and `roles.sql` test 3 changed for the 11th row and the version (approved by the overseer 2026-12-21). The Permissions screens show one more row.
- 2026-12-23: our side from the request (AUDIT_LOG P5-3, overseer approved): `20261223050000_our_side_from_request.sql` adds `foundation_request_is_app()` and makes `foundation_is_our_side()`, `foundation_users_rules`, `foundation_clients_rules`, `foundation_client_modules_rules`, `foundation_client_id_guard` and `foundation_audit_log_guard` decide "app user" from the request (claims role), not `current_user`, so a security definer function run for Tom or Olive is no longer our side. users and clients rules also refuse another business's row for an app request. `foundation_client_today(client_id)` now refuses another business from definer callers too. `foundation_person_menu_rules` and `foundation_permission_rules` unchanged on purpose. Foundation 0.14.0. New `our_side.sql` (54 tests)
- 2026-12-23: the overage claim (backoffice's request, overseer approved): `20261223060000_overage_claim.sql` adds `foundation_plan_overages.email_claimed_at` and `foundation_claim_overages(p_limit)` (service key only, FOR UPDATE SKIP LOCKED, a 10-minute retry) so two runs never email the same row. Foundation 0.14.1. New `overage_claim.sql` and `test_overage_claim.py`
- 2026-12-24: audit rows follow permissions (outside audit D2): `20261224010000_audit_log_permissions.sql` adds `foundation_audit_rule(table_name)` and the read policy `foundation_audit_by_permission`, and `foundation_audit()` no longer keeps account numbers. Foundation 0.14.2. New `audit_permissions.sql`
- 2026-12-24: every change needs a person (outside audit D3, Derek): `20261224020000_person_only.sql` adds `foundation_person_admin_client()` and `foundation_person_only()`, and `invite-user` refuses an agent's token. Foundation 0.14.3. New `agent_changes.sql`; one new test in `test_invite_user.py`
- 2026-12-24: audit rows about people's certifications need `certifications` (outside audit D5, people's request), and `job_permit_costs` (jobs, audit D6) has its rule: `20261224160000_audit_certifications.sql`. The permission's label is now "See and record other people's certifications" (`permissions.sql` and `quotes_permissions.sql` say so too). Foundation 0.14.4. New `audit_certifications.sql`
- 2026-12-24: audit rows of jobs' `job_cert_warnings` (audit D5) have the `certifications` rule, and a person reads the ones about themselves, certifications included: `20261224180000_audit_cert_warnings.sql`. Foundation 0.14.5. New `audit_cert_warnings.sql`
- 2026-12-27: `foundation_add_invited_user` refuses an app user with "Only an admin can add people, by sending an invite." (exploratory pass #22): `20261227100100_add_person_words.sql`. Foundation 0.14.6. `create_client.sql` and `agent_changes.sql` expect the new words
- 2026-12-31: the `manuals` permission (Phase 6 slice 6.1): `20261231141252_manuals_permission.sql` adds it to `foundation_permissions` ("Add and archive manuals", office on, tech off, sort order 110) with a new column `add_on`, and `foundation_person_permissions` leaves out a permission whose add-on is off. Version 0.15.0. New test `manuals_permission.sql`; `permissions.sql`, `quotes_permissions.sql` and `vendors_permission.sql` count 15, and the 7 version lines say 0.15.0
- 2026-12-31: the `stations` and `manufacturing` permissions (Phase 6 slices 6.2 and 6.3): `20261231141352_stations_manufacturing.sql` adds them to `foundation_permissions` (office on, tech off, sort orders 120 and 130, each with its add-on). No function changes. Settings, Permissions (`RolePermissions`) leaves out a permission whose add-on is off, as the Person page does (0.15.0 had missed it). Version 0.16.0. New tests `stations_permission.sql` and `manufacturing_permission.sql`; `permissions.sql`, `quotes_permissions.sql` and `vendors_permission.sql` count 17, `manuals_permission.sql` lists the three add-on permissions, and the 7 version lines say 0.16.0
- 2026-12-21: the `quotes` and `approve_quotes` permissions (Phase 5 slice 5.5): `20261222010000_quotes_permissions.sql` adds them to `foundation_permissions` ("Write quotes and change orders", office on, tech off; "Approve quotes to send", office off, tech off; sort orders 55 and 56). No function changes. Version 0.11.0. New test `quotes_permissions.sql` (33); `permissions.sql` tests 1, 69, 72, 74, `roles.sql` test 3 and `vendors_permission.sql` tests 3 and 4 changed for the 13 rows and the version (approved by the overseer 2026-12-21). The Permissions screens show two more rows.
- 2026-12-23: the `buy` permission (Phase 5 slice 5.7): `20261223010000_buy_permission.sql` adds it to `foundation_permissions` ("Order and receive parts on the to-buy list", office on, tech off, sort order 45). No function changes. Version 0.11.1. New test `buy_permission.sql` (24); `permissions.sql` tests 1, 69, 72, 74, `vendors_permission.sql` test 3 and `quotes_permissions.sql` test 3 count 14; the version lines in `roles.sql`, `vendors_permission.sql` and `quotes_permissions.sql` say 0.11.1 (approved by the overseer 2026-12-23). The Permissions screens show one more row.
- 2026-12-23: the names view (Phase 5 slice 5.9): `20261223030000_person_name_view.sql` adds `foundation_person_name_v1` (user_id, full_name, own shop only, runs as its owner, security barrier) so techs see names on jobs and the schedule. Version 0.12.0. New test `person_name.sql` (27); `view_isolation.sql` puts the view on its "filters itself" list; the version lines in `roles.sql`, `vendors_permission.sql`, `quotes_permissions.sql` and `buy_permission.sql` say 0.12.0 (approved by the overseer 2026-12-23). `own_only.sql` unchanged.
- 2026-12-23: over the plan and Cancel invite (Phase 5 slice 5.10): `20261223040000_plan_overages.sql` adds `foundation_plan_overages` (our side only), saves invites and Turn back on past the plan's limit with an overage row, `foundation_plan_over_sentence`, `foundation_cancel_invite_refusal`, `foundation_undo_plan_overage`, and a 6-argument within-plan add (`by_user_id`). `invite-user`: no limit refusal, `over_plan` in the answer, Cancel invite, undo removes the overage row. Version 0.13.0. New test `plan_overages.sql`; `people_actions.sql` and `test_invite_user.py`'s limit test say "saved and recorded" instead of "refused", and `test_invite_user.py` gains 3 Cancel invite tests (approved by the overseer 2026-12-23).
- 2026-12-31: `see_cost` is now called "See costs (parts, permits, outside work)" on the Permissions screens (was "See part cost"; it also covers permit and outside work costs). The key is unchanged. The label is in `20261231141352_stations_manufacturing.sql`, which was not on main yet, so there is no new migration or version. `permissions.sql` test 1 changed for the new words (approved by the overseer 2026-12-31).
- 2026-12-31: tests only, for the Phase 6 modules (approved by the overseer 2026-12-31). `isolation.sql`: tables not named after their module (`mfg_...` for manufacturing; `station_keys`, `badges`, `scans` for stations) count as that module's, so they may be empty for a shop that has it off; both directions of the wall are still checked, and a new test pins which names count. `definer_anon.sql`: `stations_scan` is open to anon once it exists, and a made-up key must get `bad_key`.
- 2026-12-31: tests only: `isolation.sql` counts a table that refuses anon outright (permission denied, 42501) as anon seeing nothing, for any table; any other error, or a signed-in person refused, still stops the test. A scratch table closed to anon (`isolation_probe_closed`) covers it (approved by the overseer 2026-12-31).
- 2026-12-31: tests only: `permissions.sql` turns Manuals, Stations and Manufacturing off for Grand River before it checks Tom's list, so the 14 rows hold whatever add-ons the seed turns on; a new test turns all three on and expects their three rows after the 14 (approved by the overseer 2026-12-31).
- 2026-12-31: a scan station adds its scans (slice 6.2, overseer approved; stations SPEC, Constraints): `20261231185900_device_write.sql` adds `foundation_write_for_device(client_id)` and lets `foundation_client_id_guard` take one new `public.scans` row for the business it names, when nobody is signed in, in that one call. Everything else is refused as before. Version 0.17.0. New test `device_write.sql`; `view_isolation.sql` lists stations' three views once the module is there; the 7 version lines say 0.17.0.
- 2026-12-31: tests only: `modules.sql` and `person_menu.sql` set Grand River's add-ons themselves (Parts, Reports and AI on, the rest off), so their lists hold whatever the seed turns on; new tests turn Manufacturing on and expect it in the module list, the menus (admin, office, tech) and the admin screen's list, and not in Other Shop's (approved by the overseer 2026-12-31).
- 2026-12-31: tests only: `isolation.sql`'s job-photos checks expect this test's own file plus any the seed has, so they hold whether `tools/seed_photo_files.py` ran before or after; a new check makes sure both shops have a photo to read (approved by the overseer 2026-12-31).
- 2027-01-01: tests only: `modules.sql` deletes Other Shop's add-on rows before it starts (inside its rollback), so "the core modules only" and "no add-on rows after every refused try" hold whatever the seed turns on (Manuals is coming on for both shops). Asked by shell.
- 2027-01-01: tests only: `person_menu.sql` also deletes Other Shop's add-on rows before it starts, so its menus hold whatever the seed turns on; new tests turn Manuals on for both shops and Stations on for Grand River and expect them in the menus (admin, office, tech), the module list and the admin screen's list, with Other Shop getting Manuals only (given by the overseer 2027-01-01).
- 2027-01-01: Phase 6 outside audit, E11 (overseer): `20270101152500_audit_phase6.sql` adds eight tables to `foundation_audit_rule` (`manuals`, `stations`, `mfg_products`, `mfg_bom_lines`, `mfg_routing_steps`, `mfg_orders` office; `badges` the stations permission; `mfg_order_steps` certifications or the person named), and `foundation_audit()` hides `key_hash` as it hides `account_number`. `manual_pages` has no rule on purpose: it isn't audited. Version 0.17.1; the 7 version lines say so. New test `audit_phase6.sql`. `view_isolation.sql` turns Stations on for both shops and lists `mfg_order_steps_v1` once it is there.
- 2027-01-01: audit E11 follow-up (overseer): `20270101201500_audit_station_keys.sql` gives `station_keys` the stations rule in `foundation_audit_rule`, the same as `badges`. Stations attaches the audit trigger itself. Version 0.17.2; the 7 version lines say so. New test `audit_station_keys.sql` uses the real table.
