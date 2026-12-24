# CLAUDE.md: module scheduling

**Your files:** everything in `modules/scheduling/`. Nothing outside it, except running
`python tools/sync_modules.py` and regenerating the types.

## Before you change any code in this module, read:

1. `SPEC.md` (this folder): what to build and how it's tested
2. `MODULE.md` (this folder): what is actually built now, what it owns and offers
3. `/docs/CONTRACTS.md`: shared rules (client_id, add-only, ownership, exit codes)
4. `/docs/DEPENDENCIES.md`: who reads this module's tables and views; check them before changing anything
5. `/GUI_Standards.md`: if you touch any screen
6. Your mail: `mail\scheduling\` in the main folder (`..\..\mail\scheduling\` from your agent copy).
   Your task is usually there. Reply by mail; move handled notes to `done\`. Never ask Derek
   to carry a message.

## On every commit

- Update `MODULE.md`: what changed (one line under "Changes") and the "Last verified" commit line
- Changed anything in `db/`? Run `python tools/sync_modules.py`
- Run all tests, including the isolation test and `tools/check_types.sh`
- Changing a table or view another module reads? Send its owner a request by mail first. Never just edit it.
- New table, view or reader? Update `/docs/DEPENDENCIES.md` in the same commit

## Module-specific rules

- A person missing a certification the work order needs (checked against its day) can be assigned, with a warning, never a block (slice 5.2; Derek 2026-12-24). A named certification problem is shown only to an admin, the person themself and people with the certifications permission.
