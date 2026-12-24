# SPEC: people, Phase 1

**Status:** approved by Derek 2026-12-05 · **Phase:** 1 · **Depends on:** foundation

SPEC.md says **what to build and how it's tested**. MODULE.md says **what is actually built
now**. The overseer compares the two. A spec changes only when Derek decides; record the change
under "Changes" with the date and why.

## Goal, in one sentence

Each business keeps a training matrix (which certifications exist, who holds each one, from
when and until when), and other modules can ask "is this person certified for these on that
day?" and get a plain answer naming anything missing or expired.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| The people themselves are foundation's `users` rows. This module adds certifications to them; it never copies names, emails or roles | One list of staff; foundation already owns sign-in, roles and invites | `docs/DEPENDENCIES.md` (users: foundation) |
| A certification's expiry is checked against **the day of the work**, never today | A cert that is valid today but expires before the job date must still block | `modules/people/CLAUDE.md`; `tests/known_answer/SPEC.md` step 4b |
| Issue and expiry are **dates** (`date`), in the business's own time zone. "Expires Dec 12" means valid on Dec 12, not valid on Dec 13 | Certificates carry a day, not a time | this spec |
| No expiry date means it never expires | Some certifications don't lapse (a trade ticket) | this spec |
| Certification kinds are archived, never deleted, once anyone holds one or a job type needs one | Deleting a kind a job type needs would make the check pass with nothing to check: a wrong "OK" | this spec; root `CLAUDE.md` (worst bug #2) |
| Only an Admin or office person enters certifications; a tech can see their own but never change them | A person must not be able to certify themselves | this spec |

## In scope / not in scope

**In:**
- Certification kinds per business (the matrix's columns): name, notes, archived.
- Who holds each one: person, kind, issued on, expires on (or never), a note.
- The check other modules call: `people_missing_certifications(person, kinds, on_day)`.
- Screens: People (list), Person (detail, with their certifications), Certifications (the kinds),
  the training matrix, and the forms to add or change them.
- Setup step "Certifications".
- Loading `supabase/seed/data/certifications.json` into the fake shops (by the shell session,
  once the tables exist).

**Not in (and where it goes instead):**
- Inviting people, roles, disabling someone: foundation (already built; the People screen links
  to them when foundation's invite screen exists).
- Uploading a photo or PDF of the certificate: later (needs file storage; Derek 2026-12-05).
- Expiry reminders by email: later (needs a scheduled job on our side; Derek 2026-12-05).
- Timesheets: Phase 2 with field work.
- Time off and availability: scheduling, later.

## Tables

All are client data: `client_id`, set up with `foundation_protect_table` (row rules, fill-in
trigger), so the isolation test covers them automatically.

| Table | What one row is | Columns (type, rule) | Client data? |
| --- | --- | --- | --- |
| `certification_kinds` | One kind of certification a business tracks ("Lockout/tagout") | `id` uuid; `client_id`; `name` text, required, trimmed, unique per client ignoring case; `notes` text; `archived_at` timestamptz (null = in use); `created_at`, `updated_at` | yes |
| `person_certifications` | One person holding one kind | `id` uuid; `client_id`; `user_id` uuid → `users.id`, required, same business; `kind_id` → `certification_kinds.id`, required, same business; `issued_on` date, required; `expires_on` date, null = never; `note` text; `created_at`, `updated_at`, `updated_by` | yes |

- One row per person per kind (`unique (user_id, kind_id)`). A renewal changes the dates on the
  same row; the old dates are kept in `audit_log` (`foundation_audit()` on both tables).
- No deletes from the app on `certification_kinds` (archive instead). Deleting a person's
  certification row is allowed for an Admin or office person (a cert entered by mistake), and is
  audited.

## Functions and views offered to other modules

| Name | Inputs | Returns or does | Who will use it |
| --- | --- | --- | --- |
| `people_missing_certifications(user_id, kind_ids uuid[], on_day date)` | a person, the kinds needed, the day of the work | One row per problem: `kind_id`, `kind_name`, `problem` (`missing`, `expired`, `not_yet_valid`, `archived`), `expires_on`. **No rows = certified that day.** A person who isn't an active member of the caller's business returns one row with problem `not_active`. Refused when nobody is signed in | `scheduling` (every assign and reschedule, and the live check on each assignment); `jobs` (before marking done, later before check-out) |
| `people_certification_v1` (view) | | `user_id`, `kind_id`, `kind_name`, `issued_on`, `expires_on`, `archived` (the kind), own business only | `jobs` (job type screen shows who can do it), `scheduling` (the "who can do this job" picker), `reports` |
| `people_certification_kind_v1` (view) | | `id`, `name`, `archived` (own business only) | `jobs` (a job type's required certifications) |
| `people_setup_status()` | none | (`done`, `missing`), see Setup step | `foundation_setup_overview()` |

Rules for the check, all decided here so every caller gets the same answer:
- `on_day` is required; a null day is refused ("A day is needed to check certifications."), never
  treated as today.
- Valid on a day when `issued_on <= day` and (`expires_on` is null or `day <= expires_on`).
- A kind that has been archived counts as a problem (`archived`) if a caller still asks for it.
- An empty `kind_ids` list returns no rows (nothing needed), but the person must still be active.

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| Only an Admin or office person changes the matrix | A tech adds, changes or deletes any certification or kind (their own included) | "Only an admin or office staff can change certifications." |
| Names are needed and unique | Empty name; a second "lockout/tagout" when "Lockout/tagout" exists | "Add a name." / "There's already a certification called Lockout/tagout." |
| Expiry can't be before issue | `expires_on < issued_on` | "The expiry date can't be before the issue date." |
| Issue date is needed | Saving with no issue date | "Add the date it was issued." |
| A person holds a kind once | Adding a second "Welding" row for Sofia | "Sofia Duarte already has Welding. Change the dates on it instead." |
| Same business only | A row whose `user_id` or `kind_id` belongs to another business | "This record belongs to another business." (foundation's wall) |
| Kinds aren't deleted | Deleting a `certification_kinds` row from the app | "Certifications can't be deleted. Archive it instead." |
| An archived kind can't be given out | Adding a person's row for an archived kind | "Lockout/tagout is archived. Bring it back first." |
| Off means off | Any write while `people` is off for the business (`foundation_module_is_on`) | "People isn't turned on for this business." (people is core, so this only guards against a bad switch) |

## Screens

All in `modules/people/ui/`, added to the app shell's routes. Words follow `GUI_Standards.md`.

| Screen | Layout | What it must do |
| --- | --- | --- |
| People | List page | Everyone in the business (from `foundation_user_v1`): name, role, status, and a count "3 certifications, 1 expiring soon". Search by name. Tap or click opens Person |
| Person | Detail page | Name, role, status badge; a "Certifications" tab listing each: kind, issued, expires, a status badge (Valid / Expires in N days / Expired). "Add certification" for Admin and office. A tech sees their own page read-only |
| Certification form | Form | Kind (choice), Issued on, Expires on (blank = never expires, said in words under the field), Note. Each rule above checked when leaving a field and on Save |
| Certifications | List page | The kinds: name, how many people hold it (valid today), archived or not. "Add certification type"; Archive / Bring back |
| Training matrix | List page | One row per person, one column per kind, each cell Valid / Expires soon / Expired / blank. On touch, one card per person listing what they hold. Filter: show only expired or expiring |

"Expires soon" means within 30 days of today.

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** no · **After:** foundation · **Add-on:** no

| What the owner enters or imports | Saved in | Missing means (blocked feature and its message) |
| --- | --- | --- |
| The certification kinds the business tracks, or "We don't track certifications" | `certification_kinds`, and a `tracks_certifications` choice saved per business in a `people_settings` table (client data) | Nothing is blocked: job types simply require none. The setup list shows "Not done" until one or the other is chosen |
| Who holds each (optional at setup) | `person_certifications` | Nothing blocked; scheduling will refuse people without the certifications a job needs, naming them |

`people_setup_status()` says "done" when the business has at least one certification kind that
isn't archived, **or** has chosen "We don't track certifications". Missing: "Add the
certifications your people hold, or say you don't track them."

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Isolation | foundation's `isolation.sql` (finds the new tables itself) | Passes with both tables in it; nothing to add |
| The check | `modules/people/db/tests/check.sql` | On the seed: Tom, Hydraulics repair + Lockout/tagout, today+2 → no rows; today+10 → one row, Lockout/tagout, `expired`, expires today+7; Jordan → two rows, both `missing`; Mei, CNC lathe, today → `expired`; the day of expiry itself → valid; a day before `issued_on` → `not_yet_valid`; a disabled person → `not_active`; a person from the other business → `not_active`, never their certs; null day → refused with its message; no one signed in → refused |
| Rules | `modules/people/db/tests/rules.sql` | Every blocked case in "Rules" is refused with its message, for a tech and (where it applies) for an Admin; Admin and office can add, change and delete a person's row; renewals leave the old dates in `audit_log` |
| Setup | `modules/people/db/tests/setup.sql` | A brand-new business: "not done" with the missing line; after one kind: done; after "we don't track": done; Grand River and Other Shop: done |
| Seed | `tools/check_seed.py` (shell session) | The 16 rows from `certifications.json` are loaded with real dates; Tom's Lockout/tagout expires on seed day + 7 |
| Screens | Playwright, `apps/web/tests/` (shell session adds routes; people session the screens) | People, Person, form and matrix, light and dark, desktop and phone; a tech sees no "Add certification"; the form shows each rule's message |

## Done when

- [ ] Both tables exist with row rules through `foundation_protect_table`, audited
- [ ] `people_missing_certifications` gives the answers in "The check" above
- [ ] All rules refuse with their messages; a tech can't change anything
- [ ] The setup step is registered and its check passes both ways
- [ ] The seed loads `certifications.json`; `check_seed.py` passes
- [ ] Screens built, screenshot images approved by Derek
- [ ] Views and functions listed in `docs/DEPENDENCIES.md`; `module_versions` shows people `0.1.0`
- [ ] Full suite passes, including isolation and the known-answer runner

## Open questions for Derek

None right now. Answered (Derek, 2026-12-05): Admin and office enter certifications, techs only view; no certificate photos or PDFs yet; no expiry reminder emails yet; "expires soon" is 30 days.

## Changes

- 2026-12-05: first draft (overseer), from the business plan, the fake shop data and
  `tests/known_answer/SPEC.md`
- 2026-12-05: approved by Derek, with the overseer's recommended answers to every open question (listed above). Changes from here on need his OK and a dated line here
- 2026-12-12: a tech reads only their own certifications in the database too, not just on screen; office and admin still see everyone (Derek, outside audit C3: "Yes, own only"). Tested as Tom: other people's rows are 0.
- 2026-12-12: nobody may add, change or remove their own certification, except an Admin who is the only active person in the business (a solo shop). Refused with "You can't enter your own certification. Ask another Admin or office person." Checked in the database; tests as Priya (refused), Dana with others in the business (refused), and a solo Admin (allowed). (Derek, exploratory pass E1: "Only a solo shop's admin").
- 2026-12-17: a person, not an agent, makes every change to certifications, certification kinds and the "We don't track certifications" choice (it turns the certification check off for the business). An agent gets "A person has to do this." Checked in the database; tests as Priya with the agent mark (refused) and without it (allowed). (Derek, outside audit C2, 2026-12-12; the choice added 2026-12-17.)


## Phase 5, slice 5.1: roles and switches (approved by Derek 2026-12-19)

Full draft as approved: `oversight/SPEC_DRAFT_5_1_roles_switches.md`. People builds step 2, after foundation's step 1 is merged.

### Screens

| Screen | Module | What it does |
| --- | --- | --- |
| Person page, Permissions tab | people | Each permission: its plain label and three choices: Default (shows on or off), On, Off. Only an admin can change it; others see it read-only. Saving shows "Saved. Sam can now receive stock." |
| Settings, Permissions | foundation (shell route) | The shop defaults: one column per role, office and tech. Admin only |
| People, Invite person | people | Name, email, role. Past the plan's people limit it refuses: "Your plan allows 10 people. Contact us to add more." |
| Person page actions | people | Change role, Turn off, Turn back on, Send invite again. Admin only. Turning off someone with scheduled work is allowed; that work shows as a problem (today's behaviour) |

People's own switch-over: recording other people's certifications asks `foundation_caller_can('certifications')`. The read rule on person records (own or office) stays on the office check. Since 2026-12-24 (Derek's D5 answer, overseer) reading another person's certifications needs `certifications` (admins always have it); everyone reads their own; without it the screens say "Not shown" and "You can't see <name>'s certifications. Ask an admin to turn it on for you." Tests: each screen in light and dark on desktop, tablet and phone; Invite one under and at the plan limit; the Permissions tab read-only for office and tech; `certifications` both ways (a tech with it on is allowed, an office person with it off is refused), with the no-self-certify rule unchanged.

## Slice 5.10: People screens (Derek approved 2026-12-23)

The full spec is `oversight/SPEC_DRAFT_5_10_people_screens.md`, approved by Derek on 2026-12-23 ("Approve all three"), with the suggested small points. It is part of this SPEC. This module's parts:
- people shows the over-the-limit sentence, the Cancel invite button and confirm box, and the turn-off box's open work order sentence (from scheduling's view).
