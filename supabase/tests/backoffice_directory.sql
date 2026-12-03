-- The directory is locked down: no app user can read or change directory.* directly; only our
-- side can call backoffice_directory_write; a public_key must be the public key only; the lookup
-- gives the same shape of answer for a known and an unknown email; emails are stored as keyed
-- hashes and found whatever their case; removing a login falls back to the default address.
--
-- Makes its own rows inside the test (empties the directory first); rolled back.
-- The keys below are made-up test strings shaped like keys, not real keys: their signature part
-- is the word "sig".

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ---------------------------------------------------------------- helpers (this session only)

create function pg_temp.as_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;

create function pg_temp.as_user() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.as_service() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  execute 'set local role service_role';
end $$;

create function pg_temp.as_us() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- A JWT-shaped string with the given role claim (unsigned: "sig").
create function pg_temp.fake_jwt(role text) returns text language sql immutable as $$
  select 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.'
      || rtrim(translate(encode(convert_to(json_build_object('iss', 'supabase-demo', 'role', role)::text,
                                           'UTF8'), 'base64'), '+/', '-_'), '=')
      || '.sig'
$$;

-- Empty the directory for this test (rolled back at the end).
delete from directory.logins;
delete from directory.clients;
delete from directory.default_address;

-- ---------------------------------------------------------------- 1. nobody reads or writes it directly

select pg_temp.as_anon();
select throws_ok('select * from directory.clients', '42501', null, 'anon can''t read directory.clients');
select throws_ok('select * from directory.logins', '42501', null, 'anon can''t read directory.logins');
select throws_ok('select * from directory.default_address', '42501', null, 'anon can''t read directory.default_address');
select throws_ok('select * from directory.hash_key', '42501', null, 'anon can''t read the hash key');
select throws_ok($$insert into directory.clients (client_id, name, api_url, public_key)
                  values (gen_random_uuid(), 'X', 'http://x', 'sb_publishable_x')$$,
                 '42501', null, 'anon can''t add a client');
select throws_ok($$insert into directory.logins (email_hash, client_id)
                  values (repeat('a', 64), gen_random_uuid())$$,
                 '42501', null, 'anon can''t add a login');
select throws_ok('delete from directory.logins', '42501', null, 'anon can''t remove logins');
select throws_ok($$select directory.email_hash('a@b.c')$$, '42501', null, 'anon can''t run the hash');
select pg_temp.as_us();

select pg_temp.as_user();
select throws_ok('select * from directory.clients', '42501', null, 'signed-in user can''t read directory.clients');
select throws_ok('select * from directory.logins', '42501', null, 'signed-in user can''t read directory.logins');
select throws_ok('select * from directory.default_address', '42501', null, 'signed-in user can''t read directory.default_address');
select throws_ok('select * from directory.hash_key', '42501', null, 'signed-in user can''t read the hash key');
select throws_ok($$update directory.clients set status = 'active'$$, '42501', null, 'signed-in user can''t change a client');
select throws_ok('delete from directory.clients', '42501', null, 'signed-in user can''t remove clients');
select throws_ok($$insert into directory.default_address (api_url, public_key)
                  values ('http://evil', 'sb_publishable_x')$$,
                 '42501', null, 'signed-in user can''t set the default address');
select pg_temp.as_us();

-- Even the service key goes through the one writer, never the tables.
select pg_temp.as_service();
select throws_ok('select * from directory.clients', '42501', null, 'service_role can''t read directory.clients directly');
select throws_ok('select * from directory.hash_key', '42501', null, 'service_role can''t read the hash key');
select throws_ok($$insert into directory.logins (email_hash, client_id)
                  values (repeat('a', 64), gen_random_uuid())$$,
                 '42501', null, 'service_role can''t write directory.logins directly');
select throws_ok($$select directory.email_hash('a@b.c')$$, '42501', null, 'service_role can''t run the hash itself');
select pg_temp.as_us();

select ok((select relrowsecurity from pg_class where oid = t::regclass), t || ': row rules are on')
from unnest(array['directory.clients', 'directory.logins', 'directory.default_address', 'directory.hash_key']) t;

-- ---------------------------------------------------------------- 2. only our side may write

select pg_temp.as_anon();
select throws_ok($$select public.backoffice_directory_write('set_default',
                    '{"api_url":"http://evil","public_key":"sb_publishable_x"}')$$,
                 '42501', 'New businesses are set up by HorseBenchSuite.', 'anon calling the writer is refused');
select pg_temp.as_us();

select pg_temp.as_user();
select throws_ok($$select public.backoffice_directory_write('add_client',
                    '{"client_id":"11111111-0000-0000-0000-000000000099","name":"Sneaky","api_url":"http://evil","public_key":"sb_publishable_x"}')$$,
                 '42501', 'New businesses are set up by HorseBenchSuite.', 'signed-in user calling the writer is refused');
select throws_ok($$select directory.write('set_default', '{}')$$, '42501', null,
                 'signed-in user can''t reach the inside writer');
select pg_temp.as_us();

select is((select count(*) from directory.clients), 0::bigint, 'nothing was written by the refused calls');
select is((select count(*) from directory.default_address), 0::bigint, 'no default address was written');

-- ---------------------------------------------------------------- 3. no default yet: every lookup refused alike

select pg_temp.as_anon();
select throws_ok($$select * from public.directory_lookup('nobody@example.com')$$, '55000',
                 'Sign-in isn''t set up yet: the directory has no default address.',
                 'with no default address, a lookup is refused');
select pg_temp.as_us();

-- ---------------------------------------------------------------- 4. the public-key check

select pg_temp.as_service();
select lives_ok(format($$select public.backoffice_directory_write('set_default', %L::jsonb)$$,
                       json_build_object('api_url', 'http://127.0.0.1:54321', 'public_key', pg_temp.fake_jwt('anon'))),
                'service_role sets the default address with an anon key');
select throws_like(format($$select public.backoffice_directory_write('set_default', %L::jsonb)$$,
                          json_build_object('api_url', 'http://127.0.0.1:54321', 'public_key', pg_temp.fake_jwt('service_role'))),
                   'Default address: public_key must be the public key only%',
                   'a service_role JWT is refused as the default key');

select lives_ok(format($$select public.backoffice_directory_write('add_client', %L::jsonb)$$,
                       json_build_object('client_id', 'aaaaaaaa-0000-0000-0000-000000000001', 'name', 'Dir Test A',
                                         'api_url', 'http://a.example.test', 'public_key', pg_temp.fake_jwt('anon'),
                                         'plan_code', 'basic')),
                'add client A with an anon JWT');
select lives_ok(format($$select public.backoffice_directory_write('add_client', %L::jsonb)$$,
                       json_build_object('client_id', 'bbbbbbbb-0000-0000-0000-000000000002', 'name', 'Dir Test B',
                                         'api_url', 'http://b.example.test', 'public_key', 'sb_publishable_testBkey_123')),
                'add client B with an sb_publishable_ key');
select throws_like(format($$select public.backoffice_directory_write('add_client', %L::jsonb)$$,
                          json_build_object('client_id', 'cccccccc-0000-0000-0000-000000000003', 'name', 'Dir Test C',
                                            'api_url', 'http://c.example.test', 'public_key', pg_temp.fake_jwt('service_role'))),
                   'Client "Dir Test C" (cccccccc-0000-0000-0000-000000000003): public_key must be the public key only%',
                   'a service_role JWT is refused, naming the client');
select throws_like(format($$select public.backoffice_directory_write('add_client', %L::jsonb)$$,
                          json_build_object('client_id', 'cccccccc-0000-0000-0000-000000000003', 'name', 'Dir Test C',
                                            'api_url', 'http://c.example.test', 'public_key', 'sb_secret_testCkey_123')),
                   'Client "Dir Test C" %: public_key must be the public key only%',
                   'an sb_secret_ key is refused, naming the client');
select throws_like(format($$select public.backoffice_directory_write('add_client', %L::jsonb)$$,
                          json_build_object('client_id', 'cccccccc-0000-0000-0000-000000000003', 'name', 'Dir Test C',
                                            'api_url', 'http://c.example.test', 'public_key', 'not a key at all')),
                   'Client "Dir Test C" %: public_key must be the public key only%',
                   'junk is refused as a key');
select throws_like(format($$select public.backoffice_directory_write('add_client', %L::jsonb)$$,
                          json_build_object('client_id', 'cccccccc-0000-0000-0000-000000000003', 'name', 'Dir Test C',
                                            'api_url', 'http://c.example.test', 'public_key', 'eyJhbGciOiJIUzI1NiJ9.!!!.sig')),
                   'Client "Dir Test C" %: public_key must be the public key only%',
                   'a JWT with an unreadable payload is refused');
select throws_like(format($$select public.backoffice_directory_write('set_address', %L::jsonb)$$,
                          json_build_object('client_id', 'bbbbbbbb-0000-0000-0000-000000000002',
                                            'public_key', pg_temp.fake_jwt('service_role'))),
                   'Client "Dir Test B" %: public_key must be the public key only%',
                   'changing a client''s key to a service_role JWT is refused');
select pg_temp.as_us();

-- Second lock: a direct write by postgres can't skip the check either.
select throws_like($$insert into directory.clients (client_id, name, api_url, public_key)
                     values ('dddddddd-0000-0000-0000-000000000004', 'Dir Test D', 'http://d.example.test', 'sb_secret_x')$$,
                   'Client "Dir Test D" %: public_key must be the public key only%',
                   'a direct insert with a secret key is refused too');
select is((select count(*) from directory.clients), 2::bigint, 'only A and B were saved');
select is((select public_key from directory.clients where client_id = 'bbbbbbbb-0000-0000-0000-000000000002'),
          'sb_publishable_testBkey_123', 'B kept its public key after the refused change');

-- ---------------------------------------------------------------- 5. logins are keyed hashes

select pg_temp.as_service();
select lives_ok($$select public.backoffice_directory_write('add_login',
                   '{"client_id":"aaaaaaaa-0000-0000-0000-000000000001","email":"  Ann.Admin@Example.COM "}')$$,
                'add a login for A (mixed case, spaces)');
select lives_ok($$select public.backoffice_directory_write('add_login',
                   '{"client_id":"bbbbbbbb-0000-0000-0000-000000000002","email":"bob@example.com"}')$$,
                'add a login for B');
select throws_ok($$select public.backoffice_directory_write('add_login',
                   '{"client_id":"bbbbbbbb-0000-0000-0000-000000000002","email":"ANN.ADMIN@example.com"}')$$,
                 '23505', 'This email already signs in to a business.',
                 'the same email in another case can''t be added to a second business');
select throws_ok($$select public.backoffice_directory_write('add_login',
                   '{"client_id":"bbbbbbbb-0000-0000-0000-000000000002","email":"not-an-email"}')$$,
                 '22023', 'add_login needs a valid email.', 'a bad email is refused');
select throws_ok($$select public.backoffice_directory_write('add_login',
                   '{"client_id":"eeeeeeee-0000-0000-0000-000000000005","email":"x@example.com"}')$$,
                 'P0002', 'There is no such client in the directory.', 'a login for an unknown client is refused');
select pg_temp.as_us();

select is((select count(*) from directory.logins), 2::bigint, 'two logins stored');
select ok(not exists (select 1 from directory.logins
                      where email_hash ilike '%ann%' or email_hash ilike '%example%' or email_hash ilike '%bob%'),
          'no stored hash contains the email');
select ok(not exists (select 1 from directory.logins
                      where email_hash in (encode(extensions.digest('ann.admin@example.com', 'sha256'), 'hex'),
                                           encode(extensions.digest('bob@example.com', 'sha256'), 'hex'))),
          'the hash is keyed (not a plain SHA-256 of the email)');
select ok((select bool_and(email_hash ~ '^[0-9a-f]{64}$') from directory.logins), 'hashes are 64 hex characters');

-- ---------------------------------------------------------------- 6. the lookup

create temp table answers (label text, api_url text, public_key text, status text);
grant all on answers to public;

select pg_temp.as_anon();
insert into answers select 'known', * from public.directory_lookup('ann.admin@example.com');
insert into answers select 'known_upper', * from public.directory_lookup('  ANN.ADMIN@EXAMPLE.COM');
insert into answers select 'unknown', * from public.directory_lookup('nobody@example.com');
insert into answers select 'empty', * from public.directory_lookup('');
insert into answers select 'null', * from public.directory_lookup(null);
select pg_temp.as_us();

select pg_temp.as_user();
insert into answers select 'known_signed_in', * from public.directory_lookup('bob@example.com');
select pg_temp.as_us();

select is((select count(*) from answers where label = l), 1::bigint, l || ': exactly one row')
from unnest(array['known', 'known_upper', 'unknown', 'empty', 'null', 'known_signed_in']) l;
select ok(not exists (select 1 from answers where api_url is null or public_key is null or status is null),
          'every answer has api_url, public_key and status filled in');
select is((select api_url from answers where label = 'known'), 'http://a.example.test', 'a known email finds its client');
select is((select api_url from answers where label = 'known_upper'), 'http://a.example.test',
          'the same email in upper case with spaces finds the same client');
select is((select api_url from answers where label = 'known_signed_in'), 'http://b.example.test',
          'a signed-in user can look up too');
select is((select api_url || ' ' || status from answers where label = 'unknown'), 'http://127.0.0.1:54321 active',
          'an unknown email gets the default address');
select is((select public_key from answers where label = 'unknown'), pg_temp.fake_jwt('anon'),
          'an unknown email gets the default public key');

-- Same shape, by the function's own definition: three text columns, one row, whatever the email.
select is((select pg_get_function_result('public.directory_lookup(text)'::regprocedure)),
          'TABLE(api_url text, public_key text, status text)', 'the lookup always returns the same columns');

-- ---------------------------------------------------------------- 7. status and removal

select pg_temp.as_service();
select lives_ok($$select public.backoffice_directory_write('set_status',
                   '{"client_id":"aaaaaaaa-0000-0000-0000-000000000001","status":"suspended"}')$$,
                'suspend A');
select throws_ok($$select public.backoffice_directory_write('set_status',
                   '{"client_id":"aaaaaaaa-0000-0000-0000-000000000001","status":"gone"}')$$,
                 '23514', null, 'an unknown status is refused');
select pg_temp.as_us();

select pg_temp.as_anon();
select is((select status from public.directory_lookup('ann.admin@example.com')), 'suspended',
          'the lookup returns a suspended client''s status');
select pg_temp.as_us();

select pg_temp.as_service();
select throws_ok($$select public.backoffice_directory_write('remove_client',
                   '{"client_id":"aaaaaaaa-0000-0000-0000-000000000001"}')$$,
                 'P0001', null, 'a client with logins can''t be removed');
select lives_ok($$select public.backoffice_directory_write('remove_login', '{"email":"Ann.Admin@example.com"}')$$,
                'remove A''s login (any case)');
select throws_ok($$select public.backoffice_directory_write('remove_login', '{"email":"ann.admin@example.com"}')$$,
                 'P0002', 'There is no such sign-in email in the directory.', 'removing it twice says so');
select lives_ok($$select public.backoffice_directory_write('remove_client',
                   '{"client_id":"aaaaaaaa-0000-0000-0000-000000000001"}')$$,
                'then A can be removed (undo)');
select throws_ok($$select public.backoffice_directory_write('drop_everything', '{}')$$,
                 '22023', null, 'an unknown action is refused');
select pg_temp.as_us();

select pg_temp.as_anon();
select is((select api_url || ' ' || status from public.directory_lookup('ann.admin@example.com')),
          'http://127.0.0.1:54321 active', 'after removing the login, the lookup falls back to the default');
select is((select api_url from public.directory_lookup('bob@example.com')), 'http://b.example.test',
          'other logins are untouched');
select pg_temp.as_us();

select * from finish();
rollback;
