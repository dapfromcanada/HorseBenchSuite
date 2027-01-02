# MODULE: stations

**Version:** 0.1.3 · **Status:** slice 6.2 built and merged in main (b55780d, run 89): tables, key/badge/scan functions, views, screens, kiosk, firmware (simulator-tested; not compiled here), marked built. Phase 6 audit fixes E2, E5, E6, E11 merged (0.1.2, run 90). station_keys audit trail on branch stations/keys-audit (0.1.3, with foundation 7df2aeb), not merged. Open: shell's e2e spec for the stations screens and kiosk, and the known-answer step · **Last verified against code:** stations/keys-audit (off main 6e765fa + foundation 7df2aeb), 2027-01-01
**Owner of:** stations, station_keys, badges, scans · **Depends on:** foundation, jobs, scheduling, people

Keep this file short: two pages at most. It describes what the code does now, not plans.

## What it does, in one sentence

A shop registers scan stations (ESP32 scan points or a kiosk tablet), each with its own device key that
can only add scans, and people scan a badge and a work order to say "started" or "stopped"; the
office sees the scans and a live board.

## Tables it owns

| Table | What one row is | Key columns |
| --- | --- | --- |
| stations | one scan point or kiosk | `name` (1-60, unique per business, any case), `place` (≤ 60), `kind` (scan_point, kiosk), `archived_at` |
| station_keys | one device key | `key_hash` (sha-256 hex; the key is never stored), `label`, `last_used_at`, `revoked_at`, `revoked_by`, `refused_count`, `last_refused_at` (refused tries with a revoked key or an archived station's key; added beyond the spec for "counted for the office") |
| badges | a person's badge code | `person_id`, `code` (4-40 capitals and digits; unique among live badges per business; one live badge per person), `archived_at`, `created_by` (who set it), `updated_by` (who replaced or archived it) |
| scans | one scan (add-only, for everyone) | `station_id`, `key_id`, `badge_code`, `person_id`, `work_order_id`, `action`, `scanned_at`, `received_at` (clock time), `warnings` jsonb (`[{kind, text, hidden}]`), `result` |

## What it reads from other modules

Inside definer functions and owner-run views, always pinned to one business (docs/DEPENDENCIES.md,
"Slice 6.2"): foundation `users`, `clients` (and its `time_zone` for the shop's date), `client_modules`,
`foundation_caller_can('stations' / 'certifications')`, `foundation_module_is_on`,
`foundation_person_name_v1`; jobs `jobs`, `work_orders`, `work_order_certifications`; scheduling
`work_order_people`; people `person_certifications`, `certification_kinds`.

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `stations_scan(key, badge, work_order, action, scanned_at)` | device key; work order code `<job>-<wo>` (bare job = WO 1; "WO " allowed); returns `{result, message, first_name, warnings[]}`, or `{result, message}` for bad_key / off / too_many (no row) | scan points, kiosk (anon) |
| `stations_work_order_scans_v1` | see DEPENDENCIES.md | jobs' Work order page, via the `WorkOrderScans` piece |
| `stations_setup_status()` | `done`, `missing` | foundation's setup list |
| ui: `StationsRoutes`, `KioskPage`, `WorkOrderScans`, `paths` | | shell, jobs |

## Rules it enforces

| Rule | Where | Test |
| --- | --- | --- |
| Add-on on | `stations_check_manager()`; `stations_scan` checks `client_modules` for the key's business ('off') | stations.sql |
| Who manages: admin or `stations` switch | `stations_check_manager()`; restrictive read rules on keys and badges | stations.sql |
| A key does only one thing | only `stations_scan` is open to anon; anon reads 0 rows (row rules), never `key_hash` or `warnings` (column grants); views for signed-in people only | station_key_wall.sql, scan_as_api.sql, test_sim.py |
| Writes only through the functions | trigger `stations_writes_through_functions` (row by row, after the row rules) refuses any writer but the functions' owner | stations.sql, foundation_isolation.sql |
| Revoked, unknown, archived-station or inactive-business key: key words, no row, counted | `stations_scan` | stations.sql, test_sim.py |
| Key shown once, hash only | `stations_make_key`; column grants hide `key_hash` | stations.sql |
| Own business only | every lookup by the key's `client_id`; client wall | stations_isolation.sql |
| Unknown badge / work order (row kept); done, cancelled, turned-off person on start: not_allowed (row kept) | `stations_scan` | stations.sql |
| Certification and crew: warn, never block (start only) | `stations_scan` | stations.sql, test_sim.py |
| Over 30 scans a minute from one key: refused, no row | `stations_scan` | stations.sql |
| Device clock over 24 h off: received time used, warned. Over 5 minutes off: kept, with "This station's clock is off by 23 hours." (minutes under an hour); never blocked | `stations_scan` | stations.sql, audit_fixes.sql |
| The board and the scan lists go by the office's clock (`received_at`), not the device's | `stations_scans_v1`, `stations_work_order_scans_v1`, `stations_live_v1`; `loadScans`, `loadLive` | audit_fixes.sql |
| Stations off: its stations, keys, badges and scans can't be read | restrictive read rule `stations_add_on_on` on the four tables; the views check `foundation_module_is_on('stations')` | audit_fixes.sql |
| Audit trail: stations, badges and station_keys (foundation's `foundation_audit`); a key update of only `last_used_at`, `refused_count` or `last_refused_at` (a scan) writes no row | triggers `foundation_audit`, `foundation_audit_update` (station_keys) | audit_fixes.sql, keys_audit.sql |
| Scans add-only | row trigger `stations_scans_add_only` (update, delete) and a truncate trigger; our side too | stations.sql |
| A tech sees only their own scans; a certification's name only for admin, the person, `certifications` | restrictive read rule on `scans`; `warnings` only through `stations_scans_v1` | stations.sql |

## Screens

| Screen | Layout | File in `ui/` |
| --- | --- | --- |
| Stations, with Badges (`/m/stations`) | List page | StationsList.tsx |
| Add station (`/m/stations/new`) | Form | StationForm.tsx |
| Station (`/m/stations/station/:id`): keys, Make key (shown once), Revoke, last 50 scans every 5 s, Archive | Detail page | StationPage.tsx |
| Set badge (`/m/stations/badge`) | Form | BadgeForm.tsx |
| Live board (`/m/stations/live`), every 5 s | Dashboard | LiveBoard.tsx |
| Scans piece of the Work order page | piece | WorkOrderScans.tsx (ScanTable: on the Work order page each scan shows its station, on the Station page its work order, in the desktop table and the touch cards alike; scanWhere in rules.ts) |
| Kiosk (`/kiosk`): key once (kept on the tablet), badge, work order, Start / Stop, big result and warnings | full screen; scans with the kiosk's own key only, never the tablet's sign-in (`kioskRequest`) | KioskPage.tsx; rules.test.ts, test_sim.py test 5 |

## Firmware

`firmware/scan_point` (ESP-IDF C): scanner on UART1, Start/Stop buttons, two lights, the key set over
the serial console and kept in NVS. `firmware/sim` makes the same call. `firmware/build_check.py`
compiles it in the ESP-IDF container when the image is present; otherwise "skipped" (no image here). Over https it checks the server's certificate with ESP-IDF's bundle (`esp_crt_bundle_attach`, `sdkconfig.defaults`); plain http is for the simulator and a shop's test network only (README). Checked by reading the source: tests/firmware.test.ts.

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| mail 2026-12-31 | stations → foundation | the `stations` switch; `stations_scan` on definer_anon.sql's open-to-anon list | done (foundation 6c5e254, 5455b45) |
| mail 2026-12-31 | stations → shell | seed (Stations on for Grand River, two stations, test keys, badges), routes `/m/stations/*` and `/kiosk`, e2e spec, known-answer step | seed and routes done (shell 067376a, in main); e2e spec for the stations screens and kiosk, and the known-answer step: not yet (only work-order-scans.spec.ts) |
| mail 2026-12-31 | stations → foundation | the client guard refuses `stations_scan`'s row through the API (anon claims): a sanctioned way to write for the key's business; the three views on view_isolation's "filters itself" list | done: foundation 0.17.0 (bb6ea30) adds `foundation_write_for_device`; `stations_scan` calls it right before its one insert, after every check (scan_as_api.sql) |
| mail 2026-12-31 | stations → shell | seed rows in all four tables (foundation_isolation.sql); since foundation 5455b45 one shop with rows is enough | done (shell 067376a: both shops; foundation_isolation passes) |
| report 2026-12-31 | stations → overseer | `tests/overseer/probe_wall_phase5.sql`: the three owner views and `stations_scan` on its known lists | done (overseer f1bef5c; 34 passed in run_all) |
| mail 2027-01-01 | stations → foundation | for 0.1.2 (audit E6, E11): `stations` and `badges` in `foundation_audit_rule` (test audit_permissions 61); view_isolation turns Stations on for both shops before its stations rows (tests 21-22, 25-26, 29-30); `foundation_audit` hides `key_hash` like `account_number`, so station_keys can be audited | done: foundation 62b880e (run 90) and 7df2aeb (station_keys rule, 0.17.2) |

## Known limits

- Marked built (`foundation_mark_module_built('stations')`, migration 20270101120000_stations_built.sql; test built.sql), since shell's routes are in (067376a: /kiosk, /m/stations/*). Foundation's menu shows Stations to a business that has it on.
- Live lists poll (5 s, 15 s); no realtime.
- Scans are add-only for everyone, our side too (audit E13 accepted): a leaked key is stopped by revoking it.
- Firmware not compiled on this machine: the ESP-IDF image isn't here and isn't downloaded, so
  `build_check.py` says "skipped" and why. Per the spec the simulator is the test (overseer OK,
  2026-12-31). The scan screen is the serial console plus two lights.

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-31: slice 6.2: tables, keys, badges, `stations_scan`, views, setup step, screens, kiosk, firmware, simulator (0.1.0). Table rights follow the repo pattern (grants plus row rules and a write trigger) so foundation's wall sweep runs; the shop's date from `clients.time_zone`, since `foundation_client_today` refuses a device
- 2026-12-31: `stations_scan` names the key's business with `foundation_write_for_device` right before its insert, after every check (foundation 0.17.0), so a device can scan through the API; scan_as_api.sql checks that the 31st scan in a minute and a revoked key name no business and add no row
- 2026-12-31: the kiosk's call is built by `kioskRequest` (ui/rules.ts) from the kiosk's own setup only (public key, device key), sent with `credentials: "omit"`, so whoever is signed in on the tablet never goes into a scan. A turned-off person still signed in on a kiosk: their badge's scans are saved (Start refused as turned off, Stop saved); the same call with their sign-in is refused by foundation's wall (test_sim.py test 5, rules.test.ts). The simulator fails instead of skipping when `HBS_REQUIRE_SIM=1` (for run_all)
- 2027-01-01: marked built (20270101120000_stations_built.sql, version 0.1.1), so the menu shows Stations. stations.sql now sets its own add-on and Other Shop state inside its rollback, so it passes with or without shell's stations seed
- 2027-01-01: the touch cards of ScanTable showed the job on the Work order page and the station on the Station page (the desktop table was right). Both now use scanWhere (rules.ts), and rules.test.ts checks the words and that both use it
- 2027-01-01: Phase 6 audit fixes (0.1.2, 20270101200000_stations_audit_fixes.sql; audit_fixes.sql, firmware.test.ts). E2: the board and the scan lists go by `received_at`; a device clock more than 5 minutes off is accepted with "This station's clock is off by N hours/minutes.". E6: with Stations off nothing of its four tables or three views is readable. E11: badges keep `created_by`/`updated_by`; stations and badges have foundation's audit trigger. E5: the firmware attaches ESP-IDF's certificate bundle; the README says http is for tests only (not compiled here)
- 2027-01-01: station_keys get foundation's audit trail (0.1.3, 20270101210000_stations_keys_audit.sql; keys_audit.sql). Making, revoking, deleting or changing a key writes an audit row; an update of only `last_used_at`, `refused_count` or `last_refused_at` (every scan, and every refused scan) writes none. The log hides `key_hash` (foundation 0.17.1); Dana reads the rows, Sofia (no stations permission) doesn't
