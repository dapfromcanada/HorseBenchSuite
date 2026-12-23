# Slice 5.10 spec draft: over the plan's limit, Cancel invite, and the turn-off warning

**Approved by Derek 2026-12-23 ("Approve all three"), with the suggested small points.** Written by the overseer on 2026-12-23 from Derek's
answers 3, 5 and 2 and their follow-up (`oversight/PHASE5_PROPOSAL_NINE_ANSWERS_2026-12-22.md`,
parts C, F and G; `docs/DECISIONS.md` 2026-12-21 and 2026-12-22):
- inviting past the plan's limit: **let it through and tell us**, by **email each time**;
- a wrong sign-in email: the admin fixes it before the invite is accepted, then us;
- turning off a person with work scheduled: **allow and warn**.

It builds on 5.1 to 5.9. Once Derek approves it, it goes into the foundation, people, backoffice
and shell SPECs with a dated line.

## What changes, in plain words

- **Going over the plan's people limit is allowed.** Today an admin's invite, or Turn back on,
  is refused at the limit: "Your plan allows 10 people. Contact us to add more." From now on it
  goes through, and the admin sees: "Sam is invited. You now have 11 people; your plan covers
  10. We'll contact you about your plan."
  - **We get an email each time** a shop goes over: which shop, how many people, the plan's
    number, who did it, and when. The address is a setting on our side, never in code or Git.
  - Each time is also kept as a record that **only our side** can read.
- **Cancel invite** on the Person page, for an admin, only while the person is still "invited"
  and has never signed in. It removes the invite the same way our side's undo does, and frees
  the email. The admin then invites the right email. Once the person has signed in, changing
  their email stays with us, as today.
- **Turn off warns first.** The confirm box says: "Sam is on 3 work orders that aren't done.
  They'll show as problems until someone else is put on them. Turn Sam off?" Nothing on any
  work orders: the box is as today.
- **Not in 5.10:**
  - plans and billing for our side (we contact the shop ourselves);
  - an admin changing a signed-in person's email.

## What stays exactly as today

- Only an admin invites, cancels invites, and turns people on or off.
- A seat is a person who is active or invited. A turned-off person holds none.
- Turning off is allowed, and the work then shows as a problem.
- The client wall: the over-the-limit record is never readable by any shop.

## Tables (add-only)

| Table | Owner | Change |
| --- | --- | --- |
| `foundation_plan_overages` | foundation | **New:** `client_id`, `people_count`, `plan_max_people`, `by_user_id`, `at`, `emailed_at` (null until sent). Read and written only by our side and the database's own functions; no app user reads it |

## Rules

| Rule | Owner | Test |
| --- | --- | --- |
| Invite and Turn back on past the limit: saved, the overage row written in the same save, the answer carries the "We'll contact you" sentence | foundation, people | pgTAP, Python (invite-user), screen test |
| One overage row each time a save takes the shop past its plan (not one per day) | foundation | pgTAP |
| No shop can read the overage rows, its own included | foundation | pgTAP, isolation test |
| Backoffice emails our side for each row not yet emailed, then sets `emailed_at`. A failed email stays unsent and is tried again; the invite itself never fails because of it | backoffice | Python tests with a fake mailer (no real email in tests) |
| Cancel invite: admin only, person still invited and never signed in, own shop. After a sign-in: "Sam has signed in. To change the email, contact us." | foundation, people | pgTAP both ways, Python |
| Cancel invite removes the invite as our side's undo does: the person, their sign-in and their login in the directory | foundation | pgTAP, Python |
| The turn-off box counts the person's work orders that aren't done or cancelled (as supervisor or crew), and still lets the admin go ahead | people (reads scheduling's view) | screen test |

## Screens

- **Invite person and Turn back on:** no refusal at the limit. After saving, the "We'll contact
  you" sentence in a yellow box.
- **Person page:** a **Cancel invite** button for an invited person who hasn't signed in (admin
  only), with a confirm box: "Cancel Sam's invite? The invite link stops working and you can
  invite the right email."
- **Turn off:** the confirm box gets the work-order sentence when there is work.
- The overseer approves the screenshots.

## Fake shop

- **The seed:** no change. Tests put Grand River on a test-only plan near its limit, as slice
  5.1's test does today.
- **New known-answer step 17:**
  1. Dana invites one person past the plan. It's saved, the sentence shows, and one overage row
     is written. Backoffice's fake mailer gets one email.
  2. Dana cancels that invite before it's accepted. The person and the sign-in are gone.
  3. Dana opens Turn off for Marcus, and the box names his open work orders. She cancels.
  4. An Other Shop person can't read the overage row.

## Tests that change (your yes needed: they expect today's refusal)

- **foundation:** `people_actions.sql` and the 5.1 "Invite limit" test lines: refused becomes
  "allowed and recorded".
- **foundation (Python):** `test_invite_user.py`, the 409 `limit` cases become 200 with the
  overage.
- **people:** `person_actions.test.ts` and the Invite screenshots.
- Each module lists the exact lines before changing them, with `[test-change]`.

## Build order

1. **foundation:** the overage table, the changed limit check, Cancel invite, and invite-user.
2. **people** and **backoffice**, side by side:
   - people's screens: the sentence, Cancel invite, and the turn-off warning;
   - backoffice's email of each overage, with a fake mailer in tests.
3. **shell:** known-answer step 17 and the screenshots.
4. **everyone else:** nothing; they run their tests.

## Small points, suggested answers (OK or change)

| # | Point | Suggested |
| --- | --- | --- |
| 1 | Turn back on past the limit | Allowed and recorded, the same as an invite |
| 2 | One email per overage, or one a day | One each time (Derek: "email") |
| 3 | Can the shop see its overage list? | No, only we can. The admin sees the sentence at the moment it happens |
| 4 | Cancel invite after a sign-in | No; contact us, as today |
| 5 | The turn-off box counts which work | Work orders not done or cancelled, as supervisor or crew |

## Clarified after approval

- 2026-12-23 (overseer, from foundation's question): the client isolation test needs rows for every client table in both fake shops, so shell seeds one overage row per shop, already emailed (`emailed_at` set), so backoffice never sends for them. This replaces "The seed: no change". isolation.sql doesn't change.
