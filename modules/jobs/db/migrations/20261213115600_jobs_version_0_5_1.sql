-- jobs: module_versions jobs 0.5.1 (a tech reads only their own time entries).

insert into public.module_versions (module, version) values ('jobs', '0.5.1')
  on conflict (module) do update set version = excluded.version, updated_at = now();
