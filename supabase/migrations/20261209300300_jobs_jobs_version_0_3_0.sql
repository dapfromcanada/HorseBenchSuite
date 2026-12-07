-- jobs slice (j): module_versions jobs 0.3.0 (Phase 2 screens: field screens on the tablet and
-- the office additions). The overseer's slice (j) note asks for 0.3.0.

insert into public.module_versions (module, version) values ('jobs', '0.3.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();