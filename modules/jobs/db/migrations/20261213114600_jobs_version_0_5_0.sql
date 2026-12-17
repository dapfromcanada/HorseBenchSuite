-- jobs: module_versions jobs 0.5.0 (outside audit C2: a person makes every jobs change).

insert into public.module_versions (module, version) values ('jobs', '0.5.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();
