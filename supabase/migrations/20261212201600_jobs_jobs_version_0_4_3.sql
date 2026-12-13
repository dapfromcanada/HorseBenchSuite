-- jobs: module_versions jobs 0.4.3 (exploratory pass fixes: at most 24 hours per person per day).

insert into public.module_versions (module, version) values ('jobs', '0.4.3')
  on conflict (module) do update set version = excluded.version, updated_at = now();
