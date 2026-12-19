-- inventory 0.2.3: Phase 4 words (migration 20261218200100: duplicate location sentence, archived parts
-- take no edit, Receive or Count). Derek approved the bump, DECISIONS 2026-12-18.
update public.module_versions set version = '0.2.3', updated_at = now() where module = 'inventory';
