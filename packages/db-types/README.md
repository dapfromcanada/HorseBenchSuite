# db-types

`database.ts` is generated from the database. Never edit it by hand:
`npx supabase gen types typescript --local > packages/db-types/database.ts`
`tools/check_types.sh` fails if it's out of date.
