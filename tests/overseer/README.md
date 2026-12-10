# The overseer's probes

Break-it checks the overseer writes when it verifies a slice, kept here so anyone can rerun them
(outside audit B3, 2026-12-10). Each is plain SQL run as `postgres` against a **freshly seeded**
local database; it signs in as the fake shop's people by setting the JWT claims, tries what must
be refused or must hold, prints one line per check, and rolls everything back.

| File | Slice | What it checks |
| --- | --- | --- |
| `probe_slice_f.sql` | (f) | customers and people: the client wall, office-only changes, imports |
| `probe_slice_g.sql` | (g) | jobs and job types: numbers, required certifications, office-only |
| `probe_slice_h.sql` | (h) | scheduling: the cert check on the work day, assignments only through functions |
| `probe_open_jobs.sql` | (f)/(h) | customers' open-jobs counts match jobs |
| `probe_slice_i.sql` | (i) | field work: check-out, check-in once, needs review, recall |
| `probe_slice_j.sql` | (j) | the tablet's checkout state and the seeded out jobs |
| `probe_slice_k.sql` | (k) | money and inventory: approval by a person only, isolation, arithmetic, stock rules |
| `probe_prices_menu.sql` | part prices, menu per person | a tech gets no price, cost or audit row unless the admin's switch allows prices; menus follow role and admin choices; no cross-business reads |

Run them all, with the rest of the suite: `.\tools\run_all.ps1` (Windows PowerShell). One alone:

```powershell
Get-Content tests\overseer\probe_slice_k.sql -Raw | docker exec -i supabase_db_HorseBenchSuite psql -U postgres -d postgres -q
```

Each ends with `PROBES: N passed, N failed` (slice f prints `TOTAL N pass, N fail`). A probe
that no longer matches the seed is the overseer's to update, with the reason in the commit.
