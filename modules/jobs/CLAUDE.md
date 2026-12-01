# CLAUDE.md: module jobs

**Your files:** everything in `modules/jobs/`. Nothing outside it, except running
`python tools/sync_modules.py` and regenerating the types.

## Before you change any code in this module, read:

1. `MODULE.md` (this folder): what this module does, owns and offers
2. `/docs/CONTRACTS.md`: shared rules (client_id, add-only, ownership, exit codes)
3. `/docs/DEPENDENCIES.md`: who reads this module's tables and views; check them before changing anything
4. `/GUI_Standards.md`: if you touch any screen
5. Open GitHub issues labelled `request` and `to:jobs`

## On every commit

- Update `MODULE.md`: what changed (one line under "Changes") and the "Last verified" commit line
- Changed anything in `db/`? Run `python tools/sync_modules.py`
- Run all tests, including the isolation test and `tools/check_types.sh`
- Changing a table or view another module reads? Open a request first. Never just edit it.
- New table, view or reader? Update `/docs/DEPENDENCIES.md` in the same commit

## Module-specific rules

- A job can't be checked out to a tech without the certifications its job type requires.
- Work that syncs after a recall is kept and flagged, never thrown away (pending Derek's final decision).
