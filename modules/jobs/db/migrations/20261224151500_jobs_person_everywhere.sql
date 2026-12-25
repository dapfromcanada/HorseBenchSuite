-- jobs: audit D3 (Derek 2026-12-24, DECISIONS: "All changes AI makes need to be OK'd by us").
--
-- Every change to jobs' data by an app caller now needs a person: a token with the agent mark
-- (foundation_caller_is_person() false) gets "A person has to do this." (42501), and nothing
-- changes. The audit measured jobs_check_out and the check-in going through for Tom's agent-marked
-- token.
--
-- 1. jobs_require_person(): the check. It reads the token, not the database role, so it also holds
--    inside jobs' security definer functions (check-out, check-in, Mark done, recall, ...), where
--    the role is the owner's. A token that isn't an app person's (our side: the service key, or no
--    token at all) is never stopped.
-- 2. Already refusing an agent first (audit C2, 20261213114500 and 20261219213100): everything that
--    asks jobs_caller_can_change, jobs_caller_has_jobs, jobs_caller_can_book or
--    jobs_caller_is_office: the office's functions and the row rules (jobs_require_changer).
--    Not covered until now [measured 2026-12-24]: the two switches (jobs_set_work_orders_on,
--    jobs_set_time_per_person_on) and the tablet's check-out and check-in (by the tech).
-- 3. A trigger on every jobs table (jobs_rules_person, before insert, update or delete; it fires
--    after jobs_rules by name, so the permission sentences still come first): any write, by any
--    function or directly, is refused for an agent. This covers the tablet's functions and every
--    function that doesn't call jobs_require_changer, and anything added later.
-- Left open on purpose: reading (views, warnings, the caller_* questions); jobs has no function
-- that only makes a proposal. Other modules' functions that write jobs tables (scheduling's
-- assign, money's quote-to-job) are refused by the same trigger when an agent calls them.
-- No new words. module_versions jobs 0.10.6.

create function public.jobs_require_person()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if coalesce(auth.jwt() ->> 'role', '') in ('anon', 'authenticated')
     and auth.uid() is not null
     and not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
end
$$;
revoke execute on function public.jobs_require_person() from public;
-- The person rule runs as the caller, so callers may run the check (it only ever refuses an agent).
grant execute on function public.jobs_require_person() to anon, authenticated, service_role;

create function public.jobs_person_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  perform public.jobs_require_person();
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_person_rules() from public, anon, authenticated, service_role;

do $$
declare
  t text;
begin
  foreach t in array array['job_checkins', 'job_checkouts', 'job_notes', 'job_numbers', 'job_permit_costs',
                           'job_permit_work_orders', 'job_permits', 'job_photos', 'job_time_entries',
                           'job_type_certifications', 'job_types', 'jobs', 'jobs_settings',
                           'work_order_certifications', 'work_order_documents', 'work_order_vendor_costs',
                           'work_order_waits_for', 'work_orders'] loop
    execute format('create trigger jobs_rules_person before insert or update or delete on public.%I
                      for each row execute function public.jobs_person_rules()', t);
  end loop;
end
$$;

insert into public.module_versions (module, version) values ('jobs', '0.10.6')
  on conflict (module) do update set version = excluded.version, updated_at = now();
