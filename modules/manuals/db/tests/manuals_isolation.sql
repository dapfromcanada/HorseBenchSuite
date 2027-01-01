-- manuals, slice 6.1: the wall between businesses (worst bug #1), for manuals in particular.
-- foundation's isolation test covers every client table and bucket in general; this one checks
-- what the spec names: Other Shop sees no Grand River manual, page, search hit, view row or file,
-- and can't archive, change or upload into Grand River's, and the reverse.
--
-- Both shops get Manuals on and one manual each (made here, with a file), whose page says the
-- same word, "flywheel", so a search that leaked would find the other shop's page.
-- Everything is rolled back.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function pg_temp.count_as(uid uuid, stmt text) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.sign_in(uid);
  execute stmt into n;
  perform pg_temp.sign_out();
  return n;
end $$;

-- Rows a statement changes, as someone.
create function pg_temp.changed_as(uid uuid, stmt text) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.sign_in(uid);
  execute stmt;
  get diagnostics n = row_count;
  perform pg_temp.sign_out();
  return n;
end $$;

create function pg_temp.throws_as(uid uuid, stmt text, code text, msg text, descr text)
returns text language plpgsql as $$
declare res text;
begin
  perform pg_temp.sign_in(uid);
  res := throws_ok(stmt, code, msg, descr);
  perform pg_temp.sign_out();
  return res;
end $$;

select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manuals');
select public.foundation_turn_module_on('d2000000-0000-4000-8000-000000000000', 'manuals');

create temp table shops (name text primary key, client uuid, admin uuid, tech uuid, manual uuid);
grant all on shops to public;
insert into shops (name, client, admin, tech) values
  ('Grand River', 'd1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000005'),
  ('Other Shop',  'd2000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000001', 'd2000000-0000-4000-8000-000000000002');

-- Each admin adds a manual and uploads its file; our side reads it.
create function pg_temp.add_manual(shop text) returns void language plpgsql as $$
declare s shops; id uuid;
begin
  select * into s from shops where name = shop;
  perform pg_temp.sign_in(s.admin);
  id := public.manuals_add(shop || ' flywheel manual', null, null, 'f.pdf', 1000);
  insert into storage.objects (bucket_id, name) values ('manuals', s.client || '/' || id || '.pdf');
  perform pg_temp.sign_out();
  perform public.manuals_save_pages(id, array[shop || ': check the flywheel key every month.']);
  update shops set manual = id where name = shop;
end $$;
select pg_temp.add_manual('Grand River');
select pg_temp.add_manual('Other Shop');

create function pg_temp.wall(me text, other text) returns setof text language plpgsql as $$
declare m shops; o shops; who text;
begin
  select * into m from shops where name = me;
  select * into o from shops where name = other;
  foreach who in array array['admin', 'tech'] loop
    declare uid uuid := case who when 'admin' then m.admin else m.tech end;
            what text := me || '''s ' || who;
    begin
      return next is(pg_temp.count_as(uid, format('select count(*) from public.manuals where client_id = %L', o.client)), 0::bigint,
                     what || ' sees none of ' || other || '''s manuals');
      return next is(pg_temp.count_as(uid, format('select count(*) from public.manual_pages where client_id = %L', o.client)), 0::bigint,
                     what || ' sees none of ' || other || '''s pages');
      return next is(pg_temp.count_as(uid, format('select count(*) from public.manuals_v1 where id = %L', o.manual)), 0::bigint,
                     what || ' sees no manuals_v1 row of ' || other);
      return next is(pg_temp.count_as(uid, format('select count(*) from public.manuals_search(''flywheel'', 50) where manual_id = %L', o.manual)), 0::bigint,
                     what || '''s search finds nothing of ' || other);
      return next is(pg_temp.count_as(uid, 'select count(*) from public.manuals_search(''flywheel'', 50)'), 1::bigint,
                     what || '''s search finds its own page only');
      return next is(pg_temp.count_as(uid, format('select count(*) from storage.objects where bucket_id = ''manuals'' and name like %L', o.client || '/%')), 0::bigint,
                     what || ' opens none of ' || other || '''s manual files');
      return next is(pg_temp.changed_as(uid, format('update public.manuals set title = ''Mine now'' where id = %L', o.manual)), 0::bigint,
                     what || ' changes none of ' || other || '''s manuals');
      return next is(pg_temp.changed_as(uid, format('update storage.objects set metadata = metadata where bucket_id = ''manuals'' and name like %L', o.client || '/%')), 0::bigint,
                     what || ' changes none of ' || other || '''s files');
    end;
  end loop;

  return next pg_temp.throws_as(m.admin, format('select public.manuals_set_archived(%L, true)', o.manual),
    'P0002', 'That manual isn''t there.', me || '''s admin can''t archive ' || other || '''s manual: not found');
  return next pg_temp.throws_as(m.admin,
    format('insert into storage.objects (bucket_id, name) values (''manuals'', %L)', o.client || '/' || gen_random_uuid() || '.pdf'),
    '42501', null, me || '''s admin can''t upload into ' || other || '''s folder');
  return next pg_temp.throws_as(m.admin,
    format('insert into public.manuals (client_id, title, file_bytes) values (%L, ''Planted'', 10)', o.client),
    '42501', 'This record belongs to another business.', me || '''s admin can''t add a manual to ' || other);
end $$;

select pg_temp.wall('Other Shop', 'Grand River');
select pg_temp.wall('Grand River', 'Other Shop');

select is((select title from public.manuals where id = (select manual from shops where name = 'Grand River')),
          'Grand River flywheel manual', 'Grand River''s manual is unchanged after every attempt');
select is((select archived_at from public.manuals where id = (select manual from shops where name = 'Other Shop')),
          null, 'Other Shop''s manual is not archived after every attempt');

select * from finish();
rollback;
