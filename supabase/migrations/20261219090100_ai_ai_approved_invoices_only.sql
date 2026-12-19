-- ai: Ask's money totals count approved invoices only (click-through pass 3, 2026-12-19).
-- "What is the total of all invoices?" counted void invoice 2327 ($248.60). The catalog's words
-- for money_invoice_v1 now tell the model what counts. Words only: no table, view or rule
-- changes, so the module version stays 0.3.1.

update public.ai_catalog
set description = 'One invoice (office only). Money totals count approved invoices only '
                  '(status = ''approved''): void invoices never count, and drafts aren''t billed yet.',
    columns = (select jsonb_agg(case c->>'name'
                 when 'status' then jsonb_build_object('name', 'status', 'meaning',
                   'draft (not billed yet), approved (billed: the only status that counts in money totals) or void (cancelled: never counts)')
                 when 'total_cents' then jsonb_build_object('name', 'total_cents', 'meaning',
                   'total, in cents (add only approved invoices)')
                 else c end order by n)
               from jsonb_array_elements(columns) with ordinality as e(c, n))
where view_name = 'money_invoice_v1';