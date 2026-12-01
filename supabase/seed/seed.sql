-- The fake test shop: both clients and their 10 people (modules/foundation/SPEC.md,
-- "The fake test shop"). Loaded by `npx supabase db reset` (supabase/config.jsonc,
-- db.seed.sql_paths). Runs as postgres, after every migration.
--
-- Fixed UUIDs, so tests can name each business and person:
--   Grand River Machine & Repair  d1000000-0000-4000-8000-000000000000
--     its people                  d1000000-0000-4000-8000-0000000000NN  (NN = 01..08)
--   Other Shop                    d2000000-0000-4000-8000-000000000000
--     its people                  d2000000-0000-4000-8000-0000000000NN  (NN = 01..02)
-- (The pgTAP tests make their own businesses with a0/b0/c0/f0 prefixes; d1/d2 never clash.)
--
-- No passwords in Git: every auth user gets an empty encrypted_password, which can never
-- match. `python tools/set_test_passwords.py` sets HBS_TEST_PASSWORD from .env after a reset.
--
-- Not loaded here yet (their tables don't exist): business details on clients (slice d),
-- modules turned on (slice d), directory rows (slice c), and everything in data/ (each owning
-- module loads its own part). See data/README.md.

-- ---------------------------------------------------------------------------- clients

insert into public.clients (id, name, time_zone, currency, plan_code, status) values
  ('d1000000-0000-4000-8000-000000000000', 'Grand River Machine & Repair',
   'America/Toronto', 'CAD', 'team_10', 'active'),
  -- team_5, not solo: Other Shop has two people and solo allows one.
  ('d2000000-0000-4000-8000-000000000000', 'Other Shop',
   'America/Edmonton', 'CAD', 'team_5', 'active');

-- ---------------------------------------------------------------------------- people

create temporary table seed_people (
  id        uuid primary key,
  client_id uuid not null,
  full_name text not null,
  email     text not null,
  role      text not null
);

insert into seed_people (id, client_id, full_name, email, role) values
  ('d1000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000000', 'Dana Whitfield', 'dana.whitfield@grandriver.test', 'owner'),
  ('d1000000-0000-4000-8000-000000000002', 'd1000000-0000-4000-8000-000000000000', 'Priya Raman',    'priya.raman@grandriver.test',    'office'),
  ('d1000000-0000-4000-8000-000000000003', 'd1000000-0000-4000-8000-000000000000', 'Marcus Bell',    'marcus.bell@grandriver.test',    'tech'),
  ('d1000000-0000-4000-8000-000000000004', 'd1000000-0000-4000-8000-000000000000', 'Sofia Duarte',   'sofia.duarte@grandriver.test',   'tech'),
  ('d1000000-0000-4000-8000-000000000005', 'd1000000-0000-4000-8000-000000000000', 'Tom Kowalczyk',  'tom.kowalczyk@grandriver.test',  'tech'),
  ('d1000000-0000-4000-8000-000000000006', 'd1000000-0000-4000-8000-000000000000', 'Aaron Little',   'aaron.little@grandriver.test',   'tech'),
  ('d1000000-0000-4000-8000-000000000007', 'd1000000-0000-4000-8000-000000000000', 'Mei Chen',       'mei.chen@grandriver.test',       'tech'),
  ('d1000000-0000-4000-8000-000000000008', 'd1000000-0000-4000-8000-000000000000', 'Jordan Price',   'jordan.price@grandriver.test',   'tech'),
  ('d2000000-0000-4000-8000-000000000001', 'd2000000-0000-4000-8000-000000000000', 'Olive Other',    'olive.other@othershop.test',     'owner'),
  ('d2000000-0000-4000-8000-000000000002', 'd2000000-0000-4000-8000-000000000000', 'Otto Other',     'otto.other@othershop.test',      'tech');

-- Supabase Auth users, confirmed, with no usable password. The empty strings in the token
-- columns matter: Supabase Auth can't read a NULL there and would fail the sign-in.
insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change
)
select '00000000-0000-0000-0000-000000000000', p.id, 'authenticated', 'authenticated', p.email,
       '', now(),
       '{"provider": "email", "providers": ["email"]}'::jsonb,
       jsonb_build_object('full_name', p.full_name),
       now(), now(), '', '', '', ''
from seed_people p;

insert into auth.identities (provider_id, user_id, identity_data, provider, created_at, updated_at)
select p.id::text, p.id,
       jsonb_build_object('sub', p.id::text, 'email', p.email, 'email_verified', true),
       'email', now(), now()
from seed_people p;

insert into public.users (id, client_id, full_name, email, role, status)
select p.id, p.client_id, p.full_name, p.email, p.role, 'active'
from seed_people p;

drop table seed_people;
