-- manuals 0.1.1: fixes from the Phase 6 outside audit (2027-01-01; overseer's decisions in
-- docs/DECISIONS.md, 2027-01-01).
--
--   E6   With Manuals off, manuals and manual_pages (and so manuals_v1) read nothing in the app.
--        The search and the files already refused; now the tables do too (the SPEC's "Module on").
--   E11  manuals and manual_pages keep foundation's audit trail. foundation_audit_rule doesn't
--        name them, so their audit rows are the admin's to read (foundation's default).
--
-- Add-only: one restrictive read policy per table and two triggers. Nothing dropped or renamed.

insert into public.module_versions (module, version) values ('manuals', '0.1.1')
  on conflict (module) do update set version = excluded.version, updated_at = now();

-- ---------------------------------------------------------------------------------------------
-- E6. Off hides the data
-- ---------------------------------------------------------------------------------------------

-- On top of the wall (foundation_protect_table keeps each business to its own rows). Our side
-- (service_role) skips row rules, so the converter and the seed are not affected.
create policy manuals_module_on on public.manuals as restrictive for select to anon, authenticated
  using ((select public.foundation_module_is_on('manuals')));
create policy manuals_module_on on public.manual_pages as restrictive for select to anon, authenticated
  using ((select public.foundation_module_is_on('manuals')));

-- ---------------------------------------------------------------------------------------------
-- E11. The audit trail
-- ---------------------------------------------------------------------------------------------

create trigger manuals_audit
  after insert or update or delete on public.manuals
  for each row execute function public.foundation_audit();
create trigger manual_pages_audit
  after insert or update or delete on public.manual_pages
  for each row execute function public.foundation_audit();
