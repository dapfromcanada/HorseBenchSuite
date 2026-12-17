-- jobs: module_versions jobs 0.4.1 (outside audit C3: a tech reads only their own tablet packets).
insert into public.module_versions (module, version) values ('jobs', '0.4.1')
  on conflict (module) do update set version = excluded.version, updated_at = now();