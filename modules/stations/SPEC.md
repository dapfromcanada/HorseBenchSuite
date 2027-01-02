# SPEC: stations, Phase 6 (slice 6.2)

**Status:** approved by the overseer 2026-12-31, under Derek's go-ahead of that morning ("answer all
the questions yourself for now"); Derek can change any of it later · **Phase:** 6 · **Depends on:**
foundation, jobs (work orders), people (names), shell (routes)

SPEC.md says **what to build and how it's tested**. MODULE.md says **what is actually built
now**. The overseer compares the two. A spec changes only when Derek decides; record the change
under "Changes" with the date and why.

## Goal, in one sentence

A shop registers scan stations (small ESP32 scan points or a tablet in kiosk mode), each with its own
key that can only add scan records, and people scan a badge and a work order to say "started" or
"stopped" there, so the office sees who is working on what, where, live.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| ESP32 scan points and Linux SBC kiosks | business plan, Decided | plan rev 24 |
| Each device has its own key that can only add scan records, through one database function | a stolen device can't read or change anything | `CLAUDE.md`, plan (Decided) |
| Stations is an add-on in Phase 6 | Derek 2026-12-01, 2026-12-19 | `docs/PLAN.md` |
| Certifications warn, never block, at a station too | Derek 2026-12-19 and 2026-12-24 (warn, never block) | root `CLAUDE.md` |
| 6.2 records scans and shows them; it does not change a work order's status or anyone's time | AI agents and devices propose; people approve anything touching schedules and money | root `CLAUDE.md` (Safety) |
| Firmware is C with ESP-IDF; 6.2 is tested with a device simulator, not real hardware | no hardware on the build machine; the simulator speaks the same HTTP calls | overseer 2026-12-31 |
| Machine cycle counts, RFID readers, scales and label printers wait for later slices | keep 6.2 small | overseer 2026-12-31 |

## In scope / not in scope

**In:** stations (name, place, kind), device keys (made once, shown once, can be revoked), people's
badge codes, the scan function, the Stations page and its live list, a "Scans" piece on the Work order
page, kiosk mode (the web app's scan screen with a device key), the ESP32 firmware's scan loop, a
simulator, the setup step, the fake shop's two stations.

**Not in (and where it goes instead):** cycle counts and machine monitoring (6.4); turning scans
into time entries (later, with a person's approval); RFID, scales, label printers (later); changing a
work order's status from a scan (never automatic).

## Tables

| Table | What one row is | Columns (type, rule) | Client data? |
| --- | --- | --- | --- |
| `stations` | one scan point or kiosk | `id`, `client_id`, `name` 1–60 (unique per business), `place` ≤ 60, `kind` ('scan_point', 'kiosk'), `archived_at`, `created_by`, `created_at`, `updated_at` | yes |
| `station_keys` | one device key | `id`, `client_id`, `station_id`, `key_hash` (the key itself is never stored), `label` ≤ 60, `last_used_at`, `revoked_at`, `revoked_by`, `created_by`, `created_at` | yes |
| `badges` | a person's badge code | `id`, `client_id`, `person_id`, `code` (unique per business, 4–40 letters and digits), `archived_at`, `created_at` | yes |
| `scans` | one scan at a station | `id`, `client_id`, `station_id`, `key_id`, `badge_code`, `person_id` (null if unknown), `work_order_id` (null if unknown), `action` ('start', 'stop'), `scanned_at` (the device's time), `received_at`, `warnings` jsonb, `result` ('ok', 'unknown_badge', 'unknown_work_order', 'not_allowed') | yes |

Scans are add-only: no one updates or deletes one.

## Functions and views offered to other modules

| Name | Inputs | Returns or does | Who will use it |
| --- | --- | --- | --- |
| `stations_scan(key text, badge text, work_order text, action text, scanned_at timestamptz)` | a device key and what was scanned | adds one `scans` row and returns its result, the person's first name and any warnings; nothing else is readable with a device key | ESP32 scan points, kiosks |
| `stations_work_order_scans_v1` | — | a work order's scans, newest first (station, person, action, time, warnings) | jobs' Work order page |
| `stations_setup_status()` | — | 'done' when the business has a station with a live key and at least one badge | foundation's setup list |

## Rules to enforce

| Rule | Blocked case | Message (device screen or app) |
| --- | --- | --- |
| Module on | Stations add-on off | "Stations isn't turned on for your business." |
| Who manages | adding stations, making or revoking keys, setting badges: admin, or a person with the `stations` switch (on for admin and office, off for techs) | "You can't manage stations. Ask an admin to turn it on for you." |
| Key does only one thing | a device key used for anything but `stations_scan` (reading any table, view or function) | refused (no data) |
| Revoked or wrong key | a revoked, unknown or archived station's key | "This station's key isn't working. Ask the office." (no row added; counted for the office) |
| Key shown once | the key is shown only when made | "Copy this key now. You won't see it again." |
| Own business only | a key, badge or work order number from another business | treated as unknown: result 'unknown_badge' or 'unknown_work_order', and the other business sees nothing |
| Unknown badge | no live badge with that code | result 'unknown_badge': "We don't know that badge." (row kept) |
| Unknown work order | no work order with that number in the business | result 'unknown_work_order': "We can't find that work order." (row kept) |
| Done or cancelled work order | a start on a done or cancelled work order | result 'not_allowed': "That work order is done." / "That work order is cancelled." (row kept) |
| Turned-off person | a start by a turned-off person | result 'not_allowed': "This badge belongs to someone who's turned off." (row kept) |
| Certification (warn, never block) | the person lacks a certification the work order needs | result 'ok' with the warning: "<First name> isn't certified for <cert>." shown on the device and kept on the scan |
| Not on the crew (warn) | the person isn't on the work order's crew | result 'ok' with "<First name> isn't on this work order's crew." |
| Stop with no start (warn) | a stop when the person has no open start on that work order | result 'ok' with "<First name> wasn't started on this work order." (overseer, 2027-01-02, explore W2) |
| Started elsewhere (warn) | a start while the person is still started on another work order | result 'ok' with "<First name> is still started on Job <n>-<w>." The other start stays open (overseer, 2027-01-02, explore W3) |
| Empty box (kiosk) | Start or Stop with the Badge or Work order box empty | nothing is sent; the kiosk says "Scan your badge." or "Type the work order." (overseer, 2027-01-02, explore W1) |
| Badge replaced (warn) | setting a badge for someone who already has one | the form says "<Name> already has badge <code>. Saving replaces it." before Save (overseer, 2027-01-02, explore W6) |
| Forget key (kiosk) | Forget key on the kiosk | asks "Forget this station's key? The office will have to type it again." with Forget and Keep (overseer, 2027-01-02, explore W7) |
| Speed limit | more than 30 scans a minute from one key | "Too many scans. Wait a minute." (no row) |
| Clock (warn) | `scanned_at` more than 5 minutes from the server's time | result 'ok' with "This station's clock is off by <N> hours." (minutes when under an hour); lists and the board sort by `received_at` (overseer, 2027-01-01, audit E2) |
| Clock | `scanned_at` more than 24 hours from the server's time | `received_at` is used and the scan is marked "device clock wrong" |

## Screens

| Screen | Layout | What it must do |
| --- | --- | --- |
| Stations (`/m/stations`) | list | name, place, kind, live keys, last scan; Add station; Archive |
| Station page | detail | its keys (label, made, last used, Revoke), Make key (shows the key once), its last 50 scans live |
| Badges | list on the Stations page | person, code; Set badge; Archive |
| Live board | dashboard | who is started on what right now (last start with no stop), with warnings |
| Scans on the Work order page | piece | the work order's scans (from `stations_work_order_scans_v1`) |
| Kiosk (`/kiosk`) | full screen | enter a key once (kept on that tablet); then scan badge, scan or type the work order, press Start or Stop; big result and warnings; no menu, no other page |

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** no · **After:** foundation, people · **Add-on:** yes

| What the owner enters or imports | Saved in | Missing means (blocked feature and its message) |
| --- | --- | --- |
| a station with a key, and badges | `stations`, `station_keys`, `badges` | nobody can scan: "Add a station and give people badges first." |

`stations_setup_status()` says "done" when: the business has a station that isn't archived with a key
that isn't revoked, and at least one live badge.

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Every rule above | `db/tests/stations.sql` | each block, result and message as listed |
| A key reads nothing | `db/tests/station_key_wall.sql` | with a device key, every table and view gives nothing and every other `stations_*` function is refused; foundation's `definer_anon.sql` covers every other function (overseer, 2027-01-01, audit E10) |
| Isolation | `db/tests/stations_isolation.sql` and foundation's isolation test | Other Shop's key, badge and work order numbers are unknown to Grand River and the reverse |
| Simulator | `firmware/sim/test_sim.py` | the simulator scans start and stop with Grand River's key, gets 'ok' and the warning for an uncertified person; a revoked key gets the key words |
| Firmware builds | `firmware/` build check (ESP-IDF in a container if available; else marked skipped with the reason) | the scan-point firmware compiles |
| Screens | e2e spec (shell places it) | Dana adds a station, makes a key (shown once), sets Tom's badge; the kiosk scans a start; the live board and Work order page show it with Tom's warning; a tech sees no Add station |
| Known answer | `tests/known_answer/` new step | the fake shop's kiosk scans Marcus starting the seeded work order; the live board shows him on it |

The fake shop gets two stations ("Front bench" kiosk, "Bay 2" scan point), a key for each (test keys
in the seed only), and badges for Marcus, Sofia and Tom.

## Done when

- [ ] Every test above passes, and the full suite and the isolation test pass
- [ ] MODULE.md describes what's built; DEPENDENCIES.md lists the function and view and their readers
- [ ] The firmware README says how to flash a scan point and set its key

## Open questions for Derek

1. Should a scan ever become a time entry by itself? (6.2 says no: a person approves, later.)

## Changes

- 2026-12-31: first version, approved by the overseer under Derek's go-ahead of 2026-12-31.
