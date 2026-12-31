# SPEC: money, Phase 3

**Status:** approved by Derek 2026-12-09 · **Phase:** 3 · **Depends on:** foundation (business
details), customers, jobs, inventory (parts used, when the add-on is on) · **Add-on:** no (core)

SPEC.md says **what to build and how it's tested**. MODULE.md says **what is actually built
now**. The overseer compares the two. A spec changes only when Derek decides; record the change
under "Changes" with the date and why.

## Goal, in one sentence

A finished job becomes an invoice for its hours and parts, worked out exactly in cents with the
business's tax; a person checks and approves it before it gets its number, and the office records
what was paid.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| `money` is **core**: every business can invoice | "without money even a $25 solo client couldn't invoice" | `docs/DECISIONS.md` 2026-12-01 |
| Money in **integer cents** with a currency column, never floating point | Shared rule | `docs/CONTRACTS.md` §7 |
| Tax is worked out **on the invoice subtotal, rounded half up to the cent** | Derek, 2026-12-01 (known answer: 13% of 48650 = 6324.5 → 6325) | `docs/DECISIONS.md` 2026-12-01; known answer SPEC |
| Each line's amount is rounded half up to the cent too (qty × unit price; labour minutes × hourly rate ÷ 60) | Same rule, one place; 210 min × 11000 ÷ 60 = 38500 exactly | this spec |
| **Agents may draft; a person approves** before an invoice gets its number or goes to a customer | Shared rule; money `CLAUDE.md` | CONTRACTS §5; money `CLAUDE.md` |
| Invoice numbers are **unique per business** | Shared rule | CONTRACTS §1 |
| No hidden defaults: no labour rate or tax set means **no invoice**, with a plain message, never 0% tax | Shared rule | CONTRACTS §9 |
| Invoices work **with or without** the inventory add-on: parts lines come from inventory when it's on; otherwise the office types lines | Other Shop has inventory off | DECISIONS 2026-12-01; seed |

## In scope / not in scope

**In:** money settings (labour rate, tax, currency, payment terms, next invoice number); an
invoice drafted from a done job (labour from the job's minutes, parts from parts used); typed
lines on a draft; approve (number given, locked); void (number kept, never reused); payments
recorded by hand (amount, day, how paid); balance and "Overdue"; a printable invoice page; the
"Make invoice" piece on jobs' Job page; the setup step; the fake shops' past invoices in the seed.

**Not in (and where it goes):** quotes and estimates, online approval, the client portal (plan:
Planned; later). Card payments through Stripe (Planned; later, with the portal). Emailing invoices
(later: printing or saving as PDF from the browser now). QuickBooks Online and Xero sync (**Q1**).
Job costing and profit per job (Planned; `reports`). Tax-exempt customers and more than one tax on
an invoice (later; one tax per business now). Credit notes (later; void and re-issue now).

## Tables (all client data, `foundation_protect_table`, audited)

| Table | What one row is | Columns (type, rule) |
| --- | --- | --- |
| `money_settings` | One business's invoicing settings | `client_id` (one row each); `labour_rate_cents_per_h` int > 0; `currency` (`CAD`); `tax_name` ("HST", "GST"); `tax_rate_percent` numeric(5,2) ≥ 0 (0 only when the business isn't registered, from `foundation_business_v1.tax_registered`); `payment_terms_days` int ≥ 0; `next_invoice_number` int > 0 |
| `money_invoices` | One invoice | `id`; `client_id`; `number` int, **unique per business, set only on approval**; `job_id` (optional; at most one invoice that isn't void per job); `customer_id`; `status` (`draft`, `approved`, `void`); `tax_name`, `tax_rate_percent` (copied from settings when drafted); `subtotal_cents`, `tax_cents`, `total_cents`; `currency`; `issued_on`, `due_on` (set on approval); `approved_by`, `approved_at`; `void_reason`, `voided_by`, `voided_at` |
| `money_invoice_lines` | One line on an invoice | `id`; `client_id`; `invoice_id`; `kind` (`labour`, `part`, `other`); `description` required; `qty` numeric > 0; `unit_price_cents` int ≥ 0; `amount_cents` int (qty × unit price, rounded half up); `part_number` (parts); `position` |
| `money_payments` | Money received against an invoice | `id`; `client_id`; `invoice_id`; `amount_cents` int > 0; `paid_on` date; `method` (`cash`, `cheque`, `e-transfer`, `card`, `other`); `note`; `by_user_id` |

Totals are worked out by the database from the lines whenever a draft changes, never typed.
Balance = total − payments; "paid" = approved and balance 0; "overdue" = approved, balance > 0
and `due_on` before the shop's today.

## Functions and views offered to other modules

| Name | Inputs | Returns or does | Who will use it |
| --- | --- | --- | --- |
| `money_draft_from_job(job_id)` | office | Makes a draft: a labour line (job's minutes at the labour rate, "Labour, 3.5 h"), a part line per part used (inventory on), totals with tax | the Job page ("Make invoice") |
| `money_add_line` / `money_change_line` / `money_remove_line` | office; draft only | Typed lines; totals worked out again | the Invoice page |
| `money_approve(invoice_id)` | **a person** (office or admin), never an agent | Gives the next number, sets issued and due days, locks it | the Invoice page |
| `money_void(invoice_id, reason)` | office | Voids an approved invoice; its number is never used again; the job can be invoiced again | the Invoice page |
| `money_record_payment(invoice_id, amount_cents, paid_on, method, note)` | office | Saves a payment | the Invoice page |
| `money_invoice_v1` (view) | | Invoices with customer name, job number, balance, paid, overdue | screens; `reports`; later the dashboard |
| `money_job_invoice_v1` (view) | | Per job: its invoice (number, status, balance), if any | jobs' Job page and Jobs list |
| `money_setup_status()` | | Done / not done, with what's missing | the app shell's setup list |

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| No guessing | Drafting with no labour rate or no tax setting | "Set up your labour rate and taxes first." |
| Office only | A tech reading or changing invoices or payments | "Only the office can see invoices." |
| Own business only | Another business's invoice or customer | "That invoice isn't in this business." |
| Own business only | Another business's job (2026-12-19, Derek: the old words said "invoice" for a job) | "That job isn't in this business." |
| Only finished work | Drafting from a job that isn't done | "Job 1361 isn't done yet." |
| One invoice per job | A second draft or invoice for a job that has one that isn't void | "Job 1361 already has invoice 2051." (or "…a draft invoice.") |
| Approved means locked | Changing lines or totals of an approved or void invoice | "An approved invoice can't be changed. Void it and make a new one." |
| A person approves | Approval by an agent or by our side's scripts | "A person has to approve this invoice." |
| Something to bill | Approving an invoice with no lines or a total of 0 | "This invoice has nothing to bill." |
| Real lines | Qty 0 or less; negative price; empty description | "Enter more than 0." / "A price can't be below 0." / "Say what this line is for." |
| A reason to void | Void with no reason; voiding a draft (delete it instead) | "Say why you're voiding it." / "Drafts can be deleted instead." |
| Pay only what's owed | Payment on a draft or void invoice; more than the balance; 0 or less | "Approve the invoice before recording a payment." / "That's more than the $54.75 still owing." / "Enter more than 0." |
| Numbers never reused | A number given twice in one business (two approvals at once) | (refused by the database; the second approval tries again with the next number) |

## Screens

| Screen | Layout | What it must do |
| --- | --- | --- |
| Invoices | List page | Number, customer, job, issued, due, total, balance; status badges Draft, Approved, Paid, Overdue, Void; filter by status; search by number or customer |
| Invoice | Detail page | Business and customer details, lines, subtotal, tax, total, payments, balance; Approve (confirmed: "Approve invoice for Paris Plains Dairy, $549.75? It gets the next number and can't be changed after."), Print, Record payment, Void; draft: add, change, remove lines, Delete draft |
| Job page piece | jobs' Job page | Done job with no invoice: "Make invoice"; with one: its number, status and balance, linked |
| Money settings | Form (also the setup screen) | Labour rate, tax name and rate (0 and locked when not registered), payment terms, next invoice number |
| Print | Page for printing | One page per invoice, the business's legal name, address and tax number, the customer and site, lines, totals, due day |

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** yes · **After:** foundation (business details: legal name, address, tax registered) · **Add-on:** no

| What the owner enters or imports | Saved in | Missing means (blocked feature and its message) |
| --- | --- | --- |
| Labour rate | `money_settings` | Drafting: "Set up your labour rate and taxes first." |
| Tax name and rate (or "not registered", 0%) | `money_settings` | Same |
| Payment terms (days) and the next invoice number (to carry on from an old system) | `money_settings` | Approving: "Set up your invoice numbers first." |

`money_setup_status()` says "done" when: the business has a settings row with a labour rate,
a tax setting that matches its registration, payment terms and a next invoice number.

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Isolation | foundation's `isolation.sql` | The four tables: each fake shop sees only its own |
| Arithmetic | `modules/money/db/tests/totals.sql` | The known-answer invoice to the cent (38500 + 6450 + 3700 = 48650; tax 6325; total 54975); a half cent rounds up; Other Shop's 5% GST |
| Rules | `modules/money/db/tests/rules.sql` | Every rule above refuses with its message; approval numbers are next in order and never repeat; a void number is never reused |
| Without inventory | `modules/money/db/tests/no_inventory.sql` | Other Shop drafts from a done job: labour line only; typed part lines work |
| Setup | `modules/money/db/tests/setup.sql` | Not done for a new business; done for both fake shops; drafting blocked with the message when not done |
| Known answer | step 8 | Labour 38500, seal kit 6450, oil 3700, subtotal 48650, HST 6325, total 54975 cents CAD; number next for Grand River |
| Screens | Playwright | Invoices, Invoice (draft and approved), Approve dialog, Money settings, Print, the Job page piece; light and dark, desktop, tablet, phone |

## Done when

- [ ] Tables, functions and views above, with row rules, audit and isolation
- [ ] Every rule refuses with its message; the arithmetic test matches to the cent
- [ ] Known-answer step 8 real and passing
- [ ] Seed: both shops' settings from `clients.json`; past invoices for the jobs `jobs.json`
      marks invoiced, approved and paid, so the next number follows them
- [ ] Screens built; images approved by Derek; `module_versions` money `0.1.0`; full suite passes

## Open questions for Derek

None right now. Answered (Derek, 2026-12-09): the recommended answer to each question below.

1. **QuickBooks / Xero** (Q1; the plan's open decision "build money features or hand off to
   QuickBooks/Xero sync"). *Recommended:* build our own invoices now (money is core, and the
   known-answer test needs an invoice), and add a sync to QuickBooks Online and Xero later, so a
   shop's accountant still gets the numbers. *Other choice:* no invoices of our own; send each
   finished job to QuickBooks or Xero and invoice there.
2. **When an invoice gets its number** (Q4). *Recommended:* on approval, so deleted drafts leave
   no gaps and a number, once given, is never reused (a voided invoice keeps it). *Other choice:*
   a number as soon as the draft is made.

## Changes

- 2026-12-09: first draft (overseer), from the business plan (Money rows), known-answer step 8,
  `docs/DECISIONS.md` (money core, tax rounding) and `clients.json`.
- 2026-12-09: approved by Derek, with the recommended answers to Q1 and Q4 (our own invoices
  now, QuickBooks/Xero sync later; the number is given on approval and never reused).
- 2026-12-12: a labour line's text follows its quantity ("Labour, 2.75 h"); text the office typed stays. Print on a draft says "This invoice is a draft. Approve it before printing." with Back to invoice. A next invoice number already used is not saved; the next free number is, and the screen says "Saved. Invoice 2300 is already used, so the next invoice will be 2326." (Derek, exploratory pass E2/E9/E14, words approved 2026-12-12.)


## Phase 5, slice 5.1: roles and switches (approved by Derek 2026-12-19)

Full draft as approved: `oversight/SPEC_DRAFT_5_1_roles_switches.md`. After foundation's step 1 is merged, one commit, as in B7:

- Every money table and function that asks the office check asks `foundation_caller_can('billing')` instead. Money settings stay on the office check, as today (corrected 2026-12-19 by the overseer: office people already change them and approved tests rely on it; making them admin only would be Derek's call).
- Tests: its existing tests are unchanged and passing. Each permission is tested both ways: a tech with it on is allowed, and an office person with it off is refused at the database with a plain sentence.

## Slice 5.5: quotes and change orders (Derek approved 2026-12-21)

The full spec is `oversight/SPEC_DRAFT_5_5_quotes.md`, approved by Derek on 2026-12-21
("Approve 5.5"), with the suggested small points. It is part of this SPEC. This module's parts:
- money owns quotes, change orders, their lines, expected work orders and documents, the "Quotes required" setting and the next quote number, every rule in the spec's Rules table, the agreed-total view, the Quotes list, the Quote page, print and the Change orders tab piece. Invoices don't change in 5.5. Minor version bump.

## Slice 5.6: billing (Derek approved 2026-12-22)

The full spec is `oversight/SPEC_DRAFT_5_6_billing.md`, approved by Derek on 2026-12-22
("Approve 5.6"), with the suggested small points. It is part of this SPEC. This module's parts:
- money adds invoice `kind` (job, deposit, progress; existing invoices are 'job'), `percent` and `sequence`; line kinds quoted, change_order, outside, less_billed (the only line below zero); `money_outside_billing` (at cost, markup, customer pays; actual cost with `see_cost`); `default_markup_percent`; views `money_job_billing_v1` and `money_quoted_vs_actual_v1`. Every rule in the spec's Rules table: one deposit per job; on a set-price job deposits and progress can't go above the agreed total (refused); the final subtracts approved deposit and progress amounts before tax, waits for open drafts, can't go below 0; time-and-materials finals need each outside work order's billing choice. A job with no quote bills exactly as today. Owns the Job page Billing piece, the Quoted vs actual tab, the outside piece on the Work order page, the invoice badges and print titles. Minor version bump.

## Explore fix #17 (Derek decided 2026-12-30)

- Make job also passes the quote's **permit** lines to jobs, which adds each one as a needed permit on the new job (jobs SPEC, "Explore fix #17"): description, qty, unit price and, for a line under an expected work order, which one. It is one step with making the job: if either part fails, nothing is made. Tested by money's pgTAP on `money_make_job` (permit lines go across; a quote without them sends none) alongside the jobs tests.
- Decided 2026-12-31 (Derek, after a plainer explanation: "I agree with you", so **Once approved**; this replaces his first "Right away" answer the same morning): on Quoted vs actual a permit's cost counts as actual only once the permit is **approved**. A needed or applied permit adds nothing to actual permit cost. The quoted price copied onto the permit is a starting figure the office can change to the real fee. Tested by money's pgTAP (needed and applied permits count $0; approving it counts its cost; changing the cost after approval changes the actual; Other Shop sees none) and the known answer: step 14f still expects $0, since the fake shop's permit is only needed.
