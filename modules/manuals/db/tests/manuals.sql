-- manuals, slice 6.1: every rule in modules/manuals/SPEC.md "Rules to enforce", tried and broken,
-- the setup check, the storage bucket's rules, and the our-side converter functions.
--
-- Uses the seed's people: Dana (admin), Priya (office), Tom (tech) of Grand River. Turns Manuals
-- on and off for Grand River here, and makes one brand-new business for the "not done" check.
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

create function pg_temp.p(who text) returns uuid language sql immutable as $$
  select case who
    when 'dana'  then 'd1000000-0000-4000-8000-000000000001'
    when 'priya' then 'd1000000-0000-4000-8000-000000000002'
    when 'tom'   then 'd1000000-0000-4000-8000-000000000005'
    when 'nina'  then 'd9000000-0000-4000-8000-000000000001'
  end::uuid
$$;

-- Runs one statement as someone; returns the first column of the first row as text.
create function pg_temp.as_who(uid uuid, stmt text) returns text language plpgsql as $$
declare out text;
begin
  perform pg_temp.sign_in(uid);
  execute stmt into out;
  perform pg_temp.sign_out();
  return out;
exception when others then
  perform pg_temp.sign_out();
  raise;
end $$;

-- throws_ok for a statement run as someone.
create function pg_temp.throws_as(uid uuid, stmt text, code text, msg text, descr text)
returns text language plpgsql as $$
declare res text;
begin
  perform pg_temp.sign_in(uid);
  res := throws_ok(stmt, code, msg, descr);
  perform pg_temp.sign_out();
  return res;
end $$;

create function pg_temp.lives_as(uid uuid, stmt text, descr text) returns text language plpgsql as $$
declare res text;
begin
  perform pg_temp.sign_in(uid);
  res := lives_ok(stmt, descr);
  perform pg_temp.sign_out();
  return res;
end $$;

-- ---------------------------------------------------------------- the setup step and the view

select is((select row(s.required, s.after, s.screen, s.add_on)::text from public.setup_steps s where s.module = 'manuals'),
          row(false, '{foundation}'::text[], '/m/manuals', true)::text,
          'the Manuals setup step: not required, after foundation, an add-on, on /m/manuals');

select hasnt_column('public', 'manuals_v1', 'file_path', 'manuals_v1 has no file path');
select has_column('public', 'manuals_v1', 'title', 'manuals_v1 has the title');

select is((select version from public.module_versions where module = 'manuals'), '0.1.1', 'manuals is at 0.1.1');
select ok((select m.built from public.modules m where m.code = 'manuals'),
          'manuals is marked built, so the menu can list it (foundation_my_modules lists only built modules)');

-- ---------------------------------------------------------------- Module on

select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'manuals');

select pg_temp.throws_as(pg_temp.p('dana'),
  $$select public.manuals_add('GR-200 manual', 'Grand River', 'GR-200', 'gr200.pdf', 1000)$$,
  '42501', 'Manuals isn''t turned on for your business.',
  'module off: even the admin can''t add a manual');
select pg_temp.throws_as(pg_temp.p('tom'),
  $$select count(*) from public.manuals_search('torque', 8)$$,
  '42501', 'Manuals isn''t turned on for your business.',
  'module off: search says Manuals isn''t on');
select is(pg_temp.as_who(pg_temp.p('dana'), $$select row(done, missing)::text from public.manuals_setup_status()$$),
          row(false, array['Manuals isn''t turned on for your business.'])::text,
          'module off: the setup check is not done and says why');

select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manuals');

-- ---------------------------------------------------------------- Who uploads and archives

select pg_temp.throws_as(pg_temp.p('tom'),
  $$select public.manuals_add('GR-200 manual', null, null, 'gr200.pdf', 1000)$$,
  '42501', 'You can''t add or archive manuals. Ask an admin to turn it on for you.',
  'a tech without the switch can''t add a manual');
select pg_temp.throws_as(pg_temp.p('tom'),
  $$insert into public.manuals (title, file_bytes) values ('Sneaky', 1000)$$,
  '42501', 'You can''t add or archive manuals. Ask an admin to turn it on for you.',
  'a tech can''t add one straight into the table either');

-- ---------------------------------------------------------------- PDF only, size, title, make, model

select pg_temp.throws_as(pg_temp.p('dana'),
  $$select public.manuals_add('GR-200 manual', null, null, 'gr200.docx', 1000)$$,
  '23514', 'Upload a PDF.', 'a .docx is refused');
select pg_temp.throws_as(pg_temp.p('dana'),
  $$select public.manuals_add('GR-200 manual', null, null, 'gr200', 1000)$$,
  '23514', 'Upload a PDF.', 'a file with no .pdf ending is refused');
select pg_temp.throws_as(pg_temp.p('dana'),
  $$select public.manuals_add('GR-200 manual', null, null, 'gr200.pdf', 52428801)$$,
  '23514', 'That file is too big. Keep it under 50 MB.', 'one byte over 50 MB is refused');
select pg_temp.throws_as(pg_temp.p('dana'),
  $$select public.manuals_add('GR-200 manual', null, null, 'gr200.pdf', 0)$$,
  '23514', 'Upload a PDF.', 'an empty file is refused');
select pg_temp.throws_as(pg_temp.p('dana'),
  $$select public.manuals_add('   ', null, null, 'gr200.pdf', 1000)$$,
  '23514', 'Give the manual a title of 120 characters or fewer.', 'a blank title is refused');
select pg_temp.throws_as(pg_temp.p('dana'),
  format($$select public.manuals_add(%L, null, null, 'gr200.pdf', 1000)$$, repeat('t', 121)),
  '23514', 'Give the manual a title of 120 characters or fewer.', 'a 121-character title is refused');
select pg_temp.throws_as(pg_temp.p('dana'),
  format($$select public.manuals_add('GR-200 manual', %L, null, 'gr200.pdf', 1000)$$, repeat('m', 61)),
  '23514', 'Keep the make and model to 60 characters or fewer.', 'a 61-character make is refused');
select pg_temp.throws_as(pg_temp.p('dana'),
  format($$select public.manuals_add('GR-200 manual', null, %L, 'gr200.pdf', 1000)$$, repeat('m', 61)),
  '23514', 'Keep the make and model to 60 characters or fewer.', 'a 61-character model is refused');

-- ---------------------------------------------------------------- adding works

create temp table ids (name text primary key, id uuid);
grant all on ids to public;

select pg_temp.lives_as(pg_temp.p('dana'),
  format($$insert into ids values ('a', public.manuals_add(%L, 'Grand River', 'GR-200', 'GR200.PDF', 52428800))$$, repeat('t', 120)),
  'a 120-character title, 50 MB exactly and a .PDF ending are fine');
select pg_temp.lives_as(pg_temp.p('priya'),
  $$insert into ids values ('b', public.manuals_add('Scanned manual', null, null, 'scan.pdf', 2000))$$,
  'the office can add a manual');

select is((select row(m.status, m.file_path, m.created_by, m.pages, m.archived_at, m.make)::text
           from public.manuals m join ids on ids.id = m.id where ids.name = 'a'),
          row('processing', 'd1000000-0000-4000-8000-000000000000/' || (select id from ids where name = 'a') || '.pdf',
              pg_temp.p('dana'), null::integer, null::timestamptz, 'Grand River')::text,
          'a new manual is processing, stored at <client_id>/<manual_id>.pdf, added by Dana');

select pg_temp.throws_as(pg_temp.p('dana'),
  format($$update public.manuals set status = 'ready', pages = 3 where id = %L$$, (select id from ids where name = 'a')),
  '42501', 'Only HorseBenchSuite can change this.', 'nobody in the app marks a manual ready');
select pg_temp.throws_as(pg_temp.p('dana'),
  format($$update public.manuals set file_path = 'elsewhere.pdf' where id = %L$$, (select id from ids where name = 'a')),
  '42501', 'Only HorseBenchSuite can change this.', 'nobody in the app moves a manual''s file');
select pg_temp.throws_as(pg_temp.p('dana'),
  format($$delete from public.manuals where id = %L$$, (select id from ids where name = 'a')),
  '42501', null, 'nobody in the app deletes a manual (archive instead)');
select pg_temp.throws_as(pg_temp.p('dana'),
  format($$insert into public.manual_pages (manual_id, page, body) values (%L, 1, 'made up')$$, (select id from ids where name = 'a')),
  '42501', null, 'nobody in the app writes a page');
select pg_temp.throws_as(pg_temp.p('dana'),
  format($$update public.manuals set title = '' where id = %L$$, (select id from ids where name = 'a')),
  '23514', 'Give the manual a title of 120 characters or fewer.', 'a title can''t be blanked later');
select pg_temp.lives_as(pg_temp.p('dana'),
  format($$update public.manuals set title = 'GR-200 Service Manual', model = 'GR-200' where id = %L$$, (select id from ids where name = 'a')),
  'the admin can change the title, make and model');

-- ---------------------------------------------------------------- the converter's functions (our side)

select pg_temp.throws_as(pg_temp.p('dana'),
  format($$select public.manuals_save_pages(%L, array['made up'])$$, (select id from ids where name = 'a')),
  '42501', null, 'nobody in the app saves pages');
select pg_temp.throws_as(pg_temp.p('dana'),
  format($$select public.manuals_mark_failed(%L, 'nope')$$, (select id from ids where name = 'a')),
  '42501', null, 'nobody in the app marks a manual failed');

select is(public.manuals_save_pages((select id from ids where name = 'a'),
                                    array['Page one words.', 'Page two words.', 'Page three words.']),
          'ready', 'three pages of text: ready');
select is((select row(m.status, m.pages, m.failed_reason)::text from public.manuals m where m.id = (select id from ids where name = 'a')),
          row('ready', 3, null::text)::text, 'the manual is ready with 3 pages');
select results_eq(
  format($$select page, body from public.manual_pages where manual_id = %L order by page$$, (select id from ids where name = 'a')),
  $$values (1, 'Page one words.'), (2, 'Page two words.'), (3, 'Page three words.')$$,
  'each page''s text is saved under its number');
select throws_ok(
  format($$select public.manuals_save_pages(%L, array['again'])$$, (select id from ids where name = 'a')),
  '23514', 'This manual isn''t waiting to be read.', 'a ready manual isn''t read twice');

select is(public.manuals_save_pages((select id from ids where name = 'b'), array['', '   ', E'\n']),
          'failed', 'no readable text on any page: failed');
select is((select row(m.status, m.pages, m.failed_reason)::text from public.manuals m where m.id = (select id from ids where name = 'b')),
          row('failed', null::integer, 'We couldn''t read any text in this PDF. Scanned manuals aren''t supported yet.')::text,
          'a scanned PDF fails with the spec''s words');
select is((select count(*) from public.manual_pages where manual_id = (select id from ids where name = 'b')), 0::bigint,
          'a scanned PDF keeps no pages');

select pg_temp.lives_as(pg_temp.p('dana'),
  $$insert into ids values ('c', public.manuals_add('Not really a PDF', null, null, 'fake.pdf', 10))$$,
  'a file named .pdf is accepted until it is read');
select lives_ok(format($$select public.manuals_mark_failed(%L, 'Upload a PDF.')$$, (select id from ids where name = 'c')),
                'our side can mark a manual failed');
select is((select row(m.status, m.failed_reason)::text from public.manuals m where m.id = (select id from ids where name = 'c')),
          row('failed', 'Upload a PDF.')::text, 'a file that isn''t really a PDF fails with "Upload a PDF."');

-- ---------------------------------------------------------------- Archived

select pg_temp.throws_as(pg_temp.p('tom'),
  format($$select public.manuals_set_archived(%L, true)$$, (select id from ids where name = 'a')),
  '42501', 'You can''t add or archive manuals. Ask an admin to turn it on for you.', 'a tech can''t archive');
select pg_temp.throws_as(pg_temp.p('tom'),
  format($$update public.manuals set archived_at = now() where id = %L$$, (select id from ids where name = 'a')),
  '42501', 'You can''t add or archive manuals. Ask an admin to turn it on for you.', 'a tech can''t archive in the table either');
select pg_temp.throws_as(pg_temp.p('dana'),
  $$select public.manuals_set_archived('00000000-0000-4000-8000-000000000000', true)$$,
  'P0002', 'That manual isn''t there.', 'archiving a manual that isn''t there says so');
select pg_temp.lives_as(pg_temp.p('dana'),
  format($$select public.manuals_set_archived(%L, true)$$, (select id from ids where name = 'a')), 'the admin archives a manual');
select isnt((select archived_at from public.manuals where id = (select id from ids where name = 'a')), null, 'it is archived');
select pg_temp.lives_as(pg_temp.p('priya'),
  format($$select public.manuals_set_archived(%L, false)$$, (select id from ids where name = 'a')), 'the office puts it back');
select is((select archived_at from public.manuals where id = (select id from ids where name = 'a')), null, 'it is back');

-- ---------------------------------------------------------------- everyone in the business reads

select is(pg_temp.as_who(pg_temp.p('tom'), format($$select count(*) from public.manuals where id in (select id from ids)$$)),
          '3', 'a tech lists the business''s manuals');
select is(pg_temp.as_who(pg_temp.p('tom'), format($$select count(*) from public.manual_pages where manual_id = %L$$, (select id from ids where name = 'a'))),
          '3', 'a tech reads its pages');
select is(pg_temp.as_who(pg_temp.p('tom'), format($$select count(*) from public.manuals_v1 where id in (select id from ids)$$)),
          '3', 'a tech reads manuals_v1');

-- ---------------------------------------------------------------- the audit trail (audit E11)

select ok(exists (select 1 from public.audit_log where table_name = 'manuals' and action = 'insert'
                  and row_id = (select id from ids where name = 'a')::text),
          'adding a manual is in the audit log');
select ok(exists (select 1 from public.audit_log where table_name = 'manuals' and action = 'update'
                  and row_id = (select id from ids where name = 'a')::text
                  and changes -> 'new' ->> 'archived_at' is not null),
          'archiving a manual is in the audit log');
-- Pages aren't audited (overseer 2027-01-01): only our converter writes them, and a whole page per
-- audit row would bloat audit_log.
select ok(not exists (select 1 from public.audit_log where table_name = 'manual_pages'),
          'saved pages are not copied into the audit log');

-- ---------------------------------------------------------------- the storage bucket

select is((select row(b.public, b.file_size_limit, b.allowed_mime_types)::text from storage.buckets b where b.id = 'manuals'),
          row(false, 52428800::bigint, array['application/pdf'])::text,
          'the manuals bucket is private, 50 MB at most, PDFs only');

select pg_temp.lives_as(pg_temp.p('dana'),
  $$insert into ids values ('d', public.manuals_add('Upload test', null, null, 'up.pdf', 1000))$$, 'a manual to upload');
select pg_temp.throws_as(pg_temp.p('tom'),
  format($$insert into storage.objects (bucket_id, name) values ('manuals', %L)$$, (select file_path from public.manuals where id = (select id from ids where name = 'd'))),
  '42501', null, 'a tech without the switch can''t upload the file');
select pg_temp.throws_as(pg_temp.p('dana'),
  $$insert into storage.objects (bucket_id, name) values ('manuals', 'd1000000-0000-4000-8000-000000000000/no-such-manual.pdf')$$,
  '42501', null, 'no file without its manual');
select pg_temp.throws_as(pg_temp.p('dana'),
  format($$insert into storage.objects (bucket_id, name) values ('manuals', %L)$$, (select file_path from public.manuals where id = (select id from ids where name = 'a'))),
  '42501', null, 'no file for a manual that has already been read');
select pg_temp.lives_as(pg_temp.p('dana'),
  format($$insert into storage.objects (bucket_id, name) values ('manuals', %L)$$, (select file_path from public.manuals where id = (select id from ids where name = 'd'))),
  'the admin uploads the file of a processing manual she added');
-- The seed's sample PDF may already be in the folder (shell uploads it; run_all does that after
-- pgTAP, other runs before). Put a stand-in there either way, so the count below must not see it.
insert into storage.objects (bucket_id, name)
values ('manuals', 'd1000000-0000-4000-8000-000000000000/d1000000-0000-4000-8000-00000000a001.pdf')
on conflict do nothing;
select is(pg_temp.as_who(pg_temp.p('tom'), format($$select count(*) from storage.objects where bucket_id = 'manuals' and name = %L$$, (select file_path from public.manuals where id = (select id from ids where name = 'd')))),
          '1', 'a tech can open the business''s manual files');

select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'manuals');
select is(pg_temp.as_who(pg_temp.p('tom'), $$select count(*) from storage.objects where bucket_id = 'manuals'$$),
          '0', 'module off: no manual file opens');
-- Audit E6 (2027-01-01): off hides the data too, not only the search (the SPEC's "Module on").
select is(pg_temp.as_who(pg_temp.p('tom'), format($$select count(*) from public.manuals where id in (select id from ids)$$)),
          '0', 'module off: a tech reads no manuals');
select is(pg_temp.as_who(pg_temp.p('tom'), format($$select count(*) from public.manual_pages where manual_id = %L$$, (select id from ids where name = 'a'))),
          '0', 'module off: a tech reads no manual pages');
select is(pg_temp.as_who(pg_temp.p('dana'), format($$select count(*) from public.manuals_v1 where id in (select id from ids)$$)),
          '0', 'module off: not even the admin reads manuals_v1');
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manuals');

-- ---------------------------------------------------------------- setup check

-- A brand-new business with Manuals on and nothing added.
insert into public.clients (id, name, plan_code) values ('d9000000-0000-4000-8000-000000000000', 'Manuals New Shop', 'solo');
insert into auth.users (id, instance_id, aud, role, email)
values (pg_temp.p('nina'), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'nina@manualsnew.test');
insert into public.users (id, client_id, full_name, email, role, status)
values (pg_temp.p('nina'), 'd9000000-0000-4000-8000-000000000000', 'Nina New', 'nina@manualsnew.test', 'owner', 'active');
select public.foundation_turn_module_on('d9000000-0000-4000-8000-000000000000', 'manuals');

select is(pg_temp.as_who(pg_temp.p('nina'), $$select row(done, missing)::text from public.manuals_setup_status()$$),
          row(false, array['Add a manual first.'])::text, 'a new business: not done, "Add a manual first."');

-- Only a failed manual, or only an archived one, isn't enough.
select pg_temp.lives_as(pg_temp.p('nina'),
  $$insert into ids values ('n', public.manuals_add('New shop manual', null, null, 'n.pdf', 1000))$$, 'Nina adds a manual');
select is(pg_temp.as_who(pg_temp.p('nina'), $$select done::text from public.manuals_setup_status()$$),
          'false', 'still processing: not done');
select public.manuals_save_pages((select id from ids where name = 'n'), array['Words on the page.']);
select is(pg_temp.as_who(pg_temp.p('nina'), $$select row(done, missing)::text from public.manuals_setup_status()$$),
          row(true, '{}'::text[])::text, 'one ready manual: done');
select pg_temp.as_who(pg_temp.p('nina'), format($$select public.manuals_set_archived(%L, true)$$, (select id from ids where name = 'n')));
select is(pg_temp.as_who(pg_temp.p('nina'), $$select done::text from public.manuals_setup_status()$$),
          'false', 'its only ready manual archived: not done');

select is(pg_temp.as_who(pg_temp.p('nina'), $$select count(*) from public.foundation_setup_overview() where module = 'manuals'$$),
          '1', 'the setup list shows the Manuals step for a business with the add-on on');

-- The fake shop (the seed's sample manual), with the test's own manuals taken away first.
-- The seed is shell's (supabase/seed/). Until it carries the sample manual these three checks are
-- SKIPPED, with a message saying so; once Grand River has any manual row, they must pass.
delete from public.manual_pages where manual_id in (select id from ids);
delete from public.manuals where id in (select id from ids);
create temp table seeded as
select exists (select 1 from public.manuals where client_id = 'd1000000-0000-4000-8000-000000000000') as yes;

select case when (select yes from seeded) then
  is(pg_temp.as_who(pg_temp.p('dana'), $$select row(done, missing)::text from public.manuals_setup_status()$$),
     row(true, '{}'::text[])::text, 'the fake shop: done (its sample manual is ready)')
  else skip('SKIPPED: the seed has no sample manual yet (shell, supabase/seed)', 1) end;
select case when (select yes from seeded) then
  is((select count(*) from public.manuals
      where client_id = 'd1000000-0000-4000-8000-000000000000' and title = 'Grand River Shop Compressor GR-200 Service Manual'
        and status = 'ready' and pages = 3 and archived_at is null), 1::bigint,
     'the fake shop has its 3-page sample manual, ready')
  else skip('SKIPPED: the seed has no sample manual yet (shell, supabase/seed)', 1) end;
select case when (select yes from seeded) then
  is((select count(*) from public.manual_pages p join public.manuals m on m.id = p.manual_id
      where m.title = 'Grand River Shop Compressor GR-200 Service Manual' and p.page = 2
        and p.body like '%Torque the head bolts to 35 ft-lb.%'), 1::bigint,
     'the sample manual''s page 2 holds the torque line')
  else skip('SKIPPED: the seed has no sample manual yet (shell, supabase/seed)', 1) end;

select * from finish();
rollback;
