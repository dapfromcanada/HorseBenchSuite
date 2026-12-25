# MODULE: backoffice

**Version:** 0.1.0 · **Status:** slice (c) built (the directory, the create-client script); slice 5.10 built (overage emails) · **Last verified against code:** the commit that adds the overage emails (see Changes)
**Owner of:** the `directory` schema · **Depends on:** foundation (create and undo helpers, plans, time zone check, `foundation_plan_overages`)

Keep this file short: two pages at most. It describes what the code does now, not plans.
Plans go in GitHub issues. Update it on every commit that changes this module.

## What it does, in one sentence

Keeps the directory (where each hosted business lives, found at sign-in by email, with no client
business data and never an admin key) and creates businesses with their first Admin (the
create-client script), and emails our side each time a shop goes over its plan (overage emails).
Update rollout and billing: not built yet.

**Hosted only.** A self-hosted copy runs the same migration, so the `directory` schema exists
there, but it stays empty and the app never calls it. Nothing in a business's own database needs
a directory row.

## Tables it owns

All in schema `directory` (migration `db/migrations/20261203120000_directory.sql`). No app role
(`anon`, `authenticated`) and not even `service_role` can read or write them directly: privileges
revoked, row rules on with no policies. Only the two functions below get in (they run as the owner).

| Table | What one row is | Key columns |
| --- | --- | --- |
| `directory.clients` | One business and where it lives | `client_id` uuid key; `name`; `api_url` (`http(s)://...`); `public_key` (public key only, checked); `plan_code`; `placement` `own`/`pod`; `pod_name` (empty unless `pod`, required for `pod`); `app_version`; `status` `active`/`suspended`/`closed`/`moving`; `updated_at` |
| `directory.logins` | One sign-in email and its business | `email_hash` text key (HMAC-SHA256, 64 hex); `client_id` → `directory.clients`. One email, one business |
| `directory.default_address` | Where an unknown email is sent (at most one row) | `api_url`, `public_key` (checked), `updated_at` |
| `directory.hash_key` | The email hash key (one row) | `key` bytea, 32 random bytes |

**The email hash key** is made by the migration on the database it runs on
(`gen_random_bytes(32)`) and kept in `directory.hash_key`, readable only inside the directory's
own functions. It is never in Git. A `db reset` makes a new key; fine, since no hash is stored
outside the database. (Vault was not used: a locked table is simpler and just as closed here.)

**The default address** is a row written by `backoffice_directory_write('set_default', ...)`,
never in Git. Locally `tools/set_local_directory.py` writes it (with the local public key) along
with the fake shops' rows, after each `db reset`. Until it is set, every lookup is refused the same way, known email
or not ("Sign-in isn't set up yet: the directory has no default address.").

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `foundation_create_client_rows(...)`, `foundation_undo_create_client(client_id)` | foundation | create-client steps 2 and its undo |
| `plans` (`code`), `foundation_is_time_zone(zone)` | foundation | create-client checks the plan and time zone before anything is made |
| `foundation_plan_overages` (claims unsent rows with `foundation_claim_overages`; sets `emailed_at`, gives back `email_claimed_at`), `clients` (name, plan, time zone), `users` (name, email) | foundation | overage emails, service key only |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `directory_lookup(email text)` returns table (`api_url`, `public_key`, `status`) | Anyone (`anon`, `authenticated`, `service_role`). Always exactly one row. Email is trimmed and lower-cased before hashing. Unknown (or empty) email: the default address with status `active`. No call limit (Phase 0) | app shell sign-in and reset (hosted mode only) |
| `backoffice_directory_write(action text, args jsonb default '{}')` returns jsonb (`{"ok":true,...}`) | Our side only (`service_role`, or `postgres` for seed/tests). Anyone else: "New businesses are set up by HorseBenchSuite." (42501). Actions and `args` keys below | create-client script (hosted mode), `invite-user` (hosted only), the seed |

`backoffice_directory_write` actions:

| `action` | `args` | Does |
| --- | --- | --- |
| `add_client` | `client_id`, `name`, `api_url`, `public_key`, optional `plan_code`, `placement` (`own`), `pod_name`, `app_version`, `status` (`active`) | Adds a business |
| `set_status` | `client_id`, `status` | Changes its status |
| `set_address` | `client_id`, any of `api_url`, `public_key`, `placement`, `pod_name` | Changes where it lives |
| `remove_client` | `client_id` | Removes it; refused while it has logins. For "all or nothing" undo |
| `add_login` | `client_id`, `email` (plain; hashed inside) | Adds a sign-in email; refused if that email (any case) already has one |
| `remove_login` | `email` | Removes it (any case) |
| `set_default` | `api_url`, `public_key` | Sets the default address |

Errors: `22023` bad input or a non-public key; `P0002` no such client or login; `23505` email
already used; `P0001` remove_client with logins left; `23514` an unknown status or placement.

## The create-client script

`service/create_client.py`: our side only, never in the app. Makes a business and invites its
first Admin (the role code stays `owner`). Tests: `service/tests/test_create_client.py` (local stack) and `test_create_client_undo.py`
(no database: the database dropping mid-run).

    python modules/backoffice/service/create_client.py --name "..." --admin-email ... \
        --admin-name "..." --plan solo [--time-zone America/Toronto] [--mode hosted|self-hosted]
        [--app-url http://...] [--json]

- **Settings, environment only:** `HBS_MODE` (`hosted` | `self-hosted`; `--mode` overrides),
  `HBS_APP_URL` (the app's address, no path; `--app-url` overrides), `SUPABASE_URL` (https
  unless 127.0.0.1/localhost), `SUPABASE_SERVICE_ROLE_KEY` (never an argument, never printed),
  `SUPABASE_ANON_KEY` (hosted only: the public key saved in the directory). Same names as
  `invite-user`.
- **Steps:** (1) Auth admin **create user**, then invite that id only, link
  `<app>/set-password?kind=invite`; an email with any sign-in is refused here before any email
  goes out: "This email can't be invited. Contact HorseBenchSuite if this is wrong." (2)
  `foundation_create_client_rows`. (3) Hosted only: directory `add_client` then `add_login`.
  Self-hosted mode never calls the directory.
- **All or nothing:** a failure undoes, in reverse, only what this run made (directory login,
  directory client, `foundation_undo_create_client`, the Auth user it created) and exits 2 with
  `step` = `auth_invite` | `create_rows` | `directory`. The undo also runs when the database drops
  mid-run (exit 3) or on an unexpected error (exit 3). It never stops on its own errors: each undo
  step it can't do goes in `left_behind`, and later steps are still tried where safe (the directory
  client waits for its login, the Auth user for the business rows).
- **Exit codes:** 0 made; 1 bad input (`step` = `input`, nothing done); 2 refused or failed at
  a step; 3 settings missing or wrong (nothing done) or unexpected error. `--json` prints one
  object: `status`, `summary`, `counts`, `problems`, `step`, and on success `client_id`,
  `admin_user_id`, `admin_email`, `mode`. Raw Auth or database messages go to stderr only.

## The overage emails (slice 5.10)

`service/overage_emails.py`: our side only, run on a schedule, never part of an invite (so an
invite never waits for it or fails because of it). Tests: `service/tests/test_overage_emails.py`
(a fake mailer; no real email).

    python modules/backoffice/service/overage_emails.py [--json] [--tries 2]

- First claims the unsent rows, up to 500 at a time, in one atomic call:
  `foundation_claim_overages` (foundation's; FOR UPDATE SKIP LOCKED; it stamps
  `email_claimed_at`). Two runs at once never get the same row, so each row gets one email. A
  claim older than 10 minutes (a run that died) is taken again.
- Sends one email to our address for every claimed row, oldest first, then sets `emailed_at`
  on that row only if it is still empty. Already-emailed rows (the seed's) are never sent.
- A failed email is tried `--tries` times (1 to 5, default 2) and otherwise stays unsent; its
  claim is given back at the end of the run, so the next run tries it at once. The other rows
  still go. A row emailed but not marked (database error, or marked by
  someone else meanwhile) is reported; a run after 10 minutes may email it again (a second email beats a
  missed one).
- The email (to us, not on any screen): subject "Over plan: <shop> has N people, plan allows M";
  body: shop and id, the limit then and the plan now, people now and how many over, the person
  added ("no longer in the shop (invite cancelled)" if gone), who did it ("HorseBenchSuite (our
  own tool)" when `by_user_id` is empty), when (shop's time zone and UTC), the overage id.
- **Settings, environment only:** `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`,
  `HBS_OVERAGE_EMAIL_TO` (our address), `HBS_SMTP_HOST`, `HBS_SMTP_PORT` (587),
  `HBS_SMTP_USER`, `HBS_SMTP_PASSWORD`, `HBS_SMTP_FROM`, `HBS_SMTP_TLS` (`starttls`,
  `ssl`, or `none` for localhost only). The mail server is contacted only when there is
  something to send.
- **Exit codes:** 0 all unsent rows emailed (or none); 2 some still unsent (named in
  `problems`); 3 settings or database problem, nothing marked. `--json`: one object. Raw
  server messages go to stderr only; keys and passwords are never printed.

## Rules it enforces

| Rule | Where (constraint, function, screen) | Test |
| --- | --- | --- |
| Nobody using the app reads or changes `directory.*` directly (service_role neither) | revoked privileges + row rules with no policies | `db/tests/directory.sql` §1 |
| Only our side writes the directory | `backoffice_directory_write` checks the caller; inside work in schema `directory` the app roles can't reach | §2 |
| The directory never holds an admin key: `public_key` is an anon JWT (payload `role` = `anon`) or an `sb_publishable_` key; anything else refused, naming the client | trigger `check_public_key` on `clients` and `default_address` (so even a direct postgres write is checked) | §4 |
| Emails stored only as keyed hashes; any case finds the same business | `directory.email_hash` | §5, §6 |
| The lookup never shows who has an account: one row of the same shape for every email | `directory_lookup` | §3, §6, §7 |
| Creating a business is all or nothing, and never re-sends, changes or deletes a sign-in it didn't create | `service/create_client.py` | `service/tests/test_create_client.py` (forced failure at each step; pending invitee, signed-up and bare sign-ins untouched) |
| Our side hears about every overage: a row is marked emailed only after its email went out; a failed one stays unsent and is tried again; two runs at once never email the same row | `service/overage_emails.py` | `service/tests/test_overage_emails.py` |

## Screens

| Screen | Layout (list, detail, form, dashboard) | File in `ui/` |
| --- | --- | --- |
| (none) | | |

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |

## Known limits

- No call limit on `directory_lookup` (Phase 0, local only; an Edge Function in front before going live).
- The JWT check reads the payload's `role` only; it can't verify the signature (no secret here).
- A known email answers a little slower than an unknown one could in theory (one more join); not measured.
- Create-client: a business's `api_url` in the directory is `SUPABASE_URL` (one database per run); pods and moving a client come later.
- Overage emails: nothing schedules the script yet (our side's job runner, later; go-live work). A row emailed but not marked stays claimed and may be emailed again after 10 minutes.
- Create-client: an invite email sent at step 1 can't be recalled if a later step fails; its link then leads nowhere (tested).

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-03: the directory: schema `directory`, keyed email hash (key made in the database),
  `backoffice_directory_write`, public-key check, `directory_lookup`; `db/tests/directory.sql` (73 tests)
- 2026-12-04: the create-client script (`service/create_client.py`), hosted and self-hosted, all or
  nothing, create-first (never re-sends); `service/tests/test_create_client.py` (15 tests)
- 2026-12-04: create-client undo can't crash (#42): a database drop or error during the undo is
  listed in `left_behind` with exit 2 or 3, never Python's 1; `test_create_client_undo.py` (7 tests)
- 2026-12-23: slice 5.10, overage emails (`service/overage_emails.py`): one email to our side per
  unsent `foundation_plan_overages` row, then `emailed_at`; failed ones tried again;
  `service/tests/test_overage_emails.py` (10 tests, fake mailer)
- 2026-12-23: the overage claim: rows are claimed with `foundation_claim_overages` (foundation 0.14.1)
  before sending, so two runs never email the same row; a failed email gives its claim back;
  4 more tests (two claims at once, two runs at once, a claim over 10 minutes, a failure frees it)
- 2026-12-24: tests only: when a create-client test ERRORs, it prints one line `ERROR: cause: <step> after
  <seconds>: ...`, with what the database was doing and who blocked whom (one-off flake, overseer run
  63, cause not proven); 4 more tests in `test_create_client.py` (19)
