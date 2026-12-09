-- jobs slice (k): module_versions jobs 0.4.0 (Phase 3: parts in the packet and the check-in).

insert into public.module_versions (module, version) values ('jobs', '0.4.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();