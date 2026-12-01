# CLAUDE.md: module foundation

**Your files:** everything in `modules/foundation/`. Nothing outside it, except running
`python tools/sync_modules.py` and regenerating the types.

## Before you change any code in this module, read:

1. `SPEC.md` (this folder): what to build and how it's tested
2. `MODULE.md` (this folder): what is actually built now, what it owns and offers
3. `/docs/CONTRACTS.md`: shared rules (client_id, add-only, ownership, exit codes)
4. `/docs/DEPENDENCIES.md`: who reads this module's tables and views; check them before changing anything
5. `/GUI_Standards.md`: if you touch any screen
6. Open GitHub issues labelled `request` and `to:foundation`

## On every commit

- Update `MODULE.md`: what changed (one line under "Changes") and the "Last verified" commit line
- Changed anything in `db/`? Run `python tools/sync_modules.py`
- Run all tests, including the isolation test and `tools/check_types.sh`
- Changing a table or view another module reads? Open a request first. Never just edit it.
- New table, view or reader? Update `/docs/DEPENDENCIES.md` in the same commit

## Module-specific rules

- Every client-data table in every module gets `client_id` and row rules; this module owns the helper that fills it in.
- The client isolation test lives here and must pass on every release.
