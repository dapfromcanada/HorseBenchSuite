# Slice 5.5 spec draft: quotes and change orders

**Approved by Derek 2026-12-21 ("Approve 5.5"), with the suggested small points.** Written by the overseer on 2026-12-21 from the approved Phase 5
proposal (`oversight/PHASE5_PROPOSAL_2026-12-19.md`, slice 5.5) and Derek's answers in
`oversight/RULES_REVIEW_2026-12-19.md`. It builds on slices 5.1 to 5.4 (all merged, main
f322f25). Nothing here is built. Once Derek approves it, it goes into the money, jobs,
foundation and shell SPECs with a dated line.

## What changes, in plain words

- **A quote is the price we give the customer before the work.** It's rough, not a full plan
  (Derek, 2026-12-19). It comes in three styles:
  - **One line:** "Price: $10,000".
  - **Time and materials:** an hourly rate (for example $95 an hour), with an optional rough
    estimate.
  - **Full:** lines for labour (hours × rate), material, outside work, permits and other costs.
- **A quote can list the work orders it expects**, for example "Pour slab (outside)" and "Rig
  and move (ours)". These become the job's first work orders.
- **The life of a quote:**
  1. **Draft:** someone with `quotes` writes it.
  2. **Approved to send:** someone with `approve_quotes` checks it.
  3. **Accepted or declined:** the office records the customer's answer (who, when, how) and can
     add a document, such as the signed quote.
  4. **Make job:** an accepted quote becomes one job, with one work order per expected work order
     (open, no day yet). With no work orders listed, the job gets work order 1, titled after the
     quote.
- **Good until:** a quote has an optional "good until" date. Past it, the app warns
  ("Q-2031 was good until 2027-01-15."); it never blocks.
- **Change orders.** Example: walls torn out, mold found, mold removers called in. A change order
  belongs to a job. It has its own number (CO-1, CO-2), a reason, its own lines and price, and its
  own customer answer. When accepted, it adds its work orders to the same job.
- **The job shows what was agreed:** "Quoted $17,950 + CO-1 $3,200 = $21,150". It shows only to
  people with `quotes`.
- **The shop setting "Quotes required"** (proposal, Derek 2026-12-19). It's on by default.
  - **On:** a new job comes from an accepted quote. On the Jobs page, "New job" becomes
    "New quote". A quote can be one line, so a small service call is still quick.
  - **Off** (a salon or cleaner, where the price comes from a price list or is typed in): quotes
    and change orders don't show anywhere, and jobs are made as today.
- **Not in 5.5:**
  - billing: deposit, progress and final invoices, how outside costs are billed, quoted versus
    actual (5.6);
  - the invoice itself, which doesn't change in 5.5;
  - the "to buy" list (5.7);
  - sending a quote by email or a customer signing online (later). For now the office prints or
    saves the quote, and records the answer.

## What stays exactly as today

- **Every existing job keeps working without a quote.** Its quote stays blank: nothing is made up
  for the 365 seed jobs. The database still allows a job without a quote, so every existing test,
  check-out, invoice and known-answer step keeps its answer.
- **Invoices don't change.** A job's invoice is still made from its time, parts and typed lines.
- **With work orders off (5.2 setting):** a quote has no expected work orders, and an accepted
  quote makes a job with work order 1 only.
- **With "Quotes required" off:** nothing about quotes shows anywhere. No screenshot changes for
  that shop.

## Tables (add-only)

| Table | Owner | Change |
| --- | --- | --- |
| `money_quotes` | money | **New:** number (Q-1001 up, per shop, given when the quote is made), customer_id, site_id, equipment_id (optional), job_type_id (optional), title, style ('one_line', 'time_and_materials', 'full'), hourly_rate_cents (time and materials only), estimate_cents (optional), good_until (optional), notes, status ('draft', 'approved', 'accepted', 'declined'), approved_by/_at, answer_by_name, answered_on, answer_how ('signed', 'email', 'phone', 'in_person'), recorded_by/_at, job_id (set once a job is made), created_by/_at |
| `money_change_orders` | money | **New:** job_id, number (CO-1 up, per job), title, reason, good_until, status (as quotes), approved_by/_at, answer fields as quotes, created_by/_at |
| `money_quote_lines` | money | **New:** quote_id or change_order_id (exactly one), kind ('labour', 'material', 'outside', 'permit', 'other'), description, qty (> 0), unit_price_cents (≥ 0), amount_cents (worked out, half up), vendor_id (optional, outside lines), planned_work_order_id (optional), position |
| `money_planned_work_orders` | money | **New:** quote_id or change_order_id (exactly one), title, kind ('ours', 'outside', 'client'), vendor_id (optional), position, work_order_id (set once made) |
| `money_quote_documents` | money | **New:** quote_id or change_order_id, file name, storage_path, uploaded_by/_at (PDF, JPG or PNG, up to 20 MB, as 5.4's documents) |
| `money_settings` | money | add `quotes_required` (default true), `next_quote_number` (default 1001) |
| `jobs` | jobs | add `quote_id` (optional; blank for every existing job) |
| `work_orders` | jobs | add `change_order_id` (optional) |
| foundation permission list | foundation | add `quotes` ("Write quotes and change orders": admin on, office on, tech off) and `approve_quotes` ("Approve quotes to send": admin on, office off, tech off) |

Every new table has `client_id` and row rules, and goes in the client isolation test.

## Rules

| Rule | Owner | Test |
| --- | --- | --- |
| Writing and changing quotes, change orders, their lines and expected work orders needs `quotes`. Without it, no quote rows are seen at all, prices included ("You can't work on quotes. Ask an admin to turn it on for you.") | money | pgTAP both ways |
| Approving to send needs `approve_quotes` ("You can't approve quotes. Ask an admin to turn it on for you."). Only a draft with at least one line, a customer and a total above $0 (one line, full) or an hourly rate (time and materials) can be approved ("This quote has nothing to price.") | money | pgTAP both ways |
| Recording the customer's answer needs `quotes`, and only on an approved quote ("Approve this quote before recording the customer's answer.") | money | pgTAP |
| An approved, accepted or declined quote or change order can't be changed ("This quote was approved. Make a new version instead."). A declined quote can be copied into a new draft | money | pgTAP |
| **Make job:** only an accepted quote, once ("Q-2031 already has job 1050."). Needs `quotes` and `jobs`. Jobs makes the job and its work orders through jobs' own function, with the quote's customer, site, machine and job type, and checks them with customers' check as every new job does | money, jobs | pgTAP |
| A change order belongs to a job that isn't done or cancelled ("Job 1050 is done. A change order can't be added."). Accepting it adds its expected work orders to the job (open, no day) | money, jobs | pgTAP |
| Customer, site, machine, job type and vendor must be from the caller's own shop, with each owner's existing words | money | pgTAP, isolation test |
| Totals are never typed: line amount is qty × price, rounded half up; quote total is the sum of lines; the job's agreed total is the quote plus accepted change orders | money | pgTAP |
| **Warning, not block:** a quote or change order still waiting for an answer past its good-until date ("Q-2031 was good until 2027-01-15.") | money | pgTAP |
| AI may draft a quote; a person approves it and records the answer ("A person has to do this.", as invoices) | money | pgTAP |
| "Quotes required" is changed by an admin only ("Only an admin can change this."). When it's on, the Jobs page offers "New quote" in place of "New job". The database still allows a job without a quote (existing jobs and tests) | money, jobs, shell | pgTAP and screen test |
| A tech sees no quote, change order or price, even on a job they're on. The job page shows the agreed total only with `quotes` | money, jobs | pgTAP and screen test |

## Screens

- **Money → Quotes** (new, with `quotes`; hidden when "Quotes required" is off): a list with a
  search box and status filter, and a "New quote" button.
- **Quote page:**
  - customer, site, machine, job type and title;
  - a **Style** picker (one line, time and materials, full);
  - the lines, with a total;
  - **Expected work orders** (hidden when work orders are off);
  - good until, notes and documents;
  - buttons for its status: Approve to send, Record answer, Make job, Copy to new quote, Print;
  - a yellow box with its warning.
- **Job page:**
  - the side panel shows "Quote Q-2031" and the agreed total (with `quotes`);
  - a new **Change orders** tab: a list with "Add change order", using the same page as a quote.
- **Work order page:** "From CO-1" when a change order added it.
- **Settings → Money settings:** a "Quotes required" switch (admin) and the next quote number.
- **Print:** a plain printable quote with the shop's name, the customer, the lines and the
  total, like the invoice print.
- The overseer approves the screenshots (Derek, 2026-12-21).

## Fake shop

- **The seed adds quotes to Grand River:** one draft, one approved, one declined, and one
  accepted with its job. Other Shop gets 1 quote, used by the isolation test.
- **New known-answer steps** (14 to 14c) use a new Acme quote, Q-2031, "Move a CNC lathe to Bay 4
  and pour a new slab", full style, total $17,950, with the 5 expected work orders of the worked
  example. The steps check:
  1. the draft is approved, then accepted (signed);
  2. Make job gives one job with 5 open work orders, in order, with the right kinds and vendors;
  3. change order CO-1, "Mold found", $3,200, adds "Mold removal" (outside) and "Rebuild wall"
     (ours), and the job's agreed total is $21,150;
  4. no invoice number changes, and an Other Shop person sees none of it.

No existing step or seed count changes, except the new quote counts.

## Tests that change

None expected. Every existing job keeps a blank quote, and the database still allows jobs
without one. If a module finds a test that must change, it stops and mails the overseer first.
A change needs `[test-change]`, and Derek's OK when the expected behaviour changes.

## Build order

1. **foundation:** the `quotes` and `approve_quotes` permissions.
2. **jobs:**
   - `jobs.quote_id` and `work_orders.change_order_id`;
   - one function money calls to make a job (and its work orders) from a quote, and to add a
     change order's work orders.
3. **money:**
   - the quote, change order, line, expected work order and document tables;
   - row rules and functions;
   - the "Quotes required" setting;
   - the views others read: agreed total per job, and the quote number;
   - the Quotes list, the Quote page, print, and the Change orders tab piece.
4. **shell:**
   - the routes and menu (Money → Quotes);
   - "New quote" on the Jobs page when quotes are required;
   - the seed, the known-answer steps and the screenshots.
5. **customers, scheduling, inventory, ai, people:** nothing; they run their tests.

## Small points, suggested answers (OK or change)

| # | Point | Suggested |
| --- | --- | --- |
| 1 | Who owns quotes and change orders | money (proposal) |
| 2 | Who approves a quote before it goes out | Anyone with `approve_quotes`, including the person who wrote it, so a solo owner isn't stuck. A "needs a second person" setting can come later |
| 3 | "Quotes required" when on | Checked on the screens only: "New job" becomes "New quote". The database doesn't refuse a job without a quote, so old jobs, tests and tools keep working |
| 4 | Existing jobs | Keep a blank quote. We don't make up one-line quotes for them |
| 5 | Changing a sent quote | Not allowed. Copy it into a new draft (the old one stays as it was) |
| 6 | Quote numbers | Q-1001 up per shop, set in Money settings, given when the quote is made |
| 7 | Change order numbers | CO-1 up per job |
| 8 | Sending by email, online signing | Later. For now print, and record the answer |
| 9 | Quotes on the customer's page | Later |
