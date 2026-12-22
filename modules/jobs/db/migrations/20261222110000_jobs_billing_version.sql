-- Slice 5.6 (billing): jobs places money's Billing, Quoted vs actual and outside billing pieces.
-- No table, view or rule changes; screens only. Patch version bump, as the slice 5.6 SPEC asks.
--   module_versions jobs 0.10.1

insert into public.module_versions (module, version) values ('jobs', '0.10.1')
  on conflict (module) do update set version = excluded.version, updated_at = now();
