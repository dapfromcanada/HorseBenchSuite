# Exploratory test pass: what the agent does

Run at the end of every phase, **after** the Fable outside audit (Derek, 2026-12-12). The scripted
tests check what someone thought to write down; this pass uses the app like a real person and
tries to break it.

## Rules

- **Fake test shop only**, on the local app (http://127.0.0.1:3000). Never a live client.
- **Take the DB lock first** (`mail\db-lock`, create-new only) and hold it for the whole pass;
  remove it when done. Start from a fresh reset (`apps/web/README.md`, "Run the app locally"),
  then run `python tools/seed_photo_files.py`: a reset adds the seed's photo rows but not the files.
- **Change no code, test or doc.** You report; the owning module fixes.
- Never print the test password. It is `HBS_TEST_PASSWORD` in `.agent-copies\shell\.env`.
- Use the built-in browser. Save screenshots of anything wrong in `mail\overseer\explore-<date>\`.
- **Follow `docs/manual/AI_MANUAL.md` exactly** first (Derek, 2026-12-17). Where a step is wrong, unclear or
  can't be done, report it as kind **manual** (the manual is fixed) or as a bug (the app is fixed).
  Check every `[... not confirmed]` and `[... inferred ...]` spot and report the real words. Then explore.
- For Ask and Suggest techs, run the AI service's fake copy:
  `node apps/web/scripts/run-ai-service.mjs --port 8787 --app-url http://127.0.0.1:3000`. Never the real key.

## Who and where

Do each task as the person it fits, at desktop and phone sizes (tablet for anything a tech does).
**Sign in as every fake-shop login** (Derek, 2026-12-18), not only the ones below: check each one's
menu matches their role and menu settings, reach every screen they may, and try one thing they must not
(by button and by typing the address). Report a "Who was tested" table.

| Person | Role | Business |
| --- | --- | --- |
| Dana | admin | Grand River |
| Priya | office | Grand River |
| Tom | tech | Grand River |
| Jordan | tech, Customers hidden | Grand River |
| Olive | admin | Other Shop |

## Tasks (add a row for each phase's new features)

| Phase | Task |
| --- | --- |
| 1 | Sign in and out; wrong password; find a customer and a site; add a customer with a site |
| 2 | Create a job, schedule it to a certified tech, try an uncertified one; as Tom, check out, go offline, do the work, come back, check in |
| 3 | Put parts on a job, use them on the tablet, check in; make the invoice; change a part price; hide and show a menu item for someone; set up people and certifications |
| 4 | Ask the shop questions as Dana, Priya and Tom; compare answers with the screens; try to make it show another shop's data or change something; use up the allowance. Suggest techs as Priya: every pick certified that day, Approve, Skip, Approve all, a stale one; as Tom and Olive it must not show |
| 5 | As Dana, turn a switch off for Priya on the Permissions tab and check she loses that thing (button and address); put a crew and supervisor on a work order, add a needed certification nobody holds and see the warning (never a block); give one tech two overlapping work orders (warning, not block); as Tom, take out a work order on the tablet, log time, use more of a part than is on the shelf ("Count this part"), check in; add a vendor work order, a permit, a document and a waits-for; make a quote, turn it into a job with draft work orders, add a change order; bill a deposit, a progress invoice and the final (final minus billed); check quoted versus actual; the "to buy" list; Move stock; as a tech, see only other people's names; invite past the user limit, Cancel an invite, turn a person off who has open work orders (warning) |
| 6 | Follow Parts 19 to 21. Manuals: search a page, Ask the manuals (answer always names a page), add and archive a manual, Tom can't add. Stations: add a station, make and revoke a key (shown once), set a badge, scan on the kiosk (certification and crew warn, never block; unknown badge and work order refused, row kept), the live board and the Scans tab (a tech sees only their own), the simulator's clock warning. Manufacturing: bill and routing, Finish with steps not done warns (Keep working), Tom marks a step he isn't certified for (warns; Marcus sees only "Tom is missing a certification this step needs."), finish 5001, short stock refuses 5002, empty bill. Olive and Otto see none of Grand River's manuals, stations or orders, and Other Shop's kiosk key is refused. Also recheck two fixes from the 2026-12-31 pass: Tom offline on My jobs gets a reason, not "No jobs on this tablet." (#13), and saving a permit lands on the **Permits** tab (#15) |

For every task also try: back button, refresh mid-form, double-click Save, empty and very long
input, a person who shouldn't be allowed, Olive looking for Grand River's data.

## What to report

One note in `mail\overseer\` named `<date>-explore-phase<N>.md`. One line per finding:

- **What happened**, step by step, and who was signed in, at which size
- **Kind:** bug (wrong result, error, data shown that shouldn't be) / blocked wrongly / allowed
  wrongly / confusing words / layout / slow / manual (the AI manual is wrong or unclear)
- **Screenshot** file name, if any

The overseer turns each real bug into a failing test first, mails the fix to the owning module,
and brings wording and layout ideas to Derek.
