# SPEC: module backoffice

Backoffice had no SPEC.md before slice 5.10 (what it does today is in `MODULE.md`). This file starts with the 5.10 section; earlier work is described in `MODULE.md` and the phase specs.

## Slice 5.10: email for each overage (Derek approved 2026-12-23)

The full spec is `oversight/SPEC_DRAFT_5_10_people_screens.md`, approved by Derek on 2026-12-23 ("Approve all three"), with the suggested small points. It is part of this SPEC. This module's parts:
- backoffice emails our side for each `foundation_plan_overages` row not yet emailed, then sets `emailed_at`; a failed email is tried again; a fake mailer in tests; the address is a setting on our side, never in code or Git.
