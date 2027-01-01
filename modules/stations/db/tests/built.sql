-- Stations is marked built (foundation_mark_module_built), so foundation's menu can show it to a
-- business that has Stations on. Shell's routes are in: /kiosk and /m/stations/* (shell 067376a).

begin;
create extension if not exists pgtap with schema extensions;
select plan(2);

select ok((select built from public.modules where code = 'stations'), 'stations is marked built');
select ok((select not core from public.modules where code = 'stations'), 'stations is still an add-on');

select * from finish();
rollback;
