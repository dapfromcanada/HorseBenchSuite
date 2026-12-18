-- ai: mark the module built, so "Ask" shows in the menu (modules/ai/SPEC.md "Phase 4", Screens).
-- Slice (o) put the Ask and Usage pages on main (ce36b7c, shell's route /m/ai/*), so a business
-- with AI on now has a page behind the menu item. Foundation's person_menu still decides who sees
-- it (role defaults, the admin's choices, AI on or off).

select public.foundation_mark_module_built('ai');

insert into public.module_versions (module, version) values ('ai', '0.2.1')
  on conflict (module) do update set version = excluded.version, updated_at = now();