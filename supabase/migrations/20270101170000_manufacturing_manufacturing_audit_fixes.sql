-- Manufacturing: Phase 6 audit fixes (overseer 2027-01-01, from the Fable 5.2 outside audit).
--   E1  A step's named certification gap is for an admin, the person, or the certifications switch
--       (Derek 2026-12-24); everyone else reads the hidden words, as stations does. Warnings are
--       kept as {"text", "hidden"}; the column is no longer readable from the table, only through
--       mfg_order_steps_v1.
--   E6  With Manufacturing off for a business, its rows can't be read (a restrictive row rule on
--       the five tables; mfg_orders_v1 and mfg_order_steps_v1 follow).
--   E7  Finish with steps not done warns, never blocks: it returns "<n> of <m> steps aren't done."
--   E9  Finish on an order whose bill was emptied says "This order's bill has no parts."
--   E11 The five tables get foundation's audit trigger.
-- E3 (the material check's business filter) follows once inventory offers inventory_part_stock.
-- Version 0.2.0.

-- ---------------------------------------------------------------------------------------------
-- 1. E1: who reads a step's certification gap
-- ---------------------------------------------------------------------------------------------

-- The hidden words name the person, never the certification.
create function public.mfg_hidden_warning(warning text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when mfg_hidden_warning.warning like '% isn''t certified for %'
              then split_part(mfg_hidden_warning.warning, ' isn''t certified for ', 1)
                   || ' is missing a certification this step needs.'
              else 'A certification this step needs is missing.' end
$$;
-- Pure text: the caller runs it inside mfg_order_steps_v1, so a signed-in person may call it.
revoke execute on function public.mfg_hidden_warning(text) from public, anon;
grant execute on function public.mfg_hidden_warning(text) to authenticated, service_role;

-- Warnings already kept as plain text become {"text", "hidden"}.
update public.mfg_order_steps s
set warnings = (select coalesce(jsonb_agg(case when jsonb_typeof(x) = 'string'
                                               then jsonb_build_object('text', x #>> '{}',
                                                                       'hidden', public.mfg_hidden_warning(x #>> '{}'))
                                               else x end order by o), '[]'::jsonb)
                from jsonb_array_elements(s.warnings) with ordinality e (x, o))
where jsonb_array_length(s.warnings) > 0;

create or replace function public.mfg_mark_step_done(order_step_id uuid)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  me    uuid := public.foundation_current_client_id();
  st    public.mfg_order_steps;
  o     public.mfg_orders;
  step  public.mfg_routing_steps;
  first text;
  w     text[] := '{}';
  kept  jsonb := '[]';
  prob  record;
begin
  perform public.mfg_require_on();
  perform public.mfg_require_person();
  select * into st from public.mfg_order_steps s
  where s.id = mfg_mark_step_done.order_step_id and s.client_id = me for update;
  if st.id is null then
    raise exception 'That production order isn''t in this business.' using errcode = '42501';
  end if;
  select * into o from public.mfg_orders x where x.id = st.order_id;
  if o.status <> 'started' then
    raise exception 'A done order can''t change.' using errcode = '23514';
  end if;
  if st.done_at is not null then
    raise exception 'That step is already done.' using errcode = '23514';
  end if;
  select * into step from public.mfg_routing_steps s where s.id = st.step_id;
  if step.cert_type_id is not null then
    select split_part(btrim(n.full_name), ' ', 1) into first
    from public.foundation_person_name_v1 n where n.user_id = auth.uid();
    for prob in
      select m.kind_name, k.name
      from public.people_missing_certifications(auth.uid(), array[step.cert_type_id],
                                                public.foundation_client_today(me)) m
      left join public.certification_kinds k on k.id = step.cert_type_id and k.client_id = me
    loop
      w := w || format('%s isn''t certified for %s.', coalesce(first, 'This person'), coalesce(prob.kind_name, prob.name));
      exit;
    end loop;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('text', t, 'hidden', public.mfg_hidden_warning(t))), '[]'::jsonb)
  into kept from unnest(w) t;
  update public.mfg_order_steps
  set person_id = auth.uid(), done_at = now(), warnings = kept
  where id = st.id;
  return w;
end
$$;

-- The table: every column but warnings (which only the view gives, by who may see it).
-- A column added to mfg_order_steps later must be granted here too.
revoke select on public.mfg_order_steps from authenticated;
grant select (id, client_id, order_id, step_id, person_id, done_at, created_at) on public.mfg_order_steps to authenticated;

-- One business's order steps, with each warning's words by who may see them: the name of the
-- certification only for an admin, the person who did the step, or the certifications switch.
-- Runs as its owner, pinned to the business and to Manufacturing being on.
create view public.mfg_order_steps_v1 with (security_barrier = true) as
select s.id, s.order_id, s.step_id, s.person_id, s.done_at,
       coalesce((select array_agg(case when s.person_id = auth.uid() or public.foundation_caller_can('certifications')
                                       then coalesce(x ->> 'text', x #>> '{}')
                                       else coalesce(x ->> 'hidden', public.mfg_hidden_warning(x #>> '{}')) end
                                  order by o)
                 from jsonb_array_elements(s.warnings) with ordinality e (x, o)), '{}') as warnings
from public.mfg_order_steps s
where s.client_id = public.foundation_current_client_id()
  and public.foundation_module_is_on('manufacturing');

revoke all on public.mfg_order_steps_v1 from public, anon, authenticated, service_role;
grant select on public.mfg_order_steps_v1 to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. E6: the add-on off hides its rows
-- ---------------------------------------------------------------------------------------------

-- Restrictive: on top of foundation's business row rules, never instead of them.
create policy mfg_module_on on public.mfg_products as restrictive for select to anon, authenticated
  using ((select public.foundation_module_is_on('manufacturing')));
create policy mfg_module_on on public.mfg_bom_lines as restrictive for select to anon, authenticated
  using ((select public.foundation_module_is_on('manufacturing')));
create policy mfg_module_on on public.mfg_routing_steps as restrictive for select to anon, authenticated
  using ((select public.foundation_module_is_on('manufacturing')));
create policy mfg_module_on on public.mfg_orders as restrictive for select to anon, authenticated
  using ((select public.foundation_module_is_on('manufacturing')));
create policy mfg_module_on on public.mfg_order_steps as restrictive for select to anon, authenticated
  using ((select public.foundation_module_is_on('manufacturing')));

-- ---------------------------------------------------------------------------------------------
-- 3. E7, E9: Finish warns about steps not done; an emptied bill says so
-- ---------------------------------------------------------------------------------------------

-- The return type changes (void -> text[]), so the function is made again, same name and input.
drop function public.mfg_finish_order(uuid);

-- started -> done. All or nothing: refused while any part is short or the bill is empty; inventory
-- takes every part out and adds the made quantity in (inventory_production_finish, once per order).
-- Steps not done warn, never block: returns "<n> of <m> steps aren't done." (or nothing).
create function public.mfg_finish_order(order_id uuid)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  o       public.mfg_orders;
  made    uuid;
  short   record;
  lines   jsonb;
  open_n  integer;
  all_n   integer;
begin
  perform public.mfg_require_planner();
  o := public.mfg_order_in(mfg_finish_order.order_id);
  select * into o from public.mfg_orders x where x.id = o.id for update;
  if o.status <> 'started' then
    raise exception 'A done order can''t change.' using errcode = '23514';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('item_id', e.part_id, 'qty', e.needed)), '[]'::jsonb) into lines
  from public.mfg_explode(o.client_id, o.product_id, o.qty) e;
  if jsonb_array_length(lines) = 0 then
    raise exception 'This order''s bill has no parts.' using errcode = '23514';
  end if;
  select c.part_number, c.short into short
  from public.mfg_check_rows(o.client_id, o.id) c where c.short > 0
  order by lower(c.part_number) limit 1;
  if short.part_number is not null then
    raise exception 'You can''t finish this: % is short by %.', short.part_number, public.mfg_qty_words(short.short)
      using errcode = '23514';
  end if;
  select p.part_id into made from public.mfg_products p where p.id = o.product_id;
  perform public.inventory_production_finish(o.id, o.number, lines, made, o.qty, null);
  update public.mfg_orders set status = 'done', done_at = now(), done_by = auth.uid() where id = o.id;
  select count(*) filter (where s.done_at is null), count(*) into open_n, all_n
  from public.mfg_order_steps s where s.order_id = o.id;
  if open_n = 0 then
    return '{}';
  end if;
  return array[format('%s of %s steps %s done.', open_n, all_n, case when open_n = 1 then 'isn''t' else 'aren''t' end)];
end
$$;
revoke execute on function public.mfg_finish_order(uuid) from public, anon;
grant execute on function public.mfg_finish_order(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. E11: the audit trail
-- ---------------------------------------------------------------------------------------------

create trigger foundation_audit after insert or update or delete on public.mfg_products
  for each row execute function public.foundation_audit();
create trigger foundation_audit after insert or update or delete on public.mfg_bom_lines
  for each row execute function public.foundation_audit();
create trigger foundation_audit after insert or update or delete on public.mfg_routing_steps
  for each row execute function public.foundation_audit();
create trigger foundation_audit after insert or update or delete on public.mfg_orders
  for each row execute function public.foundation_audit();
create trigger foundation_audit after insert or update or delete on public.mfg_order_steps
  for each row execute function public.foundation_audit();

-- ---------------------------------------------------------------------------------------------
-- 5. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.2.0', updated_at = now() where module = 'manufacturing';
