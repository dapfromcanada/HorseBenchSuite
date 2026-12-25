-- money (2026-12-24, overseer): the Job page's agreed total ("Agreed total" in jobs' side panel, and the
-- Change orders tab) said "Quoted $0" for a time and materials quote with no lines. Such a quote needs
-- only an hourly rate, so its total is 0. Now: "Estimate $3,333", or "Time and materials" with no
-- estimate, and agreed_cents is blank: nothing was agreed at $0. Accepted change orders follow as before.
-- Every other quote reads as in 20261222030000_money_quotes.sql. Same columns; security invoker.
-- Test: db/tests/agreed_words.sql.
create or replace view public.money_job_agreed_v1 with (security_invoker = true) as
  select q.job_id, q.id as quote_id, public.money_quote_label(q.number) as quote_number,
         q.total_cents as quote_total_cents,
         coalesce(co.cents, 0)::integer as change_orders_cents,
         case when not x.by_the_hour then q.total_cents + coalesce(co.cents, 0) end::integer as agreed_cents,
         q.currency,
         case when not x.by_the_hour then 'Quoted ' || public.money_dollar_words(q.total_cents)
              when x.base is not null then 'Estimate ' || public.money_dollar_words(x.base)
              else 'Time and materials' end
           || coalesce(co.words, '')
           || case when co.cents is null or x.base is null then ''
                   else ' = ' || public.money_dollar_words(x.base + co.cents) end
           as words
  from public.money_quotes q
  cross join lateral (
    select q.style = 'time_and_materials' and q.total_cents = 0 as by_the_hour,
           case when q.style = 'time_and_materials' and q.total_cents = 0 then nullif(q.estimate_cents, 0)
                else q.total_cents end as base
  ) x
  left join lateral (
    select sum(o.total_cents) as cents,
           string_agg(' + ' || public.money_change_order_label(o.number) || ' ' || public.money_dollar_words(o.total_cents),
                      '' order by o.number) as words
    from public.money_change_orders o
    where o.job_id = q.job_id and o.status = 'accepted'
  ) co on true
  where q.job_id is not null;
