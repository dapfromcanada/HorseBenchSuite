# Phase 5 proposal: quotes, jobs with work orders, roles with switches, billing

Proposal for Derek. Nothing here is built. Written by the overseer, 2026-12-19, from Derek's
talk the same day (notes: `oversight/RULES_REVIEW_2026-12-19.md`, "Talk with Derek"). Derek
decided this becomes the next phase, ahead of manuals, stations and manufacturing, which move
to Phase 6.

## In one picture

```
Quote (one line, T&M with an hourly rate, or full: labour, material, outside, permits)
  -> customer approves -> Job
       -> Work orders (ours / outside contractor / client)
            each lists only what it needs: people, parts, purchasing, outside resources, documents
       -> Change orders (own price, own approval) add work orders
       -> Deposit (can be 0) -> progress invoices -> final invoice (minus what was billed)
       -> Quoted versus actual
Under everything: roles (admin, office, tech) + admin on/off switches per person; planning and certifications warn, never block
```

## The worked example (becomes part of the fake shop)

Quote Q-2031, Acme: move a CNC lathe to Bay 4 and put a new slab under it. Total $17,950.

| WO | What | Type | Needs | Waits for |
| --- | --- | --- | --- | --- |
| 1 | Cut, dig out, pour slab | Outside: concrete co. (cost + 10%) | Their quote, slab drawing | - |
| 2 | Inspect slab | Outside: Acme's engineer (Acme pays) | Sign-off sheet | WO 1 |
| 3 | Disconnect power | Client | Tracked only | - |
| 4 | Rig and move | Ours: 4 riggers, rigging cert | Skates, rollers, crane rental, lift plan | WO 2, WO 3 |
| 5 | Set, level, anchor | Ours: 2 riggers | Shims, anchor bolts to buy, sign-off sheet | WO 4 |

Change order CO-1: mold found, adds "Mold removal" (outside) and "Rebuild wall" (ours).

## Who owns what

| Module | Gets |
| --- | --- |
| foundation | Permission list (fixed; an unknown name is an error); shop default per role; per-person on/off override; one question for every module: `foundation_caller_can(permission)`. Shop settings: time tracking on/off, see costs default |
| people | Person page: Permissions tab (role defaults shown, admin flips switches). Invite person, change role, turn off, send again (review topic 4) |
| money | Quotes and quote lines (set price, T&M rate, or grouped lines); quote approval; change orders; deposit; progress and final invoices; how each outside cost is billed (at cost, markup, customer pays); quoted versus actual |
| jobs | Work orders under a job: type (ours, outside, client), status, planned dates, waits-for, vendor and its cost, documents (instructions, drawings, sign-off sheets); time per person per work order when tracking is on. **Permits** on a job, tied to the work orders that need them: kind, issued by, number, cost, status (needed, applied, approved), valid dates, document |
| scheduling | A supervisor and crew per work order; the certification check moves to the work order, across the crew, as a warning; viewers who aren't assigned |
| inventory | Parts held and used per work order, pulled and returned by the people assigned (with the parts switch); a simple "to buy" list per work order (requested, ordered, received). Full purchase orders later |
| customers (owner to confirm) | **Vendors**, their own table (not mixed with customers): name, kind (contractor, supplier, rental, engineer), contacts, address, account number, payment terms, notes, active; Work orders, vendor quotes, parts orders and vendor bills point to a vendor |
| ai | Suggest techs per work order; Ask reads the new views |
| shell | Tablet packet per work order, routes, menus, seed (the example above), known-answer steps |

## Warn, never block, for planning (Derek, 2026-12-19)

Permits not approved or expired, vendor quotes past their date, parts still to buy, a work order
started before the one it waits for: the app **warns, never blocks**. "Never block or people will
just tick the box to keep things moving then it is lost. Warnings just remind people." Warnings
show on the work order, the job and the schedule until they are cleared.

## Certifications warn too (Derek, 2026-12-19)

Each work order has a **supervisor** (runs it, takes it out on the tablet, signs it off; needs
no certifications) and a **crew**. It states the certifications and licences it needs, checked
**across the crew**: the app warns only when **nobody on the crew** holds a needed one (or every
holder's has expired), and it **warns and does not block** ("the work order should state what
certs and licenses are required but not blocked"). The warning shows on the work order, the
schedule and the tablet, and the record keeps who scheduled whom. **This changes a Phase 1
rule:** today scheduling refuses a person without the certification, and many tests check that.
On approval, those tests change to "warns" with `[test-change]` notes, and CLAUDE.md's second
"worst bug" is reworded.

## Rules that never become switches (these still block)

1. The client wall. Many shops (our clients) share one database; no shop ever sees another
   shop's data. Customers and vendors are records, not users, and don't sign in.
2. Only an admin flips switches; every change is logged with who and when. AI may propose, a
   person approves.
## Build order (each slice: spec approved by Derek, then build, full test, merge)

| Slice | What | Why this order |
| --- | --- | --- |
| 5.1 | Roles and switches: foundation's permission list and `caller_can`; people's Permissions tab and invite screens; then each module swaps "is office?" for "can do X?", one module per commit | Everything after asks "can this person do X?" |
| 5.2 | Work orders: every existing job gets one work order holding its person, parts and time, so today's flow keeps passing; then several people per work order, and required certifications and licences per work order (warn, not block) | The core change; tested hardest, alone |
| 5.3 | Field: tablet takes out a work order, not a job; time per person if tracking is on; parts per work order | Builds on 5.2 |
| 5.4 | Outside and client work orders, vendors, permits, documents, waits-for, warnings | Planning on top of work orders |
| 5.5 | Quotes (one line, T&M, full) -> job with draft work orders; change orders | Needs work orders to fill |
| 5.6 | Billing: deposit, progress, final minus billed, outside cost choice, quoted versus actual | Needs quotes and work orders |
| 5.7 | "To buy" list per work order | Smallest, last |

The known-answer test grows with each slice: quote, approve, job with work orders, deposit,
progress, final. Its expected numbers change with a note saying why, as the rules require.

## Data that already exists

Add-only, as always. No table or column is dropped. Existing jobs get one work order each, so
the 365 seed jobs, every existing test and the invoice numbers stay the same. Scheduling's
"one person per job" rule is replaced by a new per-work-order table. The old table stays, read
only.

## Small points, with the overseer's suggested answers (OK or change)

| # | Point | Suggested |
| --- | --- | --- |
| 1 | Who can view a work order besides the people on it | Office and admin always; a "See all work orders" switch for others |
| 2 | Techs seeing names on other work orders of the same job | Names only, no phone or email |
| 3 | Quote valid for N days | A "good until" date on our quotes and vendor quotes, blank allowed; warns when passed (Derek: yes, time period) |
| 4 | Who approves a quote before it goes out | A "Approve quotes" switch; a shop setting lets a solo owner skip the second person |
| 5 | Invites past the plan's people limit | Refuse, with a plain sentence |
| 6 | Turning off a person with scheduled work | Allowed; their work orders show as problems (today's behaviour) |
| 7 | Holdback | Later |
| 8 | Failed inspection and overrides | Later ("let's not go that deep") |
| 9 | Tasks as a checklist inside a work order | Later |

## One question for Derek before specs are written

Which module looks after the Vendors table? Suggested: `customers`, because it already handles
company names, addresses, contacts and imports. The table stays separate from Customers.

## Other kinds of business (Derek, 2026-12-19)

One core, with features each business turns off. No separate module versions per industry, "as long as it is not a compromise for the user". So every Phase 5 spec says what disappears when its feature is off: no empty tabs, greyed buttons or steps to skip. Slice 5.5 adds the shop setting "Quotes required" (on by default; off for a salon or cleaner, where the price comes from a price list or is typed in). Starter packs (Rigging, Cleaning, Salon) come later.
