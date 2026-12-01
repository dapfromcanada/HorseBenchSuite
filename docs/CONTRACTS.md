# CONTRACTS.md: rules shared by every module

These rules hold everywhere. A change to this file needs Derek's OK and a dated line in
"Changes" at the bottom. If code disagrees with this file, the code is wrong until Derek says otherwise.

## 1. Clients and data isolation

- Every table that holds client data has a `client_id` column. The database fills it in from the
  logged-in user. App code never sets it.
- Every such table has row rules: a user sees only rows where `client_id` is their client.
- The same tables and rules exist in pod databases (several solo clients) and in a client's own database.
- Numbers that must be unique (invoice numbers, job numbers) are unique **per client**:
  `unique (client_id, number)`.
- Every release runs the isolation test: log in as client A, try to read and change client B's
  rows in every table. Any success fails the release.

## 2. Database changes

- All changes go through migration files in the owning module's `modules/<module>/db/migrations/`,
  named `<timestamp>_<what>.sql` (timestamp as `YYYYMMDDHHMMSS`, unique across all modules).
- `tools/sync_modules.py` copies them to `supabase/migrations/` as `<timestamp>_<module>_<what>.sql`.
  Those copies are generated; never edit them.
- **Add-only:** never drop or rename a table or column. Rows can be deleted.
- A migration runs inside one transaction. It must work on a fresh database and on a copy of the
  previous release's database.
- Each module has a version number in the `module_versions` table, bumped by its migrations.

## 3. Ownership

- Each table has exactly one owning module, listed in `docs/DEPENDENCIES.md`.
- Other modules read it through a named view (`<owner>_<what>_v<n>`, e.g. `jobs_open_v1`).
  A view never changes shape once another module uses it; make a `_v2` instead.
- Writing to another module's table: only through a database function the owner provides.

## 4. Generated types

- `packages/db-types/database.ts` is generated from the database and committed.
- `tools/check_types.sh` fails if it differs from a fresh generation. Run it before every commit
  that touches `supabase/`.

## 5. Agents (AI)

- Agents propose, people approve anything touching money, customers, schedules or certifications.
- Every proposal and every decision is logged in `agent_log` with who approved it.
- Agents never read another client's data and never see raw keys.

## 6. Services and scripts (Python, command line)

- Exit codes: **0** pass, **1** warn, **2** fail, **3** could not run. An unhandled error is 3, never 0 or 1.
- Each run can print a JSON summary with `--json`: status, one-line summary, counts, problems.
- No pop-ups, no prompts when run with `--json`. A run with nobody watching must never wait for input.

## 7. Dates, times and units

- Stored in UTC (`timestamptz`). Shown in the client's time zone.
- Units are part of the column name when not obvious: `run_time_h`, `weight_kg`, `cost_cad`.
- Money is stored as integer cents with a currency column, never as floating point.

## 8. Findings and reports

Every claim in a finding, request or report carries a confidence mark:
**[measured]**, **[confirmed]** or **[inference]** (see the root `CLAUDE.md`).

## Changes

- 2026-12-01: first draft.
