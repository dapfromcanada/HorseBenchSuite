-- Vendors (Phase 5 slice 5.4, Derek 2026-12-21; SPEC "Slice 5.4", oversight/SPEC_DRAFT_5_4_planning.md).
-- customers owns `vendors`. Changes need the `vendors` permission (admin and office on, tech off),
-- and a person, not an agent. Everyone in the shop reads names; account number, payment terms and
-- notes need `vendors`. A vendor from another shop can't be picked ("That vendor isn't in your
-- business."). Archived, not deleted. Both ways for the permission. Makes its own vendors (names
-- with "Test" in them), so it doesn't lean on the seed's. Everything is rolled back.
--
--   Grand River (d1..00): Dana (Admin) d1..01, Priya (office) d1..02, Marcus (tech) d1..03
--   Other Shop  (d2..00): Olive (Admin) d2..01

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid, agent boolean default false) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when agent then json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)
         else json_build_object('sub', uid, 'role', 'authenticated') end::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;
create function pg_temp.as_admin(sql text) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
  execute sql;
  perform pg_temp.sign_out();
end $$;

-- ---------------------------------------------------------------- the table

select has_table('public', 'vendors', 'customers owns a vendors table');
select columns_are('public', 'vendors', array['id', 'client_id', 'name', 'kind', 'contact_name', 'phone', 'email',
  'street', 'city', 'province', 'postal_code', 'account_number', 'payment_terms', 'notes', 'archived_at',
  'created_at', 'updated_at'], 'with the spec''s columns');
select is((select relrowsecurity and relforcerowsecurity from pg_class where oid = 'public.vendors'::regclass), true,
          'row rules are on (foundation_protect_table)');
select has_view('public', 'customers_vendor_v1', 'other modules read vendors through customers_vendor_v1');
select is((select array_to_string(reloptions, ',') ~ 'security_invoker=(true|on)' from pg_class
           where oid = 'public.customers_vendor_v1'::regclass), true, 'the view reads through the caller''s row rules');

-- Our side makes the test's vendors: two in Grand River (one archived) and one in Other Shop.
insert into public.vendors (client_id, name, kind, account_number, payment_terms, notes) values
  ('d1000000-0000-4000-8000-000000000000', 'Test Concrete Co.', 'contractor', 'GR-ACCT-1', 'Net 30', 'Calls back fast'),
  ('d1000000-0000-4000-8000-000000000000', 'Old Test Cranes', 'rental', null, null, null),
  ('d2000000-0000-4000-8000-000000000000', 'Other Test Rentals', 'rental', 'OS-ACCT-9', 'Net 15', 'Other Shop''s secret');
update public.vendors set archived_at = now() where name = 'Old Test Cranes';

create temp table k (k text primary key, id uuid);
grant select on k to public;
insert into k select 'concrete', id from public.vendors where name = 'Test Concrete Co.'
  union all select 'old cranes', id from public.vendors where name = 'Old Test Cranes'
  union all select 'other shop', id from public.vendors where name = 'Other Test Rentals';
create function pg_temp.id(name text) returns uuid language sql as $$ select id from k where k.k = $1 $$;

-- ---------------------------------------------------------------- office: add, change, archive

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select lives_ok($$insert into public.vendors (name, kind, contact_name, phone, email, street, city, province, postal_code,
                                              account_number, payment_terms, notes)
                  values ('  Test Engineering  ', 'engineer', ' Ana ', '519-555-0171', 'ana@testeng.test', '4 Bay St',
                          'Brantford', 'on', 'n3t5a1', ' TE-77 ', 'Net 45', ' Stamps drawings ')$$,
                'an office person adds a vendor');
select results_eq($$select name, kind, contact_name, province, postal_code from public.vendors where name = 'Test Engineering'$$,
                  $$values ('Test Engineering'::text, 'engineer'::text, 'Ana'::text, 'ON'::text, 'N3T 5A1'::text)$$,
                  'tidied: spaces trimmed, province and postal code in capitals');
select is((select client_id from public.vendors where name = 'Test Engineering'), 'd1000000-0000-4000-8000-000000000000'::uuid,
          'in her own business');
select lives_ok(format($$update public.vendors set phone = '519-555-0172', payment_terms = 'Net 60' where id = %L$$, pg_temp.id('concrete')),
                'an office person changes a vendor');
select lives_ok($$update public.vendors set archived_at = now() where name = 'Test Engineering'$$, 'and archives one');
select lives_ok($$update public.vendors set archived_at = null where name = 'Test Engineering'$$, 'and brings it back');

-- The plain-words checks.
select throws_ok($$insert into public.vendors (name) values ('   ')$$, '23514', 'Add a name.', 'a vendor needs a name');
select throws_ok(format($$insert into public.vendors (name) values (%L)$$, repeat('x', 101)), '23514',
                 'Keep the name to 100 characters or fewer.', 'names stay to 100 characters');
select throws_ok($$insert into public.vendors (name, kind) values ('Test Kindless', 'plumber')$$, '23514',
                 'Pick a kind: contractor, supplier, rental, engineer or other.', 'kind is from the fixed list');
select throws_ok($$insert into public.vendors (name, phone) values ('Test Phone', '12')$$, '23514',
                 'Phone looks like 519-555-0123.', 'phone is checked as customers'' are');
select throws_ok($$insert into public.vendors (name, email) values ('Test Mail', 'nope')$$, '23514',
                 'Email looks like name@example.com.', 'email is checked');
select throws_ok($$insert into public.vendors (name, province) values ('Test Prov', 'ZZ')$$, '23514',
                 'Province must be a Canadian province or territory.', 'province is checked');
select throws_ok($$insert into public.vendors (name, postal_code) values ('Test Post', '12345')$$, '23514',
                 'Postal code looks like A1A 1A1.', 'postal code is checked');
select throws_ok($$insert into public.vendors (name) values ('test concrete co.')$$, '23505',
                 'There''s already a vendor called test concrete co.', 'no two active vendors with the same name');
select lives_ok($$insert into public.vendors (name, kind) values ('Old Test Cranes', 'rental')$$,
                'an archived vendor''s name can be used again');
select is((select kind from public.vendors where name = 'Old Test Cranes' and archived_at is null), 'rental',
          'kind is kept');
select is((select kind from public.vendors where name = 'Test Concrete Co.'), 'contractor', 'kind is kept on a change');

-- Archived, not deleted.
select throws_ok(format($$delete from public.vendors where id = %L$$, pg_temp.id('concrete')), '42501',
                 'Vendors can''t be deleted. Archive it instead.', 'an office person can''t delete a vendor');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');  -- Dana, Admin
select throws_ok(format($$delete from public.vendors where id = %L$$, pg_temp.id('concrete')), '42501',
                 'Vendors can''t be deleted. Archive it instead.', 'nor can an admin');
select lives_ok($$insert into public.vendors (name, kind) values ('Test Admin Supply', 'supplier')$$, 'an admin adds a vendor');
select pg_temp.sign_out();
select is((select count(*) from public.vendors where id = pg_temp.id('concrete')), 1::bigint, 'the vendor is still there');

-- ---------------------------------------------------------------- reading: names for all, accounts with `vendors`

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select is((select count(*) from public.vendors where name like '%Test%'), 5::bigint,
          'a tech reads his business''s vendors (names)');
select is((select count(*) from public.customers_vendor_v1 where name like '%Test%'), 5::bigint, 'through the view too');
select results_eq($$select name, kind, archived from public.customers_vendor_v1 where name like 'Old Test%' order by archived$$,
                  $$values ('Old Test Cranes'::text, 'rental'::text, false), ('Old Test Cranes', 'rental', true)$$,
                  'the view shows kind and archived');
select throws_ok($$select account_number from public.vendors$$, '42501', null, 'a tech can''t read account numbers');
select throws_ok($$select payment_terms from public.vendors$$, '42501', null, 'or payment terms');
select throws_ok($$select notes from public.vendors$$, '42501', null, 'or notes');
select is((select count(*) from public.customers_vendor_private()), 0::bigint,
          'customers_vendor_private() gives a tech without `vendors` nothing');
select throws_ok($$update public.vendors set name = 'Marcus Concrete' where name = 'Test Concrete Co.'$$, '42501',
                 'You can''t change vendors. Ask an admin to turn it on for you.', 'a tech can''t change a vendor');
select throws_ok($$insert into public.vendors (name) values ('Marcus Vendor')$$, '42501',
                 'You can''t change vendors. Ask an admin to turn it on for you.', 'or add one');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select throws_ok($$select account_number from public.vendors$$, '42501', null,
                 'even the office reads account numbers only through customers_vendor_private()');
select results_eq($$select account_number, payment_terms, notes from public.customers_vendor_private() where id = pg_temp.id('concrete')$$,
                  $$values ('GR-ACCT-1'::text, 'Net 60'::text, 'Calls back fast'::text)$$,
                  'an office person reads account number, payment terms and notes');
select results_eq($$select p.account_number, p.notes from public.customers_vendor_private() p
                    join public.vendors v on v.id = p.id where v.name = 'Test Engineering'$$,
                  $$values ('TE-77'::text, 'Stamps drawings'::text)$$, 'tidied too');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the wall: another shop's vendors

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.vendors where name = 'Other Test Rentals'), 0::bigint, 'Priya sees none of Other Shop''s vendors');
select is((select count(*) from public.customers_vendor_v1 where id = pg_temp.id('other shop')), 0::bigint, 'nor through the view');
select is((select count(*) from public.customers_vendor_private() where id = pg_temp.id('other shop')), 0::bigint,
          'nor its account number');
select is((select count(*) from public.customers_vendor_private() where account_number = 'OS-ACCT-9'), 0::bigint,
          'Other Shop''s account number never shows');
select lives_ok(format($$update public.vendors set name = 'Hijacked' where id = %L$$, pg_temp.id('other shop')),
                'a change aimed at Other Shop''s vendor finds nothing');
select throws_ok(format($$select public.customers_check_vendor('d1000000-0000-4000-8000-000000000000', %L)$$, pg_temp.id('other shop')),
                 '42501', 'That vendor isn''t in your business.', 'Other Shop''s vendor can''t be picked');
select throws_ok(format($$select public.customers_check_vendor('d2000000-0000-4000-8000-000000000000', %L)$$, pg_temp.id('other shop')),
                 '42501', 'That vendor isn''t in your business.', 'not even naming Other Shop as the business');
select throws_ok(format($$select public.customers_check_vendor('d1000000-0000-4000-8000-000000000000', %L)$$, gen_random_uuid()),
                 '42501', 'That vendor isn''t in your business.', 'a vendor that doesn''t exist can''t be picked');
select lives_ok(format($$select public.customers_check_vendor('d1000000-0000-4000-8000-000000000000', %L)$$, pg_temp.id('concrete')),
                'her own vendor can be picked');
select lives_ok($$select public.customers_check_vendor('d1000000-0000-4000-8000-000000000000', null)$$,
                'no vendor is fine here (jobs warns, never blocks)');
select throws_ok(format($$select public.customers_check_vendor('d1000000-0000-4000-8000-000000000000', %L)$$, pg_temp.id('old cranes')),
                 '23514', 'Old Test Cranes is archived. Bring it back first.', 'an archived vendor can''t be picked');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus: jobs checks for a tech too
select lives_ok(format($$select public.customers_check_vendor('d1000000-0000-4000-8000-000000000000', %L)$$, pg_temp.id('concrete')),
                'the check works for a tech without `vendors` too');
select pg_temp.sign_out();
select is((select name from public.vendors where id = pg_temp.id('other shop')), 'Other Test Rentals', 'Other Shop''s vendor is untouched');
select lives_ok(format($$select public.customers_check_vendor('d2000000-0000-4000-8000-000000000000', %L)$$, pg_temp.id('other shop')),
                'our side checks any business''s vendor');

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Other Shop's Admin
select is((select count(*) from public.vendors where name like '%Test%'), 1::bigint, 'Olive sees only her own vendor');
-- Narrowed to the test's own vendor (the seed gives Other Shop vendors of its own): she reads its
-- account number, and every row she gets is her own business's, one per vendor she can see.
select results_eq(format($$select account_number from public.customers_vendor_private() where id = %L$$, pg_temp.id('other shop')),
                  $$values ('OS-ACCT-9'::text)$$, 'and reads her own vendor''s account number');
select is_empty($$select p.id from public.customers_vendor_private() p
                  where not exists (select 1 from public.vendors v where v.id = p.id
                                    and v.client_id = 'd2000000-0000-4000-8000-000000000000')$$,
                'and only her own business''s account numbers');
select is((select count(*) from public.customers_vendor_private() where account_number = 'GR-ACCT-1'), 0::bigint,
          'never Grand River''s');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the `vendors` permission, both ways

-- A tech switched on: allowed, and reads the closed columns.
select pg_temp.as_admin($$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000003', 'vendors', true)$$);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select lives_ok($$insert into public.vendors (name, kind) values ('Marcus Test Lifts', 'rental')$$,
                'a tech with `vendors` switched on adds a vendor');
select lives_ok($$update public.vendors set contact_name = 'Mo' where name = 'Marcus Test Lifts'$$, 'and changes it');
select lives_ok($$update public.vendors set archived_at = now() where name = 'Marcus Test Lifts'$$, 'and archives it');
select is((select account_number from public.customers_vendor_private() where id = pg_temp.id('concrete')), 'GR-ACCT-1',
          'and reads account numbers');
select pg_temp.sign_out();

-- The shop's default for techs.
select pg_temp.as_admin($$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000003', 'vendors', null)$$);
select pg_temp.as_admin($$select public.foundation_set_role_permission('tech', 'vendors', true)$$);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select lives_ok($$update public.vendors set contact_name = 'Shop default' where name = 'Test Concrete Co.'$$,
                'with techs'' default on, a tech changes a vendor');
select pg_temp.sign_out();
select pg_temp.as_admin($$select public.foundation_set_role_permission('tech', 'vendors', null)$$);

-- An office person switched off: refused everywhere, and nothing changes.
select pg_temp.as_admin($$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000002', 'vendors', false)$$);
create temp table before_off as
  select string_agg(concat_ws(',', id, name, kind, contact_name, phone, account_number, payment_terms, notes, archived_at), ';' order by id) as s
  from public.vendors;
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok($$insert into public.vendors (name) values ('Priya Test Vendor')$$, '42501',
                 'You can''t change vendors. Ask an admin to turn it on for you.', 'an office person switched off can''t add');
select throws_ok(format($$update public.vendors set phone = '519-555-0199' where id = %L$$, pg_temp.id('concrete')), '42501',
                 'You can''t change vendors. Ask an admin to turn it on for you.', 'or change');
select throws_ok(format($$update public.vendors set archived_at = now() where id = %L$$, pg_temp.id('concrete')), '42501',
                 'You can''t change vendors. Ask an admin to turn it on for you.', 'or archive');
select throws_ok(format($$update public.vendors set account_number = 'X' where id = %L$$, pg_temp.id('concrete')), '42501',
                 'You can''t change vendors. Ask an admin to turn it on for you.', 'or set an account number');
select throws_ok(format($$delete from public.vendors where id = %L$$, pg_temp.id('concrete')), '42501',
                 'You can''t change vendors. Ask an admin to turn it on for you.', 'or delete');
select is((select count(*) from public.customers_vendor_private()), 0::bigint, 'and no longer reads account numbers');
select is((select count(*) from public.vendors where name like '%Test%'), 6::bigint, 'but still reads the names');
select pg_temp.sign_out();
select is((select string_agg(concat_ws(',', id, name, kind, contact_name, phone, account_number, payment_terms, notes, archived_at), ';' order by id)
           from public.vendors), (select s from before_off), 'nothing changed while Priya was switched off');
select pg_temp.as_admin($$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000002', 'vendors', null)$$);

-- The customers permission doesn't open vendors, and vendors doesn't open customers.
select pg_temp.as_admin($$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000003', 'customers', true)$$);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select throws_ok($$insert into public.vendors (name) values ('Marcus Other Vendor')$$, '42501',
                 'You can''t change vendors. Ask an admin to turn it on for you.', '`customers` switched on doesn''t let a tech change vendors');
select pg_temp.sign_out();

-- A person, not an agent.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001', true);
select throws_ok($$insert into public.vendors (name) values ('Agent Test Vendor')$$, '42501', 'A person has to do this.',
                 'an agent acting for Dana can''t add a vendor');
select throws_ok(format($$update public.vendors set notes = 'agent' where id = %L$$, pg_temp.id('concrete')), '42501',
                 'A person has to do this.', 'or change one');
select pg_temp.sign_out();

-- Nobody signed in.
select pg_temp.sign_out();
set local role anon;
select is((select count(*) from public.vendors), 0::bigint, 'nobody signed in sees no vendors');
select throws_ok($$insert into public.vendors (client_id, name) values ('d1000000-0000-4000-8000-000000000000', 'Anon Vendor')$$,
                 '42501', null, 'or adds one');
reset role;

-- ---------------------------------------------------------------- our side, and the audit log

select lives_ok(format($$delete from public.vendors where id = %L$$, pg_temp.id('old cranes')), 'our side may delete a vendor');
select cmp_ok((select count(*) from public.audit_log where table_name = 'vendors'), '>', 0::bigint,
              'vendor changes go in the audit log');

select * from finish();
rollback;
