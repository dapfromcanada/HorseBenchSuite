# HorseBenchSuite

An all-in-one operations platform for small businesses: customers, scheduling, a training
matrix, jobs, inventory, money, reports and AI help, with manufacturing and field-service
add-ons. One web app for office, tablet and phone, on Supabase.

**Status (2026-12-10):** Phases 0 to 3 are built and tested on the fake test shop: accounts and
the client wall, customers, people and certifications, jobs, scheduling, the offline tablet,
parts and invoices. Where everything stands: `oversight/STATUS.md`. Run every test:
`.\tools\run_all.ps1`.

## Start here

| If you are | Read |
| --- | --- |
| Derek | This file, then `docs/PLAN.md` |
| Claude, any session | `CLAUDE.md`, then the module's `modules/<name>/CLAUDE.md` |

## Layout

| Path | What lives there |
| --- | --- |
| `CLAUDE.md` | Rules for every Claude session in this repo |
| `GUI_Standards.md` | How every screen is built |
| `docs/` | `PLAN.md`, `CONTRACTS.md` (shared rules), `DEPENDENCIES.md` (who owns what), `DECISIONS.md` |
| `oversight/` | The overseer's job (`LEAD.md`), where everything stands (`STATUS.md`), findings (`AUDIT_LOG.md`) |
| `modules/<name>/` | **Everything one module owns:** `SPEC.md` (what to build), `MODULE.md` (what's built), `CLAUDE.md`, `db/` (tables and tests), `ui/` (screens), `service/` or `firmware/` if it has them. 13 modules |
| `apps/web/` | The app shell: menus, layout, login; it imports each module's `ui/` (created in Phase 0) |
| `supabase/` | Generated copies of the modules' `db/` files (`tools/sync_modules.py`), plus `seed/` (the fake test shop) |
| `packages/db-types/` | TypeScript types generated from the database |
| `tests/known_answer/` | The end-to-end test on the fake test shop |
| `tests/overseer/` | The overseer's break-it probes, rerun by `tools/run_all.ps1` |
| `tools/` | Commit checks, type drift check, session launchers, `run_all.ps1` (the whole suite) |
| `templates/` | Templates for new modules, specs and mail notes |
| `mail/` | The shared mailbox, one folder per session (gitignored, made by setup) |

## How work happens

- **Module sessions:** a folder with a `.hbs-module` file holding `jobs` makes any Claude Code
  session opened there (Code tab included) a jobs session that can only edit `modules/jobs/`.
  Each agent works in its own copy inside this folder, `.agent-copies\<name>\` (gitignored). `tools/session.sh jobs`
  (Windows: `.\tools\session.ps1 jobs`) does the same from a terminal.
- **Overseer:** a session with no module (`tools/session.sh` alone). It follows
  `oversight/LEAD.md`: runs all the tests, checks the modules, keeps `oversight/STATUS.md`
  current and reports to Derek. It doesn't build features.
- **Notes between sessions** (tasks, reports, requests between modules): the shared mailbox,
  `mail\<who>\` in this folder (gitignored). Every session checks its mail first. Derek never
  carries messages; the overseer starts agent sessions and tells them to check their mail.
- **Every commit:** a "Why:" and "Tested:" line, and the module's `MODULE.md` updated. A hook checks both.

## One-time setup on a new computer

1. Install Git, Node.js 20+, Python 3, Docker Desktop.
2. Run `setup.bat` in this folder (or `setup.bat -DryRun` to see what it would do first). It
   copies the `.claude` and `.github` files from `templates/`, starts the Git repository, turns
   on the commit checks and checks Python. It never deletes or overwrites anything, and is safe
   to run again.
3. Phase 0 adds: `npx supabase init`, `npx supabase start`, and the web app setup.
