-- stations 0.1.3: station_keys get foundation's audit trail (audit E11 follow-up; overseer 2027-01-01).
-- Foundation 0.17.2 (7df2aeb) hides key_hash in the log and lets admins and office people with the
-- stations permission read these rows. Making, revoking, deleting or changing a key writes a row.
-- An update that changes only last_used_at, refused_count or last_refused_at writes none: every
-- scan writes one of them, and audit rows can never be deleted.

create trigger foundation_audit after insert or delete on public.station_keys
  for each row execute function public.foundation_audit();

create trigger foundation_audit_update after update on public.station_keys
  for each row
  when ((to_jsonb(old) - array['last_used_at', 'refused_count', 'last_refused_at'])
        is distinct from (to_jsonb(new) - array['last_used_at', 'refused_count', 'last_refused_at']))
  execute function public.foundation_audit();

insert into public.module_versions (module, version) values ('stations', '0.1.3')
  on conflict (module) do update set version = excluded.version, updated_at = now();