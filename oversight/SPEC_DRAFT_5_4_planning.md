# Slice 5.4 spec draft: outside and client work, vendors, permits, documents, waits-for, warnings

**Approved by Derek 2026-12-21 ("Approve 5.4").** Written by the overseer on 2026-12-21 from the approved Phase 5
proposal (`oversight/PHASE5_PROPOSAL_2026-12-19.md`, slice 5.4), on top of slices 5.2 and 5.3
(merged 2026-12-21). Nothing here is built. Once Derek approves it, it goes into the jobs,
customers, foundation, scheduling and shell SPECs with a dated line.

## What changes, in plain words

- **A work order has a kind: ours, outside or client.**
  - **Ours:** as today, with a supervisor, crew, tablet, time and parts.
  - **Outside:** a contractor does it, for example "Cut, dig out, pour slab" by a concrete company.
    It names a **vendor**, the vendor's quoted cost and the date their quote is good until. It has
    no crew and no tablet; the office marks it done.
  - **Client:** the customer does it, for example "Disconnect power". It's tracked only, with a
    planned day; the office marks it done.
- **Vendors get their own list**, kept apart from customers: the concrete company, the crane
  rental, the engineer. Customers and vendors are records, not users, and never sign in.
- **Permits on a job**, tied to the work orders that need them, for example a building permit for
  WO 1. Each permit has a kind, who issues it, a number, a cost, a status (needed, applied,
  approved), the dates it's valid and a document.
- **Documents on a work order:** instructions, drawings, sign-off sheets, vendor quotes and permit
  copies, as PDF or picture files. The tablet shows the work order's documents.
- **Waits-for:** a work order can wait for other work orders of the same job, for example "Rig and
  move" waits for "Inspect slab" and "Disconnect power".
- **Warnings, never blocks (Derek, 2026-12-19).** The app warns when:
  - a permit isn't approved yet, or isn't valid on the work order's day;
  - a vendor's quote is past its good-until date;
  - a work order is taken out or marked done before a work order it waits for is done;
  - an outside work order has no vendor;
  - certifications are missing (already built in 5.2).

  Warnings show on the work order, the job, the schedule and the tablet. They go away by
  themselves once the cause is fixed.
- **Not in 5.4:**
  - how outside costs are billed (at cost, markup, customer pays) and quoted versus actual (5.6);
  - quotes and change orders (5.5);
  - the "to buy" list (5.7);
  - signing a sheet on the tablet screen (later: a photo of the signed sheet is enough for now).

## What stays exactly as today

- **Every existing work order is "ours".** Every check-out, check-in, invoice, known-answer step
  and screenshot keeps its answer.
- **With work orders off:** no kinds, waits-for, permits or documents show anywhere, and no
  screenshot changes. The Vendors list is hidden too, since nothing uses it.
- **The invoice doesn't change in 5.4.** Vendor costs are stored but not billed until 5.6.

## Tables (add-only)

| Table | Owner | Change |
| --- | --- | --- |
| `vendors` | customers | **New:** name, kind (contractor, supplier, rental, engineer, other), contact name, phone, email, street, city, province, postal code, account number, payment terms, notes, archived_at |
| `work_orders` | jobs | add `kind` ('ours', 'outside', 'client'; default 'ours', so every existing row is 'ours'), `vendor_id`, `vendor_cost_cents`, `vendor_quote_good_until` |
| `work_order_waits_for` | jobs | **New:** work_order_id, waits_for_id (both in the same job) |
| `job_permits` | jobs | **New:** job_id, kind, issued_by, number, cost_cents, status ('needed', 'applied', 'approved'), valid_from, valid_to |
| `job_permit_work_orders` | jobs | **New:** permit_id, work_order_id (which work orders need the permit) |
| `work_order_documents` | jobs | **New:** job_id, work_order_id (blank means the whole job), permit_id (optional), kind ('instructions', 'drawing', 'sign_off', 'vendor_quote', 'permit', 'other'), file name, storage_path, uploaded_by, uploaded_at |
| foundation permission list | foundation | add `vendors` (admin on, office on, tech off) |

Every new table has `client_id` and row rules, and goes in the client isolation test.

## Rules

| Rule | Owner | Test |
| --- | --- | --- |
| Adding and changing vendors needs `vendors`. Everyone in the shop can read vendor names; account number, payment terms and notes need `vendors` | customers | pgTAP both ways |
| A vendor from another shop can't be picked ("That vendor isn't in your business.") | customers, jobs | pgTAP, isolation test |
| Kind, vendor, vendor cost, waits-for, permits and documents are changed with `jobs` (the permission work orders use since 5.2) | jobs | pgTAP both ways |
| Vendor cost is shown only to people with `see_cost` | jobs | pgTAP and screen test |
| **Outside and client work orders** can't have crew, can't be taken out on a tablet and have no time lines ("Outside and client work orders aren't done on our tablets. Mark it done here."). The office marks them done with `jobs` | jobs, scheduling | pgTAP |
| Changing an "ours" work order with crew to outside or client is refused until its crew is taken off ("Take the crew off this work order first.") | jobs | pgTAP |
| **Waits-for:** both work orders are in the same job; a work order can't wait for itself, and loops are refused ("WO 2 already waits for WO 4, so WO 4 can't wait for WO 2."). These are bad data, so they're refused, not warned | jobs | pgTAP |
| **Warning, not block:** taking out or marking done a work order whose waits-for work isn't done or cancelled is allowed and warns ("Waits for WO 2 Inspect slab, which isn't done yet.") | jobs | pgTAP both ways |
| **Warning, not block:** a permit tied to a work order that isn't approved, or isn't valid on its day ("Building permit isn't approved yet." / "Building permit runs out on 2027-01-10, before this work order's day.") | jobs | pgTAP |
| **Warning, not block:** a vendor quote past its good-until date ("Bayview Concrete's quote was good until 2026-12-15.") | jobs | pgTAP |
| **Warning, not block:** an outside work order with no vendor ("Pick the vendor for this outside work.") | jobs | pgTAP |
| One view, `jobs_work_order_warnings_v1`, lists every warning per work order, with certification warnings from 5.2 included, so the job, schedule and tablet all show the same list | jobs, scheduling | pgTAP |
| Documents: PDF, JPG or PNG only, up to 20 MB each, kept in the shop's own storage folder. Another shop can't read the file ("isolation test" covers storage) | jobs | pgTAP and storage test |
| The tablet packet carries the work order's documents and warnings, so they can be opened offline | jobs, shell | pgTAP and screen test |
| A tech sees documents and permits only for work orders they're on, office and admin see them all (as work orders are seen today) | jobs | pgTAP |

## Screens

- **Settings → Vendors** (new, with `vendors`): a list with a search box, and an "Add vendor"
  form. Archive, not delete, as customers do. Hidden when work orders are off.
- **Work order page:**
  - a **Kind** picker (ours, outside, client);
  - for outside work: vendor, vendor cost (with `see_cost`) and "Quote good until";
  - **Waits for:** pick other work orders of the job;
  - **Documents:** a list with an "Add document" button;
  - **Warnings:** the yellow box lists every warning.
- **Job page:**
  - the Work orders tab shows each row's kind and a warning count;
  - a new **Permits** tab: a list with an "Add permit" form, and which work orders need each one.
- **Schedule:** outside and client work orders show on their day with the vendor or "Client" in
  place of a crew, and a warning mark when they have warnings.
- **Tablet, work order:** a **Documents** tab, and the warnings in the yellow box.
- New and changed screens: **Derek approves the screenshots** (new screens).

## Fake shop

- **Seed adds 3 vendors to Grand River:** Bayview Concrete (contractor), Lift-Rite Cranes (rental)
  and Northline Engineering (engineer). Other Shop gets 1 vendor, used by the isolation test.
- **New known-answer steps** use a new Acme job, "Move the grinder to Bay 5", so steps 11 to 12b
  keep their answers. It has the 5 work orders of the worked example:
  1. WO 1 outside, Bayview Concrete, $4,800, quote good until a set date, needs the building
     permit;
  2. WO 2 outside, Northline Engineering, waits for WO 1;
  3. WO 3 client, "Disconnect power";
  4. WO 4 ours, waits for WO 2 and WO 3;
  5. WO 5 ours, waits for WO 4.
- **The steps check:**
  - the warnings: permit not approved, and WO 4 taken out early;
  - the warnings go away once the permit is approved and WO 1 to WO 3 are marked done;
  - the job turns done, and its invoice labour is unchanged by the vendor cost.

No existing step or seed count changes, except the new vendor count.

## Tests that change

None expected: every existing work order is "ours" and keeps today's answers. If a module finds a
test that must change, it stops and mails the overseer first. A change needs `[test-change]`, and
Derek's OK when the expected behaviour changes.

## Build order

1. **foundation:** the `vendors` permission.
2. **customers:** the `vendors` table, row rules, the view other modules read, and the Vendors
   screen.
3. **jobs:**
   - work order kind and vendor fields;
   - waits-for, permits and documents (with storage);
   - the warnings view;
   - the packet;
   - the Work order and Job page screens.
4. **scheduling:** no crew on outside and client work; the schedule rows and warning marks.
5. **shell:**
   - the Settings → Vendors route;
   - the tablet Documents tab and warnings;
   - offline storage of documents;
   - the seed, the known-answer steps and the screenshots.
6. **money, inventory, ai, people:** nothing; they run their tests. ai's Ask reads the new views
   later.

## Small points, suggested answers (OK or change)

| # | Point | Suggested |
| --- | --- | --- |
| 1 | Who owns the Vendors table | customers (it already handles names, addresses, contacts and imports). The table stays separate from Customers |
| 2 | Who changes vendors | A new `vendors` permission: admin and office on, tech off |
| 3 | Can a warning be dismissed | No. A warning goes away when its cause is fixed, so it can't be ticked off and forgotten |
| 4 | Outside and client work: who marks it done | The office, with `jobs`; no tablet |
| 5 | Document files | PDF, JPG or PNG, up to 20 MB each |
| 6 | Signed sign-off sheets | For now, a photo of the signed sheet added as a "sign-off" document; signing on screen later |
| 7 | Vendors when work orders are off | Hidden, since nothing uses them |

Clarified 2026-12-21 (overseer, no change in who may do what): 5.2 built work orders on the `jobs` permission, not `plan_work_orders` or `see_all_work_orders`, which were never added. This spec now names `jobs`, which is on for admin and office and off for techs, the same people the draft meant.
