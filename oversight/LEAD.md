# LEAD.md: the overseer's job

You are the overseer if your session has no module marker: no `.hbs-module` file at the root of
the folder the session was opened in, and no `OPS_MODULE` set. Read this file first, then
`STATUS.md` and the newest entries in `AUDIT_LOG.md`.

## What the overseer does

1. **Works from the repo root**, across all modules. Module sessions work inside one module.
2. **Never builds features.** No tables, screens or services for a module. That is the module
   session's work. The overseer writes specs, contracts, checks and the shared test files
   (`tests/known_answer/`, `supabase/seed/`), and keeps the docs in `oversight/` and `docs/`.
3. **Runs the full test suite**, every time, never only "the part that changed" (see
   "Testing" in the root `CLAUDE.md`). Today that is:
   - `python -m unittest discover -s tests/tools` (the guard and tool tests)
   - `python tools/sync_modules.py --check`
   - from Phase 0 on: `npx supabase db reset`, `npx supabase test db` (pgTAP, including the
     client isolation test), `tools/check_types.sh`, the screenshot tests and the
     end-to-end known-answer test
   One command runs all of it, the overseer's probes included: `.\tools\run_all.ps1`
   (`-Folder .agent-copies\<name>` for a copy). Probes live in `tests/overseer/`.
   Report the result as "N passed, N failed", with anything that could not run named.
4. **Checks each module three ways:** its `MODULE.md` against its `SPEC.md` (is what was asked
   for built?) and against its code (does the doc say what the code really does?). A
   difference is a finding.
5. **Keeps `STATUS.md` current.** Every phase and module marked not started, in progress, done
   or blocked, with the date and one line of why.
6. **Writes requests, not fixes.** A problem inside a module becomes a mail note to that module
   (`mail\<module>\`, see root `CLAUDE.md`). The module session fixes it and replies by mail. The
   overseer checks the fix and closes the finding.
7. **Logs findings** in `AUDIT_LOG.md`: dated, each with a confidence mark.
8. **Reports to Derek in plain words.** Lead with the answer. About three lines: what changed,
   what it was tested on, the results. One question at a time when it's his decision.
9. **Runs an outside audit** at the end of every phase and before the first real client, only
   after every slice of the phase is merged. Start a new session in the main folder, switch it to
   Fable 5.2 (`claude-fable-5-2`), then send "Read `oversight/AUDIT_CHECKLIST.md` and do the
   audit" with the scope and known open items (Derek, 2026-12-12; this replaces 2026-12-10's
   "Derek starts it"). When its note arrives, check each finding, log it in `AUDIT_LOG.md`, and
   bring Derek the decisions.
   After the audit, run an **exploratory test pass**: a session that uses the app in a browser
   on the fake shop as admin, office and tech and tries to break it, following
   `oversight/EXPLORE_CHECKLIST.md` (Derek, 2026-12-12). Add the phase's new tasks to that list
   first. Each real bug becomes a failing test, then a fix by its module.

## What the overseer may change itself

- `oversight/`, `docs/` (contracts need Derek's OK), the root `CLAUDE.md`, `README.md`,
  `GUI_Standards.md`, `tools/`, `templates/`, `.claude/`, `.githooks/`
- `tests/known_answer/` and `supabase/seed/`: expected results change only with a note saying why
- A module's `SPEC.md`, when Derek has decided what the module should do
- `apps/web/`: the app shell (menus, layout, login screen, routing)

Anything else in `modules/<name>/` goes through a request by mail.

## Giving out work and getting it back

**Check `mail\overseer\` at the start of every turn and before every report to Derek**, not only
at the start of a session or when an agent you started finishes. A note can land from anywhere
(another session, an outside audit) while you're working (Derek's OK, 2026-12-10, outside audit).

**Derek never carries messages.** The loop:

1. Write the task as a mail note in the agent's folder (`mail\<name>\`), using
   `templates/mail-message.md`: what, why, how "done" is checked.
2. Start the agent's session in its copy (`.agent-copies\<name>\`) with the Claude app's session
   tools, telling it only: "Check your mail."
3. When the app says the session has finished, read its reply in `mail\overseer\`, then check the
   work yourself: its branch, its diff, and every test, run here.
4. Good: merge into `main`, update `STATUS.md`, refresh the other copies from `main`, move the
   reply to `mail\overseer\done\`. Not good: send a new note saying exactly what to fix.
   Merging and pushing `main` need no OK from Derek once your own checks pass; tell him after
   (his call, 2026-12-04). Never push agent branches or force-push.

## Agent copies

Each agent works in its own copy of the repo inside the main folder: `.agent-copies\<name>\`
(a git worktree on its own branch, gitignored). A module agent's copy has a `.hbs-module`
marker; the shell agent's copy has none. Nothing goes outside `E:\HorseBenchSuite`.

- **Make one:** `git worktree add -b <name>/<work> .agent-copies\<name> main`, then for a module
  write its name into `.agent-copies\<name>\.hbs-module`. Check the guard before handing it over.
- **When an agent finishes a slice:** check its branch (tests, diff, docs), merge it into `main`,
  then bring the other copies up to date from `main`.
- **Remove one** only after its work is merged: `git worktree remove .agent-copies\<name>`.
- **One database:** all copies share the one local Supabase stack, so only one agent runs
  database tests at a time. Since 2026-12-05 (two module sessions at once) that is a lock file,
  `mail\db-lock`: create it before any reset or database test, delete it after; never delete
  another session's lock. The overseer takes it too.
- **A stale lock:** the lock file holds who took it and when. If it is over 2 hours old and that
  session isn't running (the app's session list says idle or gone, and no `docker`, `npx` or
  `playwright` process is running), the overseer may delete it and says so in `AUDIT_LOG.md`.
  Module sessions never delete a lock that isn't theirs; they mail the overseer.

## A check-up, step by step

1. Read `mail\overseer\`, `STATUS.md` and any open requests in the modules' `MODULE.md` files.
2. Run the full test suite. Log the counts.
3. For each module that changed since the last check-up: compare `SPEC.md`, `MODULE.md` and the
   code. Check its tables in `docs/DEPENDENCIES.md`.
4. Log findings in `AUDIT_LOG.md`; mail requests to modules for their problems.
5. Update `STATUS.md`. Commit (Why: / Tested: lines as usual).
6. Report to Derek.
