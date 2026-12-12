-- money: use foundation's one "is this person office?" check (outside audit B7).
--
-- Why: money kept its own role list (role in ('owner','office')) in money_caller_is_office().
-- Every module having its own list means one can drift and give a wrong OK. foundation now offers
-- foundation_caller_is_office() (active Admin or office person of the caller's own active
-- business; false for techs, anon, inactive people and the service key).
--
-- What: money_caller_is_office() now just asks foundation (kept by name: money_require_office,
-- money_office_client and the generated types use it). The office-only row rules are dropped and
-- re-created by the same name, calling foundation directly. Same people, same answers.
-- money_caller_is_person() is not a role check (it asks "a person, not an agent or script?") and
-- stays as it is.

create or replace function public.money_caller_is_office()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.foundation_caller_is_office()
$$;

revoke execute on function public.money_caller_is_office() from public;
grant execute on function public.money_caller_is_office() to anon, authenticated, service_role;

do $$
declare
  t text;
begin
  foreach t in array array['money_settings', 'money_invoices', 'money_invoice_lines', 'money_payments'] loop
    execute format('drop policy money_office_only on public.%I', t);
    execute format('create policy money_office_only on public.%I as restrictive for all to anon, authenticated '
                   'using ((select public.foundation_caller_is_office())) '
                   'with check ((select public.foundation_caller_is_office()))', t);
  end loop;
end
$$;
