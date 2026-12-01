# AUDIT_LOG.md: findings

Dated findings from the overseer. Newest at the bottom. Every finding has a confidence mark:
**[measured]** ran it, the number is here; **[confirmed]** the code or owner's doc says so and it
was checked; **[inference]** reasoning only, treat it as a question.

Each finding ends with what happened to it: **fixed** (commit), **request** (issue link),
**open** or **Derek to decide**.

---

## 2026-12-01: first look at the repo

1. **[measured]** The live module guard (`.claude/hooks/module_guard.py`) was an older copy than
   its template. A `jobs` session could still edit `apps/web/src/modules/jobs/`,
   `services/jobs/` and `firmware/jobs/` (the old split layout), and both copies let a module
   session edit the generated files in `supabase/`. A new test failed 8 times before the fix,
   13 passed after. **Fixed** in `11f77bf`.
2. **[confirmed]** `GUI_Standards.md` sent decisions to a `SPEC.md` that didn't exist; decisions
   live in `docs/DECISIONS.md`. **Fixed** in `897cae6`.
3. **[confirmed]** The root `CLAUDE.md` says everything in `supabase/` is generated and never
   edited, but `supabase/seed/` (the fake test shop) is written by hand. **Open:** the rule
   should say "except `supabase/seed/`". Belongs to the overseer.
4. **[confirmed]** There is no single command that runs every test. `LEAD.md` lists them one by
   one. **Open:** add `tools/run_all_tests` once Phase 0 adds the database tests.
5. **[inference]** The module guard covers Claude's Edit and Write tools only. A shell command
   can still write outside a module's folder; the commit checks and review are the backstop.
   **Open**, known limit.

## 2026-12-01: module setup contract added

6. **[confirmed]** `docs/CONTRACTS.md` §9 now says every module provides a setup step, a
   `<module>_setup_status()` check and a setup-list entry. `modules/foundation/SPEC.md` has none
   of these yet, and doesn't offer `foundation_register_setup_step`, which every other module's
   setup needs. **Fixed** in the spec the same day (Derek chose business details: address,
   province, phone, GST/HST number or "not registered").

## 2026-12-01: outside review of the foundation spec

7. **[confirmed]** The spec had `foundation_create_client` and `foundation_invite_user` as
   database functions that send invite emails. A database function can't use the Supabase Auth
   admin tools. **Fixed** in the spec: a backoffice script and an Edge Function, each calling
   SQL helpers, all or nothing.
8. **[confirmed]** Two functions wrote the directory. **Fixed:** one writer,
   `backoffice_directory_write`; `backoffice` owns the directory.
9. **[confirmed]** `directory_lookup` promised a call limit a database function can't easily
   give. **Open:** no limit in Phase 0 (local only); put an Edge Function in front before going
   live.
10. **[confirmed]** `tools/sync_modules.py` copies only `db/` files; Edge Functions in
    `modules/<m>/functions/` need copying to `supabase/functions/`. **Open:** shell session,
    before slice (b).

## 2026-12-01: check of "Before (a)", local Supabase stack (`5b838f3`, shell agent)

Checked by the overseer: only `supabase/config.jsonc` and `supabase/.gitignore` added; no keys or
passwords in the commit (scanned); in its copy 50 passed, 0 failed; 11 of 12 containers healthy.
Merged into `main`.

11. **[measured]** `supabase/config.jsonc` has `enable_signup: true` and
    `minimum_password_length: 6`. The foundation spec says only approved accounts (no public
    sign-up) and 10 characters. **Open:** fix in slice (b), with a test.
12. **[measured]** `supabase_vector` (log collector) restarts in a loop on Docker Desktop.
    Harmless locally. **Open**, known limit.
13. **[measured]** The Supabase CLI isn't pinned (`npx` fetched 3.4.0); a new CLI could change
    behaviour between runs. **Open:** pin it when `apps/web` gets its `package.json` (slice b).
14. **[confirmed]** The CLI writes `config.jsonc`, not `config.toml`; the task note said
    `config.toml`. No doc or tool depends on the name. **Closed.**

## 2026-12-01: check of slice (a), the client wall (`a4f0389`, foundation agent)

Checked by the overseer: read the whole migration; on a fresh database 138 pgTAP passed, 0 failed
(in the agent's copy and again on `main` after the merge); the overseer's own 25 break-in probes
(other business's rows, moving rows, self-promotion, plan changes, forged or deleted audit rows,
disabled, no-client and anonymous users) all refused; `check_types.sh` passes on `main`; tools 50
passed, 0 failed. Derek accepted the agent's extra rules (now in the spec). Merged as `98d9192`.

15. **[measured]** After a fresh checkout `check_types.sh` failed: `core.autocrlf` true plus
    `text=auto` gave `database.ts` CRLF; the generator writes LF. **Fixed** in `cff20a5`
    (`eol=lf` for that file; `CLAUDE.md` warns against PowerShell's `>`, which writes UTF-16).
16. **[confirmed]** `isolation.sql` can only read, change and delete-test tables that have rows
    for both test businesses; others get a `diag` note, not a failure. **Open:** after the seed
    lands, run it on the seeded database, and make a protected table with no rows for both
    businesses a failure there.
17. **[confirmed]** `invited` users get their client as soon as they can sign in. **Open:** slice
    (c) sets a user `active` when they first set their password.
18. **[confirmed]** For slice (c): `audit_log` rows can't be deleted, so an undone create-client
    leaves audit rows behind; and the `users` row must be deleted before its Auth user (no
    cascade). **Open:** the slice (c) task note must say so.
19. **[inference]** `foundation_current_client_id` is `security definer` and reads `users`, which
    has forced row rules; it works because the function's owner bypasses row rules. If that
    ever changes (e.g. on hosted Supabase) it would loop. **Open:** check on the first hosted
    project.
