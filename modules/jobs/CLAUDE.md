# CLAUDE.md: module jobs

**Your files:** everything in `modules/jobs/`. Nothing outside it, except running
`python tools/sync_modules.py` and regenerating the types.

## Before you change any code in this module, read:

1. `SPEC.md` (this folder): what to build and how it's tested
2. `MODULE.md` (this folder): what is actually built now, what it owns and offers
3. `/docs/CONTRACTS.md`: shared rules (client_id, add-only, ownership, exit codes)
4. `/docs/DEPENDENCIES.md`: who reads this module's tables and views; check them before changing anything
5. `/GUI_Standards.md`: if you touch any screen
6. Your mail: `mail\jobs\` in the main folder (`..\..\mail\jobs\` from your agent copy).
   Your task is usually there. Reply by mail; move handled notes to `done\`. Never ask Derek
   to carry a message.

## On every commit

- Update `MODULE.md`: what changed (one line under "Changes") and the "Last verified" commit line
- Changed anything in `db/`? Run `python tools/sync_modules.py`
- Run all tests, including the isolation test and `tools/check_types.sh`
- Changing a table or view another module reads? Send its owner a request by mail first. Never just edit it.
- New table, view or reader? Update `/docs/DEPENDENCIES.md` in the same commit

## Module-specific rules

- Certifications warn, never block (slice 5.2, Derek 2026-12-19 and 2026-12-20): a job can be scheduled, checked out and marked done when someone lacks a certification the work needs; the warning shows and is kept. Still refused: nobody assigned, a turned-off person.
- Work that syncs after a recall is kept and flagged, never thrown away (pending Derek's final decision).
