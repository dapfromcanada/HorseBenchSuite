-- ai: Ask counts each part once (slice 5.8, 2026-12-23).
-- inventory_item_v1 is one row per part per stock location; with the seed's Truck 2, "What do our
-- parts cost?" summed a part kept in two places twice (Grand River's prices: 204820 cents, not
-- 197040). The catalog's words for inventory_item_v1 now tell the model to count each part once.
-- Words only: no table, view or rule changes, so the module version stays as it is.

update public.ai_catalog
set description = 'One part, per stock location (Parts add-on): one row per part per stock location, '
                  'so a part kept in two places is two rows. For what parts cost or sell for, count '
                  'each part once (select distinct id, cost_cents, price_cents first); add up on_hand '
                  'and allocated across the rows.',
    columns = (select jsonb_agg(case c->>'name'
                 when 'cost_cents' then jsonb_build_object('name', 'cost_cents', 'meaning',
                   'what the part costs the shop, in cents (office only; else null); the same on each of the part''s rows, so count each part once')
                 when 'price_cents' then jsonb_build_object('name', 'price_cents', 'meaning',
                   'the sale price, in cents (null when the person may not see it); the same on each of the part''s rows, so count each part once')
                 else c end order by n)
               from jsonb_array_elements(columns) with ordinality as e(c, n))
where view_name = 'inventory_item_v1';
