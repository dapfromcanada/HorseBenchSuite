-- The training matrix's rules (modules/people/SPEC.md, "Rules to enforce", "Tests: Rules").
-- Every blocked case refused with its message, for a tech and (where it applies) for an admin or
-- office person; admin and office add, change and delete a person's row; renewals keep the old
-- dates in audit_log. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ---------------------------------------------------------------- helpers (this session only)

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

-- ---------------------------------------------------------------- the fake shops' certifications

-- UNTIL THE SEED HAS THEM: the same values as supabase/seed/data/certifications.json (day
-- offsets from today). Only where missing; these lines come out once shell loads the data file.
insert into public.certification_kinds (client_id, name)                                          -- UNTIL THE SEED HAS THEM
select v.c, v.n from (values                                                                     -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000'::uuid, 'CNC lathe'), ('d1000000-0000-4000-8000-000000000000', 'CNC mill'), -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'Forklift'), ('d1000000-0000-4000-8000-000000000000', 'Hydraulics repair'), -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'Lockout/tagout'), ('d1000000-0000-4000-8000-000000000000', 'Manual machining'), -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'Welding'), ('d2000000-0000-4000-8000-000000000000', 'Welding') -- UNTIL THE SEED HAS THEM
) v(c, n)                                                                                        -- UNTIL THE SEED HAS THEM
where not exists (select 1 from public.certification_kinds k where k.client_id = v.c and k.name = v.n); -- UNTIL THE SEED HAS THEM
insert into public.person_certifications (client_id, user_id, kind_id, issued_on, expires_on)      -- UNTIL THE SEED HAS THEM
select v.c, v.u, k.id, current_date + v.i, current_date + v.e from (values                       -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000'::uuid, 'd1000000-0000-4000-8000-000000000001'::uuid, 'CNC lathe', -1460, 365), -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001', 'CNC mill', -1460, 365),             -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000003', 'CNC lathe', -900, 560),             -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000003', 'CNC mill', -900, 560),              -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000003', 'Lockout/tagout', -700, 395),        -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000004', 'Welding', -1200, 260),              -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000004', 'Lockout/tagout', -600, 495),        -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000004', 'Forklift', -500, 595),              -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'Hydraulics repair', -800, 300),     -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'Lockout/tagout', -1088, 7),         -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000006', 'Manual machining', -2000, 700),     -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000006', 'Forklift', -400, 695),              -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000007', 'CNC mill', -750, 345),              -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000007', 'Welding', -650, 445),               -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000007', 'CNC lathe', -1125, -30),            -- UNTIL THE SEED HAS THEM
  ('d2000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000002', 'Welding', -300, 795)                -- UNTIL THE SEED HAS THEM
) v(c, u, n, i, e)                                                                               -- UNTIL THE SEED HAS THEM
join public.certification_kinds k on k.client_id = v.c and k.name = v.n                          -- UNTIL THE SEED HAS THEM
where not exists (select 1 from public.person_certifications p where p.user_id = v.u and p.kind_id = k.id); -- UNTIL THE SEED HAS THEM

create function pg_temp.k(n text) returns uuid language sql as $$
  select id from public.certification_kinds
  where client_id = 'd1000000-0000-4000-8000-000000000000' and name = n
$$;
create temporary table ids as select
  pg_temp.k('Lockout/tagout') as lot, pg_temp.k('Welding') as weld, pg_temp.k('Forklift') as fork,
  pg_temp.k('CNC mill') as mill,
  (select id from public.certification_kinds where client_id = 'd2000000-0000-4000-8000-000000000000'
     and name = 'Welding') as other_weld,
  (select id from public.person_certifications where user_id = 'd1000000-0000-4000-8000-000000000003'
     and kind_id = pg_temp.k('CNC mill')) as marcus_mill,
  (select id from public.person_certifications where user_id = 'd1000000-0000-4000-8000-000000000005'
     and kind_id = pg_temp.k('Lockout/tagout')) as tom_lot,
  (select id from public.person_certifications where user_id = 'd2000000-0000-4000-8000-000000000002') as otto_weld;
grant select on ids to authenticated;

create temporary table counts as select
  (select count(*) from public.certification_kinds) as kinds,
  (select count(*) from public.person_certifications) as certs,
  (select count(*) from public.people_settings) as settings;

-- ---------------------------------------------------------------- a tech changes nothing

-- Marcus Bell (tech): not even his own row.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select ok((select count(*) from public.person_certifications where user_id = 'd1000000-0000-4000-8000-000000000003') = 3,
          'a tech can see his own certifications');
select throws_ok($$insert into public.certification_kinds (name) values ('Crane')$$,
                 '42501', 'Only an admin or office staff can change certifications.', 'a tech can''t add a kind');
select throws_ok($$update public.certification_kinds set notes = 'x' where id = (select lot from ids)$$,
                 '42501', 'Only an admin or office staff can change certifications.', 'a tech can''t change a kind');
select throws_ok($$update public.certification_kinds set archived_at = now() where id = (select lot from ids)$$,
                 '42501', 'Only an admin or office staff can change certifications.', 'a tech can''t archive a kind');
select throws_ok($$delete from public.certification_kinds where id = (select lot from ids)$$,
                 '42501', 'Only an admin or office staff can change certifications.', 'a tech can''t delete a kind');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000003', weld, current_date from ids$$,
  '42501', 'Only an admin or office staff can change certifications.', 'a tech can''t certify himself');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000008', weld, current_date from ids$$,
  '42501', 'Only an admin or office staff can change certifications.', 'a tech can''t certify someone else');
select throws_ok($$update public.person_certifications set expires_on = current_date + 5000 where id = (select marcus_mill from ids)$$,
                 '42501', 'Only an admin or office staff can change certifications.', 'a tech can''t extend his own certification');
select throws_ok($$delete from public.person_certifications where id = (select tom_lot from ids)$$,
                 '42501', 'Only an admin or office staff can change certifications.', 'a tech can''t delete a certification');
select throws_ok($$insert into public.people_settings (tracks_certifications) values (false)$$,
                 '42501', 'Only an admin or office staff can change certifications.', 'a tech can''t choose "we don''t track certifications"');
select pg_temp.sign_out();
select ok((select kinds = (select count(*) from public.certification_kinds)
              and certs = (select count(*) from public.person_certifications)
              and settings = (select count(*) from public.people_settings) from counts),
          'nothing changed after every refused try by the tech');
select is((select expires_on from public.person_certifications where id = (select marcus_mill from ids)),
          current_date + 560, 'Marcus''s CNC mill dates are unchanged');

-- ---------------------------------------------------------------- kinds: names, no deletes

-- Dana Whitfield (Admin).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select throws_ok($$insert into public.certification_kinds (name) values ('')$$,
                 '23514', 'Add a name.', 'an empty name is refused');
select throws_ok($$insert into public.certification_kinds (name) values ('   ')$$,
                 '23514', 'Add a name.', 'a name of only spaces is refused');
select throws_ok($$insert into public.certification_kinds (name) values (null)$$,
                 '23514', 'Add a name.', 'no name is refused');
select throws_ok($$insert into public.certification_kinds (name) values ('lockout/tagout')$$,
                 '23505', 'There''s already a certification called Lockout/tagout.',
                 'a second "lockout/tagout" when "Lockout/tagout" exists is refused');
select throws_ok($$insert into public.certification_kinds (name) values ('  LOCKOUT/TAGOUT ')$$,
                 '23505', 'There''s already a certification called Lockout/tagout.',
                 'the same name with spaces and capitals is refused');
select throws_ok($$update public.certification_kinds set name = 'welding' where id = (select fork from ids)$$,
                 '23505', 'There''s already a certification called Welding.', 'renaming to an existing name is refused');
select throws_ok($$update public.certification_kinds set name = '' where id = (select fork from ids)$$,
                 '23514', 'Add a name.', 'renaming to blank is refused');
select throws_ok($$delete from public.certification_kinds where id = (select fork from ids)$$,
                 '42501', 'Certifications can''t be deleted. Archive it instead.', 'an admin can''t delete a kind');
select lives_ok($$insert into public.certification_kinds (name, notes) values ('  Crane operator ', '  yearly ')$$,
                'the admin adds a kind');
select is((select array[name, notes] from public.certification_kinds where lower(name) = 'crane operator'),
          array['Crane operator', 'yearly'], 'the name and notes are saved trimmed');
select lives_ok($$update public.certification_kinds set name = 'Lockout/Tagout' where id = (select lot from ids)$$,
                'a kind can be renamed with its own name in other capitals');
update public.certification_kinds set name = 'Lockout/tagout' where id = (select lot from ids);
select lives_ok($$insert into public.certification_kinds (client_id, name) values ('d1000000-0000-4000-8000-000000000000', 'Welding (TIG)')$$,
                'the admin adds a kind naming his own business');
select throws_ok($$insert into public.certification_kinds (client_id, name) values ('d2000000-0000-4000-8000-000000000000', 'Sneaky')$$,
                 '42501', 'This record belongs to another business.', 'a kind for another business is refused (foundation''s wall)');
select pg_temp.sign_out();
select is((select count(*) from public.certification_kinds where client_id = 'd2000000-0000-4000-8000-000000000000'
           and name = 'Welding'), 1::bigint, 'Other Shop''s "Welding" is no clash for Grand River''s');

-- ---------------------------------------------------------------- person certifications

-- Priya Raman (office).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on, expires_on)
    select 'd1000000-0000-4000-8000-000000000008', weld, current_date, current_date - 1 from ids$$,
  '23514', 'The expiry date can''t be before the issue date.', 'expires_on before issued_on is refused');
select throws_ok(
  $$update public.person_certifications set expires_on = current_date - 2000 where id = (select tom_lot from ids)$$,
  '23514', 'The expiry date can''t be before the issue date.', 'changing the expiry to before the issue date is refused');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000008', weld, null from ids$$,
  '23514', 'Add the date it was issued.', 'no issue date is refused');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000004', weld, current_date from ids$$,
  '23505', 'Sofia Duarte already has Welding. Change the dates on it instead.',
  'a second Welding row for Sofia is refused');
select throws_ok(
  $$update public.person_certifications set kind_id = (select weld from ids)
    where user_id = 'd1000000-0000-4000-8000-000000000004' and kind_id = (select fork from ids)$$,
  '23505', 'Sofia Duarte already has Welding. Change the dates on it instead.',
  'changing Sofia''s Forklift row into a second Welding is refused');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd2000000-0000-4000-8000-000000000002', weld, current_date from ids$$,
  '42501', 'This record belongs to another business.', 'a person from another business is refused');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000008', other_weld, current_date from ids$$,
  '42501', 'This record belongs to another business.', 'a kind from another business is refused');
select throws_ok(
  $$insert into public.person_certifications (client_id, user_id, kind_id, issued_on)
    select 'd2000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000002', other_weld, current_date from ids$$,
  '42501', 'This record belongs to another business.', 'a row for another business is refused (foundation''s wall)');
update public.person_certifications set expires_on = current_date + 9999 where id = (select otto_weld from ids);
select pg_temp.sign_out();
select is((select expires_on from public.person_certifications where id = (select otto_weld from ids)),
          current_date + 795, 'another business''s certification is not even seen, so not changed');

-- Archived kinds can't be given out.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok($$update public.certification_kinds set archived_at = now() where id = (select lot from ids)$$,
                'the admin archives Lockout/tagout');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000008', lot, current_date from ids$$,
  '23514', 'Lockout/tagout is archived. Bring it back first.', 'an archived kind can''t be given out');
select throws_ok(
  $$update public.person_certifications set kind_id = (select lot from ids)
    where user_id = 'd1000000-0000-4000-8000-000000000006' and kind_id = (select fork from ids)$$,
  '23514', 'Lockout/tagout is archived. Bring it back first.', 'a row can''t be moved to an archived kind');
select lives_ok($$update public.person_certifications set note = 'renewal booked' where id = (select tom_lot from ids)$$,
                'a row already holding the archived kind can still be changed (its note)');
select lives_ok($$update public.certification_kinds set archived_at = null where id = (select lot from ids)$$,
                'the admin brings Lockout/tagout back');
select lives_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000008', lot, current_date from ids$$,
  'brought back, it can be given out again (Jordan, Lockout/tagout, never expires)');
select pg_temp.sign_out();

-- Admin and office add, change (renew) and delete; every change audited.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on, expires_on, note)
    select 'd1000000-0000-4000-8000-000000000008', fork, current_date - 3, current_date + 362, '  first ticket ' from ids$$,
  'the office adds Jordan''s Forklift');
select is((select note from public.person_certifications where user_id = 'd1000000-0000-4000-8000-000000000008'
           and kind_id = (select fork from ids)), 'first ticket', 'the note is saved trimmed');
select lives_ok(
  $$update public.person_certifications set issued_on = current_date, expires_on = current_date + 1095
    where id = (select tom_lot from ids)$$,
  'the office renews Tom''s Lockout/tagout (same row, new dates)');
select is((select updated_by from public.person_certifications where id = (select tom_lot from ids)),
          'd1000000-0000-4000-8000-000000000002'::uuid, 'updated_by is the office person who renewed it');
select lives_ok($$delete from public.person_certifications where id = (select marcus_mill from ids)$$,
                'the office deletes a certification entered by mistake');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok($$update public.person_certifications set note = 'checked' where id = (select tom_lot from ids)$$,
                'the admin changes a certification');
select lives_ok(
  $$delete from public.person_certifications where user_id = 'd1000000-0000-4000-8000-000000000008'
      and kind_id = (select fork from ids)$$,
  'the admin deletes a certification');
select pg_temp.sign_out();

select is((select count(*) from public.person_certifications where id = (select marcus_mill from ids)), 0::bigint,
          'the deleted row is gone');
select ok((select (changes -> 'old' ->> 'issued_on')::date = current_date - 1088
                  and (changes -> 'old' ->> 'expires_on')::date = current_date + 7
                  and (changes -> 'new' ->> 'expires_on')::date = current_date + 1095
                  and actor_user_id = 'd1000000-0000-4000-8000-000000000002'
           from public.audit_log
           where table_name = 'person_certifications' and row_id = (select tom_lot from ids)::text
             and action = 'update' and changes -> 'new' ->> 'issued_on' = current_date::text
           order by id limit 1),
          'the renewal leaves Tom''s old dates (and who renewed) in audit_log');
select is((select count(*) from public.audit_log where table_name = 'person_certifications'
           and row_id = (select marcus_mill from ids)::text and action = 'delete'), 1::bigint,
          'the delete is audited');
select ok(exists (select 1 from public.audit_log where table_name = 'certification_kinds'
                  and row_id = (select lot from ids)::text and action = 'update'
                  and changes -> 'new' ->> 'archived_at' is not null),
          'archiving a kind is audited');

-- The value rules hold for our side too (the seed can't load a bad row).
select throws_ok(
  $$insert into public.person_certifications (client_id, user_id, kind_id, issued_on, expires_on)
    select 'd1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000008', mill,
           current_date, current_date - 1 from ids$$,
  '23514', 'The expiry date can''t be before the issue date.', 'our side: expiry before issue is refused');
select throws_ok(
  $$insert into public.person_certifications (client_id, user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000002', mill, current_date from ids$$,
  '42501', 'This record belongs to another business.', 'our side: a person from another business is refused');

-- ---------------------------------------------------------------- people_settings

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$insert into public.people_settings (tracks_certifications) values (true)$$,
                'the office saves the "tracks certifications" choice');
select throws_ok($$insert into public.people_settings (tracks_certifications) values (false)$$,
                 '23505', null, 'one choice per business');
select lives_ok($$update public.people_settings set tracks_certifications = false$$, 'the choice can be changed');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is((select count(*) from public.people_settings), 0::bigint, 'another business doesn''t see Grand River''s choice');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- off means off

-- people is core, so this can only happen through a bad switch. Fake one (rolled back): make
-- people an add-on for a moment and turn it off for Grand River.
update public.modules set core = false where code = 'people';
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'people');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select throws_ok($$insert into public.certification_kinds (name) values ('Rigging')$$,
                 '42501', 'People isn''t turned on for this business.', 'people off: adding a kind is refused');
select throws_ok($$update public.person_certifications set note = 'x' where id = (select tom_lot from ids)$$,
                 '42501', 'People isn''t turned on for this business.', 'people off: changing a certification is refused');
select throws_ok($$delete from public.person_certifications where id = (select tom_lot from ids)$$,
                 '42501', 'People isn''t turned on for this business.', 'people off: deleting a certification is refused');
select throws_ok($$update public.people_settings set tracks_certifications = true$$,
                 '42501', 'People isn''t turned on for this business.', 'people off: the setup choice is refused');
select pg_temp.sign_out();

select * from finish();
rollback;
