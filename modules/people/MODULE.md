# MODULE: people

**Version:** 0.7.1 · **Status:** Phase 1 built (slice f), wired by shell at `/m/people/*`; shared StatusBadge tones, ConfirmDialog and DetailPage in use; Person page Menu tab (menu per person); a tech reads only their own certifications in the database (C3); a person makes every people change (C2); nobody certifies themselves except an admin (D9, 2026-12-24); Phase 5 slice 5.1 step 2: `certifications` permission, Permissions tab, Invite person, Person page actions; slice 5.10: the Turn off box names open work orders, past the plan's limit is saved with a yellow box, Cancel invite · **Last verified against code:** people/explore2, 2026-12-31 commit (Change role)
**Owner of:** `certification_kinds`, `person_certifications`, `people_settings` · **Depends on:** foundation

Keep this file short: two pages at most. It describes what the code does now, not plans.
Plans go in GitHub issues. Update it on every commit that changes this module.

## What it does, in one sentence

Keeps each business's training matrix (which certifications exist, who holds each, from when
until when) and answers "is this person certified for these on that day?" for other modules.

## Tables it owns

From `db/migrations/20261207100000_people_phase1.sql`. All client data (`foundation_protect_table`),
all audited (`foundation_audit()`).

| Table | What one row is | Key columns |
| --- | --- | --- |
| `certification_kinds` | One kind a business tracks ("Lockout/tagout") | `id`; `client_id`; `name` (trimmed, unique per business any case: index on `(client_id, lower(name))`); `notes`; `archived_at` (null = in use); `created_at`, `updated_at` |
| `person_certifications` | One person holding one kind | `id`; `client_id`; `user_id` → `users`; `kind_id` → `certification_kinds`; `issued_on` date; `expires_on` date (null = never); `note`; `created_at`, `updated_at`, `updated_by` (auth user, no foreign key; null for our side). `unique (user_id, kind_id)`; check `expires_on >= issued_on` |
| `people_settings` | The business's setup choice | `id`; `client_id` (unique); `tracks_certifications` (false = "We don't track certifications"); `updated_at`, `updated_by` |

Also: `foundation_register_module('people', 'People', true, '{}')`, `module_versions` people `0.7.1` (0.2.0 in `20261212201200_people_own_only.sql`, 0.4.0 in `20261213120500_people_person_check.sql`, 0.5.0 in `20261216120300_people_no_self_certify.sql`, 0.6.0 in `20261219160500_people_certifications_permission.sql`, 0.6.1 in `20261224130500_people_admin_self_certify.sql`, 0.7.0 in `20261224150500_people_cert_reads.sql`, 0.7.1 in `20261227100200_people_kind_name_length.sql`).

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `users` (inside its own triggers and the check, through the row rules) | foundation | same business, person's name in messages, who may edit, active or not |
| `foundation_user_v1`, `foundation_client_v1` | foundation | screens: the people list; the business's time zone for "today" |
| `foundation_caller_is_office()` | foundation | who may change the matrix (`people_caller_can_edit()`; foundation's one list, no role list of people's own) |
| `foundation_current_client_id()`, `foundation_module_is_on('people')`, `foundation_protect_table`, `foundation_audit`, `foundation_register_module`, `foundation_register_setup_step` | foundation | the wall, "off means off", audit, registration |
| `foundation_person_menu(user_id)`, `foundation_set_person_menu(user_id, module_code, shown)`, `foundation_reset_person_menu(user_id)` | foundation | the Person page's Menu tab (admin only; foundation checks admin and same business) |
| `foundation_caller_can('certifications')` | foundation | who may read other people's certifications (`people_own_only`; audit D5) and record them (`people_check_cert_writer()`), what the screens show (`canReadCertsOf`), and whether the Person page shows the certification buttons (`Matrix.certsOn`) |
| `foundation_person_permissions(user_id)`, `foundation_set_person_permission(user_id, permission, is_on)` | foundation | the Person page's Permissions tab (everyone who sees the page reads it; only an admin changes it; foundation checks) |
| Edge Function `invite-user` (`functions.invoke`, the signed-in person's token) | foundation | Invite person (`{email, full_name, role}`; past the plan's limit it's saved and the answer carries `over_plan`, slice 5.10), Send invite again (`{resend: true, user_id}`) and Cancel invite (`{cancel: true, user_id}`, slice 5.10); its answers' `error` sentences are shown as they come |
| `scheduling_work_order_v1` (`work_order_id`, `status`, `supervisor_id`, `crew_ids`) | scheduling | the Turn off box: how many work orders, not done or cancelled, the person is on as supervisor or crew (`loadOpenWorkOrders`, `countOpenWorkOrders`; slice 5.10 part G) |
| `foundation_set_person_role(user_id, role)`, `foundation_set_person_status(user_id, status)` → the status now | foundation | Person page actions: Change role, Turn off (`disabled`), Turn back on (`active`; comes back `invited` for someone who never set a password). Refusals (last admin, admin only) shown word for word |
| `foundation_plan_over_sentence()` | foundation | after Turn back on: the "We'll contact you about your plan" sentence, or null within the plan (slice 5.10) |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `people_missing_certifications(user_id, kind_ids uuid[], on_day date)` | → rows (`kind_id`, `kind_name`, `problem`, `expires_on`), ordered by kind name. **No rows = certified that day.** `problem`: `missing` (not held, or the kind isn't one of the caller's business's: name empty), `archived` (kind archived), `not_yet_valid` (day before `issued_on`), `expired` (day after `expires_on`). Not an active member of the caller's business (disabled, invited, unknown, null, another business's): one row `not_active`, kind empty. Valid when `issued_on <= day <= expires_on` (null = never). Refused: nobody signed in / disabled / business not active, "Sign in to check certifications." (`42501`); null day "A day is needed to check certifications." (`22004`); null list or a null in it "The certifications to check are needed (an empty list means none)." (`22004`). Empty list: no rows if active. Security invoker (caller's row rules): a tech asking about someone else sees none of their rows, so gets `missing`, never "certified" (C3). `authenticated`, `service_role` | scheduling, jobs (planned) |
| `people_certification_v1` (view) | `user_id`, `kind_id`, `kind_name`, `issued_on`, `expires_on`, `archived` (own business; without the certifications permission, only your own rows) | jobs, scheduling, reports (planned) |
| `people_certification_kind_v1` (view) | `id`, `name`, `archived` (own business) | jobs (planned) |
| `people_setup_status()` | → one row (`done`, `missing`); no row when nobody is signed in. Done: a kind not archived, or "we don't track" chosen. Missing: "Add the certifications your people hold, or say you don't track them." | `foundation_setup_overview()` |

Setup step: "Certifications", not required, after `foundation`, screen `/m/people/certifications`, not an add-on.

## Rules it enforces

"App user" = `anon`/`authenticated`. Who-rules apply to app users; value rules to everyone (the seed too).

| Rule | Where | Test |
| --- | --- | --- |
| Only an active admin or office person changes the certification list or the "we don't track" choice: "Only an admin or office staff can change certifications." (`42501`) | `people_check_app_writer()` in those tables' triggers, through `people_caller_can_edit()` = `foundation_caller_is_office()` (migration `20261212160200_people_office_check.sql`) | `rules.sql`, `permission.sql` |
| Recording other people's certifications (add, change, remove) needs the `certifications` permission (`foundation_caller_can`: the person's switch, else the shop's default for their role, else built-in: admin and office on, tech off). Refused: an office person switched off "You can't record certifications. Ask an admin to turn it on for you."; anyone else "Only an admin or office staff can change certifications." (a tech by default, as before). The person and "already has it" lookups go through `people_cert_person_name` / `people_cert_held` (security definer, own business, only for someone with the permission), so a tech switched on gets right answers though they can't read others' rows | `people_check_cert_writer()` in `people_person_certifications_rules` (migration `20261219160500_people_certifications_permission.sql`) | `permission.sql` |
| A person, not an agent (token with `hbs_agent`), makes every change to certifications, kinds and the "we don't track" choice: "A person has to do this." (`42501`; checked after the admin/office check) | `people_check_app_writer()` → `foundation_caller_is_person()` (migration `20261213120500_people_person_check.sql`) | `person.sql` |
| People off for the business (only through a bad switch): "People isn't turned on for this business." | same | `rules.sql` (fakes the switch, rolled back) |
| Name needed: "Add a name."; unique any case: "There's already a certification called Lockout/tagout." (`23505`, existing name) | `people_kinds_rules` | `rules.sql` |
| Name at most 60 characters: "Keep the name to 60 characters or fewer." (`23514`; checked on a new or changed name, so an older longer one can still be archived or shortened) | `people_kinds_rules`; the form (`checkKindName`) | `kind_name_length.sql`, `explore_phase5.test.ts` |
| Kinds aren't deleted by app users: "Certifications can't be deleted. Archive it instead." | `people_kinds_rules` | `rules.sql` |
| "Add the date it was issued." / "The expiry date can't be before the issue date." | `people_person_certifications_rules` (+ check constraint) | `rules.sql` |
| Person and kind in the row's business: "This record belongs to another business." (after foundation's wall) | same | `rules.sql` |
| Archived kind can't be given out (insert or move a row to it): "Lockout/tagout is archived. Bring it back first." | same | `rules.sql` |
| Once per person per kind: "Sofia Duarte already has Welding. Change the dates on it instead." (`23505`) | same + unique | `rules.sql` |
| Reading other people's `person_certifications` (and so `people_certification_v1`) needs the certifications permission: an admin always, office by default, a tech only when switched on; everyone reads their own; kinds and settings readable by all (Derek, C3, and 2026-12-24, audit D5: "HR and boss") | restrictive read rule `people_own_only` (`foundation_caller_can('certifications')` or own row) | `own_only.sql`, `cert_reads.sql` |
| `people_missing_certifications` reads as the caller: about someone whose rows you can't read it says `missing`, never certified. For a plain yes or no, another module asks from inside its own security definer function (where the answer is the true one), checks who is asking, and never lets the caller choose the kinds (one at a time would show what a person lacks) | as said; `people_person_is_active(user_id)` answers the active check for a tech with the permission, false to anyone without it | `cert_reads.sql` |
| Someone who can't read a certification changing or deleting it matches no row (hidden from them, like another business's rows); their own row gets "Only an admin or office staff can change certifications." | `people_own_only` + row triggers | `rules.sql` |
| Nobody adds, changes or removes their own certification (or moves a row onto themselves), except an Admin, at any time (Derek, 2026-12-24, D9; audited): "You can't enter your own certification. Ask another Admin or office person." (`42501`; a tech gets "Only an admin..." first, an agent "A person has to do this.") | `people_self_certify` trigger → `people_no_self_certify()` (migration `20261224130500_people_admin_self_certify.sql`; `people_caller_is_solo_admin()` stays but nothing uses it) | `self_certify.sql` |
| Names and notes saved trimmed; `updated_at`, `updated_by` set by the database | triggers | `rules.sql` |

## Tests

`db/tests/` (pgTAP; rolled back): `check.sql` (every answer in the SPEC's "The check", plus
archived, empty list, duplicates, other business's kind, invited, refusals, the views),
`own_only.sql` (Tom and Marcus read only their own; Priya and Dana read everyone's; a tech asking about someone else's certification gets "missing"),
`rules.sql` (each rule for a tech and admin/office, add/change/delete, renewal's old dates in
`audit_log`, our side's value rules, off), `setup.sql` (registration, fake shops done, new
business not done → one kind / "we don't track" → done), `person.sql` (each change as Priya with
the agent mark, top level and in `app_metadata`, refused; without it, allowed), `self_certify.sql` (Priya
refused for themself; Dana, with others active, adds, changes and removes their own, each in the audit log; an agent with Dana's token refused all three; Dana for Priya allowed; a solo admin allowed, their agent refused; makes its own solo shop), `cert_reads.sql` (who reads other people's: Priya by default, switched off, and with the shop's office default off; Tom off and on; Dana always; the true answer from inside a database function), `agent_settings.sql` (an agent with Dana's token can't change or remove the "we don't track" choice). The fake shops' certifications come from
the seed (`supabase/seed/data/certifications.json`, loaded by shell; days from the shop's own date).
`check.sql` and `rules.sql` count from `pg_temp.shop_day()` (Grand River's date in its time
zone), never `current_date` (UTC: a day ahead from 7 PM in Toronto).
`permission.sql` (the `certifications` permission both ways: Tom switched on records Marcus's, still not their own, the list or the choice, reads Marcus's too; Priya switched off refused add, no longer sees Tom's so change and remove match nothing, still changes the list; Dana always; the shop default for techs on lets Marcus, Marcus's own off beats it; the shop default for office off refuses Priya; an agent still refused).
`tests/people_rules.test.ts`, `tests/own_page.test.ts`, `tests/permissions.test.ts`, `tests/person_actions.test.ts`, `tests/turn_off.test.ts`, `tests/slice_5_10.test.ts`, `tests/cert_reads.test.ts` and `tests/explore_phase5.test.ts` (`node --test modules/people/tests/<file>`): screen
rules, badges, counts, form checks, and that each message is word for word in the migrations.
Screens type-check: `npx tsc -p modules/people/ui/tsconfig.check.json` from `apps/web`; lint:
`npm run lint` from `apps/web`. `tests/e2e/` (Playwright, written for shell's `apps/web/tests`):
`people-explore.spec.ts`, `people-not-found.spec.ts`, `people-change-role.spec.ts` (its rule: `tests/change_role.test.ts`).

## Screens

`ui/` (import `@modules/people/ui`): `PeopleRoutes` (all screens under `/m/people/*`),
`PEOPLE_BASE`, `CERTIFICATIONS_ROUTE`. Rules in `ui/peopleRules.ts`, reads/writes in `ui/data.ts`.
"Today" is the business's time zone; "expires soon" = within 30 days. Badges use the shared
StatusBadge: Valid / In use / Active green (`done`); Expires soon / Invited / Turned off amber
(`todo`); Expired red (`danger`); Archived plain (`neutral`).

| Screen | Layout | File in `ui/` |
| --- | --- | --- |
| People `/m/people`: name, status, role, "3 certifications, 1 expiring soon", or "Not shown" when you can't see theirs (`certSummary`); search by name; buttons to the matrix and types | List | `PeopleScreens.tsx` |
| Person `/m/people/person/:id`: name and status badge; side panel Role and "2 certifications, 1 expiring soon"; without the permission, "Not shown" and "You can't see Tom Kowalczyk's certifications. Ask an admin to turn it on for you." (also on the form when changing one); tab "Certifications": (Valid / Expires in N days / Expired, "Never" expires); "Add certification", "Change", "Delete" (shared ConfirmDialog: "Delete Tom Becker's Lockout/tagout?") for admin/office, but not on their own page (the database refuses it) unless they are an admin (`canChangeCertsOf`); on an office person's own page with none held: "Priya Raman holds no certifications yet." (no "Add the first one.") | Detail (shared `DetailPage`; loading and "not yours" show just the title and message) | `PeopleScreens.tsx` |
| Certification form `.../add`, `.../certification/:certId`: kind, issued, expires ("Leave blank if it never expires."), note; checked on leave and Save | Form | `CertificationForm.tsx` |
| Certification types `/m/people/certifications` (also the setup screen): name, In use/Archived, people holding it valid today (someone who reads only their own: "You hold it (valid today)" Yes/No; `holdersHead`, `holdersCell`, `holdersWords`); Archive / Bring back; "We don't track certifications" tick box | List | `Certifications.tsx` |
| Add certification type `/m/people/certifications/add` | Form | `Certifications.tsx` |
| Training matrix `/m/people/matrix`: person × kind cells; cards on touch; "Show only expired or expiring"; without the permission only your own row, and "You have no expired or expiring certification." | List | `PeopleScreens.tsx` |
| Person page tab "Permissions" (everyone who sees the page): "Choose what Tom can do. Default follows their role." (admin) / "What Tom can do. Only an admin can change this." (others) / "Dana is an admin, so they can always do everything."; one pick-one list per permission from `foundation_person_permissions`: "Default (on)" or "Default (off)", On, Off (read-only unless admin; an admin's rows can't change); under each "Tom can do this now." / "Tom can't do this now." or foundation's reason; saved at once, then "Saved. Tom can now receive stock." / "Saved. Tom can't receive stock now."; refusals in foundation's words (`PERMS-LOAD`, `PERMS-SET`, `-REFUSED`). Rules in `permissionsRules.ts` | Detail tab | `PersonPermissions.tsx` |
| Invite person `/m/people/invite` (admin; "Invite person" button on People): Full name, Email, Role (Tech / Office / Admin), "Send invite"; checked first with invite-user's own words; sent: "Invite sent. Sam Fox gets an email at sam@... to set a password." and the form empties; past the plan's limit also a yellow box "Sam Fox is invited. You now have 11 people; your plan covers 10. We'll contact you about your plan." (slice 5.10); refusals shown as they come (`INVITE-CHECK`, `INVITE-REFUSED`, `INVITE-SEND`) | Form | `InvitePerson.tsx` |
| Person page of someone not in the business: "This person isn't in your business."; after Cancel invite, Back shows "This invite was cancelled." (`missingPersonWords`; remembered in the open app only, for the person who cancelled it: after a reload it's the first sentence again) | Message | `PeopleScreens.tsx`, `CertificationForm.tsx`, `cancelledInvites.ts` |
| Any other address under `/m/people/`: shell's shared "We couldn't find that page." with a link Home; the address stays as typed | Message | `index.tsx` (`@/components/app/NotFound`) |
| Person page actions (admin, not on their own page; `personActions`; Cancel invite for an invited person, `canCancelInvite`, slice 5.10, see Changes): active → Change role, Turn off; invited → Change role, Send invite again, Turn off; turned off → Change role, Turn back on. Change role asks first ("Change Tom Kowalczyk's role?", "Their permissions follow the new role's defaults, plus any switches an admin has set for them.", a Role list that starts on the current role; with that role or none chosen, "Pick a different role." and nothing is saved, `roleProblem`); Turn off asks first ("Turn off Tom Kowalczyk?", "Tom Kowalczyk can't sign in until an admin turns them back on. Nothing is deleted. Work scheduled for them shows as a problem."; with open work orders it names them instead, slice 5.10 part G, see Changes). Turn back on past the plan: a yellow box with foundation's sentence. Done: "Saved. Tom Kowalczyk is now Office." / "Tom Kowalczyk is turned off. They can't sign in." / "Tom Kowalczyk is turned back on." (or "...They haven't set a password yet: send the invite again if they need it.") / "Invite sent again. Tom Kowalczyk gets a new email at tom@...". Refusals in foundation's words (`PERSON-ROLE`, `PERSON-OFF`, `PERSON-ON`, `PERSON-RESEND`, `-REFUSED`) | Page buttons and dialogs | `PersonActions.tsx` |
| Person page tab "Menu" (admins only; office and techs don't get the tab): "Choose what Tom sees in the menu. This only tidies the menu: it doesn't give or take away access to anything." (for an admin: "Dana is an admin, so their menu always shows everything that's turned on."); one tick box per module on and built (from `foundation_person_menu`), shown at once and saved (put back from the database if refused); under each "Role default: shown.", or after a change "Hidden for Tom. Role default: shown." / "Shown for Tom. Role default: hidden." (Derek, 2026-12-12), or the reason it can't change ("An admin always sees everything.", "Money is only for the office."); "Back to role defaults" (off when no choice is stored; not shown for an admin); refusals in foundation's words (codes `MENU-LOAD`, `MENU-SET`, `MENU-RESET`, `-REFUSED`) | Detail tab | `PersonMenu.tsx` |

A tech sees only their own row and page, read-only. Shell wires the route and owns the
Playwright tests (`modules.spec.ts`) and screenshots.

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| foundation tests | people → foundation | `lockout.sql` test 5, `setup.sql` tests 43, 49 | done (`bcd0fb0`, on main) |
| wiring + seed | people → shell | route, seed, Playwright screens | done (`00fc11c`, on main) |
| components | people → shell | StatusBadge danger, DetailPage, ConfirmDialog | done (`00fc11c`) |
| invite limit, send again | people → foundation | invite-user refuses past `plans.max_people`; a "send invite again" call (mail 2026-12-19) | done (`bd12c87`, foundation/slice-5-1) |
| role and status functions | people → foundation | `foundation_set_person_role`, `foundation_set_person_status` for Change role, Turn off, Turn back on (CONTRACTS: another module's table only through its functions; mail 2026-12-19) | done (`bd12c87`) |

## Known limits

- No certificate photos, expiry reminders or timesheets (SPEC: later).
- An admin gets no Change role or Turn off on their own page: another admin does that (the database also refuses the last admin).
- A tech switched on for `certifications` can read, add, change and remove other people's in the database (audit D5), but no screen offers it: a tech's People list shows only themself, because other people's `users` rows stay own or office (foundation).
- A tech who deletes or changes someone else's certification gets no message: the row is hidden from them, so nothing matches and nothing changes (overseer, 2026-12-13: fine for now, since a tech can't see the row to pick it).

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-05: Phase 1 slice (f): tables, rules, `people_missing_certifications`, views, setup
  step, version 0.1.0, screens in `ui/`; `check.sql`, `rules.sql`, `setup.sql`,
  `people_rules.test.ts` (pgTAP 667 run, 664 passed: the 3 failures are foundation's tests above)
- 2026-12-05: shared parts: Expired red (danger), Archived plain (neutral), Delete a person's
  certification with the shared ConfirmDialog; the UNTIL THE SEED HAS THEM test rows taken out
- 2026-12-05: Person page moved to the shared DetailPage (side panel: role, certification count;
  one tab, Certifications)
- 2026-12-05: `rules.sql`'s people_settings tests pass with or without the seed's settings rows
- 2026-12-05: `check.sql` and `rules.sql` count from the shop's date (`pg_temp.shop_day()`), not UTC's
- 2026-12-10: `ui/tsconfig.check.json` saved as UTF-8 without a byte-order mark (shell's encoding check)
- 2026-12-10: Menu per person: Person page tab "Menu" for admins (`PersonMenu.tsx`), on
  foundation's `foundation_person_menu` / `_set_` / `_reset_`; rules `canSetMenu`, `menuNote`,
  `hasMenuChoices`, `MENU_MESSAGES` (word for word foundation's migration) with tests
- 2026-12-10: `people_caller_can_edit()` asks `foundation_caller_is_office()` instead of its own role list (outside audit B7); same people, same answers
- 2026-12-10: office-check migration renamed to `20261212160200_people_office_check.sql` (its first timestamp clashed with jobs' and inventory's; timestamps are unique across modules)
- 2026-12-12: Menu tab: a changed row reads "Hidden for Tom. Role default: shown." / "Shown for Tom. Role default: hidden." (Derek's approval, with this wording)
- 2026-12-12: version 0.2.0: a tech reads only their own certifications in the database (outside audit C3, Derek: "Yes, own only"); `own_only.sql`; a tech's delete of someone else's row now matches nothing (no message), as the isolation test wants
- 2026-12-12: version 0.4.0: a person makes every people change; an agent gets "A person has to do this." (outside audit C2, `foundation_caller_is_person()`); `person.sql`
- 2026-12-13: own only (0.2.0) and a person (0.4.0) stacked on one branch; Known limits: a tech's change or delete of someone else's certification matches nothing, with no message
- 2026-12-12: version 0.3.0 (now 0.5.0): nobody certifies themselves, except a solo shop's admin (exploratory pass E1); the screens show the database's sentence on a refused save or delete; `self_certify.sql`; `people_rules.test.ts` reads every migration
- 2026-12-16: no self-certify brought up to main: migration renamed to `20261216120300_people_no_self_certify.sql` (after the person check), version 0.5.0; `self_certify.sql` also checks a solo admin's agent token is refused
- 2026-12-18: Phase 4 words (Derek, X9): no Add certification / Change / Delete on your own person page (except a solo shop's admin); a tech's Certification types column says "You hold it (valid today)" Yes/No instead of a count that looked shop-wide; `tests/own_page.test.ts`
- 2026-12-19: Phase 5 slice 5.1 step 2, part 1 (Derek approved the slice): recording other people's certifications asks `foundation_caller_can('certifications')` (migration `20261219160500_people_certifications_permission.sql`, `permission.sql`); Person page tab "Permissions"; Invite person; the certification buttons follow the permission; `permissions.test.ts`. Person page actions wait on foundation
- 2026-12-23: slice 5.10 part G (Derek, 2026-12-23): Turn off first counts the person's work orders not done or cancelled, as supervisor or crew (scheduling's `scheduling_work_order_v1`), and the box says "Sam is on 3 work orders that aren't done. They'll show as problems until someone else is put on them. Turn Sam off?" (one: "...1 work order that isn't done. It'll show as a problem until someone else is put on it..."); none: the box as before; can't read them: "We couldn't check Sam's work orders. Any that aren't done will show as problems. Turn Sam off?"; while counting "Checking Sam's work orders…" with Turn off waiting; only the newest count is used; `turn_off.test.ts`
- 2026-12-23: slice 5.10, the rest (on foundation `10d4776`): Invite past the plan's limit is saved; the sent line plus a yellow box "Sam is invited. You now have 11 people; your plan covers 10. We'll contact you about your plan." (`OverPlanBox.tsx`). Turn back on: the same yellow box from `foundation_plan_over_sentence`; if it can't be read, "We couldn't check your plan's people count. If you're past it, we'll contact you." Person page: "Cancel invite" for an invited person (admin, not their own page); confirm box "Cancel Sam's invite?" / "The invite link stops working and you can invite the right email." / "Keep invite" / "Cancel invite" ("Cancelling…"); refusals in foundation's words (`PERSON-CANCEL`, `-REFUSED`); done: back to People with "Sam's invite is cancelled. You can invite the right email now."; `slice_5_10.test.ts`
- 2026-12-24: version 0.6.1, outside audit D9 (Derek: "Admin is god"): an admin may add, change and remove their own certifications at any time, whoever else is in the business (audited); replaces E1's "only a solo shop's admin". Migration `20261224130500_people_admin_self_certify.sql`; the buttons show on an admin's own page (`canChangeCertsOf`). Office and techs are still refused for themselves
- 2026-12-24: outside audit D3 (Derek: "All changes AI makes need to be OK'd by us"): every people write already refused an agent; nothing to change. The three tables' row triggers check it on add, change and delete, and no function writes to them. `agent_settings.sql` covers the two writes no test had. The check applies to the app's roles (`current_user`), so a future security definer function that writes people's tables must check for a person itself
- 2026-12-24: version 0.7.0, outside audit D5 (Derek: other people's certifications are personal, "HR and boss"): reading them needs the certifications permission (migration `20261224150500_people_cert_reads.sql`); no role's default changed. An office person with it off sees "Not shown" and why, never "No certifications"; a tech with it on reads them in the database, and `people_missing_certifications` answers them truly. Scheduling must ask from inside a database function (mail 2026-12-24), or its Schedule form shows false "missing" to someone with it off; the audit log's copies are foundation's to close (mail 2026-12-24). `cert_reads.sql`, `cert_reads.test.ts`
- 2026-12-27: version 0.7.1, exploratory pass (#5, #14, #20): a certification type's name is 60 characters at most, on the form and in the database (migration `20261227100200_people_kind_name_length.sql`), and a long name without spaces wraps in the types list and on the Person page (60 wide letters still ran 79 pixels off a desktop screen); the search box and tick boxes on People, Certification types and Training matrix moved out of `ListPage`'s `intro` (a `<p>`; React warned "<div> cannot be a descendant of <p>") into its `search`; Back after Cancel invite says "This invite was cancelled.". `kind_name_length.sql`, `explore_phase5.test.ts`, and the screen test `tests/e2e/people-explore.spec.ts`, written for shell's `apps/web/tests` (run here with `tests/e2e/playwright.config.ts`)
- 2026-12-27: exploratory pass #19: a wrong address under `/m/people/` shows shell's "We couldn't find that page." instead of jumping to the People list; `tests/e2e/people-not-found.spec.ts`. No database change, so still version 0.7.1
- 2026-12-31: second exploratory pass #7: Change role with the current role (or none) still chosen says "Pick a different role." under the list and saves nothing; it used to say "Saved. Jordan Price is now Tech.". `change_role.test.ts`, `tests/e2e/people-change-role.spec.ts`. No database change, so still version 0.7.1
- 2026-12-19: slice 5.1 step 2, part 2 (on foundation `bd12c87`): Person page actions Change role, Turn off, Turn back on, Send invite again (`PersonActions.tsx`); Invite shows the plan's people limit; `person_actions.test.ts`
- 2026-12-19: version 0.6.0 (overseer, under Derek's 30-day version rule); the new words approved
- 2026-12-19: Phase 4 pass 3 words (overseer, under Derek's word-only rule): a tech's phone card for a type they don't hold says "You don't hold it today" (was "You don't hold it (valid today)"); the yes case and the desktop Yes/No are unchanged
