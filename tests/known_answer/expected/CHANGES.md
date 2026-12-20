# Changes to the known answers

Every change to a file in this folder: date, what, why, and Derek's OK. Changing an expected
answer to make a run pass is never allowed; if a real step gives a different answer, the real
step is wrong until Derek says otherwise (`../SPEC.md`).

| Date | Step | What changed | Why | Derek's OK |
| --- | --- | --- | --- | --- |
| 2026-12-05 | all | First answers, written from the SPEC's step table (approved 2026-12-01) | Slice (e), Phase 0 | SPEC approved 2026-12-01 |
| 2026-12-07 | 5, 6, 7 → 5p, 6p, 7p | Parts keys moved, values unchanged: `parts_allocated` and `stock_change` from 5 to 5p; `parts_used` from 6 to 6p (with `saved_on_device` and `synced`); `parts_used` from 7 to 7p | So 5 to 7 (jobs) can be real in Phase 2 before inventory (Phase 3) exists | Phase 2 question Q3, 2026-12-07 (SPEC.md, a1e1612) |
| 2026-12-17 | 10 (new) | New step "Ask": Priya asks "How many open jobs are there?" with ai's fake model; the answer is Grand River's 20 open jobs, the same as her Jobs list, logged once | ai's slice (o) (modules/ai/SPEC.md "Tests": the known-answer step Ask, real) | ai SPEC approved 2026-12-12; this step's row waits for the overseer's SPEC.md line |
| 2026-12-18 | 8s (new) | New step "Suggest techs": Priya presses it with ai's fake model; every pick is on scheduling_who_can_do for an open job that day; she approves one and the job is on that person's schedule, decided and assigned by her; Olive (Other Shop) sees none of it and can't approve another. Runs after 8 and before 9, so steps 1 to 8 are untouched; no existing answer changed | Phase 4 test plan T2 | Derek, 2026-12-18 (overseer note 2026-12-18-overseer-known-answer-suggest); the SPEC.md row waits for the overseer |
| 2026-12-20 | 4a, 4b | No longer refused: `blocked` false; the job is saved as scheduled to the same tech on the same day, and a new `warning` holds what the refusal named (tech, day, missing certifications, Lockout/tagout's expiry). 4c unchanged (no warning) | Slice 5.2: certifications warn, never block | Derek, 2026-12-19 (Phase 5 proposal); slice 5.2 approved 2026-12-20 |
| 2026-12-20 | 11, 11a, 11b (new) | New steps after 10: Acme's lathe move, five work orders built through the app's own calls on today + 14; WO 4 has a Rigging holder (no warning), WO 5 has none (the warning). The job number is read back (next after step 3's). Nothing before step 11 changes; no seed change | Slice 5.2 spec "Fake shop" (one known-answer step for each of WO 4 and WO 5) | Slice 5.2 approved by Derek 2026-12-20; the overseer chose the run over the seed (2026-12-20) |
| 2026-12-20 | 11 | Work orders 2 to 5 are now `scheduled` (were `open`): they have a day and a supervisor, and jobs 976890e / scheduling b2b6a82 now set them scheduled | Slice 5.2 fix: a work order with a day and a supervisor is scheduled | Overseer, 2026-12-20 (after shell asked whether `open` was intended) |
