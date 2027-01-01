-- manuals, slice 6.1: manuals_search (modules/manuals/SPEC.md "Functions and views").
--
-- The test makes its own copy of the sample manual's text (the seed's is shell's), an archived
-- manual and a processing one, all at Grand River with Manuals on, and asks as Tom (a tech).
-- Checks: "torque" ranks the sample's page 2 first; the whole question (any word matches, more
-- matches rank higher) finds page 2 first with its full text; archived and unread manuals give no
-- hits; the columns ai reads; max; a question with no words. Everything is rolled back.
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

-- Search as Tom (Grand River, tech) into a temp table, best first (row n = 1 is the top hit).
create temp table hits (n integer, manual_id uuid, title text, make text, model text, page integer,
                        snippet text, body text, rank real);
grant all on hits to public;
create function pg_temp.search(q text, mx integer) returns void language plpgsql as $$
begin
  truncate hits;
  perform pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
  insert into hits select row_number() over (), s.* from public.manuals_search(q, mx) s;
  perform pg_temp.sign_out();
end $$;

create function pg_temp.manual(title text, archived boolean, pages text[]) returns uuid language plpgsql as $$
declare mid uuid;
begin
  insert into public.manuals (client_id, title, make, model, file_bytes, created_by)
  values ('d1000000-0000-4000-8000-000000000000', manual.title, 'Grand River', 'GR-200', 1000,
          'd1000000-0000-4000-8000-000000000001')
  returning manuals.id into mid;
  if manual.pages is not null then
    perform public.manuals_save_pages(mid, manual.pages);
  end if;
  if manual.archived then
    update public.manuals set archived_at = now() where manuals.id = mid;
  end if;
  return mid;
end $$;

select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manuals');

-- Only the test's own manuals count here.
delete from public.manual_pages where client_id = 'd1000000-0000-4000-8000-000000000000';
delete from public.manuals where client_id = 'd1000000-0000-4000-8000-000000000000';

create temp table ids as
select pg_temp.manual('Grand River Shop Compressor GR-200 Service Manual', false, array[
  'Grand River Shop Compressor Service Manual. Read this manual before you service the compressor. '
    || 'Shut off the power and drain the tank before any work. Keep this manual with the machine.',
  'Cylinder head and valves. Torque the head bolts to 35 ft-lb. Tighten them in a cross pattern, '
    || 'in two passes. Check the valve plate gasket and replace it if it is torn.',
  'Daily and monthly checks. Drain water from the tank every day. Check the oil level every week; '
    || 'use SAE 30 compressor oil. Change the intake filter every three months.']) as sample,
       pg_temp.manual('Old GR-100 manual', true, array['Torque the head bolts on the old GR-100 to 40 ft-lb.']) as old,
       pg_temp.manual('Still reading', false, null) as unread;

-- ---------------------------------------------------------------- one word

select pg_temp.search('torque', 8);
select is((select row(manual_id, page)::text from hits where n = 1),
          (select row(sample, 2)::text from ids), '"torque": the sample manual''s page 2 ranks first');
select is((select count(*) from hits where manual_id = (select old from ids)), 0::bigint,
          '"torque": the archived manual gives no hits');
select is((select count(*) from hits), 1::bigint, '"torque": one hit only');
select ok((select snippet from hits where n = 1) like '%' || chr(1) || 'Torque' || chr(2) || '%',
          'the snippet marks the word found (between chr(1) and chr(2))');

-- ---------------------------------------------------------------- the whole question (any word)

select pg_temp.search('What torque for the GR-200 head bolts?', 8);
select is((select row(manual_id, title, make, model, page)::text from hits where n = 1),
          (select row(sample, 'Grand River Shop Compressor GR-200 Service Manual', 'Grand River', 'GR-200', 2)::text from ids),
          'the whole question: page 2 ranks first, though the page has no "GR-200"');
select ok((select body from hits where n = 1) like '%Torque the head bolts to 35 ft-lb.%',
          'the hit carries the page''s full text, number included');
select ok((select rank from hits where n = 1) > coalesce((select max(rank) from hits where n > 1), 0),
          'the page matching the most words ranks above every other');

select pg_temp.search('torque compressor', 8);
select is((select count(*) from hits), 3::bigint, 'any word matches: "torque compressor" finds pages 1, 2 and 3');

-- ---------------------------------------------------------------- max, no words, unread

select pg_temp.search('the tank oil head', 1);
select is((select count(*) from hits), 1::bigint, 'max 1: one hit');
select pg_temp.search('the and of', 8);
select is((select count(*) from hits), 0::bigint, 'only small words: no hits, no error');
select pg_temp.search('', 8);
select is((select count(*) from hits), 0::bigint, 'an empty question: no hits, no error');
select pg_temp.search('''\&|!:*()<-> torque', 8);
select is((select count(*) from hits), 1::bigint, 'search symbols in the question are just words, not commands');
select pg_temp.search('reading', 8);
select is((select count(*) from hits where manual_id = (select unread from ids)), 0::bigint,
          'a manual still being read gives no hits');

-- ---------------------------------------------------------------- put back

update public.manuals set archived_at = null where id = (select old from ids);
select pg_temp.search('torque', 8);
select is((select count(*) from hits), 2::bigint, 'put back: the old manual is searched again');

select * from finish();
rollback;
