# SPEC: end-to-end known-answer test, Phase 0 (stubs)

**Status:** approved by Derek 2026-12-01 · **Owner:** the overseer · **Depends on:** foundation

## Goal, in one sentence

One command runs the whole product chain on the fake test shop (a new business is set up and
its owner signs in, create a job, schedule
it to a certified tech, check out, work offline, check in, invoice) and compares every result to
a stored known answer. Steps start as stubs and become real as each module is built, inside a
test that already passes.

## How it runs

```
python tests/known_answer/run.py           # prints each step and a summary
python tests/known_answer/run.py --json    # JSON summary, no prompts (CONTRACTS.md §6)
```

- **Local only.** The runner refuses to start unless the database address is a local one
  (`localhost` / `127.0.0.1`). It can never touch live client data.
- It starts from a fresh database: `npx supabase db reset` (migrations plus the fake test shop).
- Every real step signs in as a real fake-shop user the same way the app does: first
  `directory_lookup(email)`, then the Supabase API at the address it returns, so the directory
  and the row rules both apply. Never with the service key, with two exceptions, both using the
  **local** database's service key exactly as on the real system: step 1 creates the new business
  by running `backoffice`'s create-client script, which only our side may run; and step 10 hands
  it to `ai`'s own service code, which holds it to read its view catalog and write its log, while
  the question itself runs with Priya's own token (Derek's OK, 2026-12-17).
- Test passwords come from `HBS_TEST_PASSWORD` in `.env` (gitignored).
- Exit codes (CONTRACTS.md §6): **0** every step passed and every check was real; **1** every
  step passed but some checks were stubs (warnings); **2** a step failed; **3** could not run
  (database not running, `.env` missing, not local).

## Real and stub steps

Each step has two versions in `tests/known_answer/steps.py`: a **stub** that passes data along
in memory, and a **real** one that calls the owning module's database function. A list at the
top of that file says which is used. A step switches to real when its module ships the
function. Switching never changes the expected answer; if the real step gives a different
answer, the real step is wrong until Derek says otherwise.

**A stub never counts as a pass for a blocking check.** "Uncertified tech is blocked" run as a
stub shows **WARN (stub, not checked)**, never PASS. A wrong "OK" is worse than an error.

## The steps

Dates are relative to the day of the run ("today + 2 days"), matching the seed.

| # | Step | Owner, phase real | What happens | Known answer |
| --- | --- | --- | --- | --- |
| 1 | New business | foundation, **0** | We create "Known Answer Co." with owner `kat-owner@kat.test`. The owner opens the invite email in the mail catcher, sets a password and signs in. The same call made as a signed-in Grand River owner is refused | The client exists, with a directory row (`own`, `active`, the local address) and a login for the owner's email; the lookup of that email returns the local address; the user is its `owner`, now `active`; it sees 1 client (itself) and 1 user; `foundation_setup_status()` says "not done" and lists the missing business details; the owner then saves them (Known Answer Co., 1 Test St, Guelph, `ON`, N1H 0A1, 519-555-0100, "Not registered for GST/HST") and the status says "done"; it sees none of Grand River's or Other Shop's rows. The app-side call is refused with "New businesses are set up by HorseBenchSuite." |
| 2 | Sign in at the shop | foundation, **0** | Priya Raman (office) signs in to Grand River | Signed in; client is Grand River; role `office` |
| 3 | Create a job | jobs, 1 | New job for Paris Plains Dairy, site "Main barn", equipment "Milk pump #2", job type "Hydraulic pump rebuild" (needs Hydraulics repair and Lockout/tagout) | Status `open`; job number is the next one after the seed's highest for Grand River |
| 4a | Schedule: no certs | scheduling, 1 | Try to schedule Jordan Price for today + 2 | Saved, with a warning on work order 1 naming both missing certifications (slice 5.2: certifications warn, never block; until 5.2, **Blocked**) |
| 4b | Schedule: cert expired by then | scheduling, 1 | Try to schedule Tom Kowalczyk for today + 10, after his Lockout/tagout expires | Saved, with a warning on work order 1 naming Lockout/tagout and its expiry date (slice 5.2; until 5.2, **Blocked**) |
| 4c | Schedule: certified | scheduling, 1 | Schedule Tom Kowalczyk for today + 2 (cert still valid that day) | Scheduled; status `scheduled`; assigned to Tom |
| 5 | Check out | jobs, 2 | Tom checks the job out to his tablet | Status `checked_out` |
| 5p | Check out: parts | inventory, 3 | The check-out carries parts: seal kit SK-220 × 1, hydraulic oil × 4 L | Parts allocated; stock on hand down by those amounts |
| 6 | Work offline | jobs, 2 | Offline: 3.5 h labour, one photo, a note "Replaced shaft seal, pressure tested OK" | Saved on the device, marked not synced |
| 6p | Work offline: parts | inventory, 3 | Offline: both parts marked used | Saved on the device with the rest, marked not synced |
| 7 | Check in | jobs, 2 | Back online, the job syncs | Status `done`; 3.5 h, photo and note on the job exactly once |
| 7p | Check in: parts | inventory, 3 | The same sync | Both parts on the job exactly once |
| 7s | Receive: a tech's stock switch | foundation and inventory, 5 | Mei Chen (tech), who has the `stock` switch on in the seed, receives seal kit SK-220 × 2 into Shop, signed in as herself. Jordan Price (tech, no switch) tries to receive 1 | Shop's SK-220 on hand up by **2**. Jordan is **blocked** with "Only the office can change stock."; on hand doesn't move for it. Added 2026-12-20 (Phase 5 slice 5.1 step 4, approved spec, Derek 2026-12-19; Derek chose Mei 2026-12-20) |
| 8 | Invoice | money, 3 | Invoice made from the finished job | Labour 3.5 h × $110.00 = **38500**; seal kit **6450**; oil 4 × 925 = **3700**; subtotal **48650**; HST 13% = 6324.5 rounded half up = **6325**; total **54975** cents CAD; invoice number next for Grand River |
| 8s | Suggest techs | ai and scheduling, 4 | Priya presses Suggest techs with the test (fake) model, then approves the first pick | At least one pick; every pick is on `scheduling_who_can_do` for an open job that day; after approving, the job is Scheduled on that person's day, decided and assigned by Priya; Olive sees none of it and can't approve another. Added 2026-12-18 (Derek approved, Phase 4 T2) |
| 9 | Isolation spot-check | foundation, **0** (for tables that exist) | Olive Other (Other Shop) signs in | Sees none of: Known Answer Co., the new job, its schedule, the invoice. 0 rows changed when she tries to edit them |
| 10 | Ask | ai, 4 | Priya asks "How many open jobs are there?" through ai's service with the test (fake) model and her own token | "The answer is 20.", the same as her Jobs list's open jobs; logged once in her past questions |
| 11 | Lathe move: five work orders | jobs and scheduling, 5 (slice 5.2) | Dana adds the Rigging certification kind and Tom's Rigging; Priya adds Acme Fixtures Ltd. (site, CNC lathe L-3), the job type Machine move and the job, retitles work order 1 and adds 2 to 5 (WO 4 and 5 need Rigging), on today + 14, with their supervisors and crews | The job has the next job number after step 3's (read back, not fixed); five work orders with their titles, day, supervisor, crew and needs. Built in the run, not the seed (overseer, 2026-12-20) |
| 11a | Lathe move: WO 4, Tom holds Rigging | scheduling, 5 (slice 5.2) | Read work order 4 (supervisor Aaron, no Rigging; crew Tom, holds it) | Saved, no warning: someone on it holds Rigging |
| 11b | Lathe move: WO 5, nobody holds Rigging | scheduling, 5 (slice 5.2) | Read work order 5 (supervisor Aaron, crew Jordan; neither holds Rigging) | Saved, with one warning: "Warning: Nobody on this work order holds Rigging on <today + 14>." |
| 12 | Lathe move: work orders 1 to 3 finished | jobs, 5 (slice 5.3) | Priya marks work orders 1, 2 and 3 done (jobs_mark_work_order_done), as jobs says to before the tablets bring 4 and 5 back | Work orders 1 to 3 done, 4 and 5 still scheduled; the job is not done yet |
| 12a | Lathe move: WO 4 and WO 5 out at once, WO 4 back done | jobs and inventory, 5 (slice 5.3) | Priya adds Mei Chen and Marcus Bell to WO 4's crew, adds the part "Machine skate, 10 t" (SKT-10T), receives 2 into Shop and puts both on WO 4. Aaron, supervisor of WO 4 and WO 5, takes both out on two tablets. WO 4 comes back done (sent twice): 8 h for Aaron and Tom, 7 h for Mei and Marcus, 1 skate used | Both work orders out at once; WO 4's packet carries its title, crew, time per person and its 2 skates; check-in applied once, one time line per person, all entered by Aaron; skates: 2 allocated, 1 used, 1 returned; WO 4 done; the job not done yet (WO 5 is out) |
| 12b | Lathe move: WO 5 back done, the job is done | jobs, inventory and money, 5 (slice 5.3) | WO 5 comes back done (sent twice): 4 h for Aaron and Jordan, 1 box of FST-ANCH-12 used. Priya makes the draft invoice (money_draft_from_job) | Check-in applied once; the job is done with labour 38 h, the sum of every time line on every work order; the draft invoice's labour is 38 h. Built in the run, not the seed (as step 11) |
| 13 | Grinder move: outside and client work, a permit, waits-for | customers, jobs and scheduling, 5 (slice 5.4) | Priya adds Acme's Surface grinder SG-2 and the job "Move the grinder to Bay 5" (job type Machine move), five work orders on today + 21 saved as the Work order form saves them: WO 1 outside, Bayview Concrete, $4,800, quote good until 14 days after its day; WO 2 outside, Northline Engineering, waits for WO 1; WO 3 client; WO 4 ours, Aaron with Tom, waits for WO 2 and WO 3; WO 5 ours, Aaron, waits for WO 4. A building permit, needed, for WO 1. Then tries: a person on the job's schedule, crew on WO 3, WO 1 waiting for itself, WO 2 waiting for WO 4 | Every try refused, in the database's words (scheduling's outside/client sentence twice; "A work order can't wait for itself."; "WO 4 already waits for WO 2, so WO 2 can't wait for WO 4."); WO 1 warns "Building permit isn't approved yet." and nothing else warns; Priya sees the vendor cost 480000, Tom sees none |
| 13a | Grinder move: WO 4 taken out early warns, WO 1 can't go out | jobs, 5 (slice 5.4) | Aaron takes WO 4 out while WO 2 and WO 3 aren't done; then tries to take WO 1 (outside) out | WO 4 is out, its packet warns "Waits for WO 2 Inspect slab, which isn't done yet." and "Waits for WO 3 Disconnect power, which isn't done yet." (warned, not refused); WO 1 refused |
| 13b | Grinder move: permit approved, WO 1 to 3 done, the warnings gone | jobs, 5 (slice 5.4) | Priya approves the permit (today to today + 51) and marks WO 1, 2 and 3 done | No warning left on any work order, without anyone dismissing one |
| 13c | Grinder move: WO 4 and WO 5 back done, the job is done | jobs and money, 5 (slice 5.4) | WO 4 comes back done (4 h each for Aaron and Tom); Aaron takes WO 5 out (no warnings now) and it comes back done (2 h for Aaron); Priya makes the draft invoice | The job is done with labour 10 h, the sum of every time line; the draft invoice has labour lines only, 10 h: the vendor cost isn't billed in 5.4 |
| 14 | Quote Q-2031: written, approved by Dana, accepted | money, 5 (slice 5.5) | Dana sets the next quote number to 2031 (Money settings). Priya writes Acme's quote "Move a CNC lathe to Bay 4 and pour a new slab" (step 11's site, lathe and job type), full style, the worked example's 5 expected work orders (WO 1 outside, Bayview Concrete; WO 2 outside, Northline Engineering; WO 3 client; WO 4 and WO 5 ours) and 7 lines: slab $9,080, inspection $450, rig and move 32 h × $110, crane $2,500 (Lift-Rite Cranes), set and anchor 16 h × $110, anchors $320, building permit $320. Priya tries to approve it; Dana approves it; Tom looks for it; Priya records it accepted, signed by Alex Moreau today | Q-2031, total **1795000**, the sum of its lines (amounts 908000, 45000, 352000, 250000, 176000, 32000, 32000); Priya refused: "You can't approve quotes. Ask an admin to turn it on for you."; Tom sees no quote and no line; accepted, signed, no warning, no job yet |
| 14a | Quote Q-2031: Make job gives one job and its 5 work orders | money and jobs, 5 (slice 5.5) | Priya presses Make job, then again | One open job described as the quote's title, tied to the quote, and the quote shows its number; 5 work orders, open with no day, in the quote's order with their kinds and vendors; the second Make job refused: "Q-2031 already has job <job>." |
| 14b | Change order CO-1: Mold found, accepted, agreed total $21,150 | money and jobs, 5 (slice 5.5) | Priya adds CO-1 "Mold found" to the job: Mold removal (outside) $2,320 and Rebuild wall (ours) 8 h × $110; Dana approves it; Priya records it accepted by email | CO-1 accepted, total **320000**; work orders 6 "Mold removal" (outside) and 7 "Rebuild wall" (ours) join the job, open, from CO-1; the agreed total is **2115000**: "Quoted $17,950 + CO-1 $3,200 = $21,150" |
| 14c | Quotes: no invoice number moved, Other Shop sees none | money, 5 (slice 5.5) | Read Grand River's money settings; Olive (Other Shop) reads every quote table and view for Q-2031 and CO-1 and tries Make job on it | Next invoice number as before step 14; next quote number 2032; no invoice on the job; Olive sees 0 rows everywhere and only her own seed quote (1); her Make job refused: "That quote isn't in this business." |
| 14d | Billing: deposit on Q-2031's job, $6,085.05 with tax | money, 5 (slice 5.6) | Priya drafts a deposit of 30% of the quote ($17,950.00) on Q-2031's job (step 14a) and approves it | Deposit $5,385.00 + 13% $700.05 = $6,085.05, one "Deposit" line; the job's billing reads "Agreed $21,150.00 · Billed $5,385.00 · Left $15,765.00" |
| 14e | Billing: progress 1, $9,559.80 with tax; past the agreed total refused | money, 5 (slice 5.6) | Priya drafts progress 1 at 40% of the agreed total and approves it, then tries a second progress invoice of $8,000.00 | Progress 1: $8,460.00 + $1,099.80 = $9,559.80, line "Progress 1, 40% of $21,150.00"; the $8,000.00 one refused: "That would bill $695.00 more than the agreed $21,150.00."; left $7,305.00 |
| 14f | Billing: final invoice $8,254.65; together $23,899.50; Other Shop sees none | money and jobs, 5 (slice 5.6) | The office marks work orders 1 to 6 done; WO 7 (CO-1's Rebuild wall) goes on today with Jordan as supervisor, out on his tablet and back done with 8 h, so the job is done; Priya drafts and approves the final invoice; Olive (Other Shop) reads the invoices, billing and quoted vs actual for the job and tries a deposit | Final: Q-2031 $17,950.00 + CO-1 $3,200.00 less the deposit and progress 1 = $7,305.00 + $949.65 = $8,254.65; the three together $21,150.00 + $2,749.50 = $23,899.50; billing "Left $0.00", final made; quoted vs actual has its five rows (labour 56 h quoted, 8 h actual); Olive sees 0 rows and her deposit is refused |
| 14g | To buy: shims and anchors on a work order, ordered, received, cancelled; Other Shop sees none | inventory and jobs, 5 (slice 5.7) | Priya adds an open job on Acme's site (CNC lathe L-3), work order 1 "Set, level, anchor", Aaron supervisor, Marcus crew (the spec's "job 1050, WO 5" is done by 14f; overseer option (a), 2026-12-23). Marcus asks for "Shims" (1 pack) and FST-ANCH-12 x 8; Tom (not on it) asks; Priya orders the anchors from Wellington Industrial Supply and receives them into Shop, then cancels the shims; Olive (Other Shop) reads the lines and asks | The work order warns with 2 things still to buy; Tom refused; after receiving, on hand in Shop unchanged, 8 held for the work order, shop total +8, the warning names only the shims; after the cancel no to-buy warning; Olive sees 0 rows and is refused |
| 15 | Move stock and the shelf: 4 to Truck 2, held past the shelf and flagged, counted; Tom and Other Shop can't | inventory, 5 (slice 5.8) | Priya moves 4 SK-220 from Shop to Truck 2 (inventory_move_stock); holds one more SK-220 than Shop has for 14g's work order; counts Shop at 0; Tom and Olive try to move stock | Shop -4, Truck 2 +4, total the same, the history's two rows share one move id; the hold is saved, Shop shows -1, flagged, "Saved. Count this part: ..."; after the count the flag is gone; Tom and Olive refused, Olive sees no SK-220 row and no location |
| 16 | Names and overlap: Marcus sees Sofia's name; two overlapping work orders warn, moved apart they don't | foundation, jobs and scheduling, 5 (slice 5.9) | Marcus reads the Jobs list's assignment for job 1352 and the names view; Priya adds a job like 14g's and puts Sofia on WO 1 at 9:00 for 2 h and WO 2 at 10:00 for 1 h, then moves WO 2 to 11:00; Olive reads the names view | Marcus sees "Sofia Duarte", the view has only user_id and full_name, her users row is closed to him; both work orders warn, each naming the other; after the move neither warns; Olive sees only Other Shop's two names |
| 17 | Past the plan: invite saved and emailed to us, invite cancelled, Marcus's open work counted | foundation, people and backoffice, 5 (slice 5.10) | Our side puts Grand River on a test-only plan of exactly its 8 people; Dana invites Sam Rivera through invite-user (served locally); backoffice's overage email run with a fake mailer; Dana cancels the invite; Dana's Turn off box counts Marcus's open work orders; Olive and Dana read the overage rows; team_10 put back | Saved, "You now have 9 people; your plan covers 8. We'll contact you about your plan.", one overage row, one email to our side and the row marked emailed; after the cancel no user, sign-in or directory login is left; Marcus has 2 open work orders and stays active; Olive and Dana read 0 rows |

In Phase 0, steps 1, 2 and 9 are real; 3 to 8 are stubs. Step 4b checks Tom's soon-to-expire
cert from the seed ("expires in 7 days"); Mei Chen's already-expired cert is covered in the
`scheduling` module's own tests.

Part prices (6450, 925 per litre), the labour rate and the 13% HST are fake-shop values in the
seed. Tax is 13% HST, worked out on the invoice subtotal and rounded half up to the cent
(Derek, 2026-12-01). The `money` spec must use the same rule.

## Files

| File | What |
| --- | --- |
| `tests/known_answer/run.py` | The runner |
| `tests/known_answer/steps.py` | Each step, stub and real, and the list of which is used |
| `tests/known_answer/expected/<step>.json` | The known answers. Compared on business values (names, statuses, amounts, relative dates), never on IDs or exact times |
| `tests/known_answer/expected/CHANGES.md` | Every change to an expected answer: date, what, why, Derek's OK |

## What the output looks like

```
1  New business                PASS
2  Sign in at the shop         PASS
3  Create a job                PASS (stub)
4a Schedule: no certs          WARN (stub, not checked)
...
9  Isolation spot-check        PASS
Summary: 11 checks, 0 failed; 3 real, 8 stub; exit 1 (stubs)
```

## Done when (Phase 0)

- [ ] `run.py` runs on a fresh local database and exits **1**: no failures; warnings only for
      stub steps, each named
- [ ] Steps 1, 2 and 9 are real and pass
- [ ] Every step's expected answer is stored in `expected/`
- [ ] Run against a non-local address, it stops with exit 3 before doing anything
- [ ] Break one stub's output on purpose: the run exits 2 and names the step

## Open questions for Derek

None right now. Answered: 13% HST on the subtotal, rounded half up (Derek, 2026-12-01).

## Changes

- 2026-12-01: first draft
- 2026-12-01: only approved accounts (Derek): step 1 is now "we create the business, the owner
  accepts the invite", plus a check that the app can't create a business
- 2026-12-01: the directory (Derek): every sign-in goes through `directory_lookup`; step 1
  checks the new business's directory row and login
- 2026-12-01: HST rule confirmed (Derek): 13% on the subtotal, rounded half up; invoice total
  stays 54975 cents
- 2026-12-01: setup step (`docs/CONTRACTS.md` §9): step 1 checks the new business starts with
  setup "not done", saves its business details, and ends "done"
- 2026-12-01: approved by Derek. Changes from here on need his OK and a dated line here
- 2026-12-01: step 1 runs backoffice's create-client script (foundation spec review change)
- 2026-12-07: parts split out of steps 5 to 7 into 5p, 6p, 7p (inventory, Phase 3), so steps 5
  to 7 can be real in Phase 2 before inventory exists (Derek approved, Phase 2 question Q3). No
  expected answer changed; only which phase checks the parts. The runner gains three stub checks (shell's change)
