-- manuals, Phase 6 slice 6.1 (modules/manuals/SPEC.md, approved by the overseer 2026-12-31 under
-- Derek's go-ahead): a shop's own equipment manuals, as PDFs, read into searchable pages.
--
-- Adds (add-only):
--   tables manuals, manual_pages             (client data: foundation_protect_table)
--   storage bucket manuals (private, PDF only, 50 MB), path <client_id>/<manual_id>.pdf
--   manuals_add(title, make, model, file_name, file_bytes)   a person adds a manual (switch `manuals`)
--   manuals_set_archived(manual_id, archived)                 archive or put back (switch `manuals`)
--   manuals_save_pages(manual_id, pages), manuals_mark_failed(manual_id, reason)
--                                            our side only: the converter (modules/manuals/service)
--   manuals_search(q, max)                   the caller's own business's best pages
--   manuals_setup_status()                   the setup list; setup step "Manuals"
--   view manuals_v1                          the business's manuals, no file path
--   module_versions manuals 0.1.0
--
-- Who is who (as in foundation): "app user" = role anon or authenticated; "our side" =
-- service_role or postgres (the converter with the service key, the seed, migrations).
--
-- Trigger order: BEFORE triggers fire in name order, so foundation's _foundation_client_id (the
-- wall) fills in client_id first, then manuals_rules.
--
-- The `manuals` permission is foundation's (20261231150000_manuals_permission.sql):
-- foundation_caller_can('manuals') is on for admin and office, off for techs.

insert into public.module_versions (module, version) values ('manuals', '0.1.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();

-- ---------------------------------------------------------------------------------------------
-- 1. The words (one place)
-- ---------------------------------------------------------------------------------------------

create function public.manuals_word(what text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case what
    when 'off'      then 'Manuals isn''t turned on for your business.'
    when 'cant'     then 'You can''t add or archive manuals. Ask an admin to turn it on for you.'
    when 'pdf'      then 'Upload a PDF.'
    when 'size'     then 'That file is too big. Keep it under 50 MB.'
    when 'scanned'  then 'We couldn''t read any text in this PDF. Scanned manuals aren''t supported yet.'
    when 'title'    then 'Give the manual a title of 120 characters or fewer.'
    when 'make'     then 'Keep the make and model to 60 characters or fewer.'
    when 'missing'  then 'That manual isn''t there.'
    when 'ours'     then 'Only HorseBenchSuite can change this.'
    when 'not_wait' then 'This manual isn''t waiting to be read.'
    when 'add_one'  then 'Add a manual first.'
  end
$$;

-- ---------------------------------------------------------------------------------------------
-- 2. The tables
-- ---------------------------------------------------------------------------------------------

-- One uploaded manual. Its file is in bucket `manuals` at file_path (set by the database).
create table public.manuals (
  id            uuid primary key default gen_random_uuid(),
  client_id     uuid not null references public.clients (id),
  title         text not null,
  make          text,
  model         text,
  file_path     text not null default '',
  file_bytes    integer not null,
  pages         integer,
  status        text not null default 'processing',
  failed_reason text,
  archived_at   timestamptz,
  created_by    uuid references public.users (id),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  constraint manuals_title check (btrim(title) <> '' and char_length(title) <= 120),
  constraint manuals_make check (make is null or char_length(make) <= 60),
  constraint manuals_model check (model is null or char_length(model) <= 60),
  constraint manuals_file_bytes check (file_bytes between 1 and 52428800),
  constraint manuals_pages check (pages is null or pages >= 1),
  constraint manuals_status check (status in ('processing', 'ready', 'failed')),
  constraint manuals_ready_pages check (status <> 'ready' or pages is not null),
  constraint manuals_failed_reason check ((status = 'failed') = (failed_reason is not null)),
  constraint manuals_id_client unique (id, client_id)
);
create index manuals_client_idx on public.manuals (client_id);

-- The text of one page. Written only by our side (the converter, the seed).
create table public.manual_pages (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null references public.clients (id),
  manual_id  uuid not null,
  page       integer not null,
  body       text not null,
  search     tsvector generated always as (to_tsvector('english', body)) stored,
  constraint manual_pages_page check (page >= 1),
  constraint manual_pages_one_per_page unique (manual_id, page),
  -- A page belongs to a manual of the same business.
  constraint manual_pages_manual foreign key (manual_id, client_id) references public.manuals (id, client_id)
);
create index manual_pages_client_idx on public.manual_pages (client_id);
create index manual_pages_search_idx on public.manual_pages using gin (search);

select public.foundation_protect_table('public.manuals');
select public.foundation_protect_table('public.manual_pages');

-- App users read both (the wall keeps them to their own business), add and change manuals only
-- as manuals_rules allows, and never delete one (archive instead); pages are our side's only.
-- The grants stay ordinary on purpose: the rules below refuse with words, and foundation's wall
-- test can try every change on every client table (a missing grant would stop it with an error).
-- Not in audit_log in 6.1 (the spec doesn't ask; a new audited table needs foundation's
-- foundation_audit_rule first).
revoke all on public.manuals, public.manual_pages from anon, authenticated;
grant select, insert, update, delete on public.manuals, public.manual_pages to authenticated, service_role;
grant select on public.manuals, public.manual_pages to anon;  -- the wall shows anonymous nothing

-- ---------------------------------------------------------------------------------------------
-- 3. The rules
-- ---------------------------------------------------------------------------------------------

-- Module on, then the `manuals` switch: the two checks before any add or archive.
create function public.manuals_check_can_change()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.foundation_module_is_on('manuals') then
    raise exception '%', public.manuals_word('off') using errcode = '42501';
  end if;
  if not public.foundation_caller_can('manuals') then
    raise exception '%', public.manuals_word('cant') using errcode = '42501';
  end if;
end
$$;

create function public.manuals_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    perform public.manuals_check_can_change();
    if tg_op = 'INSERT' then
      if new.status <> 'processing' or new.pages is not null or new.failed_reason is not null
         or new.archived_at is not null then
        raise exception '%', public.manuals_word('ours') using errcode = '42501';
      end if;
      new.created_by := auth.uid();
      new.created_at := now();
    elsif new.id is distinct from old.id or new.file_path is distinct from old.file_path
          or new.file_bytes is distinct from old.file_bytes or new.pages is distinct from old.pages
          or new.status is distinct from old.status or new.failed_reason is distinct from old.failed_reason
          or new.created_by is distinct from old.created_by or new.created_at is distinct from old.created_at then
      raise exception '%', public.manuals_word('ours') using errcode = '42501';
    end if;
  end if;

  -- Everyone, our side included: the spec's words, not a bare constraint name.
  new.title := btrim(new.title);
  new.make := nullif(btrim(new.make), '');
  new.model := nullif(btrim(new.model), '');
  if new.title is null or new.title = '' or char_length(new.title) > 120 then
    raise exception '%', public.manuals_word('title') using errcode = '23514';
  end if;
  if char_length(new.make) > 60 or char_length(new.model) > 60 then
    raise exception '%', public.manuals_word('make') using errcode = '23514';
  end if;
  if new.file_bytes is null or new.file_bytes < 1 then
    raise exception '%', public.manuals_word('pdf') using errcode = '23514';
  end if;
  if new.file_bytes > 52428800 then
    raise exception '%', public.manuals_word('size') using errcode = '23514';
  end if;

  if tg_op = 'INSERT' then
    -- The file's one place: <client_id>/<manual_id>.pdf (client_id is filled in by the wall first).
    new.file_path := new.client_id::text || '/' || new.id::text || '.pdf';
  end if;
  new.updated_at := now();
  return new;
end
$$;

create trigger manuals_rules
  before insert or update on public.manuals
  for each row execute function public.manuals_rules();

-- No one in the app deletes a manual (archive it instead) or writes a page (the converter does).
create function public.manuals_ours_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    raise exception '%', public.manuals_word('ours') using errcode = '42501';
  end if;
  return coalesce(new, old);
end
$$;

create trigger manuals_no_delete
  before delete on public.manuals
  for each row execute function public.manuals_ours_only();
create trigger manual_pages_ours_only
  before insert or update or delete on public.manual_pages
  for each row execute function public.manuals_ours_only();

-- ---------------------------------------------------------------------------------------------
-- 4. What a person does: add, archive, put back
-- ---------------------------------------------------------------------------------------------

-- A new manual, 'processing' until the converter reads it. The screen then uploads the file to
-- file_path and asks the converter to read it. Checks in the spec's order: module, switch, PDF,
-- size, title, make and model.
create function public.manuals_add(title text, make text, model text, file_name text, file_bytes integer)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  new_id uuid;
begin
  perform public.manuals_check_can_change();
  if manuals_add.file_name is null or lower(btrim(manuals_add.file_name)) not like '%_.pdf' then
    raise exception '%', public.manuals_word('pdf') using errcode = '23514';
  end if;
  insert into public.manuals (title, make, model, file_bytes)
  values (coalesce(manuals_add.title, ''), manuals_add.make, manuals_add.model, manuals_add.file_bytes)
  returning manuals.id into new_id;
  return new_id;
end
$$;

-- Archive (true) or put back (false). Another business's manual is "not there".
create function public.manuals_set_archived(manual_id uuid, archived boolean)
returns void
language plpgsql
set search_path = ''
as $$
begin
  perform public.manuals_check_can_change();
  update public.manuals m
  set archived_at = case when manuals_set_archived.archived then coalesce(m.archived_at, now()) end
  where m.id = manuals_set_archived.manual_id;
  if not found then
    raise exception '%', public.manuals_word('missing') using errcode = 'P0002';
  end if;
end
$$;

revoke execute on function public.manuals_check_can_change() from public, anon;
grant execute on function public.manuals_check_can_change() to authenticated, service_role;
revoke execute on function public.manuals_add(text, text, text, text, integer) from public, anon;
grant execute on function public.manuals_add(text, text, text, text, integer) to authenticated;
revoke execute on function public.manuals_set_archived(uuid, boolean) from public, anon;
grant execute on function public.manuals_set_archived(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 5. Our side: the converter saves what it read
-- ---------------------------------------------------------------------------------------------

-- One string per page, in page order. No readable text on any page (a scanned PDF): 'failed'
-- with the spec's words and no pages kept. Returns the manual's new status.
create function public.manuals_save_pages(manual_id uuid, pages text[])
returns text
language plpgsql
set search_path = ''
as $$
declare
  m public.manuals;
  n integer := coalesce(array_length(manuals_save_pages.pages, 1), 0);
begin
  select * into m from public.manuals x where x.id = manuals_save_pages.manual_id for update;
  if not found then
    raise exception '%', public.manuals_word('missing') using errcode = 'P0002';
  end if;
  if m.status <> 'processing' then
    raise exception '%', public.manuals_word('not_wait') using errcode = '23514';
  end if;
  if n = 0 or not exists (select 1 from unnest(manuals_save_pages.pages) t (body)
                          where btrim(t.body, E' \t\r\n\f') <> '') then
    update public.manuals x set status = 'failed', failed_reason = public.manuals_word('scanned')
    where x.id = m.id;
    return 'failed';
  end if;
  insert into public.manual_pages (client_id, manual_id, page, body)
  select m.client_id, m.id, t.i::integer, coalesce(t.body, '')
  from unnest(manuals_save_pages.pages) with ordinality as t (body, i);
  update public.manuals x set status = 'ready', pages = n, failed_reason = null where x.id = m.id;
  return 'ready';
end
$$;

-- A file that couldn't be read (not really a PDF, too big, broken): 'failed' with the reason.
create function public.manuals_mark_failed(manual_id uuid, reason text)
returns void
language plpgsql
set search_path = ''
as $$
begin
  update public.manuals x
  set status = 'failed', failed_reason = coalesce(nullif(btrim(manuals_mark_failed.reason), ''), public.manuals_word('pdf'))
  where x.id = manuals_mark_failed.manual_id and x.status = 'processing';
  if not found then
    raise exception '%', public.manuals_word('not_wait') using errcode = '23514';
  end if;
end
$$;

revoke execute on function public.manuals_save_pages(uuid, text[]) from public, anon, authenticated;
grant execute on function public.manuals_save_pages(uuid, text[]) to service_role;
revoke execute on function public.manuals_mark_failed(uuid, text) from public, anon, authenticated;
grant execute on function public.manuals_mark_failed(uuid, text) to service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. Search
-- ---------------------------------------------------------------------------------------------

-- q's own words, as Postgres's English search reads them (small words dropped, stems kept), each
-- quoted as a plain word so nothing in q acts as a search command. At most 32 words.
create function public.manuals_query_words(q text)
returns tsquery[]
language sql
immutable
set search_path = ''
as $$
  select coalesce(array_agg(('''' || replace(replace(l.lexeme, '\', '\\'), '''', '''''') || '''')::tsquery), '{}')
  from (select x.lexeme from unnest(to_tsvector('english', left(coalesce(q, ''), 1000))) x limit 32) l
$$;

-- The caller's own business's best pages for q. A page matches on ANY of q's words (ai's request
-- 2026-12-31: a whole question like "What torque for the GR-200 head bolts?" must find a page
-- that says "Torque the head bolts"). Rank = how many of the words the page has, plus Postgres's
-- ts_rank (under 1) to order pages with the same count. Archived manuals and manuals not yet read
-- are left out. The snippet marks the words found between chr(1) and chr(2) (the converter keeps
-- no control characters, so the screen can split on them safely). max: 1 to 50, default 10.
-- Security invoker: the wall (row rules) keeps it to the caller's business.
create function public.manuals_search(q text, max integer default 10)
returns table (manual_id uuid, title text, make text, model text, page integer, snippet text,
               body text, rank real)
language plpgsql
stable
set search_path = ''
as $$
#variable_conflict use_column
declare
  each_word tsquery[] := public.manuals_query_words(q);
  any_word  tsquery;
begin
  if not public.foundation_module_is_on('manuals') then
    raise exception '%', public.manuals_word('off') using errcode = '42501';
  end if;
  if cardinality(each_word) = 0 then
    return;
  end if;
  select string_agg(w::text, ' | ')::tsquery into any_word from unnest(each_word) w;

  return query
  select m.id, m.title, m.make, m.model, p.page,
         ts_headline('english', p.body, any_word,
                     'StartSel=' || chr(1) || ', StopSel=' || chr(2) || ', MaxWords=30, MinWords=12, MaxFragments=2'),
         p.body,
         ((select count(*) from unnest(each_word) w where p.search @@ w)::real
           + ts_rank(p.search, any_word))::real
  from public.manual_pages p
  join public.manuals m on m.id = p.manual_id and m.client_id = p.client_id
  where p.search @@ any_word
    and m.status = 'ready'
    and m.archived_at is null
  order by 8 desc, m.title, p.page
  limit greatest(1, least(coalesce(max, 10), 50));
end
$$;

revoke execute on function public.manuals_search(text, integer) from public, anon;
grant execute on function public.manuals_search(text, integer) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 7. The view other modules read
-- ---------------------------------------------------------------------------------------------

-- The business's manuals, without the file path (ai's catalog later). The wall applies.
create view public.manuals_v1 with (security_invoker = true) as
select m.id, m.client_id, m.title, m.make, m.model, m.pages, m.status, m.failed_reason,
       m.archived_at, m.created_by, m.created_at, m.updated_at
from public.manuals m;

revoke all on public.manuals_v1 from public, anon, authenticated, service_role;
grant select on public.manuals_v1 to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 8. File storage
-- ---------------------------------------------------------------------------------------------

-- One private bucket, PDFs only, 50 MB at most. Path <client_id>/<manual_id>.pdf.
-- Read: anyone in the business, with Manuals on. Add: only the file of a manual that is still
-- processing, by a person who may add manuals. No one in the app changes or deletes a file.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('manuals', 'manuals', false, 52428800, array['application/pdf'])
on conflict (id) do nothing;

create policy manuals_files_read on storage.objects for select to authenticated
  using (bucket_id = 'manuals'
         and (storage.foldername(name))[1] = (select public.foundation_current_client_id())::text
         and (select public.foundation_module_is_on('manuals')));

create policy manuals_files_add on storage.objects for insert to authenticated
  with check (bucket_id = 'manuals'
              and (storage.foldername(name))[1] = (select public.foundation_current_client_id())::text
              and (select public.foundation_module_is_on('manuals'))
              and (select public.foundation_caller_can('manuals'))
              and exists (select 1 from public.manuals m
                          where m.file_path = objects.name and m.status = 'processing'));

-- ---------------------------------------------------------------------------------------------
-- 9. Setup (docs/CONTRACTS.md §9)
-- ---------------------------------------------------------------------------------------------

-- Done when Manuals is on and the business has at least one ready manual that isn't archived.
-- One row, or none when nobody (or nobody with a business) is signed in.
create function public.manuals_setup_status()
returns table (done boolean, missing text[])
language sql
stable
set search_path = ''
as $$
  select case when not public.foundation_module_is_on('manuals') then false
              else exists (select 1 from public.manuals m where m.status = 'ready' and m.archived_at is null) end,
         case when not public.foundation_module_is_on('manuals') then array[public.manuals_word('off')]
              when not exists (select 1 from public.manuals m where m.status = 'ready' and m.archived_at is null)
                then array[public.manuals_word('add_one')]
              else '{}'::text[] end
  where public.foundation_current_client_id() is not null
$$;
revoke execute on function public.manuals_setup_status() from public, anon;
grant execute on function public.manuals_setup_status() to authenticated, service_role;

-- Not required, after foundation, an add-on. The route is the Manuals page.
select public.foundation_register_setup_step('manuals', 'Manuals', false, '{foundation}', '/m/manuals', true);

-- The screens work, so the menu may list Manuals (foundation_my_modules shows only built modules).
select public.foundation_mark_module_built('manuals');

-- Trigger helpers are not for calling through the API.
revoke execute on function public.manuals_rules() from public, anon, authenticated, service_role;
revoke execute on function public.manuals_ours_only() from public, anon, authenticated, service_role;
