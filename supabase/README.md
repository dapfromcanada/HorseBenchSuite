# supabase

**Generated folder: don't edit `migrations/` or `tests/` by hand.** Each module keeps its own
database files in `modules/<module>/db/`. `python tools/sync_modules.py` copies them here,
because the Supabase command line reads only these folders:

- `migrations/<timestamp>_<module>_<what>.sql` from `modules/<module>/db/migrations/`
- `tests/<module>_<what>.sql` from `modules/<module>/db/tests/`

`seed/` is not generated: it holds the fake test shop.
`npx supabase init` and `npx supabase start` are run in Phase 0.
