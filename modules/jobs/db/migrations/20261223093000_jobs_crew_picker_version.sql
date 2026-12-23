-- Slice 5.2 gap (overseer 2026-12-23, AUDIT_LOG P5-1): the Work order page picks the supervisor
-- and crew, calling scheduling's own functions. No table, view or rule changes; screens only.
-- Patch version bump, under the version rule.
--   module_versions jobs 0.10.2

insert into public.module_versions (module, version) values ('jobs', '0.10.2')
  on conflict (module) do update set version = excluded.version, updated_at = now();
