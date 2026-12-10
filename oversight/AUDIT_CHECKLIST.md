# AUDIT_CHECKLIST.md: the outside audit

An outside audit is a fresh read of the whole repo by a session that didn't build it, ideally
on a different model (Fable). Derek's call, 2026-12-10: one at the end of every phase and one
before the first real client.

## Rules for the auditor

- **Read only.** Change nothing in the repo or any agent copy. The only files you write are your
  report, `Audit\<date>-audit.md` in the main folder, and one note to the overseer,
  `mail\overseer\<date>-audit-<what>.md`.
- **Mark every finding:** **[measured]** you ran it and the number is in the text; **[confirmed]**
  the code or doc says so and you read it; **[inference]** your reasoning, not verified.
- **Number findings** with the audit's letter and a number (the 2026-12-10 audit used B1 to B8;
  the next uses C1, C2, ...). Say what's wrong, where, and a real example.
- **Don't fix, don't ask a module session to fix.** The overseer checks each finding, logs it in
  `oversight/AUDIT_LOG.md`, and brings Derek the decisions.
- **The test database is shared.** If you run anything that resets it, take `mail\db-lock` first
  (create-new only) and remove it after. Reading code and running `tests/tools` need no lock.

## What to check, every time

1. **One client seeing another's data** (worst bug 1). Every client table has the wall
   (`foundation_protect_table`), the isolation test finds it, and no function, view or storage
   bucket reads across businesses. New tables since the last audit especially.
2. **A wrong "OK"** (worst bug 2). Rules that must block (uncertified tech, failed check, a person
   approving money, a tech seeing money figures) are enforced in the database, not only hidden on
   screen. Role checks use the shared office check, not private copies.
3. **What a role can read.** A tech's reads: tables, views, functions, the audit trail, the tablet
   packet. Anything with money, costs or other people's data that a tech shouldn't see.
4. **Secrets.** Nothing in Git: keys, passwords, tokens, real client data. Scan the history.
5. **The guard and the commit checks.** `.claude/hooks/module_guard.py`, `.githooks/`, `tools/`
   checks: try the cases the last audit named; look for new ways round them.
6. **Changed tests.** Commits since the last audit that changed or deleted a test: each has a
   `[test-change: reason]`, and the reason holds (Derek agreed, or an approved image).
7. **Specs against code.** For each module touched since the last audit: is what `SPEC.md` asks
   for built, and does `MODULE.md` say what the code really does?
8. **The record.** `oversight/STATUS.md` and `AUDIT_LOG.md` match the repo; open findings from the
   last audit are fixed, open, or waiting on Derek, and say so.
9. **The tests themselves.** If you can take the db lock, run `.\tools\run_all.ps1` and give the
   numbers. If not, say what you couldn't run.
10. **Anything else** that would surprise Derek.

## The report

Start with a verdict in two sentences. Then: what you checked (with numbers), findings (worst
first), what looked good, and the assumptions you didn't check. Plain words, Grade 9.
