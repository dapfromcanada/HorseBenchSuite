#!/bin/sh
# Type drift check: the committed TypeScript types must match the local database exactly.
# Why: if the types drift from the database, screens compile against tables that don't exist.
# Needs the local Supabase stack running (npx supabase start).
# Exit codes: 0 pass, 2 fail (types out of date), 3 could not run.

committed="packages/db-types/database.ts"
fresh="$(mktemp)"

if ! npx supabase gen types typescript --local > "$fresh" 2>/dev/null; then
  echo "check_types: could not generate types. Is the local database running? (npx supabase start)" >&2
  rm -f "$fresh"; exit 3
fi

if [ ! -f "$committed" ]; then
  echo "check_types: $committed is missing. Run: npx supabase gen types typescript --local > $committed" >&2
  rm -f "$fresh"; exit 2
fi

if ! diff -q "$committed" "$fresh" >/dev/null; then
  echo "check_types: $committed is out of date with the database." >&2
  echo "Fix: npx supabase gen types typescript --local > $committed" >&2
  rm -f "$fresh"; exit 2
fi

rm -f "$fresh"
echo "check_types: types match the database."
exit 0
