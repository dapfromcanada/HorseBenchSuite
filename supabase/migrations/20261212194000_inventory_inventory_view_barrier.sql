-- The Parts views that run as their owner become security barriers (outside audit 2026-12-12, C1).
--
-- inventory_item_v1, inventory_job_parts_v1 and inventory_move_v1 run as their owner since
-- 20261210500000 and filter on the caller's business themselves. Without security_barrier the
-- planner could run a cheap function of the caller's (in their WHERE) before that filter and show
-- it another business's rows: Olive at Other Shop was shown all of Grand River's parts. With it,
-- the view's own filter always runs first. Tested by db/tests/view_barrier.sql.
--
-- Also: inventory 0.2.0 (audit C9: the version moves with the module's migrations). 0.2.0 covers
-- part prices and techs (20261210500000), the one office check (20261212160100) and this change.

alter view public.inventory_item_v1 set (security_barrier = true);
alter view public.inventory_job_parts_v1 set (security_barrier = true);
alter view public.inventory_move_v1 set (security_barrier = true);

update public.module_versions set version = '0.2.0', updated_at = now() where module = 'inventory';
