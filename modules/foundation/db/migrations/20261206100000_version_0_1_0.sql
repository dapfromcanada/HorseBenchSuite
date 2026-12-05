-- Foundation 0.1.0: Phase 0 is finished (modules/foundation/SPEC.md, "Done when").
-- Add-only: sets the version row that 20261201120000_client_wall.sql made at 0.0.1.

update public.module_versions set version = '0.1.0', updated_at = now() where module = 'foundation';