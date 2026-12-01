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
