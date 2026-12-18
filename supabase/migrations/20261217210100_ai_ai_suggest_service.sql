-- Suggest techs, slice (q): the log row of a press counts every dropped pick, the service's too.
--
-- The service drops picks the database can't judge on its own (a person not in
-- scheduling_who_can_do for that job and day, a job or day not in the context it was shown), and
-- the SPEC says each is "counted in the log as dropped". ai_save_suggestions gets two optional
-- arguments for those: how many the service dropped and why. Same name; the old 7-argument form
-- is replaced (its callers pass named arguments, so they keep working).

drop function public.ai_save_suggestions(uuid, uuid, text, text, integer, integer, jsonb);

create function public.ai_save_suggestions(
  client_id uuid, user_id uuid, status text, model text, input_tokens integer, output_tokens integer,
  picks jsonb, service_dropped integer default 0, service_reasons text[] default '{}')
returns table (agent_log_id uuid, saved integer, dropped integer)
language plpgsql
set search_path = ''
as $$
declare
  me       uuid := ai_save_suggestions.client_id;
  log_id   uuid;
  p        jsonb;
  k        jsonb;
  v_job    uuid;
  v_user   uuid;
  v_day    date;
  v_start  time;
  v_why    text;
  v_mins   integer;
  problem  text;
  kept     jsonb := '[]';
  n_drop   integer := greatest(coalesce(ai_save_suggestions.service_dropped, 0), 0);
  reasons  text[] := '{}';
  r        text;
  allowed  date[];
begin
  if not public.foundation_is_our_side() then
    raise exception 'Use Suggest techs to change suggestions.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.users u
                 where u.id = ai_save_suggestions.user_id and u.client_id = me) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if ai_save_suggestions.status is null
     or ai_save_suggestions.status not in ('suggested', 'over_allowance', 'no_answer', 'error') then
    raise exception 'ai_save_suggestions: unknown status.' using errcode = '22023';
  end if;
  if ai_save_suggestions.picks is not null and jsonb_typeof(ai_save_suggestions.picks) <> 'array' then
    raise exception 'ai_save_suggestions: picks is a list.' using errcode = '22023';
  end if;
  if ai_save_suggestions.status <> 'suggested'
     and jsonb_array_length(coalesce(ai_save_suggestions.picks, '[]')) > 0 then
    raise exception 'ai_save_suggestions: only a suggested press has picks.' using errcode = '22023';
  end if;

  -- The service's own drops (not in scheduling_who_can_do, not in the context, ...), named first.
  foreach r in array coalesce(ai_save_suggestions.service_reasons, '{}') loop
    r := left(btrim(coalesce(r, '')), 80);
    if r <> '' and not (r = any (reasons)) and cardinality(reasons) < 10 then
      reasons := reasons || r;
    end if;
  end loop;

  select array_agg(d) into allowed from public.ai_work_days(me, 10) d;

  for p in select x from jsonb_array_elements(coalesce(ai_save_suggestions.picks, '[]')) x loop
    problem := null;
    v_job := null; v_user := null; v_day := null; v_start := null; v_mins := null;
    begin
      if jsonb_typeof(p) <> 'object' then
        problem := 'not a pick';
      elsif coalesce(p ->> 'start_time', '') !~ '^\d{1,2}:\d{2}(:\d{2})?$' then
        problem := 'not a real time';
      else
        v_job := (p ->> 'job_id')::uuid;
        v_user := (p ->> 'user_id')::uuid;
        v_day := (p ->> 'work_on')::date;
        v_start := (p ->> 'start_time')::time;
      end if;
    exception when others then
      problem := 'not a real job, person, day or time';
    end;
    if problem is null then
      v_why := btrim(regexp_replace(coalesce(p ->> 'reason', ''), '\s+', ' ', 'g'));
      if v_why = '' then
        problem := 'no reason';
      end if;
    end if;
    if problem is null and not (v_day = any (coalesce(allowed, '{}'))) then
      problem := 'not one of the next 10 work days';
    end if;
    if problem is null then
      select t.usual_labour_minutes into v_mins
      from public.jobs j left join public.job_types t on t.id = j.job_type_id and t.client_id = me
      where j.id = v_job and j.client_id = me;
      problem := public.ai_pick_problem(me, v_job, v_user, v_day, v_start, v_mins);
    end if;
    if problem is null then
      for k in select y from jsonb_array_elements(kept) y loop
        if (k ->> 'job_id')::uuid = v_job then
          problem := 'the same job twice';
        elsif (k ->> 'user_id')::uuid = v_user and (k ->> 'work_on')::date = v_day
              and public.ai_minute_of((k ->> 'start_time')::time) < public.ai_minute_of(v_start) + v_mins
              and public.ai_minute_of((k ->> 'start_time')::time) + (k ->> 'minutes')::integer
                  > public.ai_minute_of(v_start) then
          problem := 'clashes with another suggestion';
        end if;
        exit when problem is not null;
      end loop;
    end if;
    if problem is null then
      kept := kept || jsonb_build_array(jsonb_build_object(
        'job_id', v_job, 'user_id', v_user, 'work_on', v_day, 'start_time', v_start,
        'minutes', v_mins, 'reason', left(v_why, 200)));
    else
      n_drop := n_drop + 1;
      if not (problem = any (reasons)) then
        reasons := reasons || problem;
      end if;
    end if;
  end loop;

  insert into public.agent_log (client_id, user_id, kind, question, status, row_count, reason, model,
                                input_tokens, output_tokens, cost_cents)
  values (me, ai_save_suggestions.user_id, 'suggest', 'Suggest techs', ai_save_suggestions.status,
          jsonb_array_length(kept),
          case when n_drop = 0 then null else 'dropped ' || n_drop || ': ' || array_to_string(reasons, '; ') end,
          ai_save_suggestions.model, coalesce(ai_save_suggestions.input_tokens, 0),
          coalesce(ai_save_suggestions.output_tokens, 0),
          public.ai_cost_cents(ai_save_suggestions.model, ai_save_suggestions.input_tokens,
                               ai_save_suggestions.output_tokens))
  returning id into log_id;

  insert into public.ai_suggestions (client_id, agent_log_id, job_id, user_id, work_on, start_time,
                                     expected_minutes, reason)
  select me, log_id, (kk.v ->> 'job_id')::uuid, (kk.v ->> 'user_id')::uuid, (kk.v ->> 'work_on')::date,
         (kk.v ->> 'start_time')::time, (kk.v ->> 'minutes')::integer, kk.v ->> 'reason'
  from jsonb_array_elements(kept) kk(v);

  agent_log_id := log_id;
  saved := jsonb_array_length(kept);
  dropped := n_drop;
  return next;
end
$$;
revoke execute on function public.ai_save_suggestions(uuid, uuid, text, text, integer, integer, jsonb, integer, text[])
  from public, anon, authenticated;
grant execute on function public.ai_save_suggestions(uuid, uuid, text, text, integer, integer, jsonb, integer, text[])
  to service_role;

update public.module_versions set version = '0.3.1', updated_at = now() where module = 'ai';
