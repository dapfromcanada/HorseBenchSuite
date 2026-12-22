# Phase 5 proposal, part 2: Derek's nine answers

Proposal for Derek. **Nothing here is built, and no code, SPEC or test has changed.** Written
2026-12-22 by the rules-review session, from Derek's nine answers of 2026-12-21
(`oversight/RULES_REVIEW_2026-12-19.md`, bottom; `docs/DECISIONS.md:178`). It adds to
`oversight/PHASE5_PROPOSAL_2026-12-19.md` and changes two of its small points (5 and 2).

Marks: **[confirmed]** the code or the owner's doc says so and I read it; **[inference]** my
reasoning, treat it as a question. No test was run for this proposal (nothing was built).

## In short

| # | Derek's answer | Today | Work |
| --- | --- | --- | --- |
| 1 | Only admins invite people and turn them off | Built that way | None |
| 2 | Turning off a person with work scheduled: allow and warn | Allowed; the work shows as a problem afterwards | Small: say it before the admin confirms |
| 3 | Inviting past the plan's limit: let it through and tell us | **Refused** | **Rule change** (foundation, people, backoffice) |
| 4 | A turned-off person doesn't count toward the limit | Built that way | None |
| 5 | Wrong sign-in email: admin fixes it before the invite is accepted, then us | Admin can't; only our side | Small new piece: "Cancel invite" |
| 6 | One person on two work orders the same day: warn only when the times overlap | No such warning | New warning (scheduling) |
| 7 | More parts than the shelf holds: let it through and flag "Count this part" | **Refused** online; allowed from the tablet | **Rule change** (inventory) |
| 8 | A truck is just another stock location | Locations exist; stock can't move between them | New piece: "Move stock" (inventory) |
| 9 | A tech sees other people's names on jobs, names only | **"Someone else"** | **Rule change** (foundation, jobs) |

Three answers change rules that are built and tested today: **3, 7 and 9**. (My note of
2026-12-21 said two, 7 and 9. Slice 5.1 had built the invite refusal by then, so 3 is a third.)

## Already built as answered: 1 and 4

- **1.** Inviting, roles and turning people off stay admin only, never a switch
  (`modules/foundation/MODULE.md:176`; `oversight/SPEC_DRAFT_5_1_roles_switches.md:37`) [confirmed].
- **4.** A seat is a person who is active or invited; a turned-off person holds none
  (`modules/foundation/MODULE.md:69`, `:183`) [confirmed].

## A. More parts than the shelf holds (answer 7): rule change

**Today.** Putting parts on a job or work order from the office, and recording parts used
online, are refused when the location is short: "Only 2 of SK-220 are in Shop."
(`modules/inventory/SPEC.md:76`; `modules/inventory/MODULE.md:66`, `:85`) [confirmed]. The tablet
is never refused: stock goes below zero and the part shows "Count this part: stock went below
zero." (`modules/inventory/SPEC.md:83`; `MODULE.md:92`) [confirmed].

**Proposed.** One rule everywhere: the move is saved, the location may go below zero, and the
part is flagged "Count this part". The person sees it right then: "Saved. Count this part: Shop
now shows -2 of SK-220." The flag stays on the Parts list and the Part page until someone counts
the part.

**Stays refused.** Returning more than is on the job ("Only 1 of SK-220 is on this job.",
`MODULE.md:88`) and parts on a work order that's done. Those aren't about the shelf.

**Risk.** Worst bug 2 is "a warning that should have shown and didn't". Once nothing is refused,
the flag is the only signal, so the tests must prove it shows at the moment of saving, on the
list and on the part, and clears only by a count.

**Tests that change (need Derek's yes, `[test-change]`).** `modules/inventory/db/tests/stock.sql`,
the lines that expect "Only 2 of SK-220 are in Shop." become "saved and flagged"; slice 5.3's
tests for the same refusal per work order [inference: exact lines for the inventory session to list].

**Size.** Small. Inventory only.

## B. Techs see other people's names (answer 9): rule change

**Today.** A tech reads only their own `users` row; office and admin read everyone in the
business (`modules/foundation/MODULE.md:23`, audit C3) [confirmed]. So on the Jobs list a tech
sees "Someone else" for work that isn't theirs (`modules/jobs/ui/rules.ts:413`;
`modules/jobs/tests/pass3.test.ts:19-20`; `modules/jobs/tests/e2e/jobs-pass3.spec.ts:40`, `:49`)
[confirmed]. The tablet packet already shows crew names only
(`oversight/SPEC_DRAFT_5_3_field_work.md:65`) [confirmed].

**Proposed.** Foundation offers one names-only view: person id and full name, for people in the
signed-in person's own business, and nothing else. The `users` rule stays as it is, so email,
role and status stay hidden from techs. Jobs and scheduling show the name where they show
"Someone else" now.

**Risk.** Worst bug 1. The new view must be behind the client wall and join the isolation test
and the every-view check (C11). `own_only.sql` keeps proving a tech can't read anyone else's
email.

**Tests that change.** The three jobs test lines above ("Someone else" becomes the name).
Foundation's `own_only.sql` stays, with new lines for the view.

**Size.** Small. Foundation first, then jobs and scheduling.

## C. Inviting past the plan's limit (answer 3): rule change

**Today.** An admin's invite and "Turn back on" are refused at the plan's limit: "Your plan
allows 10 people. Contact us to add more." (`modules/foundation/MODULE.md:102`, `:137`, `:183`;
`modules/people/MODULE.md:38`) [confirmed]. Slice 5.1 built this from the first proposal's small
point 5 ("Refuse"); Derek's answer of 2026-12-21 replaces it.

**Proposed.** The invite and Turn back on go through. The admin sees: "Sam is invited. You now
have 11 people; your plan covers 10. We'll contact you about your plan." Foundation writes one
row per time a shop goes over (which shop, how many, the plan's number, who, when), readable
only by our side. Our side gets an **email each time** a shop goes over (Derek, 2026-12-22:
"email"); backoffice sends it from that row.

**Risk.** Low for the two worst bugs: this is our billing, not a shop's data or a safety check.
The row must never be readable by another shop (isolation test).

**Tests that change.** `people_actions.sql` and `test_invite_user.py` (409 `limit` becomes
"allowed and recorded"), people's `person_actions.test.ts`, the 5.1 spec's "Invite limit" test,
and the Invite screenshots.

**Size.** Small to medium. Foundation, people, backoffice.

## D. Truck stock: move between locations (answer 8): new

**Today.** Stock locations exist (the seed has "Shop") and every move names one
(`modules/inventory/SPEC.md:48-49`) [confirmed]. The move kinds are receive, count, allocate,
use and return (`modules/inventory/db/migrations/20261209500000_inventory_phase3.sql:156`)
[confirmed]. There is no way to move stock from one location to another.

**Proposed.** A truck is a location like any other ("Truck 2"). A new "Move stock" action on
the Part page: part, from, to, how many. It writes two moves that share one id, out of one
location and into the other, so the history shows it as one move. Add-only: two new kinds are
added to the list; nothing is renamed. Who: people with the `stock` switch.

**Follows answer 7.** Moving more than the "from" location holds is saved and flagged "Count
this part", the same as everywhere else (Derek, 2026-12-22: "Go through and flag it").

**Size.** Small to medium. Inventory only.

## E. Overlapping times for one person (answer 6): new warning

**Today.** A person can be on several work orders in a day; the only limit is 24 hours of time
per person per day (`modules/jobs/MODULE.md:113`) [confirmed]. Scheduling's warnings cover
certifications and planning (`modules/scheduling/MODULE.md:63-65`) [confirmed]; a search of
scheduling's docs finds no overlap warning. Suggest techs already avoids overlaps
(`modules/ai/SPEC.md:179`) [confirmed].

**Proposed.** When one person is on two work orders the same day and both have a start time
and an expected length that overlap, scheduling adds a warning: "Sam is also on WO 1347-2 from
9:00 to 11:00." It warns, never blocks. It shows where the other warnings show: after saving,
on the work order and on the Schedule list. No start time on either one: no warning.

**Size.** Small. Scheduling only.

## F. Wrong email on an invite (answer 5): small new piece

**Today.** A sign-in email changes only on our side (`modules/foundation/SPEC.md:203-204`)
[confirmed]. The Person page has Change role, Turn off, Turn back on and Send invite again
(`modules/people/MODULE.md:159`) [confirmed]; undoing an invite exists but only for our side
(`foundation_undo_invited_user`, `modules/foundation/MODULE.md:76`) [confirmed].

**Proposed.** A "Cancel invite" action for an admin, only while the person is still "invited"
and has never signed in. It removes the invite the same way our side's undo does, and frees the
email. The admin then invites the right email. After the person has signed in, changing the
email stays with us, as today.

**Size.** Small. Foundation, people.

## G. Turning off a person with work scheduled (answer 2): small

**Today.** Allowed; their work then shows as a problem
(`oversight/SPEC_DRAFT_5_1_roles_switches.md:66`) [confirmed]. I found nothing in
`modules/people/ui/PersonActions.tsx` that tells the admin before they confirm [inference: a
search for "scheduled" there found nothing].

**Proposed.** The confirm box says it first: "Sam is on 3 work orders that aren't done. They'll
show as problems until someone else is put on them. Turn Sam off?"

**Size.** Very small. People (reads scheduling's view).

## Build order (each: spec approved by Derek, then build, full test, merge)

| Slice | What | Why here |
| --- | --- | --- |
| 5.8 | A (shelf) and D (move stock) | Both inventory; D uses A's rule |
| 5.9 | B (names) and E (overlap warning) | Both show on the schedule |
| 5.10 | C (over the limit), F (cancel invite), G (turn-off warning) | All on the People screens |

They come after 5.6 (billing) and 5.7 ("to buy" list), which are already planned. None of them
blocks 5.6. Derek may want 5.8 sooner if shops will keep parts on trucks from day one.

## Questions for Derek (one line each)

1. When a shop goes over its plan, how do you want to be told: a list you check, or an email each time?
   **Answered 2026-12-22: "email"** (Derek, passed on by the overseer session). So piece C sends
   our side an email each time a shop goes over; the row is still written, as the record. Which
   address it goes to is a setting on our side, never in code or Git.
2. Should "Move stock" follow the same rule as answer 7 (let it through and flag), or refuse when the "from" location is short?
   **Answered 2026-12-22: "Go through and flag it"** (Derek, passed on by the overseer session).
   So piece D saves the move and flags "Count this part", as proposed.
3. Is the order above fine, after billing (5.6) and the "to buy" list (5.7)?
   **Answered 2026-12-22: "Yes, that order"** (Derek, in this session). So 5.8, 5.9 and 5.10
   follow 5.6 and 5.7.

**All three questions are answered.** Next: the overseer drafts each slice's spec for Derek's
approval; nothing is built or changed until then.

## Nothing else is open from the review

The two items I had marked "partly settled" are settled: who approves a quote (the
`approve_quotes` switch, slice 5.5, `docs/DECISIONS.md:172`) and the list of switches (slice
5.1, `oversight/SPEC_DRAFT_5_1_roles_switches.md:19-35`) [confirmed].
