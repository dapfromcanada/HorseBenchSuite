-- money 0.3.0: the version for the Phase 4 work (X1 to X3 blocks, C2 person check before it,
-- X9 and void wording on the screens). Derek approved the bump 2026-12-18 (DECISIONS).
-- No table, function or rule changes here.
update public.module_versions set version = '0.3.0', updated_at = now() where module = 'money';
