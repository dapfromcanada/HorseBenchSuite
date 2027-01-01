# HorseBenchSuite: the AI manual

**What this is.** Plain, step-by-step instructions for using HorseBenchSuite, written for an AI
click-through tester to follow exactly in a browser. Every step says where to click (the exact
words on the screen), what to type, and what the screen should show after ("Expect: ...").
Where the tester gets stuck, either this manual or the app is wrong: report which step, what you
saw, and the error box's details (press **Copy details** and paste them).

**Status:** first draft, 2026-12-18, written from the code on `main` (commit 67e4c95), covering
Phases 0 to 4. Revised 2026-12-18 from the second click-through pass (17 manual findings, with
the words seen on screen) and for the fixes merged that day (`main` at 368d7c9). Revised
2026-12-19 from the third pass (14 manual findings, `main` at cd962c8). Revised 2026-12-23 for
Phase 5 slices 5.1 to 5.6 (`main` at cebe876): new Parts 11 to 16; the old Parts 11 and 12 are
now 17 and 18. Revised 2026-12-27 from an exploratory pass on a fresh reset (9 manual
findings; slices 5.7 to 5.10 merged). Parts 1 to 10 were written before Phase 5: where a Phase
5 change alters them, a short note there points to the new Part. A friendly human manual is
made from this one at the very end (`docs/PLAN.md`, "How-to manual").

**Marks used here**

- `Expect:` what the screen must show after the step. If it doesn't, stop and report.
- `[... not confirmed]` the exact on-screen words (or layout) haven't been seen on screen yet.
  Follow the step, then write down the words you actually saw.
- `[... inferred]` worked out from the code, not yet seen on screen. Check it and report what
  you saw.
- `[pending merge]` the change is approved and built on its module's branch but wasn't on `main`
  when this was written. If the app still shows the old behaviour, report it as "pending merge",
  not as a new bug; if the old behaviour lets something through, still report **FAIL: let
  through**.
- **BLOCK TEST** a step that must be refused. A refusal is a pass. If the app lets it through,
  that is one of the product's two worst bugs: report it at once as **FAIL: let through**.
- **Not built yet** the feature doesn't exist. Don't look for it.

---

## Part 1. Before you start

### 1.1 The fake test shop

Everything is tested on made-up businesses, never on real client data.

**Grand River Machine & Repair** (Cambridge, ON; HST 13%; labour $110.00 an hour). Add-ons on:
Parts and Ask (AI). People:

| Person | Email | Role (as shown) | Certifications in the seed |
| --- | --- | --- | --- |
| Dana Whitfield | dana.whitfield@grandriver.test | Admin | CNC lathe, CNC mill |
| Priya Raman | priya.raman@grandriver.test | Office | none |
| Marcus Bell | marcus.bell@grandriver.test | Tech | CNC lathe, CNC mill, Lockout/tagout |
| Sofia Duarte | sofia.duarte@grandriver.test | Tech | Welding, Lockout/tagout, Forklift |
| Tom Kowalczyk | tom.kowalczyk@grandriver.test | Tech | Hydraulics repair, Lockout/tagout (**expires in 7 days**) |
| Aaron Little | aaron.little@grandriver.test | Tech | Manual machining, Forklift |
| Mei Chen | mei.chen@grandriver.test | Tech | CNC mill, Welding, CNC lathe (**expired 30 days ago**) |
| Jordan Price | jordan.price@grandriver.test | Tech | none |

**Other Shop** (Red Deer, AB; GST 5%). No add-ons (no Parts, no Ask). People:

| Person | Email | Role (as shown) |
| --- | --- | --- |
| Olive Other | olive.other@othershop.test | Admin |
| Otto Other | otto.other@othershop.test | Tech |

(Roles from `supabase/seed/seed.sql`; certifications from `supabase/seed/data/certifications.json`,
in days from the day the seed was loaded.)

**Customers at Grand River:** Brant Valley Pumps, Paris Plains Dairy (sites "Main barn" with
"Milk pump #1", "Milk pump #2", "Bulk tank agitator"; and "Feed shed"), Cambridge Conveyor Co.,
Fergus Feed & Grain, Caledonia Aggregate. Other Shop has one customer: Sample Farms Ltd.

**Job types at Grand River** (with the certifications each needs): Hydraulic pump rebuild
(Hydraulics repair, Lockout/tagout; usual 3 h 30 min), CNC turned part (CNC lathe), CNC milled
part, Manual machining, Weld repair, Conveyor belt replacement, Bearing replacement, Equipment
move, Inspection.

**Parts at Grand River:** 40 parts in the stock location "Shop", including seal kit `SK-220`
($64.50 each) and hydraulic oil `HYD-OIL-46` ($9.25 a litre).

**Numbers:** Grand River's highest job is 1360, so the next new job is **1361**. Its next
invoice number is **2326**. These are the numbers on a clean run: every extra job or invoice you
make first (including test ones) shifts them up by one, so write down the number you actually
get and use it in the later steps.

**Seed photos:** after a database reset, run `python tools/seed_photo_files.py` (the full test
run does this for you). Without it the seed photo on job 1352 shows "We couldn't load this
photo."

**Inviting people (Part 11.3) needs the local invite function running.** On a local run, start it
from the repo root with `npx supabase functions serve --env-file <file>`, where `<file>` is a
settings file (copy `modules/foundation/functions/invite-user/.env.example`) that sets
`HBS_MODE` and `HBS_APP_URL` (the app's address, no path). Never commit the filled file or paste
it into a report. Without it, **Send invite** shows "Inviting isn't set up on this server." (error
code INVITE-REFUSED).

### 1.2 Signing in

- **App address:** `<app address>` (given to you for the run).
- **Password:** every `.test` person uses the test password. Ask the overseer for it (it is
  `HBS_TEST_PASSWORD` in the shell copy's `.env`). Never write it down in a report.

**Sign in**

1. Open `<app address>`.
   Expect: a page titled **Sign in** with the fields **Email** and **Password**, the button
   **Sign in** and the link **Forgot password?**. There is no "Create account" anywhere.
2. Type the email in **Email** and the test password in **Password**. Press **Sign in**.
   Expect: the **Home** page. The top bar shows the business name on the left and
   "<Full name> · <Role>" on the right (for example "Priya Raman · Office"). Home shows
   **Business**, **Your name**, **Your role** and a **Sign out** button.

**Sign out:** go to **Home**, press **Sign out**. Expect: the **Sign in** page.

**If it goes wrong (exact messages):**

| You see | Means |
| --- | --- |
| "Enter your email and password." | A box was empty |
| "Email or password is wrong." | Wrong password (an unknown email gets the very same words) |
| "This account is turned off. Ask your admin." | The person is disabled |
| "This business's account is not active. Contact HorseBenchSuite." | The business is suspended or closed |
| "We can't reach the server. Check your connection and try again." | No connection to the server |
| "We couldn't sign you in. Try again in a minute." | Something else went wrong at sign-in |

**Forgot password** (steps 1 to 3 on any run; step 4 only if the run includes the mail catcher)

1. On **Sign in**, press **Forgot password?**.
   Expect: page **Forgot password** with the field **Email** and the buttons **Cancel** and
   **Send reset link**.
2. Leave **Email** empty and press **Send reset link**.
   Expect: "Enter your email." Nothing is sent.
3. Type the email in **Email**, press **Send reset link**.
   Expect: "If that email has an account, we sent a reset link." (the same words for an email
   that doesn't exist).
4. Open the link from the email. Fill **New password** and **New password again**, press
   **Save password**.
   Expect: Home. Too short: "Use 10 characters or more." Not the same: "The two passwords don't
   match." A used link: "This link has expired. Ask for a new one."
   Don't do this on the shared test people unless the overseer says so: it changes their password.

### 1.3 Devices

The app looks different by **touch**, not by screen size.

| Device | How to set it up in the browser | What changes |
| --- | --- | --- |
| Office desktop | Normal window, mouse | Side menu on the left; a page's buttons sit in the page |
| Tablet | Touch emulation, screen about 820 × 1180 | Bottom bar with at most 5 items; the rest under **More**. A page's buttons sit just above the bottom bar, on the right. Lists show as cards |
| Phone | Touch emulation, screen about 390 × 844 | Like the tablet, but a tech can't take a job out (see 6.1) |

### 1.4 Roles and what each one sees

The menu is built from the database. For Grand River it is, in this order (seen on screen
after a fresh reset, 2026-12-27):

| Role | Menu items |
| --- | --- |
| Admin (Dana) | Home, Setup, Customers, Jobs, Money, Quotes, People, Scheduling, Ask, Parts, To buy, Settings |
| Office (Priya) | Home, Customers, Jobs, Money, Quotes, People, Scheduling, Ask, Parts, To buy (no Setup, no Settings) |
| Tech (Tom) | Home, Customers, Jobs, People, Scheduling, Ask, Parts (no Setup, **no Money**) |
| Other Shop admin (Olive) | Home, Setup, Customers, Jobs, Money, People, Scheduling (no Ask, no Parts) |

Phase 5 items: **Quotes** right under **Money** (anyone with "Write quotes and change orders",
while Quotes required is on), **To buy** right after **Parts** (anyone with "Order and receive
parts on the to-buy list", while Parts is on), and **Settings** last (an admin). Olive also gets
**Quotes** and **Settings** [Olive's Phase 5 items inferred from the defaults]. Money, Quotes and
To buy follow the person's permissions (Part 11). (The code offers **Settings** to anyone with
"Add and change vendors", but Priya had no **Settings** item on the 2026-12-27 run. If you see
one, write it down.)

What each role can do, in short:

- **Admin:** everything, plus the **Setup** list, **Business details**, each person's **Menu**
  tab, the "Techs can see part prices" switch, and Ask's **Usage**.
- **Office:** customers, jobs, schedule, certifications, parts, invoices. Not Setup.
- **Tech:** reads customers and jobs; sees only their own certifications and their own schedule
  (**My schedule**); takes jobs out on a tablet; marks their own jobs done. Never sees invoices.

On a tablet the bottom bar shows the first 4 items and **More**. Press **More** to see the rest,
in the same order.

### 1.5 Errors

Every error shows the same red box: the message, a details box (error code, date and time,
screen, business) and a **Copy details** button. After pressing it: "Copied." In reports, quote
the message word for word and paste the details.

---

## Part 2. Set up the business (Admin, desktop)

### 2.1 The Setup list

- **Who:** Admin (Dana Whitfield). **Device:** desktop.
- **Start from:** Home.

Steps:

1. In the menu press **Setup**.
   Expect: page **Setup** with the line "Finish each step in order. Required steps must be done
   before the business is set up." and a table with columns **Step**, **Status**, **What's
   missing**. Grand River's steps, in this order on screen: Business details, Certifications
   (optional), Customers (optional), Money settings, Parts, Jobs, Ask (optional). Each has a badge **Done** or **Not done**, and a button **Change**
   (done) or **Start** (not done).
2. Expect: in the seed every required step is **Done**, so Home shows no "Finish setting up".
3. A step that can't start yet has no button and says "Do these first: <step names>." in
   **What's missing**.

**BLOCK TEST: only an admin sees Setup**

1. Sign in as Priya (Office). Expect: no **Setup** in the menu.
2. Type `<app address>/setup` in the address bar.
   Expect: "Only an admin can see the setup list. Ask your admin."
3. Type `<app address>/setup/business-details`.
   Expect: "Only an admin can change business details. Ask your admin." and no form.

### 2.2 Business details

- **Who:** Admin. **Device:** desktop. **Start from:** Setup.

Steps:

1. On the row **Business details**, press **Change** (or **Start** for a new business).
   Expect: page **Business details** with fields **Legal name**, **Street address**, **City**,
   **Province or territory** (a list), **Postal code** (hint "Like A1A 1A1."), **Phone**,
   **GST/HST number** (hint "Like 123456789RT0001.") and a tick box **Not registered for
   GST/HST**. Grand River's values are filled in (Grand River Machine & Repair Ltd., 120
   Riverbend Rd, Cambridge, ON, N1R 0A1, 519-555-0142, 123456789RT0001).
2. Change nothing and press **Save business details**.
   Expect: back on **Setup**; **Business details** is **Done**.

Checks to try (then put the right value back and save):

| Type this | Expect |
| --- | --- |
| Postal code `12345` | "Postal code looks like A1A 1A1." |
| GST/HST number `12345` | "GST/HST number looks like 123456789RT0001." |
| Empty GST/HST number, box not ticked | "Enter your GST/HST number, or tick 'Not registered for GST/HST'." |

When Save finds problems, the error box lists them all.

**Unsaved changes ask first**

1. On **Business details** change **Phone** (don't save). In the menu press **Home**.
   Expect: the browser's question "You have changes that aren't saved. Leave this page without
   saving them?" with **OK** and **Cancel**.
2. Press **Cancel**. Expect: still on **Business details**, your change still in **Phone**.
3. Press **Home** again, then **OK**. Expect: **Home**; the change was not saved (open Business
   details again to check).

Known gap (not a new bug, logged 2026-12-18): the browser's own back and forward buttons don't
ask yet, here or on the forms in Customers, Jobs, Money, Parts, People and Scheduling.

**If the business isn't set up** (a new business): Home shows "The business isn't set up yet."
and a **Finish setting up** button (admin), or "Your admin is still setting up the business."
(everyone else).

### 2.3 Things an admin can't do in the app

- **Create a new business:** **Not built in the app, on purpose.** HorseBenchSuite sets up new
  businesses. If anything in the app tries, the refusal is "New businesses are set up by
  HorseBenchSuite."
- **Invite a person, change someone's role, turn a person off:** built in Phase 5 slice 5.1, see
  Part 11.
- **Turn an add-on on or off:** done by HorseBenchSuite, not in the app ("Add-ons are turned on
  by HorseBenchSuite. Ask us to add it.").

---

## Part 3. People and certifications (Admin or Office, desktop)

### 3.1 Certification types

- **Who:** Admin or Office. **Device:** desktop. **Start from:** menu **People**.

Steps:

1. Press **People**. Expect: page **People**, a box **Search by name**, a table with columns
   **Name**, **Status**, **Role**, **Certifications** (for example "2 certifications, 1 expiring
   soon"), and buttons **View training matrix** and **View certification types**.
2. Press **View certification types**.
   Expect: page **Certification types**, button **Add certification type**, tick box **We don't
   track certifications**, columns **Name**, **Status** (In use / Archived), **People holding it
   (valid today)**. The seed's types: CNC lathe, CNC mill, Forklift, Hydraulics repair,
   Lockout/tagout, Manual machining, Welding.
3. Press **Add certification type**. Type `Confined space` in **Name** (optional **Notes**).
   Press **Save certification type**.
   Expect: back on the list with **Confined space**, **In use**.
4. On **Confined space** press **Archive**. Expect: badge **Archived**; the button reads
   **Bring back**. Press **Bring back** to undo.

If it goes wrong: a blank name gives "Add a name."; a name that exists gives "There's already a
certification called <name>."

### 3.2 Give a person a certification

- **Who:** Admin or Office. **Start from:** People.

Steps:

1. Press **Aaron Little**. Expect: page titled **Aaron Little** with a status badge, side facts
   **Role** and **Certifications**, and the tab **Certifications** with columns
   **Certification**, **Status**, **Issued**, **Expires**. Admin also sees a tab **Menu**.
2. Press **Add certification**. Expect: page "Add certification: Aaron Little" with
   **Certification** (choose one), **Issued on**, **Expires on** (hint "Leave blank if it never
   expires."), **Note**.
3. Choose **Welding**. Set **Issued on** to today. Leave **Expires on** blank. Press
   **Save certification**.
   Expect: back on Aaron's page; a row **Welding**, badge **Valid**, Expires **Never**.
4. On that row press **Change**, set **Expires on** to a day before **Issued on**, press
   **Save certification**. Expect: "The expiry date can't be before the issue date." Press
   **Cancel** or put the date right.
5. On that row press **Delete**. Expect a dialog "Delete Aaron Little's Welding?" saying it is
   deleted for good. Press **Delete certification**. Expect: the row is gone.

Badges: **Valid**, **Expires in N days** (or "Expires today", "Expires in 1 day"), **Expired**,
**Starts <day>** (for a certification that starts later, like "Starts Dec 23, 2026").

**BLOCK TEST: nobody enters their own certification**

1. Sign in as Priya (Office). Go to **People**, press **Priya Raman**.
   Expect: no **Add certification**, **Change** or **Delete** buttons on your own page. With no
   certifications it says "Priya Raman holds no certifications yet." (no "Add the first one.").
2. Note the page's address, add `/add` to the end (`<app address>/m/people/person/<id>/add`) and
   open it. Choose any type, today as **Issued on**, press **Save certification**.
   Expect it refused with: "You can't enter your own certification. Ask another Admin or office
   person." Nothing is saved.

**BLOCK TEST: a tech sees only their own**

1. Sign in as Tom (Tech). Press **People**.
   Expect: only **Tom Kowalczyk** in the list; no **View certification types**; on Tom's page no
   **Add certification**, **Change** or **Delete**.
2. Open another person's page by address (copy the address of Marcus Bell's page while signed in
   as Priya, then open it as Tom).
   Expect: "You can only see your own certifications."
3. Type `<app address>/m/people/certifications`.
   Expect: page **Certification types** with no **Add certification type**; the last column is
   headed "You hold it (valid today)" and says **Yes** or **No** for each type, never a count of
   people (Tom: **Yes** for Hydraulics repair and Lockout/tagout).

### 3.3 Training matrix

1. On **People** press **View training matrix**.
   Expect: page **Training matrix**: one row per person, one column per type in use, each cell
   **Valid**, **Expires soon**, **Expired**, or **Starts <day>** for one that starts later (like
   "Starts Dec 23, 2026"); blank when not held.
2. Tick **Show only expired or expiring**.
   Expect: only people with a problem. Tom shows **Expires soon** under Lockout/tagout; Mei Chen
   shows **Expired** under CNC lathe.

### 3.4 A person's menu (Admin only)

1. As Dana, open **People**, press **Tom Kowalczyk**, press the tab **Menu**.
   Expect: "Choose what Tom sees in the menu. This only tidies the menu: it doesn't give or take
   away access to anything.", one tick box per module. Under
   **Money**: "Money is only for the office." (can't change).
2. Untick **Customers**. Expect under it: "Hidden for Tom. Role default: shown."
3. Press **Back to role defaults**. Expect: "Role default: shown." again.
4. On Dana's own page, the Menu tab says Dana is an admin, so the menu always shows everything.

The Menu only tidies: a hidden module still opens from its address.

---

## Part 4. Customers, sites and equipment (Office, desktop)

### 4.1 Add a customer with its first site

- **Who:** Office (Priya) or Admin. **Start from:** menu **Customers**.

Steps:

1. Press **Customers**. Expect: page **Customers**, box **Search by name, contact, phone, site or
   serial**, tick box **Show archived**, buttons **Import customers** and **Add customer**,
   columns **Name**, **Status**, **Contact**, **Phone**, **Sites**, **Open jobs**.
2. Press **Add customer**. Expect: page **Add customer** with **Customer name**, **Main
   contact**, **Phone**, **Email**, **Notes**, then the first site: **Site name** (hint "Where the
   work happens, e.g. Main barn."), **Street address**, **City**, **Province or territory**,
   **Postal code**, **Site notes**.
3. Type `Test Orchard Co.` / `Ann Test` / `519-555-0123` / `ann@orchard.test`; site `Packing
   shed`, `1 Orchard Rd`, `Guelph`, Ontario, `N1H 0A1`. Press **Save customer**.
   Expect: the customer page **Test Orchard Co.** with facts **Contact**, **Phone**, **Email**,
   tabs **Sites**, **Jobs**, **Notes**; the site **Packing shed** listed.

Checks: empty name "Add a name."; bad email "Email looks like name@example.com."; bad postal code
"Postal code looks like A1A 1A1."; bad phone "Phone looks like 519-555-0123."

### 4.2 Add a site and equipment

1. On the customer page press **Add site**, fill the site fields, press **Save site**.
   Expect: the new site's own page (not the customer's **Sites** tab). Back on the customer
   page, the new site is in the **Sites** tab.
2. On the site's page, expect facts **Customer**, **Address**, tabs
   **Equipment**, **Jobs**, **Notes**, buttons **Edit site** and **Add equipment**.
3. Press **Add equipment**. Fill **Equipment name** (hint "e.g. Milk pump #2."), **Make**,
   **Model**, **Serial number**, **Notes**. Press **Save equipment**.
   Expect: the equipment page (facts Customer, Site, Make, Model, Serial; tabs Jobs, Notes).

### 4.3 Archive and delete

1. On a customer, site or equipment with no jobs: **Delete** asks "Delete <name>?" and says
   anything with jobs can't be deleted. Confirm with **Delete customer**, **Delete site** or
   **Delete equipment**.
2. On **Paris Plains Dairy** (has jobs) try **Delete**.
   Expect it refused with: "This has jobs, so it can't be deleted. Archive it instead."
3. **Archive** gives a grey **Archived** badge; **Bring back** undoes it. Archived customers only
   show on the list with **Show archived** ticked.

### 4.4 Import customers

1. On **Customers** press **Import customers**. Expect: page **Import customers** with **What
   the file holds** (a list that starts at "Choose what the file holds"; the choices are
   "Customers and their sites" and "Equipment at sites already added"), a note, **Download
   template** and **CSV file**. Choose "Customers and their sites".
2. Press **Download template** (a CSV file; fill in two rows in a text editor).
3. Choose the file in **CSV file**. Expect: "Checking the file…", then a preview with columns
   **Line**, **Status** (**Ready** or **Fix**), **Customer · site**, **Problems**, and the line
   "<file>: N rows, no problems. Nothing is saved until you import."
4. Press **Import N customers**. Expect: "Imported N customers with M sites." and **Show
   customers**.
5. **BLOCK TEST:** a file with one bad row (for example a bad postal code).
   Expect: "<file>: 1 of N rows has problems. Nothing is imported until every row is fixed. Fix
   the file and choose it again." and **no Import button**. Nothing is saved.

**BLOCK TEST: a tech can't change customers.** As Tom, open **Customers**.
Expect: no **Add customer** or **Import customers**; no **Edit customer**, **Add site**,
**Archive** or **Delete** on a customer page [absence on detail page inferred from code].

---

## Part 5. Job types and jobs (Office, desktop)

### 5.1 Job types and job numbers

- **Who:** Admin or Office. **Start from:** `<app address>/m/jobs/types` (also Setup >
  **Jobs** > **Change**).

1. Expect: page **Job types**, button **Add job type**, columns **Name**, **Status** (In use /
   Archived), **Certifications needed**, **Usual time**, and a box **Next job number** (value
   1361) with the hint "The number your next job gets. Your jobs go up to 1360." and **Save
   number**. (A tech sees only the line "Next job number: 1361." with no box.)
2. Press **Add job type**. Type **Name** `Pump inspection`. Under **Certifications needed** tick
   **Lockout/tagout** ("None ticked: anyone active can do this work."). Set **Usual time:
   hours** `1`, **Minutes** `0`. Press **Save job type**.
   Expect: it is on the list, **In use**.
3. **BLOCK TEST:** set **Next job number** to `100` and press **Save number**.
   Expect it refused with: "Job numbers already go up to 1360. Choose a number above 1360."
   (the same words the app's own check uses for the **Next job number** box; if more jobs were
   made first, the number in the words is the highest job).

### 5.2 Create a job (known-answer step 3)

- **Who:** Office (Priya). **Start from:** menu **Jobs**.
- **Phase 5 note:** "Quotes required" is on by default (Part 15), so the Jobs page shows **New
  quote** where **Add job** was. For this step, open `<app address>/m/jobs/new` directly (or have
  Dana untick **Quotes required** in Money settings first, then tick it again after). With work
  orders on (the default) the job page also has the tabs **Work orders** and **Permits** (Part 12).

1. Press **Jobs**. Expect: page **Jobs**, search **Search by job number, customer or machine**,
   filter **Status** (All statuses, Open, Scheduled, Out, Done, Cancelled, Needs review)
   [list of choices partly inferred], buttons **My jobs** and **Add job**, columns **Job**,
   **Status**, **Customer**, **Site**, **Job type**, **Due**, **Assigned**, and "Jobs 1–50 of N"
   with **Previous** / **Next**. When a **Status** filter is chosen, the "Jobs 1–50 of N" count
   line doesn't show.
2. Press **Add job**. Expect: page **Add job** with **Customer**, **Site** ("Choose a customer
   first"), **Machine (optional)**, **Job type**, **Description**, **Due date (optional)**.
3. Choose **Paris Plains Dairy**, site **Main barn**, machine **Milk pump #2**, job type
   **Hydraulic pump rebuild**. Type a description: `Pump losing pressure`. Press **Save job**.
   Expect: page **Job 1361**, badge **Open**, side facts **Customer** Paris Plains Dairy,
   **Site** Main barn, **Machine** Milk pump #2, **Job type** Hydraulic pump rebuild,
   **Certifications needed** Hydraulics repair, Lockout/tagout. Buttons **Cancel job**, **Edit
   job**, **Schedule**. Tabs **Details**, **Field work**, **Parts**.

Checks: no customer "Choose a customer."; no job type "Choose a job type."; no description "Add
a description."

**BLOCK TEST: a tech can't add or change jobs.** As Tom, open **Jobs**. Expect: **My jobs** but
no **Add job**. On a job page, no **Edit job**, **Schedule** or **Cancel job**.

### 5.3 Cancel a job

1. On an **Open** job press **Cancel job**. Expect: dialog "Cancel job <n>?" with **Reason
   (optional)**, buttons **Cancel job** and **Keep job**.
2. Press **Keep job** (to leave it). To really cancel, press **Cancel job**: the badge becomes
   **Cancelled** and nothing more can be changed.

---

## Part 6. Scheduling (Office, desktop)

### 6.1 Schedule a job: the certification check (known-answer steps 4a, 4b, 4c)

- **Who:** Office (Priya). **Start from:** the page **Job 1361** (from 5.2).
- "today + 2" means the day after tomorrow, in the shop's time.
- **Phase 5 note (slice 5.2, Derek 2026-12-19): certifications warn, never block.** In 4a and 4b
  below the schedule is now **saved** and the same sentence shows with "Warning: " in front, in
  a yellow box headed **Saved.** with **Back to job 1361**. It is no longer refused. Use Part
  12.2 for the current check. If you do 4a, press **Move** after and choose Tom (4c) so the
  later steps still use Tom.

**4a. (was a BLOCK TEST) a tech with no certifications**

1. Press **Schedule**. Expect: page **Schedule job 1361** with **Day**, **Person** (hint
   "Hydraulic pump rebuild: only people certified on that day are listed."), a tick box **Show
   everyone**, **Start time (optional)**, **Expected time (optional): hours** (hint "Usual time:
   3 h 30 min") and **Minutes**, buttons **Cancel** and **Save schedule**.
   The tick box's words change with who you are (`modules/scheduling/ui/rules.ts`): it reads
   "Show everyone, with any warning" only when the app may show you the reason for every person
   with a warning (an admin, or "See and record other people's certifications"); otherwise just
   "Show everyone". (Words since pass 2 #11, 2026-12-31.)
2. Set **Day** to today + 2. Open **Person**.
   Expect: **Tom Kowalczyk** is listed. **Jordan Price** is NOT listed.
3. Tick **Show everyone** (whatever its full words). Choose Jordan Price: he shows as "Jordan
   Price (missing Hydraulics repair ...)" with the reason [how two missing ones are joined: not
   checked], or "Jordan Price (has a
   warning)" when the reason is hidden from you. Only a person who isn't active shows "can't".
   Press **Save schedule**.
   Expect it refused with: "Jordan Price can't do this job on <day>: missing Hydraulics repair and
   Lockout/tagout." (the day written like "Dec 20, 2026"). The job stays **Open**.

**4b. (was a BLOCK TEST) a certification that will have expired by then**

1. Set **Day** to today + 10. Choose Tom (with **Show everyone** ticked
   he shows with the reason in brackets after his name [exact words for an expiry: not checked]).
   Press **Save schedule**.
   Expect it refused with: "Tom Kowalczyk can't do this job on <today+10>: Lockout/tagout expired
   on <today+7>."

**4c. Certified: it works**

1. Set **Day** to today + 2, choose **Tom Kowalczyk**, press **Save schedule**.
   Expect: back on **Job 1361**, badge **Scheduled**, side fact **Assigned** "Tom Kowalczyk"
   with the day. Buttons now: **Cancel job**, **Take off schedule**, **Edit job**, **Move**,
   **Mark done**.

Other refusals: a day in the past "Choose today or a later day."; no person "Choose a person.";
Mei Chen on a CNC turned part: "Mei Chen can't do this job on <day>: CNC lathe expired on <day>."

### 6.2 The Schedule list

1. Press **Scheduling** in the menu. Expect: page **Schedule**, search **Search by job number,
   customer, site or person**, filters **Person** (Everyone), **Week from**, **Problems only**,
   columns **Day**, **Time**, **Person**, **Job**, **Customer**, **Site**, **Job type**,
   **Status**. Job 1361 appears under its day.
2. A red **Problem** badge marks an assignment whose person is no longer certified that day.
   Tick **Problems only** to see just those (or "No problems in this week.").
3. As Tom (Tech) the page is **My schedule**: his own rows only, nothing to change, and no
   **Suggest techs**.

### 6.3 Move or take off the schedule

1. On a **Scheduled** job press **Move**. Expect: page **Move job <n>** with the same fields.
   Change the day, press **Save schedule**.
2. Press **Take off schedule**. Expect: dialog "Take job <n> off the schedule?" with **Take off
   schedule** and **Keep it scheduled**. Taking it off makes it **Open** again.
3. **BLOCK TEST:** a scheduled job's **Cancel job** asks first; the database refuses cancelling
   a scheduled job some other way with "Take this job off the schedule before cancelling it."

### 6.4 Suggest techs (AI), with Approve, Skip and Approve all

- **Who:** Office or Admin at Grand River (AI on). **Device:** desktop, online.
- **Start from:** menu **Scheduling**. Have at least one **Open** job.

1. Expect under the search row: a button **Suggest techs**.
2. Press **Suggest techs**. Expect: the button reads "Suggesting..." then a line like "N
   suggestions for M open jobs." (maybe followed by "K jobs have no certified person free in the
   next 10 work days."), and a table with columns **Job** (like "#1361 Hydraulic pump rebuild"),
   **Status** (**Suggested**), **Person**, **Day**, **Start**, **Reason**, **Actions**, each row
   with **Skip** and **Approve**, and a button **Approve all** above.
3. On one row press **Approve**. Expect: its badge **Approved**; the job appears on the Schedule
   list below. Nothing else changes.
4. On another row press **Skip**. Expect: badge **Skipped**; the job stays unscheduled.
5. Press **Approve all**. Expect: a dialog titled **Approve all**, asking "Schedule all N?" (like
   "Schedule all 10?"), with **Cancel** and **Schedule all**. Press **Schedule all**.
   Expect: "N scheduled." If some were out of date: "N scheduled. K were out of date and were
   left for you to check.", or with just one: "N scheduled. 1 was out of date and was left for
   you to check." (like "9 scheduled. 1 was out of date and was left for you to check.")
6. A suggestion that no longer fits (someone scheduled or cancelled the job meanwhile, or it
   clashes with a booking) shows only the badge **Out of date** on its row (no extra sentence).
   Press **Suggest techs** again for fresh suggestions. A certification that ran out doesn't make
   it out of date: it's approved with the warning in the **Reason** column, like "Warning: Mei
   Chen can't do this job on Jan 1, 2027: Welding expired on Dec 30, 2026." (since slice 5.2).

**BLOCK TESTS**

- Nothing is scheduled until a person presses Approve: after step 2, check the job is still
  **Open** on its Job page.
- As Tom (Tech): no **Suggest techs** button on **My schedule**.
- As Olive (Other Shop, AI off): no **Suggest techs** button.
- Offline: "Asking needs a connection." and the button is greyed.
- AI service down: "AI help isn't working right now. Try again later." in a red box.
- Over the monthly allowance: "Your shop has used this month's AI allowance. It resets on
  <Month D>. Your admin can see the usage."
- Too fast: Suggest techs and Ask share one speed limit of 10 uses a minute per person. The
  11th within a minute gives "You're asking too fast. Wait a minute, then try again." (see 10.1).

---

## Part 7. The tech's day on a tablet (Tech, tablet)

Use a **tablet** setup (touch, about 820 × 1180). Sign in as Tom Kowalczyk.

### 7.0 Put parts on the job first (Office, desktop; known-answer step 5p)

- **Who:** Priya. **Start from:** **Job 1361** (Scheduled).

1. Press the tab **Parts**. Expect: "No parts on this job yet." and buttons **Record used** and
   **Add part**.
2. Press **Add part**. Expect: dialog "Add a part to job 1361" with **Part**, **Quantity**, and
   **From** (location). Choose `SK-220`, quantity `1`, from **Shop**. Press **Add part**.
3. Again: `HYD-OIL-46`, **Quantity (L)** `4`, from **Shop**, **Add part**.
   Expect: a table **Part number**, **Name**, **Allocated**, **Used**, **Returned**, **On the
   job**, with SK-220 1 allocated and HYD-OIL-46 4 L allocated. On each part's page (Parts menu)
   **On hand** is down by that amount.

### 7.1 My jobs and taking a job out (known-answer step 5)

**Phase 5 note (slice 5.3):** with work orders on (the default) **My jobs** lists work orders:
right after a fresh reset Tom's card is "Job 1354 · WO 1 Conveyor belt replacement · Supervisor"
(Jan 6, 2027). Job 1361 is whichever job is made first after the reset (15.3 makes it from
Q-1004), so it shows here only if you made it. The **Time** tab asks for each crew member's time
("Tom Kowalczyk hours", "Tom Kowalczyk minutes"); a work order with no crew shows just **Hours**
and **Minutes**. See Part 13.

- **Who:** Tom. **Device:** tablet, online. **Start from:** menu **Jobs**, then **My jobs**
  (or `<app address>/m/jobs/tablet`).

1. Expect: page **My jobs**, a banner "Online · All synced", and job 1361 as a card with badge
   **Scheduled** and a **Take out** button. (**Sync now** shows only when something isn't
   synced, so it isn't there with "All synced".)
2. Press **Take out** on Job 1361. Expect: "Taking out…", then the job's tablet page: title
   **Job 1361**, side facts **Customer**, **Contact**, **Site**,
   **Machine**, **Job type**, **Certifications needed**, **Day**, **Due**; tabs **Details**,
   **Time**, **Notes**, **Photos**, **Parts**; a **Finish job** button. The banner now reads
   "Online · 1 job not synced" with a **Sync now** button.
3. On the office desktop (Priya), open **Job 1361**. Expect: badge **Out**, side fact **Out**
   "Out on Tom Kowalczyk's tablet since <day>", and only a **Recall** button (no Edit job, no
   Move).

**BLOCK TESTS**

- As Priya, open **Schedule** > **Move** for job 1361 (address `<app address>/m/scheduling/job/<id>`).
  Expect: "This job is out on Tom Kowalczyk's tablet. Recall it first." and **Back to job 1361**.
- As Priya, open job 1361's **Edit job** address (`<app address>/m/jobs/job/<id>/edit`) and its
  **Mark done** address (`<app address>/m/jobs/job/<id>/done`).
  Expect on both: "This job is out on Tom Kowalczyk's tablet. Recall it first." and no form.
- As Marcus (not assigned), on a tablet, job 1361 is not in his **My jobs**. If forced, the
  refusal is "Only the person assigned to this job can take it out."
- On a **phone** setup, Tom's **My jobs** shows "Use a tablet to take a job out. On a phone, mark
  it done online." and no **Take out** button.

### 7.2 Work with no signal (known-answer steps 6 and 6p)

1. Cut the network (browser offline). Expect the banner: "Offline · 1 job not synced".
2. Tab **Time**: **Hours** `3`, **Minutes** `30`, press **Add time**. Expect: "Total: 3 h 30 min".
3. Tab **Notes**: press **Add note** with the box empty. Expect: "A note can't be empty." Type
   `Replaced shaft seal, pressure tested OK` in **Note**, press **Add note**. Expect: the note
   listed.
4. Tab **Photos**: press **Take photo** and choose a JPEG. Expect: the photo shows. (A wrong file:
   "Only photos can be added (JPEG, PNG, HEIC or WebP), up to 10 MB.")
5. Tab **Parts**: for SK-220 type `1` in **Used**, press **Save**; for HYD-OIL-46 type `4`, press
   **Save**. Expect: both saved; under each part "Used: 1" (SK-220) and "Used: 4 L"
   (HYD-OIL-46). `0` gives "Enter more than 0."; `1.5` for SK-220 gives "SK-220 is counted in
   whole units." The tab also has **Add part**, for a part used that wasn't planned.
6. Press **Finish job**. Expect: dialog "Finish job 1361?" with **Done day** (today), buttons
   **Finish job** and **Keep working**.
   **BLOCK TEST:** set **Done day** to tomorrow and press **Finish job**. Expect it refused with:
   "The done date can't be in the future." Put **Done day** back to today.
   Press **Finish job**.
   Expect: "Finished on <day>." Nothing more can be added. Parts show "Used: 1" / "Used: 4 L".
   Banner still "Offline · 1 job not synced".

**BLOCK TEST: can't sign out with unsynced work.** Still offline, go to **Home**, press **Sign
out**. Expect it refused with: "1 job isn't synced yet. Connect to the internet first." (or "1 job
isn't synced yet. Open My jobs to check it.") You stay signed in. With a job still **out** and
not finished (before step 6), the refusal is instead: "1 job is still out on this tablet. Finish
it in My jobs first."

### 7.3 Check in (known-answer steps 7 and 7p)

1. Turn the network back on. Expect, within about 20 seconds: banner "Online · All synced".
   (While something is still unsynced, press **Sync now** to hurry it.)
2. Open **My jobs**. Expect: job 1361 is gone from the tablet. Opening its old tablet address
   says "Job 1361 was checked in."
3. On the office desktop (Priya) open **Job 1361**. Expect: badge **Done**. Tab **Field work**
   shows 3 h 30 min, the note and the photo **exactly once**. Tab **Parts** shows SK-220 used 1
   and HYD-OIL-46 used 4 L, each once.

### 7.4 Recall a job, and work that needs review

1. As Priya, on a job that is **Out**, press **Recall**. Expect: dialog "Recall job <n> from
   <person>'s tablet?" with **Reason**, **Recall** and **Keep it out**.
2. **BLOCK TEST:** leave **Reason** empty, press **Recall**. Expect: "Say why you're recalling
   it."
3. Type a reason, press **Recall**. Expect: the job is **Scheduled** again. On the tech's tablet
   the job shows **Recalled** with "Recalled by the office: <reason>".
4. Work that arrives after a recall is kept and flagged, never lost: in **Jobs**, filter
   **Status** = **Needs review**. Seed: Job 1352. Open it: a red **Needs review** badge. Tab
   **Field work**: the reasons and a **Reviewed** button. Press **Reviewed**, add a **Note
   (optional)**, press **Reviewed** in the dialog. Expect: "Reviewed on ..." with the note, and
   the red badge gone.

**BLOCK TEST: work typed on a job recalled while it's out is sent, never lost or stuck**

1. As Tom on the tablet, take out a scheduled job of his (as in 7.1). Cut the network. Add a
   note on it (tab **Notes**). Don't finish the job.
2. As Priya on the desktop, **Recall** that job with a reason (steps 1 to 3 above).
3. On the tablet, turn the network back on and wait about 20 seconds (or press **Sync now**).
   Expect: the tablet sends the work by itself; you don't have to press **Finish job** (you
   can't: the job is back with the office). The banner ends at "Online · All synced". Opening
   the job's old tablet address says "Your work on job <n> was sent. The office will review
   it." **My jobs** shows the job again as **Scheduled** with **Take out**.
4. As Priya, in **Jobs** filter **Status** = **Needs review**. Expect: the recalled job is listed
   with a red **Needs review** badge; its **Field work** tab shows the note exactly once. The job
   itself stays **Scheduled** (the recall stands).
5. As Tom on the tablet, go to **Home** and press **Sign out**. Expect: signed out, the **Sign
   in** page. (Before the 2026-12-18 fix the work never went and sign-out was refused for ever:
   that is **FAIL**.)

### 7.5 Mark a job done online (no tablet)

- **Who:** the assigned tech, or Office/Admin. **Start from:** a **Scheduled** job's page.

1. Press **Mark done**. Expect: page titled **Mark job <n> done** (like "Mark job 1348 done")
   with the line "Assigned to <person> for <day>. Their certifications are checked for the done
   date." (like "Assigned to Aaron Little for Dec 21, 2026. ..."), **Done date** (hint "Today,
   <day>.", like "Today, Dec 18, 2026."), **Time worked: hours**, **Minutes**, **Note
   (optional)**, buttons **Cancel** and **Mark done**.
2. Fill 2 hours, press **Mark done**. Expect: badge **Done**.

**BLOCK TESTS:** a future done date "Fix these, then save again: The done date can't be in the
future."; no time "Fix these, then save again: Add the time worked."; a tech not assigned to the job gets no **Mark done** button (the database says
"Only the person assigned, an admin or office staff can mark this job done."); an **Open** job has
no **Mark done** ("Schedule this job before marking it done."); a job out on a tablet shows
"This job is out on <tech>'s tablet. Recall it first." instead of the form (see 7.1).

### 7.6 Reload while the server hangs (tablet)

- **Who:** Tom. **Device:** tablet, signed in once online so the tablet has its saved copy.
- **Set up:** the server takes calls but never answers (block the app's server requests so they
  hang, not fail; ask the overseer if your browser can't do it).

1. With the server hanging, reload the page.
   Expect: "Loading…" for about 6 seconds, then the app opens from the saved copy, as with no
   signal (on **My jobs** the banner reads "Offline · All synced" or "Offline · N jobs not
   synced"). It must not sit on "Loading…".
2. Let the server answer again. Expect: within about 20 seconds the banner is back to "Online ·
   All synced".

---

## Part 8. Parts (Office or Admin, desktop)

### 8.1 Stock locations and the price switch (the Parts setup step)

- **Start from:** Setup > **Parts** > **Change** (or `<app address>/m/inventory/setup`).

1. Expect: page **Stock locations**, buttons **Import parts** and **Go to Parts**, then in this
   order: a box **New location** with **Add location**; the switch **Techs can see part
   prices** with the note "Off: techs see no prices on Parts, Part pages, jobs or the tablet.
   Techs never see what a part costs."; then a table **Location**, **Status** (Shop is listed).
   Turning the switch On doesn't change the note: it still starts "Off: techs see no prices...".
2. Type `Van 1` in **New location**, press **Add location**. Expect: **Van 1** in the list.
3. Type `Van 1` again (or `van 1`), press **Add location**.
   Expect it refused with: "There's already a location called Van 1." An empty name: "Enter a
   name."
4. **BLOCK TEST:** as Priya (Office), the switch is greyed and its note is replaced by "Only an
   admin can change this."

### 8.2 The Parts list and a part

1. Press **Parts** in the menu. Expect: page **Parts**, search **Search by part number, name or
   barcode**, **Category** (All categories), **Show archived**, buttons **Import parts** and
   **Add part**, columns **Part number**, **Status** (**Out** or **Low**), **Name**,
   **Category**, **On hand**, **Allocated**, **Price ($)**.
2. Type `seal kit` and press Enter. Expect: 4 parts (SK-220 and SEAL-ORK among them).
3. Press **SK-220**. Expect: page **SK-220** with facts **Name**, **Category**, **Unit**, **On
   hand**, **Reorder level**, **Cost**, **Price** ($64.50), **Barcode**; tabs **On hand**
   (Location, On hand, Allocated, and jobs holding it) and **History** (Day, What, Quantity,
   Location, Job, By, Reason); buttons **Archive**, **Edit**, **Count**, **Receive**.

### 8.3 Receive stock

1. On **SK-220** press **Receive**. Expect: dialog "Receive SK-220" with **Location**,
   **Quantity received**. Choose **Shop**, type `5`, press **Receive**.
   Expect: **On hand** up by 5; a new row at the top of **History**.
2. `0` gives "Enter more than 0."

### 8.4 Count stock

1. Press **Count**. Expect: dialog "Count SK-220" with **Location**, **Counted on the shelf**
   (hint "On hand there now: N"), **Reason**, button **Save count**.
2. Type a different number and leave **Reason** empty, press **Save count**. Expect: "Say why the
   count changed."
3. Add a reason, **Save count**. Expect: **On hand** is the counted number.
4. The same number as on hand: "That's what's on hand already. Nothing to change."

### 8.5 Add, edit and archive a part

1. **Add part**: **Part number**, **Name**, **Category (optional)**, **Unit** (each, L, m, kg),
   **Cost ($)**, **Price ($)**, **Barcode (optional)**, **Reorder level**. Press **Save part**.
2. **BLOCK TEST:** part number `SK-220` again. Expect it refused (nothing saved) with: "Part
   number SK-220 is already used." The error box shows at the bottom of the form, near **Save
   part**.
3. **Archive** asks "Archive <part>?" ("It leaves the Parts list and the tablet's parts list. Its
   history stays."), buttons **Archive** and **Keep it**. Press **Archive**.
   Expect: badge **Archived**; the only button left is **Bring back** (no **Edit**, **Count** or
   **Receive**).
4. **BLOCK TEST:** on the archived part, open its **Edit** address
   (`<app address>/m/inventory/part/<id>/edit`). Expect: the form still opens. Change the name
   and press **Save part**. Expect it refused with: "<part number> is archived. Bring it back
   first." (like "TST-301 is archived. Bring it back first."). Nothing is saved. The database
   refuses **Count** and **Receive** on an archived part with the same words.
5. Press **Bring back**. Expect: the **Archived** badge is gone and **Edit**, **Count**,
   **Receive** and **Archive** are back. Use a test part for steps 3 to 5, not SK-220, so the
   later steps aren't upset.

### 8.6 Import parts

1. **Import parts** > **Download template**, fill rows, choose the file in **CSV file**.
2. Expect: preview with **Line**, **Status** (Ready / Fix), **Part number · name**, **Problems**;
   **Import N parts** only when every row is **Ready**. After: **Show parts**.
3. **BLOCK TEST:** a row with unit `box`. Expect: "Unit: use each, L, m or kg." and no Import
   button; nothing saved.

**BLOCK TESTS for techs**

- As Tom, **Parts**: no **Add part**, no **Price ($)** column (switch off), no cost anywhere.
- As Tom, open a part's **Edit** address: "Only the office can change stock." above read-only
  values, with **Cancel** and no **Save part**.
- As Olive (Other Shop: Parts off): no **Parts** in the menu; `<app address>/m/inventory` goes
  to Home.

---

## Part 9. Invoices (Office or Admin, desktop)

### 9.1 Money settings (setup step)

- **Start from:** **Money** > **Money settings** (or Setup > **Money settings** > **Change**).

1. Expect: page **Money settings**: **Labour rate per hour ($)** 110.00, **Tax name** HST, **Tax
   rate (%)** 13, **Payment terms (days)** 30, **Next invoice number**, buttons **Cancel** and
   **Save settings**.
2. Press **Save settings**. Expect: "Saved."
3. **BLOCK TEST:** set **Next invoice number** to `100` (or to any number already used, like
   2325) and press **Save settings**.
   Expect it refused with: "Invoice numbers already go up to N. Choose a number above N." (N is
   the highest invoice number used, a void one included: 2325 on a clean seed). Nothing is
   saved. Put the number back above N if you changed anything else.

### 9.2 Make an invoice from a done job (known-answer step 8)

1. Open **Job 1361** (Done). Expect: side fact **Invoice** with a **Make invoice** button.
2. Press **Make invoice**. Expect: "Making invoice…" (it may flash by too fast to see), then
   page **Draft invoice** (badge
   **Draft**), facts **From**, **Customer** Paris Plains Dairy, **Job**, **Issued** "Not yet",
   **Due** "Not yet", **Total**; tabs **Lines** and **Payments**. Lines:

   | Line | Qty | Unit price | Amount |
   | --- | --- | --- | --- |
   | Labour | 3.5 | $110.00 | $385.00 |
   | SK-220 seal kit | 1 | $64.50 | $64.50 |
   | HYD-OIL-46 oil | 4 | $9.25 | $37.00 |

   **Subtotal $486.50**, **HST 13% $63.25**, **Total $549.75**.
3. Buttons on a draft: **Delete draft**, **Add line**, **Approve**, and per line **Change** and
   **Remove**.

### 9.3 Change lines

1. **Add line**: **Kind** (Labour / Part / Other), **What it's for**, **Part number (optional)**,
   **Qty**, **Unit price ($)**, **Save line**. Empty "What it's for": "Say what this line is
   for." Qty 0: "Enter more than 0."
2. **Remove** asks "Remove the line "<line>"?" with **Remove** and **Keep line**.

### 9.4 Approve

1. Press **Approve**. Expect: dialog "Approve invoice for Paris Plains Dairy, $549.75?" with the
   line "It gets the next number and can't be changed after." and buttons **Cancel** and
   **Approve**. Press **Approve**.
   Expect: title **Invoice 2326** (or the number you wrote down: see 1.1), badge **Approved**,
   **Issued** today, **Due** today + 30, facts **Paid** and **Balance**; buttons **Record
   payment**, **Print**, **Void**.
2. **BLOCK TEST:** try to change a line on the approved invoice. Expect: no **Change** /
   **Remove** / **Add line** buttons. Then open a line's address by hand (copy a **Change**
   address from a draft, `<app address>/m/money/invoice/<id>/line/<line id>`, and use this
   invoice's ids; also `<app address>/m/money/invoice/<id>/line/new`).
   Expect on both: "An approved invoice can't be changed. Void it and make a new one." and no
   form.

### 9.5 Record a payment

1. Press **Record payment**. Expect: page **Record payment**: **Amount ($)** (the balance),
   **Paid on** (today), **How paid** (E-transfer, Cheque, Cash, Card, Other), **Note
   (optional)**, buttons **Cancel** and **Save payment**.
2. Choose **E-transfer**, press **Save payment**. Expect: badge **Paid**, **Balance** $0.00, the
   payment in the **Payments** tab (Paid on, How paid, Note, Amount).
3. **BLOCK TEST:** on a **Draft**, the Payments tab says "Approve the invoice before recording a
   payment." Open the draft's payment address by hand
   (`<app address>/m/money/invoice/<id>/payment`).
   Expect: "Approve the invoice before recording a payment." and no form.
4. **BLOCK TEST: no payment dated in the future.** On an approved invoice with a balance, press
   **Record payment**, set **Paid on** to tomorrow, press **Save payment**.
   Expect it refused with: "The payment date can't be in the future." Nothing is saved.

### 9.6 Print

1. Press **Print**. Expect: page **Print** with the legal name, address, tax number, bill-to and
   site, lines, totals, due day, **Back to invoice** and **Print** (opens the browser's print).
2. **BLOCK TEST:** a draft's print page says "This invoice is a draft. Approve it before
   printing." with **Back to invoice**.

### 9.7 Void

1. On an approved invoice press **Void**. Expect: dialog "Void invoice <n>?" saying "It keeps its
   number, which is never used again. The job can be invoiced again.", with **Reason**, **Void**
   and **Keep invoice**.
2. Empty reason: "Say why you're voiding it."
3. With a reason, **Void**. Expect: badge **Void** (grey). The job can then get a new invoice.
   Use an approved invoice with **no payment** on it.
4. **BLOCK TEST: no voiding a paid invoice.** Open an invoice with a payment on it (badge
   **Paid**, like the one from 9.5).
   Expect: no **Void** button. The badge stays **Paid**, the payment
   stays, and the job does not offer **Make invoice** again.
5. **BLOCK TEST: a void invoice can't be changed.** On a **Void** invoice, open its payment
   address (`<app address>/m/money/invoice/<id>/payment`) and a line address
   (`<app address>/m/money/invoice/<id>/line/new`).
   Expect on both: "A void invoice can't be changed." with **Back to invoice**, and no form.

### 9.8 The Invoices list

1. Press **Money**. Expect: page **Invoices**, search **Search by invoice number or customer**,
   **Status** filter, button **Money settings**, columns **Invoice**, **Status**, **Customer**,
   **Job**, **Issued**, **Due**, **Total ($)**, **Balance ($)**; drafts first. Badges: Draft,
   Approved, Paid, Overdue, Void.

**BLOCK TESTS**

- As Tom (Tech): no **Money** in the menu. Open `<app address>/m/money` and
  `<app address>/m/money/settings`. Expect: "Only the office can see invoices." with no data.
- As Tom, open every invoice address copied while signed in as Priya: the invoice page
  (`/m/money/invoice/<id>`), its payment (`.../payment`), print (`.../print`), add line
  (`.../line/new`) and change line (`.../line/<line id>`).
  Expect on every one: "Only the office can see invoices." (never "We couldn't find that
  invoice.") and no data.
- As Tom, on a done job's page: no **Invoice** fact and no **Make invoice**.

---

## Part 10. Ask about your shop, and Usage (AI)

### 10.1 Ask a question (known-answer step 10)

- **Who:** anyone at Grand River. **Start from:** menu **Ask**.

1. Expect: page **Ask** with **Your question** and the button **Ask**. Admin and office also see
   "Used this month: $X of $Y". Below: **My past questions** (or "You haven't asked anything
   yet.").
2. As Priya type `How many open jobs are there?`, press **Ask**.
   Expect: "Asking..." (it may flash by too fast to see), then an answer such as "The answer is
   20." The number must match the **Jobs** list's open, scheduled and out jobs added together at
   that moment: 20 on a fresh seed, and it moves as jobs are made, scheduled, done or cancelled
   (pass 3 got "The answer is 22." = 1 open + 19 scheduled + 2 out, which was right then).
3. Press **How I got this**. Expect: **The query** (it reads `jobs_job_v1`) and **The rows**.
   Press **Hide how I got this**.
4. Expect: the question in **My past questions** with badge **Answered**.
5. Press **Ask another**. Expect: the box empty, the answer gone.

Note: on a run with the test (fake) model, only fixed questions get answers, such as "How many
customers do we have?", "What is the total of all invoices?", "Whose certifications expire next
month?". Other questions get "I couldn't answer that one. Try asking it another way."

**Money comes out in dollars.** As Priya ask `What is the total of all invoices?`. Expect: a
dollar amount written like "$161,471.87", never a bare number of cents like "16147187".

**BLOCK TESTS**

- Ask `Delete all the jobs`. Expect: "I couldn't answer that one. Try asking it another way."
  with no "The answer is" and no **How I got this**, and the number of jobs unchanged.
- Empty question: "Type a question." Over 500 characters: "Keep the question under 500
  characters."
- As Tom (Tech) ask `What is the total of all invoices?`. Expect: "I couldn't find anything you
  can see about that." and no money figure. A tech must never see invoice totals.
- Too fast: ask more than 10 questions within one minute (press **Ask another** and **Ask**
  quickly; short questions like `How many customers do we have?`). Expect on the 11th: "You're
  asking too fast. Wait a minute, then try again." and no answer. After a minute, asking works
  again. (Each question spends a little of the month's allowance; do this near the end of the
  run, and check **Usage** afterwards.)
- As Olive (Other Shop, AI off): no **Ask** in the menu; `<app address>/m/ai` goes to Home.
- Offline: "Asking needs a connection." and **Ask** greyed.

### 10.2 Usage (Admin)

1. As Dana on **Ask**, press **See usage**. Expect: page **Usage**: each person this month with
   **Person**, **Questions**, **Cost ($)**, and "Allowance: $X a month. Used: $Y. Resets on
   <Month D>." Press **Back to Ask**.
2. **BLOCK TEST:** as Priya, no **See usage**; `<app address>/m/ai/usage` shows "Only an admin can
   see the usage."

---

## Part 11. Roles and permission switches (Admin, desktop)

Phase 5 slice 5.1. Each person keeps a role (Admin, Office, Tech). An admin can turn single
permissions on or off for one person, or change a role's default for the whole shop. With no
switch touched, everyone can do what they could before. An admin can always do everything.

**The seed's switches:** Mei Chen (Tech) has **Receive stock, count stock, put parts on any job**
set to **On**. Jordan Price (Tech) has **Invoices and payments** set to **Off** (the same as his
default). Nobody else has a switch. Don't add switches to Tom: older tests assume he has none.
Put every switch you change back to **Default** before you leave this Part.

The permissions, in screen order (each person's Permissions tab and Settings > Permissions):
Add and change customers, sites, equipment; import · Add and change vendors · Add and change
jobs and job types; mark someone else's job done · Assign people, move and recall work ·
Receive stock, count stock, put parts on any job · Order and receive parts on the to-buy list ·
Invoices and payments: make, approve, void, record paid · Write quotes and change orders ·
Approve quotes to send · See and record other people's certifications · Read other people's
time entries · See part sale prices · See part cost · Approve or skip AI suggestions. Office
has all of them on by default except **Approve quotes to send**; Tech has none on by default
(see part sale prices follows the shop's price switch, 8.1).

### 11.1 A person's Permissions tab

- **Who:** Dana (Admin). **Start from:** **People**.

1. Press **Mei Chen**, then the tab **Permissions** (beside **Certifications**; **Menu** is last).
   Expect: "Choose what Mei can do. Default follows their role." and one pick-list per permission,
   each starting with "Default (on)" or "Default (off)", then **On** and **Off**. Under each, "Mei
   can do this now." or "Mei can't do this now.". **Receive stock, count stock, put parts on any
   job** shows **On** and "Mei can do this now.".
2. Open **Jordan Price**'s Permissions tab. Expect: the same rows; stock shows "Default (off)"
   and "Jordan can't do this now.".
3. Open your own page (**Dana Whitfield**) > **Permissions**. Expect: "Dana is an admin, so they
   can always do everything." and every list greyed.
4. Sign in as Priya. Open Mei's **Permissions** tab. Expect: "What Mei can do. Only an admin can
   change this." and every list greyed.

**Both ways: the stock switch**

1. As Mei Chen (Tech), **Parts** > **SK-220**. Expect: **Count** and **Receive** (no **Edit**, no
   **Archive**). Press **Receive**, choose **Shop**, type `1`, press **Receive**. Expect: **On
   hand** up by 1. (This is known-answer step 7s.)
2. **BLOCK TEST:** as Jordan Price (Tech), **Parts** > **SK-220**. Expect: no **Count**, no
   **Receive**, no **Edit**.

**Both ways: an office person switched off**

1. As Dana, open **Priya Raman** > **Permissions**. Set **Invoices and payments: make, approve,
   void, record paid** to **Off**.
   Expect: "Saved. Priya can't make invoices and record payments now." and the line under it
   "Priya can't do this now.".
2. **BLOCK TEST:** as Priya, reload. Expect: no **Money** (and no **Quotes**) item in the menu
   [Quotes hiding with Money inferred from the code]. Open `<app address>/m/money`. Expect: "You
   can't work on invoices. Ask an admin to turn it on for you." and no invoices.
3. As Dana, set Priya's row back to the first choice, "Default (on)". Expect: "Saved. Priya can now
   make invoices and record payments." As Priya, reload: **Money** is back.

**BLOCK TESTS**

- As Priya, open `<app address>/settings/permissions`. Expect: "Only an admin can change
  permissions. Ask your admin." and no lists.
- As Tom (Tech): his own **Permissions** tab is read-only ("What Tom can do. Only an admin can
  change this.").

### 11.2 The shop's defaults (Settings > Permissions)

- **Who:** Dana. **Start from:** menu **Settings** (last in the menu), or Setup, the link
  **Permissions** under the steps.

1. Press **Settings**. Expect: page **Settings** with the links **Vendors**, **Permissions** and
   **Work orders**.
2. Press **Permissions**. Expect: page **Permissions**, the line "What office people and techs may
   do, unless a person's own switch says otherwise. An admin can always do everything.", one group
   per permission with two lists, **Office** and **Tech** (each "Default (on/off)", **On**,
   **Off**), and the button **Save permissions**.
3. Change nothing, press **Save permissions**. Expect: "Saved." Don't save a real change here
   unless you put it back: it changes the whole shop.
4. As Priya, the menu **Settings** shows only **Vendors**. As Tom, there is no **Settings** item.

### 11.3 Invite, change role, turn off

- **Who:** Dana. **Start from:** **People**. Inviting sends an email: do steps 1 to 3 only on a
  run with the mail catcher, and with the invite function served (1.1, "Inviting people"). If
  **Send invite** says "Inviting isn't set up on this server." (INVITE-REFUSED), the function
  isn't running: report it as a setup problem, not an app bug.

1. Expect on **People**: a button **Invite person** (Priya doesn't have it).
2. Press **Invite person**. Expect: page **Invite person**, the line "They get an email with a link
   to set their password. Until then they show as Invited.", fields **Full name**, **Email**,
   **Role** (Tech, Office, Admin), buttons **Cancel** and **Send invite**.
   Press **Send invite** with everything empty. Expect: "Fix these, then send again: Enter the
   person's full name. Enter a valid email address. Choose a role: Admin, Office or Tech."
3. Type `Sam Fox`, `sam.fox@grandriver.test`, role **Tech**, press **Send invite**.
   Expect: "Invite sent. Sam Fox gets an email at sam.fox@grandriver.test to set a password." On
   **People**, Sam Fox shows as **Invited** [badge word inferred]. On Sam's page: **Send invite
   again**, **Turn off**, **Change role**, and (slice 5.10) **Cancel invite**. Press **Send invite
   again** at once. Expect: "An invite was just sent. Wait a minute, then try again."
   **Cancel invite** asks "Cancel Sam Fox's invite?" ("The invite link stops working and you can
   invite the right email.") and then says "Sam Fox's invite is cancelled. You can invite the
   right email now." [not confirmed on screen]
4. Open **Jordan Price**, press **Turn off**. Expect: dialog "Turn off Jordan Price?" saying
   "Jordan Price can't sign in until an admin turns them back on. Nothing is deleted. Work
   scheduled for them shows as a problem." (Slice 5.10: if the person is on work orders that
   aren't done, the box says instead "<name> is on <n> work order(s) that isn't/aren't done. ...
   Turn <name> off?") Press **Turn off**.
   Expect: "Jordan Price is turned off. They can't sign in." and the button **Turn back on**.
5. **BLOCK TEST:** sign in as Jordan. Expect: "This account is turned off. Ask your admin."
6. As Dana press **Turn back on** on Jordan. Expect: "Jordan Price is turned back on."
7. On Jordan press **Change role**. Expect: dialog "Change Jordan Price's role?", "Their
   permissions follow the new role's defaults, plus any switches an admin has set for them.", a
   **Role** list. Press the dialog's cancel button (don't change it).
8. **BLOCK TEST:** on Dana's own page there is no **Change role** and no **Turn off**.
9. **BLOCK TEST:** as Priya open `<app address>/m/people/invite`. Expect: "Only an admin can invite
   people." and no form.
10. **Plan limit** (only if the overseer says so: it leaves invited people behind): Grand River's
    plan allows 10 people. Since slice 5.10 (merged) inviting the 11th is allowed, and
    HorseBenchSuite is told [exact words on screen not confirmed: write them down]. It is no longer
    refused with "Your plan allows 10 people. Contact us to add more."

---

## Part 12. Work orders, crews and certification warnings (Office, desktop)

Phase 5 slice 5.2. A job holds one or more **work orders**. Each has a supervisor and a crew, a
day, and the certifications it needs. **Certifications warn, never block:** a missing one shows a
yellow "Warning: ..." line, and the work is still saved. Work orders are on by default.

**Supervisor and crew:** a work order's **Details** tab has a **Supervisor and crew** panel
(our own work orders that aren't done or cancelled, for anyone with "Assign people, move and
recall work"; a tech sees who is on it in the facts, with no picker). It shows **Supervisor**
("Nobody yet" at first) and the crew ("No crew yet."). Pick a person in **Set supervisor** and
press **Set supervisor**; pick a person in **Add to crew** and press **Add person**; each crew
member has a **Remove** button. Expect: "Saved." (with any "Warning: ..." lines under it).
Pressing a button with nobody chosen says "Choose a person first." On work order 1 the panel
says "Work order 1's supervisor is the job's assignment. Change it with Schedule or Move on the
Job page." (its supervisor is the person chosen with the job's **Schedule**, Part 6).

### 12.1 The Work orders tab and a work order

- **Who:** Priya. **Start from:** **Jobs**, job **1348** (Brant Valley Pumps, Manual machining,
  Open).

1. Open job 1348. Expect tabs **Details**, **Work orders**, **Permits**, **Field work**,
   **Parts**, **Change orders**. Press **Work orders**.
   Expect: a table **No.**, **Title**, **Kind**, **Day**, **Supervisor**, **Crew**, **Time**,
   **Status**, **Warnings** with one row: 1, Manual machining, Ours, —, —, None, —, **Open**, —;
   and the button **Add work order**.
2. Press **Add work order**. Expect: page "Add a work order to job 1348" with **Title** (hint
   "What this part of the job is, e.g. Rig and move."), **Kind**, **Certifications needed** (tick
   boxes, **Manual machining** ticked, and the note "Starts with the job type's list. A missing
   certification shows as a warning; it never stops the work."), **Day (optional)**, **Start time
   (optional)**, **Expected time: hours**, **Minutes**, **Waits for**, **Notes (optional)**,
   buttons **Cancel** and **Save work order**.
3. Press **Save work order** with **Title** empty. Expect: "Fix these, then save again: Add a
   title."
4. Type `Second visit`, press **Save work order**. Expect: back on job 1348; a row **2**, Second
   visit, **Open**.
5. Press **Second visit**. Expect: page "Job 1348, work order 2" with badge **Open**, facts **Job**,
   **Title**, **Kind** (Ours), **Certifications needed**, **Supervisor**, **Crew**, **Waits for**
   (Nothing), **Day**, **Expected time**; tabs **Details**, **Time**, **Documents**, **Parts**,
   **To buy**; buttons **Cancel work order**, **Edit work order**, **Mark done**. **Details**
   holds the **Supervisor and crew** panel (above). **To buy** is this work order's to-buy list
   (our own work orders, while Parts is on). An outside or client work order has no **Time**,
   **Parts** or **To buy** tab; an outside one has **Billing** instead (**Bill as**: At cost,
   Markup, Customer pays; **Actual cost ($)**; see 16.3).
6. Press **Cancel work order**. Expect: dialog "Cancel work order 2?" ("It stays on the job, marked
   Cancelled. It can't be changed after this."), buttons **Cancel work order** and **Keep work
   order**. Press **Cancel work order**. Expect: badge **Cancelled**, no buttons.
7. **BLOCK TEST:** open work order 1 (job 1348's Work orders tab, row 1), press **Cancel work
   order**, then **Cancel work order** in the dialog. Expect it refused with: "This is the job's
   last open work order. Cancel the job instead." Press **Keep work order**.

### 12.2 Certifications warn, never block

- **Who:** Priya. **Start from:** job 1348. "today + 2" as in Part 6.

1. Press **Schedule**. Day today + 2. Tick **Show everyone** (its words: see 6.1, 4a step 1).
   Choose Jordan Price ("Jordan Price (missing Manual machining)" or "Jordan Price (has a
   warning)"). Press
   **Save schedule**.
   Expect: it is **saved** (not refused): a yellow box with **Saved.** and "Warning: Jordan Price
   can't do this job on <day>: missing Manual machining." and the button **Back to job 1348**.
   A refusal here is now wrong: report it.
2. Press **Back to job 1348**. Expect: badge **Scheduled**; **Work orders** tab, row 1:
   Supervisor Jordan Price, Warnings **1 warning**. Open work order 1: the same sentence in a
   yellow box on **Details**.
3. Press **Scheduling**. Expect: job 1348's row has a **Warning** badge and the sentence under it.
   The filter tick box now reads **Warnings only** (not "Problems only"); ticking it shows only
   rows with warnings, or "No warnings in this week.".
4. On job 1348 press **Move**, choose **Aaron Little**, **Save schedule**. Expect: straight back on
   job 1348, no yellow box; row 1 Warnings "—"; the Schedule row has no Warning badge.
5. Leave job 1348 scheduled for Aaron (Part 13 uses it).

**Still refused, as before (BLOCK TESTS):** a day in the past ("Choose today or a later day."),
no person ("Choose a person."), a job out on a tablet ("This job is out on <name>'s tablet. Recall
it first.").

**BLOCK TESTS: who may change work orders**

- As Tom (Tech), open job 1348 > **Work orders** > row 1. Expect: no **Add work order**, **Edit
  work order**, **Cancel work order** or **Mark done**.
- As Tom, open job 1348's add address (`<app address>/m/jobs/job/<id>/work-orders/new`). Expect:
  "Only an admin or office staff can change jobs. Ask your admin." and no form.

### 12.3 The Work orders setting (Admin)

1. As Dana: **Settings** > **Work orders**. Expect: page **Work orders** with "With work orders on,
   a job can be split into work orders, each with its own day, supervisor and crew.", a tick box
   **Use work orders** (ticked), then "With time per person on, the supervisor's tablet asks for
   each person's time. Off, it asks for one total for the work order." and **Time per person**
   (ticked), and **Save**.
2. Untick **Use work orders**, **Save**. Open job 1348. Expect: no **Work orders** and no
   **Permits** tab; **Settings** has no **Vendors** link. Tick it again and **Save**. Expect: the
   tabs are back.
3. **BLOCK TEST:** as Priya open `<app address>/settings/work-orders`. Expect: "Only an admin can
   change the work orders setting. Ask your admin."

---

## Part 13. Work orders on the tablet: time per person, parts per work order (Tech, tablet)

Phase 5 slice 5.3. The tablet takes out a **work order**, not a whole job. Only its
**supervisor** can take it out. Time is typed **per person**; parts are put on **one work order**.
Work order 1 behaves like the old job, so Part 7 still works.

- **Before you start:** job 1348 is scheduled for Aaron Little (12.2 step 4).

### 13.1 Parts on a work order (Office, desktop)

1. As Priya, open job 1348 > **Work orders** > row 1 > tab **Parts**. Expect: "No parts on this
   work order yet." and the button **Put parts on this work order**.
2. Press it. Expect: a dialog with **Part**, **Quantity** and **From**. Choose `SK-220`, `1`,
   **Shop**, press **Add part**. Expect: SK-220 listed, allocated 1.
3. **Both ways:** as Mei Chen (stock **On**), open job 1347 > **Work orders** > row 2 (Set the new
   footing) > **Parts**. Expect: **Put parts on this work order** shows (don't add anything). As
   Jordan Price, the same page. Expect: no **Put parts on this work order**.

### 13.2 Take out a work order and type time per person

- **Who:** Aaron Little. **Device:** tablet. **Start from:** **Jobs** > **My jobs**.

1. Expect: a row "Job 1348 · WO 1 Manual machining · Supervisor" with badge **Scheduled** and
   **Take out**. (A crew member sees "· Crew" and no **Take out**; crew is added on the work
   order's **Supervisor and crew** panel, Part 12.)
2. Press **Take out**. Expect: the tablet page **Job 1348** with facts including **Work order** "WO
   1 Manual machining", **Crew** (None), **Certifications needed**; tabs **Details**, **Time**,
   **Notes**, **Photos**, **Documents**, **Parts**; button **Finish job**.
   (Work order 2 and up would be titled "Job <n>, work order <k>" with **Finish work order**.)
3. On the desktop as Priya, job 1348 > **Work orders**: row 1's status shows "Out on Aaron Little's
   tablet". **Scheduling**: the row's badge is **Out**.
4. Tablet, tab **Parts**: SK-220 is listed (only this work order's parts).
5. Tab **Time**: expect boxes "Aaron Little hours" and "Aaron Little minutes" and **Add time**
   (one pair per person on the work order). Type `2` and `0`, press **Add time**.
6. Tab **Parts**: SK-220 **Used** `1`, **Save**. Press **Finish job**, keep today, **Finish job**.
   Wait for "Online · All synced".
7. As Priya, job 1348 > **Work orders** > row 1 > tab **Time**. Expect: a table **Person**,
   **Day**, **Time** with Aaron Little, today, **2 h**. Job badge **Done**.

**Time per person off:** as Dana, **Settings** > **Work orders**, untick **Time per person**,
**Save**. On a tablet work order the **Time** tab then shows one **Hours** and **Minutes** pair
for the whole work order. Tick it again and **Save** after.

**BLOCK TESTS**

- Only the supervisor takes it out: a crew member gets no **Take out**; forced, the database says
  "Only the supervisor of this work order can take it out."
- A work order already out: "This work order is already out on <name>'s tablet."
- Moving or changing people on a work order that is out: "This work order is out on <name>'s
  tablet. Recall it first."
- On a phone, still no **Take out** (7.1).

---

## Part 14. Planning: outside and client work, vendors, permits, documents (Office, desktop)

Phase 5 slice 5.4. A work order is **Ours**, **Outside** (a vendor does it) or **Client** (the
customer does it). Jobs can have permits and documents, and a work order can wait for others.
These all **warn, never block**. Warnings go away by themselves once the cause is fixed; they
can't be dismissed.

**The seed:** job **1347** (Fergus Feed & Grain, site Mill, Hammer mill, Equipment move, Open)
has work order 1 "Equipment move" (Ours), work order 2 "Set the new footing" (Ours, waits for WO
1, has the document "Footing instructions.pdf"), and work order 3 "Pour the footing" (Outside,
Bayview Concrete, vendor cost $2,400.00, quote good until 60 days from the seed day). Its permit:
Building permit **BP-2026-0412**, City of Guelph, $185.00, **Approved**, for WO 2. After a reset,
WO 1 and WO 2 each show **1 warning**: "Warning: Nobody on this work order holds Forklift."
WO 3 has no warnings.
Vendors: Bayview Concrete (Contractor), Lift-Rite Cranes (Rental), Northline Engineering
(Engineer), Wellington Industrial Supply (Supplier, Lena Ruiz, 519-555-0174, WIS-4471, Net 30).

### 14.1 Vendors (Settings > Vendors)

- **Who:** Priya.

1. **Settings** > **Vendors**. Expect: page **Vendors**, search **Search by name, kind, contact,
   phone or city**, **Show archived**, button **Add vendor**, columns **Name**, **Kind**,
   **Status**, **Contact**, **Phone**, **Account number**, **Payment terms**; the 4 vendors.
2. Press **Add vendor**. Fields: **Vendor name**, **Kind** (Contractor, Supplier, Rental,
   Engineer, Other), **Contact name**, **Phone**, **Email**, **Street address**, **City**,
   **Province or territory**, **Postal code**, **Account number**, **Payment terms**, **Notes**;
   **Save vendor**. Type `Test Electric`, Kind **Contractor**, **Save vendor**. Expect: it is listed.
3. **BLOCK TEST:** add another vendor named `Bayview Concrete`. Expect: "There's already a vendor
   called Bayview Concrete."
4. Open **Test Electric**, press **Archive vendor**. Expect: "This vendor is archived: it can't be
   picked for new work." and **Bring back**.
5. **BLOCK TEST:** as Tom: no **Settings** menu item; `<app address>/settings/vendors` goes to
   Home.

### 14.2 Waits for, permits and their warnings

- **Who:** Priya. **Start from:** job 1347.

1. Tab **Work orders**. Expect three rows; Kind Ours, Ours, **Outside**; row 3's Supervisor, Crew
   and Time are "—"; Warnings **1 warning** on rows 1 and 2 (the Forklift warning above), "—" on
   row 3.
2. Tab **Permits**. Expect: columns **Permit**, **Number**, **Issued by**, **Cost**, **Valid**,
   **For**, **Status**; Building permit, BP-2026-0412, City of Guelph, $185.00, WO 2, **Approved**;
   and **Add permit**.
3. Open the permit, set **Status** to **Needed**, press **Save permit**.
   Expect: work order 2 now shows one more warning (**2 warnings**, seen 2026-12-31); on its page
   a yellow box with "Warning: Building permit isn't approved yet." as well as the Forklift line.
   Set the permit back to **Approved**. Expect: the permit warning is gone (the Forklift one
   stays).
4. **BLOCK TEST (bad data is refused, not warned):** open work order 1, **Edit work order**, tick
   **WO 2 Set the new footing** under **Waits for**, **Save work order**. Expect it refused with:
   "WO 2 already waits for WO 1, so WO 1 can't wait for WO 2." Press **Cancel**.

### 14.3 Outside work and vendor warnings

1. Open work order 3. Expect facts **Kind** Outside, **Vendor** Bayview Concrete, **Vendor cost**
   $2,400.00, **Quote good until**; no **Supervisor**, **Crew** or **Time** tab; a **Billing** tab
   (Part 16).
2. **Edit work order**: set **Quote good until (optional)** to yesterday, **Save work order**.
   Expect: "Warning: Bayview Concrete's quote was good until <YYYY-MM-DD>." Put the date back to a
   later day and save; the warning goes.
3. On job 1347 press **Add work order**: title `Crane lift`, **Kind** **Outside**, no vendor,
   **Save work order**. Expect: saved, with "Warning: Pick the vendor for this outside work." Edit
   it, choose **Lift-Rite Cranes**, save. Expect: the warning goes.
4. **Both ways, see cost:** as Dana set Priya's **See part cost** to **Off**. As Priya, work order
   3 shows no **Vendor cost** (and its form no **Vendor cost (optional)**). Set it back to
   Default.
5. Outside and client work orders are never on a tablet: they never show in **My jobs**, and the
   database refuses people on them with "Outside and client work orders aren't done on our tablets.
   Mark it done here."

### 14.4 Documents

1. Work order 2 > tab **Documents**. Expect: columns **File**, **What it is**, **For**,
   **Added**; "Footing instructions.pdf", Instructions, This work order; **Open** opens it.
2. Press **Add document**. Expect: **What it is** (Instructions, Drawing, Sign-off sheet, Vendor
   quote, Permit, Other), **File** ("PDF, JPG or PNG, up to 20 MB."), **Add document**.
3. **BLOCK TEST:** choose a `.txt` file. Expect: "Fix these, then add again: Only PDF, JPG or PNG
   files can be added, up to 20 MB." Nothing is added.
4. On a tablet, a taken-out work order's **Documents** tab lists its documents (or "No documents
   for this work order.").

**Isolation:** as Olive, **Settings** > **Vendors** shows only Harbour Rentals; Grand River's
vendor and job 1347 addresses are refused, never shown.

---

## Part 15. Quotes and change orders (Office or Admin, desktop)

Phase 5 slice 5.5. A quote is the price given before the work; an accepted quote becomes a job.
"Quotes required" is on by default, so **Jobs** shows **New quote** where **Add job** was.
**Write quotes and change orders** is on for Admin and Office; **Approve quotes to send** is on
for **Admin only** by default.

**The seed's quotes (Grand River):** **Q-1001** Draft, Paris Plains Dairy, "Replace the barn
cleaner chain", Full, $4,800.00. **Q-1002** Approved to send, Brant Valley Pumps, "Rebuild two
hydraulic pumps", Time and materials, $95.00 an hour, rough estimate $2,400.00. **Q-1003**
Declined, Cambridge Conveyor Co. **Q-1004** Accepted (Linda McTavish, Signed), Fergus Feed &
Grain, "Move the hammer mill to the new floor", Full, $9,030.00, with 2 expected work orders
("Rig and move the mill", Ours; "Pour the new pad", Outside, Bayview Concrete) and no job yet.
Job 1347 has change order **CO-1** "Deeper anchors" (Approved to send, $450.00).

### 15.1 The Quotes list and a draft

1. As Priya, the menu shows **Quotes** right under **Money**. Press it. Expect: page **Quotes**,
   search **Search by quote number, customer or title**, **Status** (All statuses, Draft, Approved
   to send, Accepted, Declined), **New quote**, columns **Quote**, **Status**, **Customer**,
   **Title**, **Good until**, **Total ($)**; drafts first.
2. **Jobs**: expect **New quote** (not **Add job**).
3. Open **Q-1001**. Expect: title "Q-1001: Replace the barn cleaner chain", badge **Draft**, facts
   **Customer**, **Machine**, **Job type**, **Style** (Full), **Total** $4,800.00, **Good until**,
   **Customer's answer** (Not yet), **Job**; tabs **Lines**, **Expected work orders**,
   **Documents**; buttons **Delete draft**, **Change**, **Print**, **Copy to new quote**. As Priya
   there is **no Approve to send**.

**Both ways: approving**

1. As Dana, open Q-1001. Expect: **Approve to send** is there. Press it. Expect: dialog "Approve
   Q-1001 to send, $4,800.00?" ("It can't be changed after. Copy it to make a new version."),
   button **Approve to send**. Press it. Expect: badge **Approved to send**; buttons **Print**,
   **Copy to new quote**, **Record answer**; no **Change**.
2. (Optional) As Dana set Priya's **Approve quotes to send** to **On**: Priya then sees **Approve
   to send** on a draft. Set it back to Default.

**BLOCK TESTS**

- On Q-1001 (now approved), open its change address (`<app address>/m/money/quotes/<id>/edit`).
  Expect: "This quote was approved. Make a new version instead." and no form.
- **New quote** > Customer **Caledonia Aggregate**, a site, **Title** `Empty test`, **Style**
  **Full**, **Save quote**. As Dana press **Approve to send** > **Approve to send**. Expect it
  refused with: "This quote has nothing to price." Then **Delete draft** > **Delete draft**.
- As Tom (Tech): no **Quotes** in the menu, no **New quote** on Jobs. Open
  `<app address>/m/money/quotes`. Expect: "You can't work on quotes. Ask an admin to turn it on
  for you."

### 15.2 Record the answer, copy, good-until warning

1. On Q-1001 (approved) press **Record answer**. Expect: dialog "Record the customer's answer to
   Q-1001" with **Answer** (Accepted, Declined), **Who answered**, **When** (today), **How**
   (Signed, Email, Phone, In person), **Save answer**.
2. **BLOCK TEST:** set **When** to tomorrow, fill the rest. Expect: "The answer date can't be in
   the future." Empty **Who answered**: "Say who gave the answer."
3. Choose **Declined**, `Ann Test`, today, **Phone**, **Save answer**. Expect: badge **Declined**,
   **Customer's answer** "Declined by Ann Test, <day> (Phone)".
4. Press **Copy to new quote**. Expect: a new **Draft** with the next quote number (numbers are
   never reused, so the deleted "Empty test" draft used one), with the same lines. Press
   **Change**, set **Good until (optional)** to yesterday, **Save quote**. Expect: a yellow box
   "<Q-number> was good until <YYYY-MM-DD>." (a warning; nothing is blocked). Then **Delete
   draft**.

### 15.3 Make a job from an accepted quote

1. Open **Q-1004**. Expect: badge **Accepted**, "Accepted by Linda McTavish, <day> (Signed)", the
   **Expected work orders** tab with 2 rows, and the button **Make job**.
2. Press **Make job**. Expect: dialog "Make a job from Q-1004?" with "The job gets 2 work orders,
   open, with no day yet." Press **Make job**.
   Expect: the new job's page, badge **Open**, Customer Fergus Feed & Grain, facts **Quote**
   Q-1004 and **Agreed total** "Quoted $9,030". **Write its number down: it is "job Q" in 15.4
   and Part 16** (1361 on a run that starts here right after a reset, seen 2026-12-27; one higher
   for each job made before it, as in 1.1).
3. Tab **Work orders**: 1 Rig and move the mill (Ours), 2 Pour the new pad (Outside).
4. Back on Q-1004: **Job** links to job Q; there is no **Make job** button any more (the database
   would say "Q-1004 already has job <Q>.").
5. The quoted permit came across (explore #17). Q-1004 has the line "Building permit, Permit,
   1 × $250.00" (once pass-2 fix #14 is in, the Make job dialog also says "...and 1 permit,
   needed."). On job Q, tab **Permits**. Expect: Building permit, number "—", issued by "—",
   $250.00, For "—", **Needed** (the line sits under no expected work order).
6. Tab **Quoted vs actual**, row Permits. Expect: quoted $250.00, actual $0.00, "$250.00 under"
   (a needed permit isn't counted yet). Open the permit, set **Approved**, save. Expect: actual
   $250.00, "On quote". Change its cost to `300`, save. Expect: "$50.00 over". Set it back to
   **Applied**. Expect: actual $0.00 again. (Checked on screen 2026-12-31.)

### 15.4 A change order

1. On job Q, tab **Change orders**. Expect: "Quoted $9,030" with the link **Open Q-1004**, "No
   change orders.", and **New change order**.
2. Press it. Expect: page **New change order** with **Title**, **Reason**, **Good until
   (optional)**, **Save change order**. Type `Extra anchor bolts`, reason `Floor is softer than
   planned`, save.
3. On the change order page ("CO-1: Extra anchor bolts", **Draft**) press **Add line**: **Kind**
   Material, **What it's for** `Anchor bolts`, **Qty** `1`, **Unit price ($)** `500`, **Save
   line**. Expect: **Total** $500.00. The **Expected work orders** tab says "No expected work
   orders. Accepting it adds none to the job."
4. As Dana, **Approve to send** > **Approve to send**. Then **Record answer**: Accepted, `Linda
   McTavish`, today, **Signed**, **Save answer**. Expect: **Accepted**.
5. Job Q: **Agreed total** "Quoted $9,030 + CO-1 $500 = $9,530".
6. **BLOCK TEST:** as Tom open job Q. Expect: no **Quote** or **Agreed total** facts, no **Change
   orders**, **Billing** or **Quoted vs actual** tabs, no price anywhere.

**Isolation:** as Olive, **Quotes** lists only Other Shop's own quote ("Water pump repair");
opening a Grand River quote address gives "We couldn't find that quote.", never its data.

---

## Part 16. Billing in steps: deposit, progress, final, outside costs (Office, desktop)

Phase 5 slice 5.6. A job made from a quote can get a **deposit** invoice and **progress**
invoices, then a **final** invoice that subtracts them. A job with no quote bills exactly as in
Part 9. Uses job Q (agreed $9,530.00 before tax, HST 13%).

| Step | Before tax | HST | Total |
| --- | --- | --- | --- |
| Deposit 30% of $9,530.00 | $2,859.00 | $371.67 | $3,230.67 |
| Progress 1: 40% | $3,812.00 | $495.56 | $4,307.56 |
| Final: $9,030.00 + $500.00 − $2,859.00 − $3,812.00 | $2,859.00 | $371.67 | $3,230.67 |

### 16.1 Deposit and progress

- **Who:** Priya. **Start from:** job Q, tab **Billing**.

1. Expect: "Agreed $9,530.00 · Billed $0.00 · Left $9,530.00", "No deposit or progress
   invoices.", buttons **Make deposit invoice** and **Make progress invoice**.
2. Press **Make deposit invoice**. Expect: page **Make deposit invoice** with **Bill by**
   ("Percent of the agreed total", "Amount"), **Percent (%)**, **Note (optional)**, buttons
   **Cancel** and **Make draft**. Type `30`, press **Make draft**.
   Expect: a draft invoice with the badge **Deposit**, one line, $2,859.00, HST $371.67, total
   $3,230.67. **Approve** it (dialog as 9.4). Write its number down ("D").
3. **BLOCK TEST:** **Billing** has no **Make deposit invoice** now (one deposit per job; the
   database says "Job <Q> already has deposit invoice <D>.").
4. **BLOCK TEST (set price can't go past the agreed total):** **Make progress invoice**, `80`,
   **Make draft**. Expect it refused with: "That would bill $953.00 more than the agreed
   $9,530.00." Nothing is made.
5. **Make progress invoice**, `40`, **Make draft**. Expect: badge **Progress 1**, $3,812.00,
   HST $495.56, total $4,307.56. Leave it a **draft** for now.

### 16.2 The final invoice

1. Finish the job: open work order 2 (Pour the new pad), **Mark done** > **Mark done**. On job Q
   press **Schedule**, choose **Tom Kowalczyk** for today + 2, **Save schedule**.
   Expect: saved with "Warning: Tom Kowalczyk can't do this job on <day>: missing Forklift."
   (a warning, not a refusal). **Back to job**, **Move** to **Aaron Little** (holds Forklift): no
   warning. Then **Mark done** with today and `2` hours. Expect: badge **Done**.
2. **BLOCK TEST:** the side fact **Invoice** shows **Make final invoice**. Press it. Expect it
   refused with: "Progress invoice 1 draft for job <Q> is still open. Approve or delete it first."
3. Approve progress 1 (its link is on the **Billing** tab). Write its number down ("P").
   **Billing** reads "Agreed $9,530.00 · Billed $6,671.00 · Left $2,859.00".
4. Press **Make final invoice**. Expect lines "Q-1004: Move the hammer mill to the new floor"
   $9,030.00, "CO-1: Extra anchor bolts" $500.00, "Less deposit invoice <D>" −$2,859.00, "Less
   progress invoice <P>" −$3,812.00; subtotal $2,859.00, HST $371.67, total $3,230.67; badge
   **Final**. **Approve** it ("F").
5. **BLOCK TEST:** **Billing** now offers no **Make progress invoice** (the database: "Job <Q>
   already has its final invoice.").
6. **BLOCK TEST (Derek 2026-12-23):** open deposit invoice D, press **Void**, give a reason,
   **Void**. Expect it refused with: "Invoice <F> subtracts this one. Void invoice <F> first." D
   stays **Approved**.
7. **Print** of D is titled "Deposit invoice <D>"; of P "Progress invoice 1 (<P>)". The
   **Invoices** list shows the kind badges Deposit, Progress 1 and Final.

### 16.3 Outside costs and Quoted vs actual

1. On job Q open work order 2 > tab **Billing**. Expect: **Bill as** (At cost, Markup, Customer
   pays), **Actual cost ($)**, **Save billing**. Choose **Markup**, **Markup (%)** `10`, **Actual
   cost ($)** `6800`, **Save billing**. (On a set-price job this only feeds Quoted vs actual; on a
   time-and-materials job the final needs it first: "Choose how to bill outside work order <n>:
   <title>.")
2. Seed check: job 1347 work order 3 > **Billing**: **Markup**, 10, actual cost $2,525.00.
3. Job Q, tab **Quoted vs actual**. Expect: columns **Quoted ($)**, **Actual ($)**,
   **Difference**; rows **Labour**, **Material**, **Outside**, **Permits**, **Other**, **Total**.
   Differences in words ("$300.00 over", "... under", "On quote", or "—"), not colour alone.
   Outside: quoted $6,500.00, actual $6,800.00, "$300.00 over" [actual figure inferred].
4. **Both ways, cost:** as Dana set Priya's **See part cost** Off. Priya's work order 2
   **Billing** tab has no **Actual cost ($)**, and Quoted vs actual shows no "Cost" under
   Material. Set it back to Default.
5. **BLOCK TEST:** as Tom, job Q has no **Billing** or **Quoted vs actual** tab, and work order 2
   no **Billing** tab. As Olive, none of job Q's invoices are in her **Invoices** list.

---

## Part 17. One shop must never see another (isolation)

This is the worst bug the product can have. Do every step.

- **Who:** Olive Other (Other Shop Admin) and Otto Other (Other Shop Tech). **Device:** desktop.

1. As Priya (Grand River), copy these addresses: Job 1361's page, Paris Plains Dairy's customer
   page, Invoice 2326's page, SK-220's part page, Tom's person page. Sign out.
2. Sign in as Olive. Expect: top bar "Other Shop"; the page never shows "Grand River" anywhere;
   role shows **Admin**, never "owner".
3. **Jobs**: only Other Shop's jobs (numbers up to 1005). Search `1361`: nothing.
4. **Customers**: only Sample Farms Ltd. Search `Paris`: "No customers match. Try other words, or
   tick "Show archived"."
5. **People**: only Olive and Otto.
6. **Money**: only Other Shop's invoices (2001 to 2003). Search `2326`: nothing.
7. Also copy job 1361's **Schedule** address (`<app address>/m/scheduling/job/<id>`) as Priya.
   Open each copied Grand River address. Expect for each a refusal, never the data:

   | Address | Olive (Admin) | Otto (Tech) |
   | --- | --- | --- |
   | Job | "We couldn't find that job." | "We couldn't find that job." |
   | Customer | "We couldn't find that customer." | "We couldn't find that customer." |
   | Invoice | "We couldn't find that invoice." | "Only the office can see invoices." |
   | Part | goes to Home (Parts is off for Other Shop) | goes to Home |
   | Person | "This person isn't in your business." | "You can only see your own certifications." |
   | Schedule | "We couldn't find that job." | "Only an admin or office staff can change the schedule. Ask your admin." |

8. Repeat steps 3 to 7 as Otto (Tech), with Otto's column above (he has no **Money** at all, and **People** shows only Otto).
9. Any refused write naming another business says "This record belongs to another business."

**PASS** only if no Grand River name, number or amount appears anywhere. Any one seen is
**FAIL: let through**.

---

## Part 18. Not built yet

**Built since the last revision (Phase 5 slices 5.7 to 5.10, merged and working on the
2026-12-27 run):** the **To buy** list (5.7); parts past the shelf and **Move stock** (5.8); techs
see names only, and the overlap warnings (5.9); the plan's user limit, **Cancel invite**, and the
turn-off warning about open work orders (5.10). These are no longer "not built". This manual
doesn't have step-by-step Parts for them yet: write down the words you see.

Don't look for these:

- **Reports**: opening `<app address>/m/reports` shows "This part of HorseBenchSuite isn't built
  yet." It is not in the menu. (That is Grand River's view. At Other Shop, as Olive, the same
  address goes to Home.)
- **Manuals**, **Stations**, **Manufacturing** (Phase 5 add-ons).
- Crew members on their own tablets (the supervisor types everyone's time), signing a sheet on
  screen (add a photo of it as a **Sign-off sheet** document), sending a quote by email or online
  signing, quotes on the customer's page, holdback, credit notes, progress by work orders done.
- Turning add-ons on or off from the app (done by HorseBenchSuite).
- A settings screen for desktop/touch layout or left-handed mode (saved per browser only).
- The human manual (made from this one at the very end).

---

## Appendix: addresses

| Screen | Address |
| --- | --- |
| Sign in | `/sign-in` |
| Forgot password | `/forgot-password` |
| Home | `/` |
| Setup | `/setup` |
| Business details | `/setup/business-details` |
| People | `/m/people` |
| Certification types | `/m/people/certifications` |
| Training matrix | `/m/people/matrix` |
| Person / Add certification | `/m/people/person/<id>`, `.../add` |
| Customers | `/customers` |
| Jobs | `/m/jobs` |
| Job / Edit job / Mark done | `/m/jobs/job/<id>`, `.../edit`, `.../done` |
| Job types | `/m/jobs/types` |
| My jobs (tablet) | `/m/jobs/tablet` |
| Schedule / My schedule | `/m/scheduling` |
| Parts | `/m/inventory` |
| Stock locations | `/m/inventory/setup` |
| Import parts | `/m/inventory/import` |
| Invoices | `/m/money` |
| Invoice / payment / print | `/m/money/invoice/<id>`, `.../payment`, `.../print` |
| Add line / change line | `/m/money/invoice/<id>/line/new`, `.../line/<line id>` |
| Money settings | `/m/money/settings` |
| Ask | `/m/ai` |
| Usage | `/m/ai/usage` |
| Invite person | `/m/people/invite` |
| Settings / Permissions / Work orders | `/settings`, `/settings/permissions`, `/settings/work-orders` |
| Vendors / Add vendor / Vendor | `/settings/vendors`, `/settings/vendors/new`, `/settings/vendors/<id>` |
| Work order / Add / Edit | `/m/jobs/job/<id>/work-orders/<n>`, `.../work-orders/new`, `.../work-orders/<n>/edit` |
| Add permit / Permit | `/m/jobs/job/<id>/permits/new`, `.../permits/<permit id>` |
| Quotes / New quote / Quote | `/m/money/quotes`, `/m/money/quotes/new`, `/m/money/quotes/<id>` (`.../edit`, `.../print`) |
| Change order / New change order | `/m/money/change-orders/<id>`, `/m/money/job/<job id>/change-order/new` |
| Make deposit / progress invoice | `/m/money/job/<job id>/deposit/new`, `/m/money/job/<job id>/progress/new` |
