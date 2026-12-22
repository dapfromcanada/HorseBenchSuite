# Slice 5.6 spec draft: billing (deposit, progress, final, outside costs, quoted versus actual)

**Approved by Derek 2026-12-22 ("Approve 5.6"), with the suggested small points.** Written by the overseer on 2026-12-22 from the approved Phase 5
proposal (`oversight/PHASE5_PROPOSAL_2026-12-19.md`, slice 5.6) and Derek's billing answers in
`oversight/RULES_REVIEW_2026-12-19.md`:
- deposit plus progress billing in the first version;
- the deposit can be zero;
- the final invoice subtracts what was already billed;
- the office picks how each outside cost is billed;
- quoted versus actual always works;
- holdback comes later.

It builds on slices 5.1 to 5.5 (all merged, main d66c3b1). Nothing here is built. Once Derek
approves it, it goes into the money, jobs and shell SPECs with a dated line.

## What changes, in plain words

- **A job made from a quote can be billed in steps:**
  1. **Deposit** (optional): one invoice, by amount or by percent of the agreed total. No
     deposit means no deposit invoice. That is the "deposit can be zero" case.
  2. **Progress invoices** (optional, as many as needed): each by amount or by percent of the
     agreed total, for example "Progress 1: 40%".
  3. **Final invoice**, once the job is done. It shows the full price, then one "Less" line for
     each deposit or progress invoice already approved.
- **One invoice stays the default.** A shop that never uses deposits or progress billing sees
  only "Make invoice" on a done job, as today.
- **What the final invoice bills depends on the quote's style:**
  - **One line or full quote (set price):** the quote's total, plus each accepted change order,
    as lines ("Q-2031: Move a CNC lathe to Bay 4", "CO-1: Mold found").
  - **Time and materials:** labour hours at the quote's hourly rate, parts used, and each outside
    work order billed the way the office chose.
  - **Job with no quote:** exactly as today: labour at the shop's rate and parts used.
- **Outside costs: the office picks each time** (Derek). On each outside work order:
  - **at cost**;
  - **with a markup** (a percent, for example 10%);
  - **customer pays directly** (no line on our invoice).

  The office also records the **actual cost** from the vendor's bill. It starts as the vendor's
  quoted cost from 5.4.
- **Quoted versus actual**, a new tab on the Job page. For each kind (labour, material, outside,
  permits, other), it shows what was quoted, what it actually took, and the difference:
  - labour in hours, and dollars at the quote's rate;
  - material at sale price (cost too, with `see_cost`);
  - outside at the actual vendor cost;
  - permits from the job's permits.
- **Not in 5.6:**
  - holdback (later);
  - credit notes (void and re-issue, as today);
  - vendor bills as their own records, and paying vendors (later, with purchasing);
  - profit reports (later, `reports`);
  - the "to buy" list (5.7).

## What stays exactly as today

- **A job with no quote bills exactly as today.** That covers all 365 seed jobs, the 328 past
  invoices, and every existing test and known-answer step. It's still one invoice per job, with
  the same words ("Job N already has invoice M.").
- **Every existing invoice rule holds for every kind:**
  - a person approves;
  - numbers are unique and never reused;
  - an approved invoice is locked;
  - no void once there's a payment;
  - payments can't be more than the balance or dated in the future.
- **Tax works as today** on each invoice: on its subtotal, rounded half up.
- **With "Quotes required" off:** jobs have no quote, so deposit, progress and quoted versus
  actual don't show anywhere. Nothing changes for that shop, and no screenshot changes.
- **With work orders off (5.2):** there are no outside work orders, so the outside choice and
  the outside row don't show.

## Tables (add-only)

| Table | Owner | Change |
| --- | --- | --- |
| `money_invoices` | money | add `kind` ('job', 'deposit', 'progress'; default 'job', so every existing invoice is 'job'), `percent` numeric(5,2) (optional, deposit and progress), `sequence` (progress 1, 2, 3 per job). The "one invoice that isn't void per job" rule now counts 'job' invoices only. The final invoice is the job's 'job' invoice |
| `money_invoice_lines` | money | add line kinds 'quoted' (the quote's price), 'change_order', 'outside' and 'less_billed' (points to the earlier invoice). A 'less_billed' line is the only line that can be below zero |
| `money_outside_billing` | money | **New:** work_order_id (one row per outside work order), how ('at_cost', 'markup', 'customer_pays'), markup_percent (markup only, ≥ 0), actual_cost_cents (≥ 0, read and changed only with `see_cost`), updated_by/_at |
| `money_settings` | money | add `default_markup_percent` (optional; blank means the office types it each time) |

Every new table and column has `client_id` and row rules, and goes in the client isolation test.

**New views:**
- `money_job_billing_v1` (agreed total, billed so far, left to bill, final made yes/no). It's for
  jobs' Job page.
- `money_quoted_vs_actual_v1` (per job and kind: quoted, actual, difference; cost columns null
  without `see_cost`).

## Rules

| Rule | Owner | Test |
| --- | --- | --- |
| Deposit and progress invoices need `billing`, a job made from an accepted quote, and a job that isn't cancelled and has no final invoice yet ("Job 1050 already has its final invoice.") | money | pgTAP both ways |
| One deposit per job, not counting void ones ("Job 1050 already has deposit invoice 2045."). Amount above $0 ("Enter more than 0. For no deposit, don't make one.") | money | pgTAP |
| **Set price:** deposits and progress invoices together can't go above the agreed total ("That would bill $500.00 more than the agreed $21,150.00."). **Time and materials:** no agreed total, so there's no limit, only a warning past the estimate | money | pgTAP |
| Percent is worked out on the agreed total before tax, rounded half up. The amount is stored, never worked out again | money | pgTAP |
| **Final invoice:** the job is done (as today), and no deposit or progress draft is still open ("Deposit invoice draft for job 1050 is still open. Approve or delete it first."). One "Less" line for each approved deposit or progress invoice, at its amount before tax | money | pgTAP |
| The final invoice can't be below $0 ("Earlier invoices already bill more than this job's total. Void one first.") | money | pgTAP |
| **Time and materials final:** every outside work order needs its billing choice first ("Choose how to bill outside work order 1: Pour slab."), and a markup needs its percent. No hidden defaults | money | pgTAP |
| Outside choice needs `billing`; actual cost needs `see_cost` (5.1 words). The work order must be outside and in the caller's own shop (jobs' words) | money | pgTAP, isolation test |
| A markup line: actual cost × (1 + percent), rounded half up, one line ("Pour slab (outside), cost $8,000.00 + 10%"). At cost: actual cost. Customer pays: no line | money | pgTAP |
| Quoted versus actual is seen with `quotes`; cost columns only with `see_cost`. A tech sees none of it | money | pgTAP and screen test |
| AI may draft any invoice; a person approves ("A person has to approve this invoice.", as today) | money | pgTAP |
| Void a deposit or progress invoice: as today (reason, no payment on it). Once voided, it no longer counts as billed | money | pgTAP |

## Screens

- **Job page, Billing piece (money)**, shown only to people with `billing` on a job from a
  quote:
  - "Agreed $21,150.00 · Billed $13,845.00 · Left $7,305.00";
  - buttons **Make deposit invoice** and **Make progress invoice**, each a short form: amount or
    percent, and a note;
  - **Make final invoice** on a done job, in place of "Make invoice".
- **Quoted vs actual tab** on the Job page (money piece, with `quotes`): a table with the rows
  Labour, Material, Outside, Permits, Other and Total, and the columns Quoted, Actual and
  Difference. Over-quote amounts are shown in plain words ("$1,200.00 over"), not colour alone.
- **Work order page, outside work orders (money piece, with `billing`):** "Bill as" (At cost,
  Markup __%, Customer pays) and "Actual cost" (with `see_cost`).
- **Invoices list and Invoice page:** a badge for Deposit, Progress 1 or Final. The final shows
  its "Less" lines.
- **Print:** the title says "Deposit invoice", "Progress invoice 1" or "Invoice". A final invoice
  lists the earlier invoices it subtracts, by number.
- **Settings → Money settings:** "Default markup %".
- The overseer approves the screenshots (Derek, 2026-12-21).

## Fake shop

- **The seed:**
  - one Grand River quote job gets an approved deposit;
  - one outside work order gets "markup 10%" with an actual cost;
  - Other Shop gets one deposit invoice, used by the isolation test.
- **New known-answer steps (14d to 14f)** continue Q-2031 and job 1050 from 5.5 (agreed
  $21,150.00, tax 13%):

  | Step | What | Before tax | Tax | Total |
  | --- | --- | --- | --- | --- |
  | 14d | Deposit 30% of $17,950.00 (the quote, before CO-1) | $5,385.00 | $700.05 | $6,085.05 |
  | 14e | Progress 1: 40% of $21,150.00 | $8,460.00 | $1,099.80 | $9,559.80 |
  | 14f | Final once done: $17,950.00 + $3,200.00 − $5,385.00 − $8,460.00 | $7,305.00 | $949.65 | $8,254.65 |
  |  | **All three** | **$21,150.00** | **$2,749.50** | **$23,899.50** |

  The three totals add up to exactly $21,150.00 + 13%.
- The steps also check:
  - a second progress invoice of $8,000.00 (it would pass $21,150.00) is refused;
  - the Quoted vs actual tab for job 1050 shows its five work orders' kinds;
  - an Other Shop person sees none of it.
- No existing step or seed count changes, except the new invoice counts.

## Tests that change

None expected. Existing invoices all become kind 'job', and a job with no quote bills as today.
If a module finds a test that must change, it stops and mails the overseer first. A change needs
`[test-change]`, and Derek's OK when the expected behaviour changes.

## Build order

1. **money:**
   - the invoice kind, line kinds, outside billing table, setting and views;
   - the rules and functions: deposit, progress, final from a quote, outside choice;
   - the Billing piece, the Quoted vs actual tab, the outside piece, and the invoice badges and
     print.
2. **jobs:**
   - place money's Billing piece and Quoted vs actual tab on the Job page;
   - place the outside piece on the Work order page;
   - give money a read of logged minutes per work order (if the current view isn't enough).
3. **shell:** the seed, known-answer steps 14d to 14f, and the screenshots.
4. **foundation, customers, scheduling, inventory, ai, people:** nothing; they run their tests.

## Small points, suggested answers (OK or change)

| # | Point | Suggested |
| --- | --- | --- |
| 1 | Does a job pick a "billing style"? | No picker. One invoice is the default; Deposit and Progress are buttons the office uses when it wants them |
| 2 | Tax on deposits and progress invoices | Taxed like any invoice. The final subtracts earlier amounts before tax, so the tax adds up to the full price's tax |
| 3 | Billing past the agreed total before the job is done (set price) | **Refused**, with the sentence above. Extra work goes through a change order. *This is a new block, so it's your call* |
| 4 | Do draft deposit or progress invoices count as billed? | No, only approved ones. The final waits until no other draft is open |
| 5 | A final that would come out below $0 | Refused. Credit notes come later |
| 6 | Outside cost on a set-price job | Already inside the agreed price, so it shows only in Quoted vs actual. The choice matters for time-and-materials jobs |
| 7 | Progress by work orders done (instead of amount or %) | Later |
| 8 | Who sees Quoted vs actual | `quotes`; cost numbers also need `see_cost` |
| 9 | Deposit and progress on jobs without a quote | Not in 5.6. They need an agreed total |
| 10 | Holdback | Later (Derek, 2026-12-19) |
