# MODULE: money

**Version:** 0.6.8 · **Status:** invoices built and wired; slices 5.5 (quotes) and 5.6 (billing in steps) built (new pieces not placed yet) ·
**Last verified against code:** money/explore2, second exploratory pass commit (see "Changes")
**Owner of:** money_settings, money_invoices, money_invoice_lines, money_payments, money_quotes,
money_change_orders, money_planned_work_orders, money_quote_lines, money_quote_documents (bucket `quote-documents`),
money_outside_billing, money_outside_costs ·
**Depends on:** foundation, customers, jobs, inventory (parts used, when the add-on is on)

Keep this file short: two pages at most. It describes what the code does now, not plans.

## What it does, in one sentence

A done job becomes a draft invoice (labour from its minutes, parts from inventory when on, typed
lines), worked out to the cent with the business's tax; a person in the office approves it to
give it the next number, and payments are recorded against it.

## Tables it owns

All client data: `foundation_protect_table`, audited, behind a restrictive row rule: invoices,
lines and payments need the **billing** permission (`foundation_caller_can('billing')`: admin
always; office on and tech off unless switched); money settings stay **office only**
(`foundation_caller_is_office()`). Without it a person sees no rows. Migrations
`db/migrations/20261209700000_money_phase3.sql`, `20261212180000_money_office_check.sql`,
`20261219200000_money_billing_permission.sql`.

| Table | What one row is | Key columns |
| --- | --- | --- |
| `money_settings` | One business's invoicing settings (one row each) | `labour_rate_cents_per_h` (> 0), `currency`, `tax_name`, `tax_rate_percent` numeric(5,2) (≥ 0), `payment_terms_days` (≥ 0), `next_invoice_number` (> 0); each may be empty until set up |
| `money_invoices` | One invoice | `number` (unique per business, given on approval), `job_id` (one invoice that isn't void per job), `customer_id`, `status` draft/approved/void, tax copied from settings, `subtotal_cents`/`tax_cents`/`total_cents` (worked out from lines), `currency`, `issued_on`, `due_on`, `approved_by/_at`, `void_reason`, `voided_by/_at`, `created_by` |
| `money_invoice_lines` | One line | `kind` labour/part/other, `description`, `qty` > 0, `unit_price_cents` ≥ 0, `amount_cents` (worked out), `part_number`, `position` |
| `money_payments` | Money received | `amount_cents` > 0, `paid_on`, `method` cash/cheque/e-transfer/card/other, `note`, `by_user_id` |
| `money_quotes` (5.5) | One quote, Q-n | `number` (unique per business, from `next_quote_number`), `status` draft/approved/accepted/declined, `style` one_line/time_and_materials/full, `customer_id`, `site_id`, `equipment_id`, `job_type_id`, `title`, `hourly_rate_cents`/`estimate_cents` (T&M), `total_cents` (from lines), `currency`, `good_until`, `notes`, answer (`answer_by_name`, `answered_on`, `answer_how` signed/email/phone/in_person), `approved_by/_at`, `job_id`, `copied_from` |
| `money_change_orders` (5.5) | One change order on a job, CO-n | `job_id`, `number` (per job), `title`, `reason`, status, total, good until, answer as quotes |
| `money_planned_work_orders` (5.5) | An expected work order on a quote or change order | exactly one parent, `title`, `kind` ours/outside/client, `vendor_id`, `position`, `work_order_id` (once made) |
| `money_quote_lines` (5.5) | One priced line | one parent, `kind` labour/material/outside/permit/other, `description`, `qty` > 0, `unit_price_cents` ≥ 0, `amount_cents` (worked out), `vendor_id`, `planned_work_order_id` (same parent) |
| `money_quote_documents` (5.5) | A PDF/JPG/PNG on a quote or change order | one parent, `file_name`, `storage_path` (its own folder) |

Slice 5.6 (migration `20261222100000_money_billing_steps.sql`): `money_invoices` gained `kind` job/deposit/progress
(default job), `percent`, `sequence` (progress 1, 2, …), `note`; one deposit and one final (kind job) per job that aren't
void, progress numbers unique per job. Lines gained kinds quoted/change_order/outside/less_billed (Less lines below 0,
with `billed_invoice_id`). Settings gained `default_markup_percent` (≥ 0, optional). `money_outside_billing` (one per
outside work order: `how` at_cost/markup/customer_pays, `markup_percent`; **billing**) and `money_outside_costs`
(`actual_cost_cents` ≥ 0; **billing and see_cost**); both changed only through their functions.

Quotes tables need **quotes** (`foundation_caller_can('quotes')`, restrictive row rule `money_quotes_only`);
`money_settings` gained `quotes_required` (on; admin only) and `next_quote_number` (1001). Migration
`20261222030000_money_quotes.sql`.

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `jobs_job_v1` (`id`, `number`, `customer_id`, `status`, `labour_minutes`) | jobs | drafting; job number in `money_invoice_v1` |
| `jobs.client_id`, `customers.client_id` (inside money's functions and row rules, by id) | jobs, customers | the business check, as scheduling does; FKs `job_id` → jobs, `customer_id` → customers |
| `customers_customer_v1` (`name`) | customers | customer name in `money_invoice_v1` |
| `clients.tax_registered` (inside `money_tax_registered`) and `clients.currency` | foundation | tax must match registration; settings' currency |
| `inventory_job_parts_v1` (`job_id`, `kind`, `item_id`, `part_number`, `name`, `qty`, `price_cents`, `needs_review`) | inventory | part lines (kind `use`, not needs review), only when `foundation_module_is_on('inventory')`; agreed by mail 2026-12-09 |
| `foundation_module_is_on`, `foundation_client_today(client_id)`, `foundation_current_client_id` | foundation | add-on check; issue day; overdue |
| 5.6: `work_orders` (`client_id`, `kind`, number, title), `work_order_vendor_costs` (`cost_cents`), `job_permits` (`job_id`) with `job_permit_costs` (`cost_cents`; see_cost only, audit D6), `jobs_field_work_v1` (minutes), `inventory_item_v1` (cost), `foundation_caller_can('see_cost'`, `'jobs'`, `'schedule'`, `'billing'`, `'see_others_time'`, `'see_sale_prices')` | jobs, inventory, foundation | outside lines on a T&M final, Quoted vs actual |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `money_invoice_v1` | `id`, `number`, `status`, `job_id`, `job_number`, `customer_id`, `customer_name`, `issued_on`, `due_on`, `tax_name`, `tax_rate_percent`, `subtotal_cents`, `tax_cents`, `total_cents`, `currency`, `paid_cents`, `balance_cents`, `paid`, `overdue`, `approved_by`, `approved_at`, `void_reason`, `voided_at`, `created_at` | money's screens (slice l), reports (planned) |
| `money_job_invoice_v1` | `job_id`, `invoice_id`, `number`, `status`, `total_cents`, `balance_cents`, `paid`, `overdue`, `currency` (invoice that isn't void; no row = none) | jobs' Job page piece (slice l) |
| `money_draft_from_job(job_id)` → invoice id | billing | Job page "Make invoice" (slice l) |
| `money_add_line(invoice_id, kind, description, qty, unit_price_cents, part_number)` → line id; `money_change_line(line_id, …)`; `money_remove_line(line_id)` | billing, draft only | Invoice page (slice l) |
| `money_approve(invoice_id)` → number | a person with billing (office or owner by default), token role `authenticated`, not `hbs_agent` | Invoice page (slice l) |
| `money_void(invoice_id, reason)`; `money_record_payment(invoice_id, amount_cents, paid_on, method, note)` → payment id | billing | Invoice page (slice l) |
| `money_quote_v1` (with `label`, `customer_name`, `job_number`, `warning` "Q-n was good until …"), `money_change_order_v1`, `money_job_agreed_v1` (`job_id`, `quote_total_cents`, `change_orders_cents`, `agreed_cents`, `words` "Quoted $X + CO-1 $Y = $Z"; time and materials with no lines: "Estimate $X" or "Time and materials", `agreed_cents` blank) | quotes | money's screens, jobs' Job page, shell's seed (5.5) |
| `money_approve_quote(quote_id)`, `money_approve_change_order(id)` | approve_quotes, a person | Quote page |
| `money_record_quote_answer(quote_id, accepted, by_name, answered_on, how)`, `money_record_change_order_answer(…)` (accepting adds its work orders through `jobs_add_change_order_work_orders`) | quotes, a person | Quote page |
| `money_make_job(quote_id)` → job id (through `jobs_make_job_from_quote`, agreed with jobs 2026-12-21; the quote's permit lines go across as needed permits through `jobs_add_quoted_permits`, in the same step); `money_copy_quote(quote_id)` → new draft id; `money_save_quote(quote_id or null, the form's fields, price_cents)` → the draft's id, the quote and a one-line quote's Price line in one step, as the caller | quotes (make job: a person) | Quote page, quote form |
| `money_quotes_required()` | anyone signed in | shell's menu, jobs' tab |
| 5.6: `money_invoice_v1` gained `kind`, `percent`, `sequence`, `note`, `is_final`; `money_job_invoice_v1` shows the final (kind job) only | | screens, jobs |
| 5.6: `money_job_billing_v1` (invoker view over `money_job_billing_rows()`): agreed/estimate, billed, left, deposit, progress count, final, `can_add_steps`, `warning`, `words` "Agreed $X · Billed $Y · Left $Z" | billing | Job page Billing piece |
| 5.6: `money_quoted_vs_actual_v1` (`job_id`, `kind`, quoted, actual, hours, cost, difference, `time_and_materials`, `estimate_cents` (the estimate plus accepted change orders, as in `money_job_billing_v1`; blank with none); quoted is 0 when nothing is quoted; an actual the caller can't read in full is blank, never a stand-in: labour needs see_others_time until the job is done, material see_sale_prices, outside see_cost and billing, permits see_cost and jobs or schedule, and only approved permits count; costs need see_cost) | quotes | Quoted vs actual tab |
| 5.6: `money_draft_deposit` / `money_draft_progress(job_id, amount_cents, percent, note)` → invoice id; `money_set_outside_billing(work_order_id, how, markup_percent)`; `money_set_outside_cost(work_order_id, actual_cost_cents)` (see_cost; null clears) | billing, a person | Billing piece, Work order page piece |
| `money_setup_status()` → (`done`, `missing`) | | `foundation_setup_overview()`; step "Money settings", required, after foundation, screen `/m/money/settings` |

## Rules it enforces

| Rule | Where | Test |
| --- | --- | --- |
| No guessing: "Set up your labour rate and taxes first." (no rate, or tax not matching registration) | `money_draft_from_job`, invoice insert rule | setup.sql |
| "Set up your invoice numbers first." (no terms or next number) | `money_approve` | setup.sql |
| Billing (slice 5.1): without it, "Only the office can see invoices." (a tech by default), or for an office person switched off "You can't work on invoices. Ask an admin to turn it on for you."; no rows seen. Settings: office only, as before | `money_require_billing()` in `money_office_client()` and `money_require_office()`; restrictive row rule; settings rule asks `money_require_settings_office()` | rules.sql, tech.sql, billing.sql, billing.test.ts |
| Own business: "That invoice isn't in this business." (another business's job: "That job isn't in this business.") | every function; invoice and line rules | rules.sql, pass3.sql |
| "Job N isn't done yet." / "Job N already has invoice M." / "…a draft invoice." | `money_draft_from_job`; unique index on job_id (not void) | rules.sql |
| Locked: "An approved invoice can't be changed. Void it and make a new one." | invoice and line rules (our side too) | rules.sql |
| "A person has to approve this invoice." | `money_approve` (`money_caller_is_person`) | rules.sql |
| "A person has to do this." (C2): every other change (settings, draft, lines, delete draft, void, payments) refuses an app caller with the agent mark (`hbs_agent`); the office check comes first | `money_require_person()` (asks `foundation_caller_is_person()`) inside `money_office_client()` and `money_require_office()` | person.sql |
| Quotes and agents (audit D3): "A person has to do this." for an app caller with the agent mark on quote documents (add, rename, delete, and the file upload), deleting a draft quote or change order, and calling `money_take_quote_number` directly. An agent may still write a draft quote or change order (fields, lines, expected work orders, copy): a person approves it. Every app-callable money function that changes data is on a checked list | trigger `money_person` (`money_person_rules`), `money_take_quote_number`, storage policy `money_quote_documents_add` | agent.sql |
| "This invoice has nothing to bill." | `money_approve`; invoice rule | rules.sql |
| "Enter more than 0." / "A price can't be below 0." / "Say what this line is for." | line rule | rules.sql |
| "Say why you're voiding it." / "Drafts can be deleted instead." | `money_void`; invoice rule | rules.sql |
| X1: "This invoice has a payment on it, so it can't be voided." (everyone, our side too) | trigger `money_rules_void_paid` | phase4.sql, rules.sql |
| "Approve the invoice before recording a payment." / "That's more than the $54.75 still owing." / "Enter more than 0." | payment rule | rules.sql |
| X3: "The payment date can't be in the future." (after the shop's today, `foundation_client_today`; everyone) | trigger `money_rules_payment_day` (after `money_rules`) | phase4.sql |
| Numbers never reused: settings row locked during approval; skips any number already given; unique (client_id, number) | `money_approve`; constraint | rules.sql |
| Totals never typed: line amount qty × price rounded half up; tax on the subtotal rounded half up | line and invoice rules | totals.sql |
| A labour line's own text ("Labour, 1.75 h", `money_labour_words`) follows a changed qty; typed text is kept | line rule | explore_fixes.sql |
| X2: the office can't set the next invoice number at or below the highest used (void ones count): "Invoice numbers already go up to N. Choose a number above N." (app writes only; our side isn't checked). E14's move-forward and `savedSettingsWords` stay as a backstop for our side | trigger `money_next_number` (before `money_rules`), `money_highest_number()` | phase4.sql, explore_fixes.sql, rules.sql, phase4.test.ts |
| Quotes (5.5): without `quotes` "You can't work on quotes. Ask an admin to turn it on for you."; approving needs `approve_quotes` ("You can't approve quotes. …"); approving, answers and Make job need a person; an approved one is locked ("This quote was approved. Make a new version instead." / "This change order was approved. Make a new one instead."); approve needs customer, site and something priced; answer needs who, a date not in the future and how; Make job only once, on an accepted quote with a job type; change orders only on an open job; lines and work orders checked as invoice lines; good-until passed warns, never blocks | quote row rules, `money_approve_*`, `money_record_*`, `money_make_job` | quotes.sql, quotes.test.ts |
| A refused quote save leaves nothing behind; the quote form's amounts "Enter an amount up to 999,999.99."; a new or changed quote title "Keep the title to 120 characters or fewer." (an older longer one still works; change orders have no limit) | `money_save_quote`, trigger `money_title_limit`, `amountError`, `quoteTitleError` | explore2_quotes.sql, explore2.test.ts |
| 5.6 steps: deposit/progress only on a job from a quote ("Job N has no quote, so it can't …"), not cancelled, before the final; one deposit; amount or percent (0.01-100, of agreed or estimate); set price never past the agreed total ("That would bill $X more than the agreed $Y."); deposit/progress locked once made ("…can't be changed. Delete it and make a new one."); worked-out lines locked; the final waits for open drafts, subtracts each approved deposit/progress ("Less … invoice N"), refuses a voided one at approval, and an invoice a final subtracts can't be voided first ("Invoice F subtracts this one. Void invoice F first."); T&M outside work orders need a choice and a cost; markup round half up | `money_draft_step`, `money_draft_from_job`, `money_steps_rules`, `money_check_line_change`, outside rules | billing_steps.sql (107), billing_steps.test.ts |
| Direct app writes refused: "Invoices are changed only through the invoice page." (an office person may delete a draft); "Money settings can't be removed. Change them instead." | row rules | rules.sql, setup.sql |

## Screens

`ui/` (React), exported from `ui/index.tsx` as `MoneyRoutes` (shell mounts it at `/m/money/*`)
and `JobInvoice` (jobs' Job page). Billing only (`useCanBill()`: `foundation_caller_can('billing')`,
starting from the role's default until it answers): anyone else is told why on every invoice address
(page, line, payment, print): "Only the office can see invoices.", or for an office person switched
off "You can't work on invoices. Ask an admin to turn it on for you." (`refusalWords`), and the database
shows them nothing. Money settings and its button on the list stay office only (`useIsOffice()`). Shared components only (GUI_Standards).

| Screen | Path | What it does | Test id |
| --- | --- | --- | --- |
| Invoices (List) | `/m/money` | number, customer, job, issued, due, total, balance, badge (Draft/Approved/Paid/Overdue/Void); filter by status; search number or customer; drafts first | `screen-invoices` |
| Invoice (Detail) | `/m/money/invoice/:id` | from/customer/site/job/days/totals; Lines and Payments tabs. Draft: Add line, change/remove line, Delete draft, Approve (confirm "Approve invoice for X, $Y?"). Approved: Record payment (balance > 0), Print, Void (reason; only with no payment on it, `canVoid`). The buttons are offered only with billing; the database decides | `screen-invoice` |
| Add / Change line (Form) | `…/line/new`, `…/line/:lineId` | kind, what it's for, part number, qty, unit price; `money_add_line` / `money_change_line`. An approved invoice shows "An approved invoice can't be changed. Void it and make a new one.", a void one "A void invoice can't be changed.", with Back to invoice, no form | `screen-invoice-line`, `invoice-blocked` |
| Record payment (Form) | `…/payment` | amount (the balance), paid on (shop's today), how paid, note; `money_record_payment`. A draft shows "Approve the invoice before recording a payment.", a void one "A void invoice can't be changed.", with Back to invoice, no form | `screen-invoice-payment`, `invoice-blocked` |
| Print | `…/print` | legal name, address, tax number, bill to + site, lines, totals, due day; buttons `print:hidden` (shell asked to hide its frame too); a draft shows "This invoice is a draft. Approve it before printing." and Back to invoice | `screen-invoice-print`, `print-draft` |
| Money settings (Form; the setup step) | `/m/money/settings` | labour rate, tax name and rate (0 and locked when not registered), terms, next number; 5.5: Quotes required (admin only) and next quote number; insert or update `money_settings` | `screen-money-settings` |
| Quotes (List, 5.5) | `/m/money/quotes` | number, status, customer, title, good until, total; search, status filter; New quote. `quotes` only; with Quotes required off it says so | `screen-quotes` |
| Quote / Change order (Detail, 5.5) | `/m/money/quotes/:id`, `/m/money/change-orders/:id` | facts, yellow good-until warning; tabs Lines (total), Expected work orders (hidden when work orders are off), Documents (upload). Buttons by status (`quoteButtons`): Delete draft, Change, Print, Copy to new quote, Approve to send, Record answer, Make job | `screen-quote` |
| Quote forms (5.5) | `…/new`, `…/edit`, `…/line/…`, `…/work-order/…`, `/m/money/job/:jobId/change-order/new` | the quote's customer, site, machine, job type, title, style (one line: its price; T&M: rate and estimate), good until, notes; lines; expected work orders. Drafts only | `screen-quote-form`, `screen-quote-line`, `screen-quote-work-order` |
| Print quote (5.5) | `…/print` | business, Q-n/CO-n, customer and site, lines, "Total before tax", "HST is added on the invoice." (the business's own tax name; "Tax" when it can't be read; just "Total" when it charges none), good until; the browser title is the heading, as on the invoice's print | `screen-quote-print` |
| Job page piece `JobChangeOrders({jobId, jobNumber, jobStatus})` (5.5) | jobs' Job page, tab "Change orders" | agreed total words, the change orders, New change order on an open job | `job-change-orders` |
| Job page piece `JobInvoice({jobId, jobNumber, jobStatus, onChanged?})` | jobs' Job page, fact "Invoice" | invoice link + badge + "$X owing"; done job with none: "Make invoice" (`money_draft_from_job`, opens the draft; "Make final invoice" on a job from a quote); else "—"; nothing without billing | `job-invoice`, `make-invoice` |
| Job page piece `JobBilling({jobId, jobNumber})` (5.6) | jobs' Job page, "Billing" | billing words, warning, deposit and progress invoices with badges, Make deposit / progress invoice; nothing for a job with no quote | `job-billing` |
| Make deposit / progress invoice (Form, 5.6) | `/m/money/job/:jobId/deposit/new`, `…/progress/new` | by percent or amount, note; opens the draft | `screen-deposit-form`, `screen-progress-form` |
| Job page piece `QuotedVsActual({jobId, jobNumber})` (5.6) | jobs' Job page, tab | Labour, Material, Outside, Permits, Other, Total × Quoted, Actual, Difference ("$X over"/"under"/"On quote"); time and materials: a row with nothing quoted has a blank quoted and difference, and with an estimate the Total's quoted is "Estimate $X" and its difference compares to it; `quotes` only | `quoted-vs-actual` |
| Work order piece `OutsideBilling({workOrderId, workOrderNumber, kind})` (5.6) | jobs' Work order page, outside only | Bill as At cost / Markup % (default from settings) / Customer pays; Actual cost with see_cost (vendor cost shown) | `outside-billing` |

5.6 on existing screens: Deposit / Progress N / Final badge before the status badge (list, invoice page); Print
titles "Deposit invoice N", "Progress invoice 1 (N)"; deposit and progress invoices offer no Add line, worked-out
lines no Change/Remove; Money settings has "Default markup % (optional)".

Screenshot tests: a block mailed to shell for `apps/web/tests/screens.spec.ts` (2026-12-09), 48
new images; not run on this branch (routes not wired here).

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| Agent marker `hbs_agent` | money → overseer | the claim name | OK'd by the overseer 2026-12-09 (goes into CONTRACTS §5 when `ai` is specced) |
| Two sentences not in the SPEC (direct writes, settings delete) | money → overseer | Derek's OK | asked 2026-12-09 |
| `inventory_job_parts_v1` columns | money ↔ inventory | the seam | confirmed by inventory 2026-12-09 |
| Seed: settings, 328 past invoices, payments | money ↔ shell | agreed 2026-12-09; Derek OK'd terms 30, numbers from 2001 | merged (slice k) |
| Routes `/m/money/*`, frame hidden on print, screenshot block | money → shell | wire `MoneyRoutes`, paste the tests | asked 2026-12-09 |
| `JobInvoice` as the Job page's "Invoice" fact | money ↔ jobs | the seam | agreed by jobs 2026-12-09 |
| New on-screen sentences (forms, dialogs, empty states) | money → overseer | Derek's OK | asked 2026-12-09 |
| `jobs_make_job_from_quote`, `jobs_add_quoted_permits` (explore #17), `jobs_add_change_order_work_orders`, `jobs.quote_id`, `work_orders.change_order_id` | money ↔ jobs | the 5.5 seam | agreed 2026-12-21; jobs' commit not merged here yet |
| Menu Money → Quotes, screenshot tests for the quote pages | money → shell | wire and test | asked 2026-12-21 |
| `JobChangeOrders` as the Job page's "Change orders" tab | money → jobs | place the tab | asked 2026-12-21 |
| Permissions `quotes`, `approve_quotes` | foundation | slice 5.5 | foundation's commit not merged here yet |

## Known limits

- On `money/phase3` alone the seed has no money rows, so foundation's isolation test fails its 4
  "has rows for both fake shops" checks until shell's seed is merged (the wall checks pass with
  rows: checked with scratch rows, 882 passed).
- A draft with parts from inventory is only testable once inventory's view is merged (shell's
  integration branch); on this branch Grand River's tests turn inventory off and type the parts.
- Two approvals at the very same moment can't be run from one pgTAP session; covered by the
  settings-row lock and the unique number constraint.

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-09: slice (k): tables, functions, views, setup step, module_versions 0.1.0; tests
  totals (26), rules (79), no_inventory (8), setup (24)
- 2026-12-09: slice (l): screens (Invoices, Invoice, line and payment forms, Print, Money
  settings) and the Job page piece; screenshot-test block sent to shell
- 2026-12-12: audit B7: `money_caller_is_office()` now asks `foundation_caller_is_office()`; the
  office-only row rules call foundation directly (migration `20261212180000_money_office_check.sql`).
  The screens' `useIsOffice()` still reads the role in the browser (display only; the database decides)
- 2026-12-12: exploratory pass E2, E9, E14 (migration `20261212200000_money_explore_fixes.sql`, tests
  `db/tests/explore_fixes.sql` and `tests/rules.test.ts`): a labour line's own text follows a changed
  qty; Print on a draft says it's a draft; a used next invoice number is stored as the first free one
  and Money settings says so. New words await Derek's OK
- 2026-12-17: C2, a person makes every money change (migration `20261217100200_money_person_check.sql`,
  test `db/tests/person.sql`): agent-marked tokens are refused for settings, draft, lines, delete
  draft, void and payments; `money_caller_is_person()` now calls `foundation_caller_is_person()`.
  Version 0.2.0
- 2026-12-18: Phase 4 fixes (migration `20261218170000_money_phase4_blocks.sql`, tests `db/tests/phase4.sql`,
  `tests/phase4.test.ts`; T9 `db/tests/tech.sql`): X1 no void with a payment, X2 no next number at or
  below the highest used, X3 no payment dated in the future. Screen shows the three refusals. Payment tests
  pass the shop's today. Test changes approved by Derek 2026-12-18
- 2026-12-18: Phase 4 wording X9 (test `tests/phase4words.test.ts`): a draft's payment address and an
  approved invoice's line addresses say why instead of showing the form (`BlockedPage`); a tech gets
  "Only the office can see invoices." on the payment, print and line addresses too. No database change
- 2026-12-18: a void invoice's payment and line addresses say "A void invoice can't be changed." (test
  `tests/void.test.ts`). Version 0.3.0 (migration `20261218210000_money_version_0_3_0.sql`; `setup.sql`'s
  version check moved to match). Both approved by Derek 2026-12-18
- 2026-12-19: click-through pass 3 (tests `tests/pass3.test.ts`, `db/tests/pass3.sql`): Void is offered only on an
  approved invoice with no payment on it; drafting from another business's job says "That job isn't in this
  business." (migration `20261219120000_money_job_words.sql`; `rules.sql`'s check moved to match). Version 0.3.1.
  Approved by Derek 2026-12-19
- 2026-12-19: Phase 5 slice 5.1 (tests `db/tests/billing.sql`, `tests/billing.test.ts`): invoices, lines,
  payments and every changing function ask `foundation_caller_can('billing')` instead of the office check
  (migration `20261219200000_money_billing_permission.sql`). An office person switched off gets "You can't
  work on invoices. Ask an admin to turn it on for you." (in `MESSAGES.billingOff`); a tech switched on can
  bill. Money settings stay office only. The screens still go by role (`useIsOffice()`). Version 0.4.0
- 2026-12-19: slice 5.1 screens (test `tests/billing_screens.test.ts`): the Invoices list, Invoice page
  buttons, line, payment and print pages, and Make invoice on a job ask `foundation_caller_can('billing')`
  (`useCanBill()`, role default until it answers). Someone without it sees no buttons and is told why
  (`refusalWords`). Money settings stay office only. No database change
- 2026-12-21: slice 5.5, quotes and change orders (migration `20261222030000_money_quotes.sql`, tests
  `db/tests/quotes.sql`, `tests/quotes.test.ts`): five tables, the `quote-documents` bucket, Quotes required
  and next quote number in settings, approve / answer / make job / copy functions, three views; screens
  (Quotes list, Quote and Change order pages, forms, print, `JobChangeOrders`, settings fields). Version 0.5.0
  (`setup.sql`'s version check moved to match)
- 2026-12-21: slice 5.5 after merging jobs + foundation 5.5 (567349e) and main: the overseer's wording
  ("Change the change order"), the "Work orders are turned off" and "This quote already has job n." refusals
  shown as written; types regenerated
- 2026-12-21: bug fix (jobs): the Change orders tab's quote link read "Open Q-Q-1001"; money_job_agreed_v1.quote_number
  is already the label, so the tab now uses it as is (openQuoteWords); test in `tests/quotes.test.ts`
- 2026-12-22: slice 5.6, billing in steps (migration `20261222100000_money_billing_steps.sql`, tests
  `db/tests/billing_steps.sql`, `tests/billing_steps.test.ts`): invoice kinds deposit/progress/final, Less lines,
  outside billing and actual cost, default markup, `money_job_billing_v1`, `money_quoted_vs_actual_v1`; screens
  (`JobBilling`, step forms, `QuotedVsActual`, `OutsideBilling`, badges, print titles, settings field). A job with
  no quote bills as before. Version 0.6.0 (`setup.sql`'s version check moved to match)
- 2026-12-24: audit D3 (migration `20261224113000_money_agent_check.sql`, test `db/tests/agent.sql`): an agent can no
  longer add, rename, delete or upload quote documents, delete a draft quote or change order, or take a quote number
  directly. Drafting a quote stays open (a person approves it). Version 0.6.1 (`setup.sql`'s version check moved to match)
- 2026-12-24: audit D6 (migration `20261224140000_money_permit_cost.sql`, test `db/tests/permit_actual.sql`): Quoted vs
  actual reads the permit cost from jobs' `job_permit_costs` and shows it only with see_cost. Version 0.6.2 (`setup.sql`'s
  version check moved to match)
- 2026-12-24: no wrong permit number in Quoted vs actual (migration `20261224173000_money_permit_unreadable.sql`, test
  `db/tests/permit_unreadable.sql`): someone with quotes and see_cost but neither jobs nor schedule saw $0.00, or only
  the permits on their own work orders ($15.00 of $200.00); now blank. Version 0.6.3 (`setup.sql`'s version check moved
  to match)
- 2026-12-24: no stand-in numbers in Quoted vs actual (DECISIONS 2026-12-24; migration
  `20261224190000_money_unreadable_actuals.sql`; tests `db/tests/outside_unreadable.sql`, `labour_unreadable.sql`,
  `material_unreadable.sql`, `tests/qva_total.test.ts`). Without billing the outside row showed the vendor's cost for
  the saved actual; without see_others_time an open job's labour counted only one's own hours; without
  see_sale_prices material showed $0.00. All blank now. When a row is hidden the Total's actual and difference are blank
  too (`qvaTotal`), with "Some costs are hidden from you." under the table; otherwise a line names the quoted rows
  the difference leaves out ("The difference leaves out Other: no actual yet."). Version 0.6.4 (`setup.sql`'s version check
  moved to match)
- 2026-12-24: the Job page's agreed total no longer says "Quoted $0" for a time and materials quote with no lines
  (migration `20261224193000_money_agreed_words.sql`, test `db/tests/agreed_words.sql`): "Estimate $3,333", or
  "Time and materials" with no estimate
- 2026-12-24: Quoted vs actual on a time and materials job (DECISIONS 2026-12-24; migration
  `20261224200000_money_time_and_materials_qva.sql`; tests `db/tests/qva_time_and_materials.sql`,
  `tests/qva_time_and_materials.test.ts`). Rows with nothing quoted showed $0.00 quoted and "over"; now both are blank
  (`qvaRowShown`). With an estimate the Total's quoted reads "Estimate $3,333" and its difference compares to it, with
  accepted change orders. With no estimate, the Total's difference is blank when any work has nothing quoted. The view
  has two new columns at the end; no other column changed. Version 0.6.5 (`setup.sql`'s version check moved to match)
- 2026-12-27: exploratory pass, explore-phase5 #9, #11, #23 (words only, no database change, still 0.6.5; test
  `tests/explore_phase5.test.ts`). A time and materials quote with nothing priced said its total was $0.00: its page and
  print now say "Time and materials", the Quotes list "T&M, about $2,400.00" ("T&M" with no estimate), and the approve
  question "Approve Q-1002 to send, time and materials?". Approving a change order says "Add another change order for more
  work." instead of "Copy it", and its Job link says "Job 1361". In Quoted vs actual each cell holds one amount: Material's
  cost is under the row's name, and under Outside's "Actual is cost, before markup"
- 2026-12-27: a wrong address under `/m/money/` shows shell's shared "We couldn't find that page." and keeps the address,
  instead of jumping to Invoices (explore-phase5 #19, shell's request; screen test
  `tests/e2e/money-wrong-address.spec.ts`, for shell to place in `apps/web/tests`). No database change
- 2026-12-30: explore-phase5 #17 (Derek; migration `20261231130000_money_quoted_permits.sql`, test `db/tests/quoted_permits.sql`):
  Make job passes the quote's permit lines to jobs (`jobs_add_quoted_permits`), which adds each as a needed permit: its
  words, qty times price in cents, and the work order made from the expected one it sits under. If that fails, no job is
  made. Change orders' permit lines don't go across. Version 0.6.6 (`setup.sql`'s version check moved to match)
- 2026-12-31: #17 follow-up (Derek, "Once approved"; migration `20261231140000_money_permit_approved.sql`, test
  `db/tests/permit_approved.sql`): in Quoted vs actual a permit's cost counts as actual only while the permit is approved;
  a needed or applied one adds $0. `permit_actual.sql` and `permit_unreadable.sql` now set up approved permits. Version
  0.6.7 (`setup.sql`'s version check moved to match)
- 2026-12-31: second exploratory pass #1, #5, #12, #14, #16 (words approved by the overseer; migration
  `20261231150000_money_quote_save.sql`; tests `db/tests/explore2_quotes.sql`, `tests/explore2.test.ts`, and the screen test
  `tests/e2e/money-explore2.spec.ts`, for shell to place in `apps/web/tests`). A refused quote save left an empty draft: the
  form now saves through `money_save_quote`, all or nothing, and stops an amount above 999,999.99 first. Quote titles are at
  most 120 characters and wrap on the Quotes list, Quote page and print. The printed total is before tax and says the tax
  comes on the invoice, with good until under it. Make job says how many permits go across. Print pages set the browser
  title ("Quote Q-1004", "Deposit invoice 2326"). Version 0.6.8 (`setup.sql`'s version check moved to match)
