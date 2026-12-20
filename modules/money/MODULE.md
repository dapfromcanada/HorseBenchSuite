# MODULE: money

**Version:** 0.4.0 · **Status:** slice (k) database and slice (l) screens built (screens wired by shell) ·
**Last verified against code:** money/phase5-switch, slice 5.1 screens commit (see "Changes")
**Owner of:** money_settings, money_invoices, money_invoice_lines, money_payments ·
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

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `jobs_job_v1` (`id`, `number`, `customer_id`, `status`, `labour_minutes`) | jobs | drafting; job number in `money_invoice_v1` |
| `jobs.client_id`, `customers.client_id` (inside money's functions and row rules, by id) | jobs, customers | the business check, as scheduling does; FKs `job_id` → jobs, `customer_id` → customers |
| `customers_customer_v1` (`name`) | customers | customer name in `money_invoice_v1` |
| `clients.tax_registered` (inside `money_tax_registered`) and `clients.currency` | foundation | tax must match registration; settings' currency |
| `inventory_job_parts_v1` (`job_id`, `kind`, `item_id`, `part_number`, `name`, `qty`, `price_cents`, `needs_review`) | inventory | part lines (kind `use`, not needs review), only when `foundation_module_is_on('inventory')`; agreed by mail 2026-12-09 |
| `foundation_module_is_on`, `foundation_client_today(client_id)`, `foundation_current_client_id` | foundation | add-on check; issue day; overdue |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `money_invoice_v1` | `id`, `number`, `status`, `job_id`, `job_number`, `customer_id`, `customer_name`, `issued_on`, `due_on`, `tax_name`, `tax_rate_percent`, `subtotal_cents`, `tax_cents`, `total_cents`, `currency`, `paid_cents`, `balance_cents`, `paid`, `overdue`, `approved_by`, `approved_at`, `void_reason`, `voided_at`, `created_at` | money's screens (slice l), reports (planned) |
| `money_job_invoice_v1` | `job_id`, `invoice_id`, `number`, `status`, `total_cents`, `balance_cents`, `paid`, `overdue`, `currency` (invoice that isn't void; no row = none) | jobs' Job page piece (slice l) |
| `money_draft_from_job(job_id)` → invoice id | billing | Job page "Make invoice" (slice l) |
| `money_add_line(invoice_id, kind, description, qty, unit_price_cents, part_number)` → line id; `money_change_line(line_id, …)`; `money_remove_line(line_id)` | billing, draft only | Invoice page (slice l) |
| `money_approve(invoice_id)` → number | a person with billing (office or owner by default), token role `authenticated`, not `hbs_agent` | Invoice page (slice l) |
| `money_void(invoice_id, reason)`; `money_record_payment(invoice_id, amount_cents, paid_on, method, note)` → payment id | billing | Invoice page (slice l) |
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
| Money settings (Form; the setup step) | `/m/money/settings` | labour rate, tax name and rate (0 and locked when not registered), terms, next number; insert or update `money_settings` | `screen-money-settings` |
| Job page piece `JobInvoice({jobId, jobNumber, jobStatus, onChanged?})` | jobs' Job page, fact "Invoice" | invoice link + badge + "$X owing"; done job with none: "Make invoice" (`money_draft_from_job`, opens the draft); else "—"; nothing without billing | `job-invoice`, `make-invoice` |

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
