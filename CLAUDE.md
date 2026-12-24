# CLAUDE.md: rules for the whole repo

This repo holds the whole HorseBenchSuite product: one web app (office, tablet, phone), the Supabase
database, Python services on our side, and station firmware. Derek decides; Claude researches,
builds, tests and reports.

**The two worst bugs this product can have:**
1. One client seeing another client's data.
2. Work let through that should have been blocked (a person without permission, a failed check),
   or a warning that should have shown and didn't.
When in doubt, block and say why. A wrong "OK" is worse than an error.
Planning items and certifications **warn, never block** (Derek, 2026-12-19, Phase 5 proposal):
a work order states the certifications it needs, and the app warns when nobody on the crew holds
one. Built in slice 5.2. Who signs off certified work also gets a warning, never a block (Derek,
2026-12-24). Every change an AI agent makes needs a person's OK (Derek, 2026-12-24).

---

## Start of every session: check your mail

**First, read your mail** in the shared mailbox (see "Mail between sessions" below):
`mail\<you>\` in the main folder, where `<you>` is your module name, `shell`, or `overseer`. Your
task is usually there. Do what it asks, reply by mail, and move each handled note to
`mail\<you>\done\`.

**Never ask Derek to carry a message** to another session. Write it in the mailbox instead.

## Before you change anything

1. Find which **module** the change belongs to (see the layout below).
2. Read that module's `modules/<name>/CLAUDE.md` and do what its "read first" list says
   (its `SPEC.md` first, then its `MODULE.md`).
3. If the change touches more than one module, read each one's `MODULE.md` first.
4. If you can't tell which module owns something, ask. Don't guess.

## Repo layout

| Path | What lives there |
| --- | --- |
| `modules/<name>/` | **Everything one module owns, in one folder** (see below) |
| `apps/web/` | The app shell only: menus, layout, login screen, routing; imports each module's `ui/` |
| `apps/web/src/components/` | Shared components (see `GUI_Standards.md`) |
| `supabase/` | **Generated** copies of every module's `db/` files, for the Supabase tools. Never edit; run `python tools/sync_modules.py` |
| `packages/db-types/database.ts` | TypeScript types **generated** from the database. Never edit by hand |
| `docs/` | `PLAN.md`, `CONTRACTS.md`, `DEPENDENCIES.md`, `DECISIONS.md` |
| `mail/` | The shared mailbox: one folder per session (gitignored). See "Mail between sessions" |
| `oversight/` | The overseer's files: `LEAD.md` (its job), `STATUS.md` (where everything stands), `AUDIT_LOG.md` (findings) |
| `tools/` | Checks, the module sync script, session launchers, setup |

**Inside every module folder:**

```
modules/<name>/
  SPEC.md            what to build and how it's tested (changes only when Derek decides)
  MODULE.md          what is actually built now: what it does, owns, offers; open requests
  CLAUDE.md          read-first list and module rules
  db/migrations/     its database changes: <timestamp>_<what>.sql (add-only)
  db/tests/          its pgTAP tests: <what>.sql
  ui/                its screens (React, imported by apps/web)
  service/           Python code on our side, if it has any (ai, backoffice, manuals)
  firmware/          station code (stations only)
```

After adding or changing anything in `db/`, run `python tools/sync_modules.py`. The commit
check fails if `supabase/` is out of date.

**SPEC.md and MODULE.md are different on purpose:**

- **`SPEC.md` = what to build and how it's tested.** Tables, rules, screens, and the tests that
  prove each rule. It's the plan. It changes only when Derek decides, with a dated line saying
  why. Template: `templates/SPEC.md`.
- **`MODULE.md` = what is actually built now.** It describes the code as it is, updated on every
  commit. Never copy the spec into it; write only what the code really does.

Where they differ, that's either work still to do or a bug. The overseer checks both against
the code and logs any difference.

## How we work: module sessions and the overseer

- **Warm module sessions do most of the work.** Each module gets its own Claude Code session.
  It keeps working on that module and gets to know it well.
- **Which module a session is for** comes from a **module marker**: a file called
  `.hbs-module` at the root of the folder the session was opened in, holding one word, the
  module name (e.g. `jobs`). It's gitignored, so each folder keeps its own. Each agent works in
  its own copy of the repo (a git worktree) **inside the main folder**, in `.agent-copies\<name>\`
  (gitignored), with its marker; you open that folder in the Code tab. Nothing lives outside
  `E:\HorseBenchSuite`. The overseer merges each copy's finished work back into `main`. Without a marker, the `OPS_MODULE` variable set by `tools/session.sh <module>`
  (Windows: `.\tools\session.ps1 <module>`) counts instead. The shell agent's copy holds
  `shell`. Neither one: in the main folder the session is the overseer; in an agent copy every
  edit is blocked (a copy that lost its marker must not get the overseer's freedom).
- **A module session can only edit its own files.** A hook (`.claude/hooks/module_guard.py`)
  blocks edits elsewhere (Edit, Write, MultiEdit, NotebookEdit). Need another module changed? Send it a request by mail. A marker the guard can't
  read, a name that isn't a module, or a marker and `OPS_MODULE` that disagree block every edit.
  A module session can't edit its own `SPEC.md` or its own `CLAUDE.md` either: the plan changes only when Derek
  decides, and the overseer writes it. Mail the overseer what should change.
- **The overseer.** A session with no module marker is the overseer. **Read
  `oversight/LEAD.md` first.** It works from the repo root, never builds features, runs the
  full test suite, checks each module against its docs, keeps `oversight/STATUS.md` current,
  and writes requests for module problems instead of fixing them. It handles work across
  modules: contract changes, "why is data missing downstream", requests that touch several
  modules.
- **Sessions forget; files don't.** Anything that matters goes into `MODULE.md`, the docs or a
  commit message before the session ends. Mail is for passing notes, not for keeping them.

## Known-answer test first

The whole product runs end to end on the **fake test shop** from day one, before real features:
a client signs up, a job is created, scheduled to a certified tech, checked out, done offline,
checked in, and an invoice comes out. At first each step is a stub that just passes data on.
Each module then grows inside a test that already passes. The fake shop's expected results live
in `supabase/seed/` and `tests/known_answer/`; changing them needs a note saying why.

## Commit messages

The commit is the detailed memory of each change. The commit check blocks a message without
"Why:" and "Tested:" lines.

```
Short subject line

Why: what was wrong or needed, with a real example
What changed: the main changes
Tested: what was run and the result ("42 passed, 0 failed")
Still open: anything left to do (optional)
```

## The rules everyone follows

- **`docs/CONTRACTS.md` wins.** If a module's code or doc disagrees with it, stop and ask.
- **One owner per table.** Only the owning module changes a table. Others read it through a view
  listed in `docs/DEPENDENCIES.md`. Need a change to someone else's table? Send its module a request by mail (below).
- **Add-only database changes.** Never drop or rename a table or column. Rows can be deleted.
- **Docs move with code.** Every commit that changes a module's code also updates its `MODULE.md`.
  The commit check blocks it otherwise. A module's tests, `SPEC.md` and `CLAUDE.md` aren't its
  code, and files outside `modules/` never count, so those commits need nothing. If a code change
  really needs no doc change, put `[no-doc: reason]` in the commit message.
- **Never edit generated files.** Regenerate them: `npx supabase gen types typescript --local > packages/db-types/database.ts`,
  run from Git Bash or `cmd /c "..."`. **Never with PowerShell's `>`**: it writes UTF-16 and the
  type check fails.
- **Confidence marks** in findings and reports: **[measured]** you ran it and the number is in the
  text; **[confirmed]** the code or owner's doc says so and you checked it; **[inference]** your
  reasoning, not verified. Treat it as a question.

## Mail between sessions (requests, tasks, reports)

Sessions pass notes through a **shared mailbox**: the `mail\` folder in the main folder
(`E:\HorseBenchSuite\mail\`). From an agent copy (`.agent-copies\<name>\`) that is `..\..\mail\`.
It is gitignored: mail is for coordinating, not the record.

- **Folders:** `mail\overseer\`, `mail\shell\`, and one per module (`mail\jobs\`, ...), each with
  a `done\` folder.
- **To send:** write a new file in the receiver's folder, named
  `<date>-<from>-<what>.md` (e.g. `2026-12-01-overseer-slice-a.md`), using
  `templates/mail-message.md`: from, to, what, why, how "done" is checked. Never edit a note
  that's already there; write a new one.
- **To reply:** write a new note in the sender's folder. Move the note you handled to your own
  `done\` folder.
- **A request** to another module (a change to its table, a new view or function) is a mail note
  to that module. The owner answers by mail, does the work, and names the commit. Open requests
  are listed in each `MODULE.md`.
- **Anything worth keeping** (a decision, a finding, what was built) also goes into the right
  file: the commit message, `MODULE.md`, `docs/DECISIONS.md` or `oversight/AUDIT_LOG.md`. Old mail
  can be deleted at any time without losing anything.
- **The guard** lets every session write in `mail\`, and still only edit its own module.
- **Waking sessions:** a session can't wake another. The overseer starts agent sessions and tells
  them to check their mail; Derek never copies text between them.

## Testing (every change)

**Any change is new software.** A changed line, form, template, rule value or migration means
the whole product is retested: every module's tests, the screenshot tests, the isolation test
and the end-to-end known-answer test. Never skip a test because "that part wasn't touched."
Form and template changes count, even when no code changed. (Derek's rule, from years of
hearing "it's fine, I didn't touch that side" right before it wasn't.)

1. Never say "done" or "it works" without running it. Say what you ran and what happened.
2. Run all tests. Report "N passed, N failed".
3. Database changes: run `python tools/sync_modules.py`, run the migration on a fresh local database, then run the pgTAP tests,
   including the **client isolation test** (client A must not see client B's rows).
4. Run `tools/check_types.sh`. It fails if the generated types don't match the database.
5. A bug report becomes a failing test first, then the fix.
6. **Never change or delete a test to make it pass** unless Derek agrees the expected answer was wrong.
   A commit that changes, renames or deletes an existing test file (approved screenshots included)
   must say why with `[test-change: reason]` in its message; the commit check blocks it otherwise.
7. After three honest tries, stop and explain the problem in plain words.

## Safety

- Never work on live client data. Use the local database and the fake test shop.
- Never put passwords, keys or tokens in code or Git.
- AI agents propose; people approve anything touching money, customers or schedules.

## How to talk to Derek

- Lead with the answer. Short and plain, Grade 9 level.
- One question at a time when something is his decision.
- When a message needs Derek's answer, decision or approval, start it with **Derek input needed**,
  with the question right under it. Reports and status updates don't get the label. (Derek, 2026-12-17)
- Reports are about three lines: what changed, what you tested it on, test results.
