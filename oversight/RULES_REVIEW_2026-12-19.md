# Rules review for Derek, 2026-12-19

Proposals only. Nothing here is built, and no code, SPEC or test changed. Written 2026-12-18 on
Fable 5.2 from the code and docs on main `368d7c9`. Marks: **[confirmed]** I read the line named;
**[inference]** my reasoning, treat it as a question.

## One-page summary

| # | Topic | Today | Recommended | Size | When |
| --- | --- | --- | --- | --- | --- |
| 1 | More than one person on a job | One person per job, fixed in the database | Keep one certified **lead** who signs off; add **helpers** who need no certification. Tasks per job come later | Medium (scheduling, jobs, tablet) | Phase 5, slice 3 |
| 2 | Techs pulling their own parts | Office puts parts on a job. A tech on a tablet can already add and use any part | Let a tech put parts on, and take them off, **their own jobs** | Small (inventory, one Job page piece) | Phase 5, slice 4 |
| 3 | Techs doing quotes | Not built at all | Quotes in `money`. A person with the quoting duty writes it; a person with the billing duty approves before the customer sees it | Large (new feature, own spec) | After topic 5; its own slice |
| 4 | Users and how to set them up | The database part works. There is no screen | Screens on People: Invite, Change role, Turn off, Send again; and check the plan's people limit | Small to medium (people, foundation, shell) | Phase 5, slice 1 |
| 5 | Several roles, cross-training | One role each: admin, office or tech | Keep the three roles; add **duties** a person can hold on top (any mix, with an end date for holiday cover), and a warning when only one person holds a duty | Large (foundation first, then every module) | Phase 5, slices 1 and 2 |

**Suggested order:** 4 and 5 first (they share the Person page, and 2 and 3 need duties), then 1,
then 2, then 3 with its own spec. This would go ahead of the add-ons now listed as Phase 5
(`docs/PLAN.md:16`), so the plan needs your OK to change.

**The two worst bugs, in short:** none of the recommended options changes the client wall. The
risk is all in bug 2 (work let through). Topic 5 touches every permission check, so it carries
the most risk and gets the most tests. Topic 1 keeps the certification check exactly where it is.

**Questions for you:** 23 in all, listed under each topic. The five that shape everything else:

1. Is one certified lead per job, who signs the job off, right for most of your jobs?
2. Is the list of duties in topic 5 the right list?
3. Should "Office" stay as a shortcut that means every office duty?
4. Does a tech give the customer a quoted price on the spot, or does the office send it later?
5. May the roles and users work go ahead of manuals, stations and manufacturing?

---

## 1. More than one person on a job

**Today**

- A job has exactly one person. The table allows one row per job: `constraint assignments_one_per_job unique (job_id)` (`modules/scheduling/db/migrations/20261207400000_scheduling_phase1.sql:48`) [confirmed]. It was a Phase 1 choice (`modules/scheduling/SPEC.md:22`, `docs/DECISIONS.md:39`); "several people on one job: later" (`modules/scheduling/SPEC.md:39`, `modules/jobs/SPEC.md:207`) [confirmed].
- That one person must hold every certification the job type needs, on the work day (`modules/scheduling/SPEC.md:69-70`); the check reads the job's single assignment (`20261207400000_scheduling_phase1.sql:217`) [confirmed].
- Only that person can take the job out on a tablet (`modules/jobs/db/migrations/20261211050000_jobs_parts.sql:55-57`), and a check-in from anyone else is refused (`modules/jobs/db/migrations/20261212201500_jobs_day_limit.sql:163`) [confirmed].
- Mark done: only the person assigned, an admin or the office (`20261212201500_jobs_day_limit.sql:63-71`); the job records one `done_by` (`:114`) [confirmed].
- Time entries already carry a person (`job_time_entries.user_id`, `modules/jobs/SPEC.md:216`), and the 24-hours-a-day limit is per person (`modules/jobs/MODULE.md:113`) [confirmed]. So time for more than one person fits the tables already [inference].
- Invoices take labour from one number on the job, `jobs.labour_minutes` (`modules/money/MODULE.md:33`) [confirmed]. Suggest techs proposes one person per job (`docs/DEPENDENCIES.md:163`) [confirmed].

**Options**

| | A. Lead plus helpers | B. The crew covers the certifications together | C. Tasks on a job |
| --- | --- | --- | --- |
| In plain words | The job keeps its one certified person, now called the lead. The office can add helpers. A helper needs no certification. Only the lead takes the job out and signs it off | Several people on the job; each needed certification must be held by at least one of them | A job is a list of tasks. Each task says what certification it needs and who does it. Each task is signed off by its own person |
| What changes | New table `assignment_helpers` (scheduling). `assignments` and its check stay as they are. Schedule form: "Add helper". My schedule and My jobs show helpers their jobs. The lead's tablet records time per person. Tests: helper must be active; helper can't take out, check in or mark done | A new people-per-job table; the check rewritten to look across the crew; who may take out and sign off must be decided again. Jobs, scheduling, tablet, Suggest techs | New task tables in jobs; job types become task lists; the check moves from the job to the task; packet, check-in, Mark done, invoices (labour per task), Suggest techs and the known-answer test all change |
| Risk | Low. The gate does not move: a job still can't be scheduled, taken out or marked done without a certified lead. The software can't see whose hands did the work; the lead's sign-off is the record | Medium to high. The job passes when anyone on it is certified, but nothing records that the certified person did the certified part. That is the "wrong OK" we fear | High while it is built: the check itself is rebuilt. Best match to "tasks are different" once done |
| Size | Medium | Large | Very large: a phase of its own |

**Recommendation: A now, C later as its own phase.** A gives you crews soon without touching the
certification gate. It also sets up C: a helper row can later point at a task. I would skip B:
it loosens the gate and still doesn't model tasks.

**Questions**

1. Is one certified lead per job, who signs the job off, right for most of your jobs?
2. Do some jobs need two different certifications held by two different people?
3. Should the lead enter everyone's time on their tablet, or should each helper enter their own?
4. May a helper be on two jobs on the same day?
5. Should a helper see the whole job (notes, photos, parts), the same as the lead?

## 2. Techs pulling their own parts

**Today**

- The spec says the office puts parts on a job (`modules/inventory/SPEC.md:12`), and "Only the office can change stock." (`modules/inventory/SPEC.md:74`; `modules/inventory/db/migrations/20261209500000_inventory_phase3.sql:442`) [confirmed]. Put on, take off and record used online all pass through that office check (`:517`, `:550`, `:587`) [confirmed].
- But on a tablet a tech can already pick any part from the shop's list and mark it used (`modules/jobs/ui/TabletParts.tsx:19`, `:89`). At check-in it is taken from stock, even below zero, and flagged "Count this part" (`modules/inventory/SPEC.md:163-167`; the automatic put-on is at `20261209500000_inventory_phase3.sql:792`) [confirmed].
- So a tech can use parts after the fact on a tablet, but can't reserve parts before leaving, can't return them, and can't do either online [inference from the lines above].
- Receiving and counting stock are office only (`docs/DEPENDENCIES.md:53`) [confirmed]. With "Techs can see part prices" off, a tech gets no prices at all (`docs/DECISIONS.md:56`) [confirmed].
- You decided permissions follow who is signed in, with no extra AI-only block on stock moves (`docs/DECISIONS.md:101`) [confirmed].

**Options**

| | A. Leave it | B. Techs pull for their own jobs | C. Only people with a Parts duty |
| --- | --- | --- | --- |
| In plain words | The tablet's "Add part" is the way techs pull parts | A tech assigned to a job (lead or helper) can put parts on it and return them, online and before going out. Never more than is on the shelf | Pulling parts is a duty (topic 5). A tech pulls only if the admin gave them that duty |
| What changes | Nothing | Inventory's office check gains "or assigned to this job" for put on, return and record used. The Job page's Parts tab shows the buttons to that tech. Tests both ways: own job allowed, someone else's job refused, Other Shop refused | The same, but the check asks for the duty. Needs topic 5 first |
| Risk | Stock is only right after check-in; two techs can each plan on the last seal kit | Shrinkage, not a safety risk: every move is kept with who made it and can't be edited. Prices stay hidden by the switch | Same as B, with tighter control |
| Size | None | Small | Small, after topic 5 |

**Recommendation: B**, and receiving and counting move under topic 5's duties. B is small, matches
how a five-person shop works, and every move is on record.

**Questions**

1. May a tech pull parts for a job they are not on?
2. Online, the office can't put on more than the shelf holds, but the tablet can go below zero. Keep both rules for techs?
3. Should a tech be able to receive stock and count stock, or only people given that duty?
4. Do your techs carry stock in a truck? (Truck stock is "later" in the spec, `modules/inventory/SPEC.md:38`.)

## 3. Techs doing quotes

**Today**

- Quotes are not built. Money's spec lists "quotes and estimates" as not in scope (`modules/money/SPEC.md:37`); the plan gives them to `money` (`docs/DEPENDENCIES.md:18`) [confirmed]. A search of every migration and screen finds no quote table or screen [confirmed].
- Everything in money is office only; a tech sees no rows (`modules/money/MODULE.md:18-19`) and has no Money menu item (`docs/DECISIONS.md:54`) [confirmed].
- Money's own rule: agents may draft quotes; a person approves before anything is sent (`modules/money/CLAUDE.md`, module rules) [confirmed].
- So a tech quoting runs into two walls we built on purpose: techs see no money, and (by default) no part prices [inference].

**Options**

| | A. Tech asks, office prices | B. Tech prices, office approves | C. Tech quotes on the spot |
| --- | --- | --- | --- |
| In plain words | The tech lists the work, parts and hours with no prices. The office turns it into a priced quote and sends it | A tech with the quoting duty builds the priced quote. A person with the billing duty approves it before the customer sees it | The tech builds it and hands it over. No second person |
| What changes | New `money_quotes` and `money_quote_lines`; statuses requested, draft, approved, accepted, declined; an accepted quote makes a job and later feeds the invoice. Screens: tablet "Quote request", office Quotes list and Quote page | A's tables, plus the quoting tech sees sale prices and the labour rate on the quote screen only (never cost). Needs topic 5's duties | B without the approval step |
| Risk | Lowest. Techs still see no money. Slower for the customer | A price leak to techs you didn't mean to show prices to; held back by the duty. Two people see every quote | A wrong price promised to a customer with nobody checking. Breaks today's "office only" money rule most |
| Size | Large | Large, a little more than A | Large |

**Recommendation: build A's tables with B's rule, and make "a second person approves" a switch
per business that starts on.** A solo shop turns it off; a bigger shop keeps the check. It needs
duties (topic 5) first, and it is a whole new feature, so it gets its own spec and slice. Tax,
rounding and "a person approves" follow the invoice rules already in place.

**Questions**

1. Does a tech give the customer a price on the spot, or does the office send it later?
2. May a quoting tech see sale prices? (Cost stays hidden either way.)
3. Is a quote written before any job exists, during a job when extra work is found, or both?
4. When the customer says yes, should the quote become a job by itself?
5. Does a quote need an end date ("good for 30 days")?

## 4. Users and how to set them up

**Today**

- The database part is built and tested. An admin's invite goes through the `invite-user` function: it makes the sign-in, sends the email and adds the person, all or nothing, into the admin's own business only (`modules/foundation/MODULE.md:85-102`) [confirmed].
- Only an admin changes a role or turns a person off; the last admin can't be removed (`modules/foundation/SPEC.md:200-201`; `modules/foundation/db/migrations/20261201120000_client_wall.sql:321`) [confirmed]. A turned-off person can't sign in or read (`modules/foundation/SPEC.md:207`) [confirmed].
- There is no screen for any of it. No file in `apps/web/src` or any module's `ui/` calls `invite-user` or writes `users` (search, no matches) [confirmed]; the invite screen is still "planned" (`docs/DEPENDENCIES.md:122`; `modules/people/SPEC.md:39-40`) [confirmed]. Today people are added only from our side.
- Nothing checks the plan's people limit when someone is added (`modules/foundation/MODULE.md:309`); the limits exist as data (`20261201120000_client_wall.sql:36`) [confirmed].
- A sign-in email can be changed only by our side (`modules/foundation/SPEC.md:203-204`) [confirmed].
- A scheduled job whose person is turned off shows as a problem and can't be marked done (`modules/scheduling/SPEC.md:72`, `:77`) [confirmed].

**Options**

| | A. Screens on what exists | B. A plus the plan limit and a setup step | C. B plus import from a file |
| --- | --- | --- | --- |
| In plain words | On People: "Invite person" (name, email, role). On a Person page: Change role, Turn off, Turn back on, Send invite again. Admin only | The same, and the app refuses an invite past the plan's limit with a plain sentence, and the Setup list gets an optional "Your people" step | The same, and an admin can load a list of people from a spreadsheet |
| What changes | People's screens call foundation's function and rules (like the Menu tab does). Foundation: a "send again" path. Shell: Playwright and images | Foundation: a limit check in the invite path, with tests at the limit and one over | An import with preview, all or nothing |
| Risk | Low: the rules are already in the database and tested. One new thing to decide: what happens to a turned-off person's scheduled and out jobs | Low. A shop that grows is stopped until we move its plan | More ways to invite the wrong address in bulk |
| Size | Small to medium | Medium | Medium to large |

**Recommendation: B, built together with topic 5** so the invite form and Person page are made
once with duties on them. C can wait; a shop of 5 or 10 doesn't need it.

**Questions**

1. Who may invite people and turn them off: admins only, or the office too?
2. When someone with scheduled jobs is turned off, should the app refuse until the jobs are moved, or allow it and show the jobs as problems (today's behaviour)?
3. Past the plan's limit, should the app refuse the invite, or allow it and tell us?
4. Does a turned-off person count toward the plan's limit?
5. Should an admin be able to fix a mistyped email, or does that stay with us?

## 5. A person holding several roles, and cross-training

**Today**

- Each person has one role in one column (`modules/foundation/db/migrations/20261201120000_client_wall.sql:99`), from a list of three: owner (shown as Admin), office, tech (`:26-29`) [confirmed].
- In the database, every module asks foundation one question, "is this person office?" or "admin?" (`modules/foundation/db/migrations/20261212150000_caller_is_office.sql:23`, `:39`; `docs/DEPENDENCIES.md:100`) [confirmed]. So "office" today means everything: customers, jobs, the schedule, stock, invoices and certifications [inference from each module's rules].
- A few checks still look at the role directly: the menu defaults (`modules/foundation/db/migrations/20261212100000_person_menu.sql:276-277`) and inventory's "is a tech" price check (`modules/inventory/db/migrations/20261212160100_inventory_office_check.sql:53`) [confirmed].
- The screens read the role themselves in about 14 places to show or hide buttons, for example `apps/web/src/App.tsx:78`, `modules/jobs/ui/data.ts:52`, `modules/money/ui/data.ts:94`, `modules/inventory/ui/data.ts:27`, `modules/scheduling/ui/data.ts:24`, `modules/people/ui/peopleRules.ts:271`, `modules/ai/ui/rules.ts:161` [confirmed]. Money's doc says this is display only and the database decides (`modules/money/MODULE.md:126`) [confirmed]; I take the others to work the same way [inference].
- The menu per person is tidiness, not access (`modules/foundation/SPEC.md:365-367`) [confirmed].
- Purchasing does not exist yet: purchase orders and suppliers are "not in" inventory's spec (`modules/inventory/SPEC.md:37`). Receiving exists, office only (`modules/inventory/SPEC.md:94`) [confirmed].

**Options**

| | A. Keep three roles | B. Duties on top of the role | C. Shops build their own roles |
| --- | --- | --- | --- |
| In plain words | To let a tech buy and receive, make them "office". They then get everything the office has | Admin, office and tech stay. An admin can also give any person named duties: scheduling, parts (put on, count), receiving, purchasing, billing, quoting, customers, jobs, certifications. Any mix. A duty can have an end date | Each shop makes up its own roles from tick boxes |
| What changes | Nothing | Foundation: new table `person_duties` (person, duty, from day, until day) and one new question, `foundation_caller_can(duty)`: yes for an admin, yes for office (so nothing changes for today's people), yes for anyone holding that duty today. Each module then swaps its "is office?" for "can do X?", one module per commit, as with B7. Screens ask the same question through one shared helper in place of the 14 role checks. Person page: a Duties tab. People list and Home: "Only Priya can do billing." | Everything in B, plus a role editor, and every rule tested against any mix of ticks |
| Risk | The tech who covers purchasing also sees every invoice and can change the schedule | Each swapped check is a chance for a wrong OK. Held back by: refuse by default, a fixed duty list (an unknown name is an error), a test both ways per duty per module, and the overseer's check that no module keeps a private list. Duties never stand in for certifications. One person holding buying, receiving and billing can do all three unseen | The most ways to let work through by a wrong tick; hard for us to support |
| Size | None | Large but step by step | Very large |

**Recommendation: B.** It is what you described ("a user with roles"), it leaves today's people
and all their tests unchanged, and it follows the path B7 already proved. Cross-training comes
with it:

- **Any duty on more than one person:** yes, that is the point.
- **Holiday cover:** a duty with an end date stops by itself, checked against the shop's own date.
- **A warning when only one person holds a duty:** shown to admins on People and Home. A warning, not a block.
- Only an admin gives duties; a person, not an agent; every change is in the audit log.

Read access needs a rule per duty. My proposal: billing sees invoices; quoting and billing see
sale prices; nothing else changes what a tech can read. The purchasing duty has nothing to guard
until purchase orders are built, which would be a later slice.

**Questions**

1. Is this the right list of duties: scheduling, parts, receiving, purchasing, billing, quoting, customers, jobs, certifications?
2. Should "Office" stay as a shortcut that means every office duty?
3. Should a tech with the billing duty see all invoices and prices?
4. If the same person buys, receives and pays, should the app just warn the admin, or block it?

---

## Added by the overseer, 2026-12-19: techs and other people's names

**Today:** under audit C3 (2026-12-12, "own only"), a tech can read only their own person record, so on the Jobs list and a job page a tech sees "Someone else" for any job assigned to another person (jobs pass-3 fix). Office and admin see names. [confirmed: DECISIONS 2026-12-12 and 2026-12-19]

**Question for Derek:** should a tech see who is on other jobs (name only, no email or phone)? It matters more if topic 1 (crews) goes ahead, since helpers need to see their lead.

---

## Talk with Derek, 2026-12-19: jobs, work orders, quotes

Derek's answers, in his words where given. This replaces the review's topic 1 recommendation
("lead plus helpers"): it can't handle several trades on one job.

**A job is made of work orders.** One job can have plumbers, millwrights and electricians, each on
their own work order. Derek's shop example: riggers moving a large machine; the floor is too thin,
so a concrete company cuts, digs out and pours a new slab; an engineer or the customer's rep may
check and sign off.

**The flow:** quote, approved by the customer; the job moves forward; work order breakdown. Each
work order may need any of these, not always all: purchasing, inventory, documents, employees,
outside resources.

**Work orders:**
- Our own (our people, certification checked), outside contractor, or client (work the customer does).
- Contractors and customers do **not** sign in. The office tracks their work orders for cost and planning (dates, status, their quote and bill, documents).
- Documents on a work order: instructions, drawings, sign-off sheets.
- Inspections can be work orders too, by our side or theirs.
- Outside cost on the invoice: **the office picks each time** (at cost, with a markup, or the customer pays directly).
- Failed inspections and overrides: "let's not go that deep" yet.

**Quotes:** rough, not a full work order breakdown. Built from rough labour hours, outside quotes,
material cost and permit costs. These shape the work orders after approval. Written by the
estimator, owner, sales, or in a small shop even a tech, so quoting is a **duty**, not a role.

**Seeing costs:** a shop default **with a per-person override** (Derek, 2026-12-19). This replaces
the one shop-wide "Techs can see part prices" switch.

**Not decided yet:** the duty list, where work orders sit in the plan, and the Phase 5 order.
**Roles and permissions (Derek, 2026-12-19):** keep basic roles (admin, office, tech), each with
default permissions. The admin gets a per-person switch to turn each permission on or off. This is
the same pattern as seeing costs, and replaces the review's "duties" idea. The overseer's
proposed limits: a switch never overrides certification; the client wall is never a switch; only
an admin flips switches, and each change goes in the audit log.
**End dates on switches: no** (Derek, 2026-12-19). That goes too far for now. Temporary or
scheduled changes can come later as automation, perhaps AI proposing them for an admin to
approve. "Let's just get the right layout and automation can come after."
**Sample walked through** (quote Q-2031, job 1050, five work orders: concrete, engineer
inspection, client disconnect, rig and move, set and anchor). Derek's answers to the overseer's
questions (2026-12-19):
1. A job can start without a quote (small service calls).
2. Change orders: yes, added to the same job. Derek's example: walls torn out, mold found, mold removers called in.
3. Progressive payments: undecided. Overseer to explain how billing usually works.
4. Work order breakdown: a permission (switch). It may be the estimator, each tech, or the secretary (in roofing, for example).
**Billing (Derek, 2026-12-19): deposit plus progress billing** in the first version. The
overseer's suggestion, not yet confirmed: the office picks the style per job, one invoice by
default; the final invoice subtracts what has already been billed; holdback is left for later.
Change orders: each has its own rough price and customer approval, adds work orders, and the job
total is the quote plus approved change orders.
**Change (Derek, 2026-12-19): every job has a quote, but a quote can be one line** (for example
"Price: $10,000"). This replaces answer 1 above ("a job can start without a quote"). Why: so
quoted versus actual always works. **The deposit can be zero.**
**Service calls (Derek, 2026-12-19):** the same model as any job, just smaller (a one-line quote,
one work order, one invoice). Not a separate system. **A quote may be time and materials with an
hourly rate** instead of a set price.
**Smaller points (Derek, 2026-12-19):**
1. Work orders are assigned to people, and can be viewed by more people than those assigned.
2. Each person logs their own time **if time tracking is turned on**.
3. Parts: work orders are assigned to persons; the people assigned pull and return the parts.
4. **No warning** when one person buys, receives and pays. Ordering and paying are separate (a purchaser may order while someone else pays, or may hold a company card or PayPal).
**Vendors (Derek, 2026-12-19):** "vendor" is the right word. Vendors get their own table, not
mixed with customers. Work orders, vendor quotes, parts orders and vendor bills point to a vendor.
Contractor paperwork with an expiry date (insurance, safety certificate): **always warn, never
block**. Quotes can have a time period: vendor quotes and our own quotes carry a "good until"
date, and the app warns when it has passed. Still open: which module owns the Vendors table.
**Change (Derek, 2026-12-19):** drop contractor paperwork tracking. "I am not sure it is our issue and that seems like a very special case." Not in Phase 5. A note on the vendor covers it.

**Permits (Derek, 2026-12-19):** "Permits need to be tracked I think." Overseer's draft: a permit belongs to a job and can be tied to the work orders that need it. It records what kind, who issues it, its number, cost, status (needed, applied, approved), the dates it's valid, and the permit document. Open: warn or block when a work order's permit isn't approved.

**Permits warn, never block (Derek, 2026-12-19):** "Never block or people will just tick the box to keep things moving then it is lost. Warnings just remind people." Overseer's reading: this is the rule for planning items (permits, vendor quote dates, missing parts, waits-for). Certification on our own work orders and the client wall stay blocks; they are the product's two worst bugs (CLAUDE.md).

**Certifications warn, never block (Derek, 2026-12-19):** "the work order should state what certs and licenses are required but not blocked." His example: in Canada a forklift ticket can be out of date for about two years before it becomes a real issue. This changes the scheduling rule from Phase 1 (only a certified person can be scheduled or sign off) and the wording of the second "worst bug" in CLAUDE.md. Both change only when Derek approves the proposal.
**Client wall:** Derek asked what it means. "Client" in this project is a shop that pays to use HorseBenchSuite, not his customers. Many shops share one database, and the wall stops one shop seeing another's data. Customers and vendors aren't users. Idea for later: let customers or vendors see a calendar or upload a quote.
**Supervisor and crew (Derek, 2026-12-19):** a work order can have a supervisor who runs it, takes it out on the tablet and signs it off, and needs no certifications. Example: a supervisor with no tickets runs a crew of 20. Required certifications are checked across the crew. The app **warns only when nobody on the crew holds a needed certification**.

---

## Derek's answers to the questions still open, 2026-12-21 (rules-review session)

Nine questions were still open after the 2026-12-19 talk (topic 4's five, and four left over).
Nothing changes in code or SPEC until the Phase 5 proposal is approved.

1. **Who may invite people and turn them off: admins only** (Derek, 2026-12-21: "admin"). A shop can have more than one admin today (`docs/DECISIONS.md:36`; `invite-user` takes the role `owner`, `modules/foundation/MODULE.md:88`; the only limit is at least one active admin, `modules/foundation/SPEC.md:201`) [confirmed].
2. **Turning off a person who still has work scheduled: allow it and warn** (Derek, 2026-12-21: "allow it and warn"). The app does not refuse; the jobs that person was on show a warning.
3. **Inviting past the plan's people limit: let it through and tell us** (Derek, 2026-12-21: "let it through and tell us"). The invite is not refused; our side is told so we can follow up on the plan. How we are told (backoffice) is still to be designed.
4. **A turned-off person does not count toward the plan's limit** (Derek, 2026-12-21: "no, only people who can sign in count"). Their history stays.
5. **A wrong sign-in email: the admin fixes it before the invite is accepted; after that, only our side** (Derek, 2026-12-21: "admin fixes it before the invite is accepted, then us"). Before: the admin cancels the invite and sends a new one to the right address. After the person has signed in, the 2026-12-02 rule stays (`modules/foundation/SPEC.md:203-204`).
6. **One person on two work orders the same day: yes, warn only when the times overlap** (Derek, 2026-12-21: "yes, warn only when the times overlap"). The 24-hours-a-day limit on logged time per person is unchanged (`modules/jobs/MODULE.md:113`).
7. **More parts than the shelf holds: let it through and flag "Count this part", everywhere** (Derek, 2026-12-21: "let it through and flag Count this part"). One rule for the office and the tablet. This changes today's online rule, which refuses with "Only 2 of SK-220 are in Shop." (`modules/inventory/SPEC.md:76`); the tablet already works this way (`modules/inventory/SPEC.md:83`). A rule change: it goes in the Phase 5 proposal, with inventory's SPEC and its `stock.sql` test changed only on Derek's approval.
8. **Truck stock: yes, a truck is just another stock location** (Derek, 2026-12-21: "yes, a truck is just another stock location"). No separate feature. Stock is already kept by location (`modules/inventory/SPEC.md:21`); the new piece is moving stock from one location to another, which isn't built (the move kinds are receive, count, allocate, use, return: `modules/inventory/SPEC.md:49`) [confirmed].
9. **A tech sees the names of people on other jobs: yes, names only** (Derek, 2026-12-21: "yes, names only"). Never email or phone; certifications and time entries stay own-only. This loosens audit C3 (2026-12-12, "own only") for the name alone, so it is a rule change: it goes in the Phase 5 proposal, and foundation's `own_only.sql` and the "Someone else" screens change only on Derek's approval.

**All nine are answered.** Two of them change rules that are built and tested today (7 and 9), and 3 needs a way to tell our side; each belongs in the Phase 5 proposal before any SPEC or test changes.
