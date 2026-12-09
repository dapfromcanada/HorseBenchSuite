-- inventory: the shop-facing name is "Parts", never "Inventory" (Derek, 2026-12-09;
-- docs/DECISIONS.md). The menu shows modules.name (foundation_my_modules()), so the module is
-- registered again under its shop name. foundation_register_module updates the name of a module
-- that is already there (on conflict ... set name). Code and table names stay inventory_*.
-- Add-only: one row's name changes; nothing is dropped or renamed.

select public.foundation_register_module('inventory', 'Parts', false, '{}');
