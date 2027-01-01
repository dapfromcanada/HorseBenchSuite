-- stations: mark the module built, so "Stations" shows in the menu (modules/stations/SPEC.md, slice 6.2).
-- Shell's routes are in (067376a): /kiosk (outside the signed-in frame) and /m/stations/* behind
-- WhenOn('stations'), so a business with Stations on now has a page behind the menu item.
-- Foundation's person_menu still decides who sees it (role defaults, the admin's choices, on or off).

select public.foundation_mark_module_built('stations');

insert into public.module_versions (module, version) values ('stations', '0.1.1')
  on conflict (module) do update set version = excluded.version, updated_at = now();
