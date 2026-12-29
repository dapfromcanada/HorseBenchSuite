-- jobs 0.10.9: explore #15 (Derek 2026-12-29). With "Quotes required" on, a person who may add jobs
-- but has no Quotes switch keeps "Add job" on the Jobs page (they got no button). A screen change
-- only (JobsList.tsx); this migration just records the version.
--   module_versions jobs 0.10.9

insert into public.module_versions (module, version) values ('jobs', '0.10.9')
  on conflict (module) do update set version = excluded.version, updated_at = now();