-- money: every change needs a person, not an agent (outside audit D3; Derek 2026-12-24: "All
-- changes AI makes need to be OK'd by us"). Test: db/tests/agent.sql.
--
-- Already asked for a person: settings, invoices (all three kinds), lines, payments, outside
-- billing and cost (money_office_client, money_require_office), and approve, answer and Make job
-- on quotes (money_quote_client). Missing, and added here:
--   * quote documents: add, rename, delete, and the file upload itself;
--   * deleting a draft quote or change order;
--   * calling money_take_quote_number directly (it uses a number up).
-- Left open on purpose: an agent may write a draft quote or change order (its fields, lines and
-- expected work orders, and Copy to new quote). A person approves it before it counts
-- (money_approve_quote, money_approve_change_order). A new draft still takes its number.

-- For app callers; `quotes` is asked first, so someone without it hears that. Runs before
-- money_rules ("money_person" sorts first). Our side (the seed, the functions) isn't checked here.
create function public.money_person_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    perform public.money_require_quotes();
    perform public.money_require_person();
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end
$$;
revoke execute on function public.money_person_rules() from public, anon, authenticated, service_role;

create trigger money_person before insert or update or delete on public.money_quote_documents
  for each row execute function public.money_person_rules();
create trigger money_person before delete on public.money_quotes
  for each row execute function public.money_person_rules();
create trigger money_person before delete on public.money_change_orders
  for each row execute function public.money_person_rules();

-- The same as 20261222030000_money_quotes.sql, with the person check on a direct call. From the
-- quotes' own insert rule (pg_trigger_depth() above 0) an agent's draft still gets its number.
create or replace function public.money_take_quote_number(client uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  n   integer;
  top integer;
begin
  if auth.uid() is not null
     and (client is distinct from public.foundation_current_client_id() or not public.foundation_caller_can('quotes')) then
    raise exception 'You can''t work on quotes. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  if auth.uid() is not null and pg_trigger_depth() = 0 then
    perform public.money_require_person();
  end if;
  insert into public.money_settings (client_id) values (client) on conflict (client_id) do nothing;
  select s.next_quote_number into n from public.money_settings s where s.client_id = client for update;
  select max(q.number) into top from public.money_quotes q where q.client_id = client;
  n := greatest(coalesce(n, 1001), coalesce(top, 0) + 1);
  update public.money_settings s set next_quote_number = n + 1 where s.client_id = client;
  return n;
end
$$;

-- The bucket: as before, and a person.
alter policy money_quote_documents_add on storage.objects
  with check (bucket_id = 'quote-documents'
              and (storage.foldername(name))[1] = (select public.foundation_current_client_id())::text
              and (select public.foundation_caller_can('quotes'))
              and (select public.foundation_caller_is_person()));

update public.module_versions set version = '0.6.1', updated_at = now() where module = 'money';
