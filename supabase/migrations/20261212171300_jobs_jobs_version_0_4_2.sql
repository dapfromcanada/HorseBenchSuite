-- jobs: module_versions jobs 0.4.2 (outside audit C4: job photos are pictures only, up to 10 MB).
insert into public.module_versions (module, version) values ('jobs', '0.4.2')
  on conflict (module) do update set version = excluded.version, updated_at = now();