-- A certification type's name is 60 characters at most (exploratory pass 2026-12-27, #5: a
-- 300-character name saved and pushed the table off the screen). Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- A name that was already too long before the limit: put in with people's rules off.
alter table public.certification_kinds disable trigger people_kinds_rules;
insert into public.certification_kinds (id, client_id, name) values
  ('aaaaaaaa-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000000', repeat('L', 300));
alter table public.certification_kinds enable trigger people_kinds_rules;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');

select throws_ok($$insert into public.certification_kinds (name) values (repeat('x', 300))$$,
                 '23514', 'Keep the name to 60 characters or fewer.', 'the pass''s 300-character name is refused');
select throws_ok($$insert into public.certification_kinds (name) values (repeat('x', 61))$$,
                 '23514', 'Keep the name to 60 characters or fewer.', '61 characters are refused');
select lives_ok($$insert into public.certification_kinds (name) values (repeat('x', 60))$$, '60 characters are saved');
select lives_ok($$insert into public.certification_kinds (name) values ('  ' || repeat('y', 60) || '  ')$$,
                'spaces around the name don''t count');
select lives_ok($$insert into public.certification_kinds (name) values (repeat(chr(233), 60))$$,
                'letters are counted, not bytes');
select throws_ok($$update public.certification_kinds set name = repeat('z', 61) where name = 'Forklift'$$,
                 '23514', 'Keep the name to 60 characters or fewer.', 'renaming to 61 characters is refused');
select throws_ok($$insert into public.certification_kinds (name) values ('   ')$$,
                 '23514', 'Add a name.', 'an empty name keeps its own message');

-- A name saved before the limit can still be archived, brought back and shortened.
select lives_ok($$update public.certification_kinds set archived_at = now() where id = 'aaaaaaaa-0000-4000-8000-000000000001'$$,
                'an old long name can still be archived');
select lives_ok($$update public.certification_kinds set archived_at = null where id = 'aaaaaaaa-0000-4000-8000-000000000001'$$,
                'and brought back');
select throws_ok($$update public.certification_kinds set name = repeat('M', 299) where id = 'aaaaaaaa-0000-4000-8000-000000000001'$$,
                 '23514', 'Keep the name to 60 characters or fewer.', 'but not renamed to another long name');
select lives_ok($$update public.certification_kinds set name = 'Short now' where id = 'aaaaaaaa-0000-4000-8000-000000000001'$$,
                'and shortened');
select pg_temp.sign_out();

select * from finish();
rollback;
