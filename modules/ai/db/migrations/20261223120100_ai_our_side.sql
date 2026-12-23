-- ai: "our side" from the request, not current_user (oversight/AUDIT_LOG.md P5-3; foundation's
-- foundation_request_is_app(), foundation 20261223050000_our_side_from_request.sql, 0.14.0). Inside a security definer function
-- current_user is the owner (postgres), so "current_user in (anon, authenticated)" let an app
-- user's request through. Nothing reaches these today [inference: no definer function an app user
-- can call writes them], but the next one would. Now:
--   agent_log_rules      adding: refused when the request is an app user's, even inside a definer
--   ai_settings_rules    every write: the same
--   ai_suggestions_rules adding: the same. Deciding (update) is unchanged: it must run as the
--                        owner, i.e. inside ai_approve_suggestion / ai_skip_suggestion /
--                        ai_approve_all, which check the person first and run with their claims.
-- Our side is unchanged: the service key (claims role service_role) and no claims (migrations,
-- the seed). Same words as before. No new function, column or rule for callers: version unchanged.

create or replace function public.ai_settings_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.foundation_request_is_app() then
    raise exception 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  new.updated_at := now();
  return new;
end
$$;

create or replace function public.agent_log_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op <> 'INSERT' or public.foundation_request_is_app() then
    raise exception 'The AI log can''t be changed.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.users u where u.id = new.user_id and u.client_id = new.client_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  new.question := btrim(coalesce(new.question, ''));
  if new.question = '' then
    raise exception 'Type a question.' using errcode = '23514';
  end if;
  if char_length(new.question) > 500 then
    raise exception 'Keep the question under 500 characters.' using errcode = '23514';
  end if;
  if new.month is null then
    new.month := date_trunc('month', public.foundation_client_today(new.client_id))::date;
  end if;
  return new;
end
$$;

create or replace function public.ai_suggestions_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- Decisions come only from ai_approve_suggestion / ai_skip_suggestion / ai_approve_all, which
  -- run as the owner (postgres) after checking the person, so an update needs current_user postgres
  -- (an app user's claims are expected there). Adding is our side only, by the request.
  if tg_op = 'DELETE' or current_user in ('anon', 'authenticated')
     or (tg_op = 'INSERT' and public.foundation_request_is_app())
     or (tg_op = 'UPDATE' and current_user <> 'postgres') then
    raise exception 'Use Suggest techs to change suggestions.' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' then
    if new.status <> 'proposed' or new.decided_by is not null or new.decided_at is not null then
      raise exception 'ai_suggestions: a new suggestion is proposed.' using errcode = '23514';
    end if;
    if not exists (select 1 from public.agent_log l
                   where l.id = new.agent_log_id and l.client_id = new.client_id and l.kind = 'suggest') then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
    if not exists (select 1 from public.jobs j where j.id = new.job_id and j.client_id = new.client_id)
       or not exists (select 1 from public.users u where u.id = new.user_id and u.client_id = new.client_id) then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
    return new;
  end if;
  -- UPDATE
  if old.status <> 'proposed' then
    raise exception 'This suggestion was already decided.' using errcode = '23514';
  end if;
  if (new.id, new.client_id, new.agent_log_id, new.kind, new.job_id, new.user_id, new.work_on,
      new.start_time, new.expected_minutes, new.reason, new.created_at)
     is distinct from
     (old.id, old.client_id, old.agent_log_id, old.kind, old.job_id, old.user_id, old.work_on,
      old.start_time, old.expected_minutes, old.reason, old.created_at) then
    raise exception 'ai_suggestions: only the decision changes.' using errcode = '23514';
  end if;
  if new.decided_by is null
     or not exists (select 1 from public.users u where u.id = new.decided_by and u.client_id = new.client_id) then
    raise exception 'ai_suggestions: a decision names the person.' using errcode = '23514';
  end if;
  return new;
end
$$;
