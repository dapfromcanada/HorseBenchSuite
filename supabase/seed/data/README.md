# Fake test shop: data files

The fake test shop's data, by owning module. Once a module's tables exist, its file is loaded
by `../data.sql`, generated from these files by `python tools/make_seed_data_sql.py` (loaded
now: `certifications.json`, `customers.json`, `job_types.json`, `jobs.json`, `field_work.json`,
`parts.json` (Grand River's), and `clients.json`'s money settings (slice k)). `tools/check_seed.py` checks every file, and
the database rows of the loaded ones.
Changing an expected value needs a note saying why (`modules/foundation/SPEC.md`).

| File | What | Loaded by |
| --- | --- | --- |
| `clients.json` | Business details, add-ons, labour rate, tax. Slice (k): loaded into `money_settings` (labour rate, currency, tax, `payment_terms_days` 30, `first_invoice_number` 2001: Derek 2026-12-09). Each job `jobs.json` marks `invoiced` gets an approved invoice numbered from 2001 in invoice-day order (Grand River 2001-2325, next 2326; Other Shop 2001-2003, next 2004), part lines at parts.json's prices, paid in full 14 days after issue by e-transfer | foundation (slice d), money |
| `certifications.json` | Who holds which certification, issue and expiry day | people |
| `customers.json` | Customers, each with its sites, each site with its equipment | customers |
| `job_types.json` | Kinds of job and the certifications each needs | jobs, scheduling |
| `parts.json` | Parts: number, cost, price, stock, reorder level. Slice (k): Grand River's 40 are loaded into a "Shop" location; stock is a `receive` move of stock + what the out jobs hold, so on hand = `stock` exactly. Other Shop's 3 are history only (inventory off) | inventory |
| `jobs.json` | A year of jobs. **Generated** by `python tools/make_fake_jobs.py`; never edit by hand | jobs, scheduling, money |
| `field_work.json` | Jobs taken out on a tablet and what came back: check-outs (checked in or recalled), check-ins (applied or needs review), time, notes, photos. Jobs by business and number; `out`, `recalled`, `received`, `written`, `taken` are `{day, time}` (the shop's clock on the seed day + day). An applied check-in is on a done job, a recalled check-out on a scheduled one. Slice (j): state `out` (no check-in) is a job on that tech's tablet now: the loader moves it to `checked_out` (jobs.json keeps `scheduled`): Grand River 1350 and 1351, Other Shop 1004. Photo files aren't in the seed: `tools/seed_photo_files.py` uploads one per row after each reset Slice (k): `parts` on Grand River's out rows (1350: FST-ANCH-12 x 1; 1351: x 2) are `allocate` moves from Shop at `allocated_at`, and the packet carries them as `inventory_packet_parts` does | jobs (Phase 2) |
| `vendors.json` | Slice 5.4, Derek 2026-12-21: new vendors table. Outside companies a work order can name: Grand River's Bayview Concrete (contractor), Lift-Rite Cranes (rental), Northline Engineering (engineer); Other Shop's Harbour Rentals (rental), for the isolation test. Records, not users | customers |
| `planning.json` | Slice 5.4 (jobs' note 2026-12-21): per business, on one open, unassigned job (Grand River 1347, Other Shop 1005), a work order 2 with no day or people that waits for work order 1, an approved permit valid from day -30 to day 335 tied to work order 2 with a cost (Grand River $185, Other Shop $95; since audit D6 jobs keeps it in `job_permit_costs`, read only with see_cost, so the isolation test finds both shops there), and one instructions document on work order 2 (fixed id; file `<client_id>/<job_id>/<id>.pdf` in bucket `job-documents`, a blank one-page PDF uploaded by `tools/seed_photo_files.py`). Part 2 (jobs' note 2026-12-21): an outside work order 3 on the same job with the shop's vendor (Bayview Concrete / Harbour Rentals), a quote good until day 60 and a cost (`work_order_vendor_costs`). Nothing in them warns; they are there for the isolation test. Job counts don't change | jobs |
| `quotes.json` | Slice 5.5 (Derek 2026-12-21; money's note 2026-12-21): quotes, numbered Q-1001 up per shop in file order. Grand River: a full-style draft (Paris Plains Dairy, $4,800), an approved time-and-materials quote (Brant Valley Pumps, $95/h), a declined full quote (Cambridge Conveyor, $5,370) and an accepted full quote (Fergus Feed & Grain, 2 expected work orders, $9,030) with a signed-quote document row. Other Shop: 1 accepted one-line quote ($1,200) with a document row. No quote is made into a job: every seed job keeps a blank quote (spec; jobs' tests). Each accepted quote's change order CO-1, approved and not answered, is on the planning job (Grand River 1347, Other Shop 1005), so no work order is added. Document files aren't in storage. Job counts don't change | money |
| `billing.json` | Slice 5.6 (Derek 2026-12-22; money's note 2026-12-22): per shop, how the planning job's outside work order 3 is billed and its actual cost. Grand River (1347, Pour the footing): markup 10%, actual cost $2,525.00 (the vendor quoted $2,400.00). Other Shop (1005, Crane lift): at cost, $850.00. No invoice uses them: the jobs are open and have no quote | money |
| `to_buy.json` | Slice 5.7 (Derek 2026-12-23; inventory's note 2026-12-23): to-buy lines. Grand River job 1346, work order 1: BRG-6205 x 2 ordered from Wellington Industrial Supply (the supplier added to `vendors.json` for this) and "Belt guard bracket" requested; Other Shop job 1005, work order 1: "Grease, 1 tube" requested. Job 1050's work order 5 has none (known-answer step 14g makes its own job) | inventory |
| `shelf.json` | Slice 5.8 (Derek 2026-12-23; inventory's note 2026-12-23): Grand River's location "Truck 2", and Priya's moves from Shop onto it through `inventory_move_stock`: HYD-FIT-0404 x 10, BELT-B55 x 2, FST-NUT-M12 x 4, HYD-QC-08 x 12 (of 10, so Shop shows -2, flagged "Count this part"). Parts no test counts. Other Shop has inventory off: none |
| `overlap.json` | Slice 5.9 (Derek 2026-12-23): Sofia Duarte's scheduled job 1352 gets 9:00 for 120 minutes on its assignment, and a work order 2 "Check the belt tracking" the same day at 10:00 for 60 minutes with Sofia as supervisor, so both show scheduling's overlap warning |
| `overages.json` | Slice 5.10 (the spec's Clarified section): one plan overage per shop, already emailed: Grand River 11 people on a plan of 10 (Dana, day -40), Other Shop 6 on 5 (Olive, day -20) |

## Format

- Each file is one JSON object: `about` (one line on what it is), `version` (1), `rows` (a list).
  `certifications.json` also lists every certification name in `certifications`.
- Every row has `client_id`, one of the fixed ids from `../seed.sql`:
  Grand River `d1000000-0000-4000-8000-000000000000`, Other Shop
  `d2000000-0000-4000-8000-000000000000`. People are named by their fixed user id (`user_id`,
  `assigned_user_id`), as in `../seed.sql`.
- **Dates are day offsets from the seed day**, never fixed dates: `-30` is 30 days before the
  day the seed loads, `7` is a week after. A loader turns them into real dates on the day it
  runs, counted from each business's own date (its `clients.time_zone`), not the database's UTC
  date. Fields ending in `_day` are offsets; `null` means "not set".
- Money is integer cents, CAD. Time worked is `labour_minutes` (whole minutes).
- Rows point at each other by `key` (customers, sites, equipment, job types: readable, fixed
  text like `paris-plains-dairy/main-barn`) or by `part_number`. A loader maps keys to the new
  rows' ids.
- `parts.json` `stock` is what is on hand on the seed day. Parts listed in old jobs
  (`jobs.json` `parts_used`) are history and don't change it.
- "Below reorder level" means stock above 0 but under `reorder_level`; the 3 parts at zero stock
  are counted on their own.

## Known-answer items (`tests/known_answer/SPEC.md`)

Paris Plains Dairy, site "Main barn", equipment "Milk pump #2"; job type "Hydraulic pump
rebuild" (needs Hydraulics repair and Lockout/tagout); `SK-220` at 6450; `HYD-OIL-46` at 925
per litre; Tom Kowalczyk's Lockout/tagout expires at day 7; Grand River's highest job number is
1360; labour 11000 cents/h; 13% HST.
