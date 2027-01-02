# AUDIT_LOG.md: findings

Dated findings from the overseer. Newest at the bottom. Every finding has a confidence mark:
**[measured]** ran it, the number is here; **[confirmed]** the code or owner's doc says so and it
was checked; **[inference]** reasoning only, treat it as a question.

Each finding ends with what happened to it: **fixed** (commit), **request** (issue link),
**open** or **Derek to decide**.

---

## Open findings (kept current; details in the dated sections below)

Updated 2026-12-26 (outside audit D11). Everything not listed here is fixed or decided. The
2026-12-12 list (C1 to C11, E1 to E17) is all fixed or decided; see the dated sections.

| Finding | What | Owner | State |
| --- | --- | --- | --- |
| D1 to D9 | Phase 4/5 outside audit fixes | modules | **fixed**, all in main by 2026-12-25 (D8 last, `6cc6c24`, run 67) |
| D10 | Test changes made inside a merge skip the test-change check | overseer | **fixed** 2026-12-26: the check now looks at a merge's own test edits (tools/check_test_changes.py) |
| D11 | The record is behind (STATUS, PLAN, this list, MODULE versions) | overseer | **fixed** 2026-12-26 for STATUS, PLAN and this list; ai's MODULE.md version (says 0.3.1, is 0.5.0) mailed to ai |
| D12 | Phase 4 and 5 break-it probes not rerunnable in run_all | overseer | **fixed** 2026-12-26: probe_wall_phase5 (34 checks) and probe_audit_phase45 (194 checks) kept in tests/overseer and run by run_all |
| D13 | Small reads and questions (highest invoice number, overlap past midnight, recalled tech reads permits, one entry_no counter) | modules; Derek for questions | open, after the exploratory pass |
| X5 | Phase 5 exploratory pass 2026-12-27: 23 findings (5 bugs, 2 blocked wrongly, 3 missing warnings, 12 words, 1 layout) and 9 manual lines; no isolation hole | scheduling, inventory, shell, money, jobs, people, foundation; overseer (manual); Derek (#3, #15, #16, #17) | **fixed** 2026-12-27 except Derek's four (#3, #15, #16, #17), the wrong-address pages per module, people's Save click and the Training matrix heading width (next round); merged after run 71 |
| X6 | Second exploratory pass 2026-12-31 (main e7d6189): 16 findings (4 bugs, 1 missing warning, 9 words, 2 layout) and 6 manual lines; no isolation hole (Olive tried 22 tables and views, storage, 7 write functions, 7 pages). Worst: #2 a part save with See part cost Off wiped its cost to $0 | inventory (#2), money (#1, #5, #12, #14, #16), jobs (#5, #6, #10, #13, #15), shell (#3), ai (#4, #9), scheduling (#11), people (#7), foundation (#8); overseer (M1 to M6) | open, mailed 2026-12-31 |
| T&M panel | The job page says "Quoted $X" on a time and materials quote that has lines and an estimate | money | open, later (noted by money 2026-12-25) |
| B2 | Checks not on GitHub; `--no-verify` | Derek | open; Derek to decide |
| B6 | Slice (m) migration timestamps older than main's newest | overseer | open; tidy before go-live |
| 58 | Shop floor skin (Phase 2 leftover) | shell | open |
| Go-live | Audit rows from before D5 can name people: live clients start on a database made after D5. The AI allowance and speed limit hold within one AI service process | overseer; ai | before go-live |

---

## 2026-12-01: first look at the repo

1. **[measured]** The live module guard (`.claude/hooks/module_guard.py`) was an older copy than
   its template. A `jobs` session could still edit `apps/web/src/modules/jobs/`,
   `services/jobs/` and `firmware/jobs/` (the old split layout), and both copies let a module
   session edit the generated files in `supabase/`. A new test failed 8 times before the fix,
   13 passed after. **Fixed** in `11f77bf`.
2. **[confirmed]** `GUI_Standards.md` sent decisions to a `SPEC.md` that didn't exist; decisions
   live in `docs/DECISIONS.md`. **Fixed** in `897cae6`.
3. **[confirmed]** The root `CLAUDE.md` says everything in `supabase/` is generated and never
   edited, but `supabase/seed/` (the fake test shop) is written by hand. **Open:** the rule
   should say "except `supabase/seed/`". Belongs to the overseer.
4. **[confirmed]** There is no single command that runs every test. `LEAD.md` lists them one by
   one. **Open:** add `tools/run_all_tests` once Phase 0 adds the database tests.
5. **[inference]** The module guard covers Claude's Edit and Write tools only. A shell command
   can still write outside a module's folder; the commit checks and review are the backstop.
   **Open**, known limit.

## 2026-12-01: module setup contract added

6. **[confirmed]** `docs/CONTRACTS.md` §9 now says every module provides a setup step, a
   `<module>_setup_status()` check and a setup-list entry. `modules/foundation/SPEC.md` has none
   of these yet, and doesn't offer `foundation_register_setup_step`, which every other module's
   setup needs. **Fixed** in the spec the same day (Derek chose business details: address,
   province, phone, GST/HST number or "not registered").

## 2026-12-01: outside review of the foundation spec

7. **[confirmed]** The spec had `foundation_create_client` and `foundation_invite_user` as
   database functions that send invite emails. A database function can't use the Supabase Auth
   admin tools. **Fixed** in the spec: a backoffice script and an Edge Function, each calling
   SQL helpers, all or nothing.
8. **[confirmed]** Two functions wrote the directory. **Fixed:** one writer,
   `backoffice_directory_write`; `backoffice` owns the directory.
9. **[confirmed]** `directory_lookup` promised a call limit a database function can't easily
   give. **Open:** no limit in Phase 0 (local only); put an Edge Function in front before going
   live.
10. **[confirmed]** `tools/sync_modules.py` copies only `db/` files; Edge Functions in
    `modules/<m>/functions/` need copying to `supabase/functions/`. **Fixed** in `51e43fa`
    (merged `f4754e8`), 7 tests.

## 2026-12-01: check of "Before (a)", local Supabase stack (`5b838f3`, shell agent)

Checked by the overseer: only `supabase/config.jsonc` and `supabase/.gitignore` added; no keys or
passwords in the commit (scanned); in its copy 50 passed, 0 failed; 11 of 12 containers healthy.
Merged into `main`.

11. **[measured]** `supabase/config.jsonc` has `enable_signup: true` and
    `minimum_password_length: 6`. The foundation spec says only approved accounts (no public
    sign-up) and 10 characters. **Fixed** in `cc37a62` (merged `f4754e8`): sign-up gives HTTP
    422 `signup_disabled`, 9 characters gives 422 `weak_password`, both as e2e tests.
12. **[measured]** `supabase_vector` (log collector) restarts in a loop on Docker Desktop.
    Harmless locally. **Open**, known limit.
13. **[measured]** The Supabase CLI isn't pinned (`npx` fetched 3.4.0); a new CLI could change
    behaviour between runs. **Fixed** in `23e90b3` (merged `f4754e8`): root `package.json` pins
    3.4.0; `npx supabase --version` gives 3.4.0.
14. **[confirmed]** The CLI writes `config.jsonc`, not `config.toml`; the task note said
    `config.toml`. No doc or tool depends on the name. **Closed.**

## 2026-12-01: check of slice (a), the client wall (`a4f0389`, foundation agent)

Checked by the overseer: read the whole migration; on a fresh database 138 pgTAP passed, 0 failed
(in the agent's copy and again on `main` after the merge); the overseer's own 25 break-in probes
(other business's rows, moving rows, self-promotion, plan changes, forged or deleted audit rows,
disabled, no-client and anonymous users) all refused; `check_types.sh` passes on `main`; tools 50
passed, 0 failed. Derek accepted the agent's extra rules (now in the spec). Merged as `98d9192`.

15. **[measured]** After a fresh checkout `check_types.sh` failed: `core.autocrlf` true plus
    `text=auto` gave `database.ts` CRLF; the generator writes LF. **Fixed** in `cff20a5`
    (`eol=lf` for that file; `CLAUDE.md` warns against PowerShell's `>`, which writes UTF-16).
16. **[confirmed]** `isolation.sql` can only read, change and delete-test tables that have rows
    for both test businesses; others get a `diag` note, not a failure. **Open:** after the seed
    lands, run it on the seeded database, and make a protected table with no rows for both
    businesses a failure there.
17. **[confirmed]** `invited` users get their client as soon as they can sign in. **Open:** slice
    (c) sets a user `active` when they first set their password.
18. **[confirmed]** For slice (c): `audit_log` rows can't be deleted, so an undone create-client
    leaves audit rows behind; and the `users` row must be deleted before its Auth user (no
    cascade). **Open:** the slice (c) task note must say so.
19. **[inference]** `foundation_current_client_id` is `security definer` and reads `users`, which
    has forced row rules; it works because the function's owner bypasses row rules. If that
    ever changes (e.g. on hosted Supabase) it would loop. **Open:** check on the first hosted
    project.

## 2026-12-02: check of slice (b), app shell and sign-in screens (shell agent, merged `f4754e8`)

All **[measured]** on `shell/phase0` before the merge (same tree as `f4754e8`): Playwright 34
passed, 0 failed (24 screenshots, 10 end to end); pgTAP 138 passed; check_seed 101 passed, 0
failed; tools 71 passed; sync_modules and check_types match; `npm run build` and Storybook build.
Service key only in test helpers, read from `npx supabase status` at run time. Derek approved
the 24 screenshot images as the reference images.

20. **[confirmed]** Signed-out screens show no top bar or menu, but `GUI_Standards.md` §4 says
    both appear on every screen. **Derek to decide**, then a line in the standards.
21. **[confirmed]** `tokens.css` adds layout tokens §3 doesn't list (touch target 44px, side menu
    240px, form width 480px, border 1px, focus outline 2px). **Open:** overseer adds the reason
    to `docs/DECISIONS.md` and the list to §3.
22. **[confirmed]** The spec gave no words for some Set password and error messages; the agent
    chose them (e.g. "The two passwords don't match."). **Derek to decide** (accept or change).
23. **[confirmed]** "Forgot password?" is a plain text link; §4 has no "link" element.
    **Derek: block (2026-12-18).**
24. **[confirmed]** The app can't tell a disabled person from one with no `users` row (row rules
    hide both); both get the disabled message. **Open:** for slice (c)/(d), foundation may need
    `foundation_my_status()` if they should differ. **2026-12-03:** now needed (a locked-out
    business must get its own message). **Fixed** in foundation (`foundation_my_status()`, merged `21be728`); shell
    still to use it.
25. **[confirmed]** Invite links must use `redirect_to = <app>/set-password?kind=invite`.
    **Open:** goes in the slice (c) task note (with #17 and #18).
26. **[measured]** The bottom bar with one item fills the whole bar in the selected colour.
    **Open:** check again in slice (d) when the menu has more items. **Closed 2026-12-05.**
27. **[confirmed]** Screenshot reference images are Windows-only (`-win32`). **Open:** a Linux CI
    run would need its own set.

## 2026-12-02: check of slice (c) part 1, create and invite helpers (foundation agent, merged `773f232`)

All **[measured]** on `foundation/phase0` before the merge (same tree as `773f232`): pgTAP 212
passed, 0 failed (74 new in `create_client.sql`); Playwright 34 passed; check_seed 101 passed, 0
failed; tools 71 passed; sync_modules and check_types match. The only security-definer function
in `public` that `anon` or `authenticated` can run is `foundation_current_client_id`.

- #17 (invited -> active): **fixed** in `8e37492`, trigger on `auth.users.encrypted_password`
  going from empty to set.
- #18 (undo notes): **fixed** in `8e37492`: undo helpers; audit rows stay, marked "undone";
  undo order documented in `modules/foundation/MODULE.md`.

28. **[inference]** `foundation_is_our_side()` trusts `current_user` in (`service_role`,
    `postgres`). Inside any security-definer function owned by `postgres`, `current_user` is
    `postgres`, so a future definer function that calls a create or undo helper with app-user
    input would pass the check. None does today [measured above]. **Open:** a contract line:
    no definer function may call an our-side helper.
29. **[confirmed]** `plans.max_people` isn't enforced when people are added. **Open:** backoffice
    or foundation, before paid plans.
30. **[confirmed]** An outside audit (`Audit/2026-12-02-audit.md`, untracked, by a separate
    Claude session Derek asked for) raised A1-A8. Tracked here from now on: A1 change-email via
    Auth, A4 suspended client keeps access, A7 directory optional for self-hosting, A8 self-host
    first business, all **Derek to decide** before the directory is built. A2, A3, A5, A6 overlap
    #4, #5 and new items. **Decided by Derek:** A7 two modes (b1ead7b); A8 setup script (c5bd9d9);
    A1 close it (#31); A4 lock out a business that isn't active, at the wall (mailed to
    foundation and shell 2026-12-03). All four design questions answered. **Open** for A2, A3,
    A5, A6, and until the mailed work is merged.
31. **[measured]** Audit A1 checked by the overseer: signed in as Jordan Price, `PUT
    /auth/v1/user` with a new email gave HTTP 200 and set it as a pending `new_email` (Auth email
    and `public.users.email` unchanged until the link sent to the new address is followed). So a
    user who controls the new address can move their sign-in email, and Auth, `users` and the
    directory would disagree. **Derek: close it.** Spec and DECISIONS updated; mailed to foundation
    (test first). **Fixed:** merged `21be728` (trigger on `auth.users.email_change`).
32. **[confirmed]** Derek: people see "Admin" for the top role; the code stays `owner`.
    Spec and DECISIONS updated; mailed to foundation (role name, SQL messages) and shell (screen
    words). Foundation part merged `21be728`. **Open** until shell's words are merged.
## 2026-12-03: check of foundation's Admin words, email side door, lock-out (merged `21be728`)

All **[measured]** on `foundation/phase0` at `e127445` (same tree as the merge): pgTAP 270
passed, 0 failed; `modules/foundation/tests` (Auth API) 2 OK; Playwright 34 passed; check_seed 101
passed, 0 failed; tools 71 OK; sync and types match. Overseer probes as Jordan Price: own email
change HTTP 500, nothing pending; Grand River suspended with the session open: 0 users, 0 clients,
a rename changed nothing, `foundation_my_status` = `client_not_active`; Other Shop unaffected;
active again: all 8 users back.

33. **[measured]** A refused email change still makes Supabase Auth send "confirm your new email"
    mails (to the old and new address) before the save is refused; the links are dead. The app
    gets HTTP 500 "Error sending email change email". **Open:** shell shows "Only HorseBenchSuite
    can change this." if the app ever calls it; no database fix for the mails.
34. **[confirmed]** `modules/foundation/tests/test_email_side_door.py` isn't pgTAP, so
    `supabase test db` doesn't run it. It is the guard against a Supabase upgrade reopening the
    side door. **Open:** part of audit A2 (one command runs every test); the overseer's run
    includes it meanwhile.
## 2026-12-03: check of slice (c) part 1, the directory (backoffice agent, merged `c892378`)

All **[measured]** on `backoffice/phase0` at `09b9f56` (same tree as the merge): pgTAP 343 passed,
0 failed (73 new); Auth API test 2 OK; Playwright 34 passed; check_seed 101 passed, 0 failed; tools
71 OK; sync and types match. Overseer probes (psql, as each role): anon and authenticated calls
to `backoffice_directory_write` refused; `directory.write` refused to authenticated; no table in
`directory` readable or writable by anon, authenticated or service_role; an `sb_secret_` key
refused as a public key; "Kim@Probe.TEST" with spaces finds its client; unknown and empty emails
get the default. Security-definer functions in `public` runnable by app roles:
`directory_lookup`, `foundation_current_client_id`, `foundation_my_status` (authenticated only).

35. **[inference]** `directory_lookup` gives every email the same shape of answer, not the same
    content: an email of a suspended business comes back `suspended`, and a client on its own
    address returns that address, so probing can tell an email has an account. The spec accepted
    "same shape". **Open:** revisit with the lookup call limit (#9) before hosting goes live.
36. **[confirmed]** Hosted sign-in needs the seed to write the default address and the fake
    shops' directory rows through `backoffice_directory_write`. **Open:** shell's slice (c) piece.
## 2026-12-04: check of slice (c), shell's sign-in through the directory (merged `4a4ec7e`)

All **[measured]** on `shell/phase0` at `68a92e0` (same tree as the merge), after `supabase stop`
and `start` (its `config.jsonc` adds a redirect URL): pgTAP 343 passed, 0 failed; Playwright 43
passed (24 screenshots unchanged); Auth API test 2 OK; tools 82 OK; check_seed 117 passed, 0 failed
after `tools/set_local_directory.py` (it fails the 16 directory checks without it, as designed);
sync and types match. Overseer checks: no JWT, `sb_secret_`, real `sb_publishable_` key or the test
password in the diff; `vite build` with both modes set, and with a secret directory key, each stop
with a plain message. #36 **fixed** (rows written after each reset, key read at run time).

37. **[confirmed]** With no `users` row the app now says "This account isn't set up yet. Ask your
    admin." (words chosen by shell). **Derek to decide** (keep or change), with #22.
38. **[confirmed]** Hosted mode does one `directory_lookup` per page load and can't reload into
    the app while the directory is down. **Open:** size the lookup call limit (#9) for it before
    hosting goes live.
39. **[confirmed]** Invite senders must use `redirect_to = <app>/set-password?kind=invite` (#25).
    **Open:** goes in the `invite-user` and create-client task notes.
## 2026-12-04: check of `invite-user` (foundation agent, `a16f8fe`): sent back, not merged

40. **[measured]** Cross-business: Other Shop invited `pending-…@othershop.test` (Auth invite plus
    `foundation_add_invited_user`, not yet accepted). Grand River's admin then called `invite-user`
    with the same email. Supabase Auth re-sent the invite (HTTP 200, same Auth id, a second "You've
    been invited" email, `invited_at` changed); step 2 refused ("already belongs to a business");
    the undo then tried to **delete Other Shop's person's Auth user**. Only the foreign key from
    `users.id` stopped it (HTTP 500, `left_behind: Auth user`). Its tests only tried people who had
    already accepted, which Auth refuses cleanly. **Open:** sent back to foundation, failing test
    first: never re-send, change or delete an Auth user the function didn't create.
41. **[confirmed]** `invite-user` returns the raw Auth or database message in `detail`, and "This
    email already belongs to a business." tells any admin that an email is signed up somewhere.
    **Open:** with #40: `detail` to the server log only; neutral wording.

## 2026-12-04: check of `invite-user` fix (foundation agent, `1c05ec4`, merged `228ea21`)

- **#40 fixed [measured].** The same probe again: Grand River's call got 409 "This email can't be
  invited. Contact HorseBenchSuite if this is wrong."; Other Shop's person kept the same Auth id
  and the same `invited` row; one invite email only. The function now creates the Auth user first
  (Auth's unique email key is the check) and undoes only the id it made.
- **#41 fixed [confirmed].** No `detail` field; raw messages go to the server log only; one
  neutral 409 for every email that already has a sign-in.
- **#39 partly fixed [confirmed].** `invite-user` sends `kind=invite`. **Open:** backoffice's
  create-client script, in its task note.
- New migration `20261204100000_activate_on_chosen_password.sql`: created sign-ins get a random
  password hash, so "invited -> active" now fires when the hash changes to a new non-empty value.
  Disabled stays disabled; 7 pgTAP tests [confirmed].
- Full run on the branch after a fresh reset [measured]: pgTAP 350 passed, check_seed 117 passed,
  0 failed, Playwright 43 passed, foundation Python 30 OK, tools 82 OK, sync and types pass. The
  merged tree differs from the tested one only in this file.
- Merged without asking first: Derek's standing rule from 2026-12-04 (see `LEAD.md`).

## 2026-12-04: check of the create-client script (backoffice agent, `898efc9`): sent back, not merged

- Full run on the branch after a fresh reset [measured]: pgTAP 350 passed; check_seed 117
  passed, 0 failed; Playwright 43 passed; foundation Python 30 OK; backoffice Python 15 OK;
  tools OK; sync, types and build pass.
- My probes on the local stack [measured]:
  - Another business's pending invitee, in the same case and in upper case: exit 2 at
    `auth_invite` with the neutral wording. Auth, `public` and `directory` were unchanged.
  - Self-hosted with the directory emptied first: exit 0. The business and an invited Admin
    were made, and the directory was untouched.
  - No key appeared in the output.

42. **[measured]** If the database can't be reached after step 1 made the sign-in, the script
    crashes:
    - The `CannotRun` handler calls `undo()`, whose own calls raise `CannotRun` again. It isn't
      caught, so Python exits **1**.
    - Exit 1 means "bad input, nothing done", but a sign-in (and maybe a business) can be left
      behind, with no `left_behind` and no JSON.
    - The `StepFailed` path has the same hole if the undo hits a network error.
    - Probe: patch `create` to set `auth_id` and raise `CannotRun`. Result: an uncaught
      `CannotRun`.

    **Open:** sent back to backoffice, failing test first. Any error during the undo must give a
    contract exit (2 or 3) with `left_behind`, never a crash.

## 2026-12-04: check of the create-client fix (backoffice agent, `0089c9f`, merged `75a3ad1`)

- **#42 fixed [measured].** The same no-database probe now gives exit 3, `could_not_run`, and
  `left_behind: ["business and Admin rows", "Auth user"]`, with one JSON object and no crash.
  Backoffice added 7 tests with no database needed; 6 of them failed before the fix.
- **#39 fixed [confirmed].** The create-client script also sends `kind=invite`.
- Full run on the branch after a fresh reset [measured]:
  - pgTAP 350 passed
  - check_seed 117 passed, 0 failed
  - Playwright 43 passed
  - foundation Python 30 OK
  - backoffice Python 22 OK
  - tools OK
  - sync, types and build pass

  The merged tree differs from the tested one only in this file.
- **Slice (c) is complete.**

## 2026-12-04: check of slice (d), foundation's part (`6b70bdd`, merged `91451cc`)

- **Full run on the branch after a fresh reset [measured]:**
  - pgTAP 485 passed
  - check_seed 117 passed, 0 failed
  - Playwright 43 passed
  - foundation Python 30 OK
  - backoffice Python 22 OK
  - screen rule tests (`node --test`) 8 passed
  - tools OK; sync, types and build pass
  - The merged tree is the tested tree.
- **Existing tests [confirmed]:** `isolation.sql` and `lockout.sql` gained 3 setup lines each, so
  `client_modules` has rows to check. No expected answer changed.
- **Overseer probe, 35 checks, all held [measured]:**
  - Anon and app users can't turn modules on (function or direct writes, insert, update or delete
    on `client_modules`), and can't register modules or setup steps.
  - An owner can't save another business's details (0 rows), can't forge `setup_done_at`, and
    still can't change the plan.
  - Bad province, postal code and GST, and "registered" with no number, are refused with the
    spec's messages.
  - Office users can't save details.
  - Disabled people and suspended businesses see no modules.
  - Core modules can't go off; manufacturing needs inventory.
  - Anon is denied the views outright.
43. **[confirmed]** Two rules foundation added beyond the spec: "Turn off Manufacturing first."
    (a module another one needs can't go off) and "Leave the GST/HST number empty when you're not
    registered for GST/HST." **Derek to decide** (add both to the spec, or not).
44. **[measured by foundation]** Vite couldn't bundle any module screen (`react/jsx-runtime` not
    found from `modules/`). **Open:** shell adds `resolve.dedupe` in its slice (d) part. **Fixed** (merged `62b6869`).
45. **[confirmed]** `client_modules.client_id` is `on delete cascade`. Only our side can delete a
    business, and data tables never cascade. Accepted.

## 2026-12-05: check of slice (d), shell's part (`0976c42`, merged `62b6869`)

- **Derek's call [confirmed]:** "Foundation" gets no menu item (foundation SPEC, Changes line
  2026-12-05, `fb53655`). Shell skips that one named module; every other item still comes from
  `foundation_my_modules()`, and `/m/foundation` goes Home.
- **Full run on the branch after a fresh reset [measured]:**
  - pgTAP 485 passed
  - Playwright 62 passed (2 new tests: no "Foundation" on desktop or phone)
  - check_seed 124 passed, 0 failed
  - foundation Python 30 OK; backoffice Python OK
  - node screen tests 8 passed, 0 failed
  - tools OK; sync, types and build pass
  - The merged tree is the tested tree.
- **SQL check [measured]:** Dana's menu is the core modules plus Inventory and Reports; Olive's
  is the core only; Olive sees no Grand River details.
- **Walk of a brand-new business [measured]:** `create_client.py` (hosted) made "Walk Shop"; its
  Admin signed in (test password set locally in place of the invite link), had the core six on,
  setup not done with all 7 missing items listed, a bad postal code refused, details saved and
  tidied, setup done, 0 other businesses visible.
- **24 reference images** (home, set-password, setup, business-details; light and dark; desktop,
  tablet and phone) approved by Derek 2026-12-05.
- **#44 fixed:** `resolve.dedupe` is in `apps/web/vite.config.ts`; foundation's screen builds.
- **#26 closed:** with several items the bottom bar shows only the selected item in the
  selected colour.
- **Slice (d) is complete.**
## 2026-12-05: check of slice (e), the known-answer runner (`7cf2e83`, merged `bc4e9c9`)

- **Runner on a fresh database [measured]:** exit 1, "11 checks, 0 failed; 3 real, 8 stub", every
  stub named; about 80 s. Same result again from the main folder after the merge.
- **Full run on the branch [measured]:** tools 104 OK (18 new); pgTAP 485 passed; Playwright 62
  passed, no image changed; check_seed 124 passed, 0 failed; foundation Python 30 OK; backoffice
  Python 22 OK; node 8 passed; sync, types and build pass. The merged tree is the tested tree.
- **Overseer probes [measured]:** `--api-url` set to `localhost.evil.com`, `127.0.0.1@evil.com`,
  `127.0.0.1.nip.io` and a supabase.co address, and `SUPABASE_URL` set to 10.0.0.5: all exit 3,
  database start time, client count and Auth changes the same before and after. No service key,
  anon key or test password in the diff or the runner's output.
- **Not a finding:** a different `HBS_TEST_PASSWORD` still passes, because the runner sets every
  fake-shop password to it at the start. My probe left the stack on that password; restored with
  reset, `set_test_passwords`, `set_local_directory`.
- The main folder now has its own gitignored `.env` (copied from shell's copy) so the runner runs
  from `E:\HorseBenchSuite`.
46. **[confirmed]** Step 9 counts as real while the job, schedule and invoice are listed as
    `not_checked_yet` (no tables yet). The SPEC says step 9 is real "for tables that exist", so
    accepted. **Open:** each must become a real check when jobs, scheduling and money ship.
47. **[measured]** Foundation's Phase 0 "done when" isn't all met: `module_versions` says
    foundation `0.0.1` (spec: `0.1.0`); 4 "until the seed" lines remain in its tests;
    `modules/foundation/ui/fields.tsx` still exists although shell's ChoiceFields replace it.
    **Open:** foundation's Phase 0 wrap-up. **Fixed** (merged `a89fb89`).
- **Slice (e) is complete.** All five slices of Phase 0 are merged.
## 2026-12-05: check of foundation's Phase 0 wrap-up (`16f01aa`, merged `a89fb89`)

- **Full run on the branch after a fresh reset [measured]:** pgTAP 485 passed; `module_versions`
  shows foundation `0.1.0`; check_seed 124 passed, 0 failed; Playwright 62 passed, no image
  changed; tools OK; foundation Python 30 OK; backoffice Python 22 OK; node 8 passed; sync, types
  and build pass; known-answer runner 11 checks, 0 failed, exit 1 (stubs). The merged tree is the
  tested tree.
- **One expected answer moved [confirmed]:** `roles.sql` test 3 now expects `0.1.0` instead of
  `0.0.1`. The approved SPEC's "Done when" sets 0.1.0 at the end of Phase 0, and the old migration
  said "0.0.1 until Phase 0 is finished (then 0.1.0)". Accepted; told Derek.
- **Removed stopgap lines [confirmed]:** they only filled rows the seed now has; no expected
  answer changed.
- **#47 fixed.** Foundation's "Done when" list is met item by item (its report, checked against
  this run).
- **Phase 0 is done.**
## 2026-12-05: foundation's tests with other modules (`bcd0fb0`, merged `21ebf6f`)

- People and customers each hit 3 failures in foundation's tests: `lockout.sql` test 5 wanted rows
  in every client table for its test business, and `setup.sql` 43 and 49 compared the whole setup
  list. Foundation now compares against what our side sees and filters to its own steps. Run on
  the branch [measured]: every suite passed (pgTAP 485, Playwright 62, check_seed 124). No
  expected answer about foundation itself changed.

## 2026-12-05: check of slice (f), people and customers (shell/phase1 `00fc11c`, merged `2110c4f`)

- **Full run on the branch after a fresh reset [measured]:** pgTAP 17 files, 864 tests, PASS;
  Playwright 115 passed; check_seed 134 passed, 0 failed; tools 109 OK; foundation Python 30 OK;
  backoffice Python 22 OK; node 27 passed (customers 10, foundation 8, people 9); sync, types and
  build pass; known-answer 11 checks, 0 failed, exit 1 (stubs). The merged tree is the tested tree.
- **Overseer probes, 38 of 38 [measured]** (`probe_slice_f.sql`, all rolled back): Tom's pump job
  certs fine on today+2 and on the expiry day (today+7), Lockout/tagout `expired` on today+8;
  Jordan both `missing`; Mei's CNC lathe `expired`; an unknown kind id and another business's kind
  id each give a problem row (never a silent OK); an Other Shop person gives `not_active` with no
  names; null day refused; nobody signed in refused; an archived kind gives `archived` and can't be
  given out. Priya sees no Other Shop rows in the 5 new tables or the views and can't write any;
  Marcus (tech) can't extend, add or delete his own certification, add a kind, or add, rename or
  delete a customer, but reads Grand River's 5 customers. Place check: fits, wrong machine, wrong
  site and Other Shop's site each answered with the SPEC's words; equipment and sites can't move
  to another customer.
- **Screenshots:** 48 new and 12 changed, approved by Derek 2026-12-05.
- **Slice (f) is done.**

48. **[confirmed]** Foundation's `isolation.sql` puts no rows in people's or customers' tables
    for its own test businesses, so its read/change/delete checks on those tables check nothing
    (customers' report; diag only). Covered for now by customers' `rules.sql` and the overseer's
    probe (Grand River vs Other Shop), but the isolation test is the guard for worst bug #1 and
    should fail on its own if a new table leaks. **Open:** request to foundation. **Fixed** (`3cb2941`, merged `7a2fde9`): checks now also run Grand River vs Other Shop on every client table, and a table with no rows for both fake shops fails by name. Foundation showed a leaky probe policy on `customer_equipment` fails 10 tests naming the table.
49. **[confirmed]** "Expired" shows with the warning (yellow) badge in people's screens; GUI
    Standards §7 lock status colours and red means danger. Shell's shared `StatusBadge` now has
    `danger`. **Open:** people switches to the shared components; images re-approved then. **Fixed** (`c4f6e6e`, merged `7a2fde9`; images approved by Derek).
50. **[confirmed]** Customers added a rule the SPEC doesn't have: "A site can't move to another
    customer." (it stops machines changing customer through their site). **Open:** Derek's OK,
    then a dated line in customers' SPEC. **Closed:** Derek kept it 2026-12-05; added to the SPEC.
51. **[measured]** `.claude/hooks/module_guard.py` line 14 gives a Python SyntaxWarning (invalid
    escape sequence). The guard still works (own module and mail allowed, others blocked). **Open,
    minor:** overseer to fix the string.
52. **[confirmed]** Known gaps against the SPECs, waiting on jobs: customers' list has no "open
    jobs" column and its Jobs tabs say "Jobs come in a later step". Correct for now (a column of
    zeros would be a wrong answer). **Open:** with slice (g).
## 2026-12-05: check of the slice (f) cleanup (shell/phase1 `9b1cf23`, merged `7a2fde9`)

- **What it holds:** foundation `3cb2941` (isolation with real rows), customers `8b15598` and people
  `c4f6e6e`/`6a55cbf`/`6223554` (shared components, stopgap test lines out, Person on DetailPage,
  Delete with ConfirmDialog), shell `7d4bbd4` (people_settings seed, both shops tracking) and
  `9b1cf23` (Delete-dialog Playwright test, 18 re-taken images).
- **Full run after a fresh reset [measured]:** pgTAP 17 files, 1054 tests, PASS; Playwright 116
  passed; check_seed 135 passed, 0 failed; tools 109 OK; foundation Python 30 OK; backoffice Python
  22 OK; node 27 passed; sync, types and build pass; overseer probes 38/38; known-answer 11 checks,
  0 failed, exit 1 (stubs). The merged tree is the tested tree.
- **Two test changes, checked [confirmed]:** `people_rules.test.ts` expects `danger` for Expired
  (GUI Standards §7; Derek told); people's `rules.sql` settings tests remove Grand River's seeded
  row first (rolled back) and count other businesses' rows. No rule or message changed, and the
  wall check gained two tests.
- **Screenshots:** 18 changed (person, matrix, customer), approved by Derek 2026-12-05.
- #48 and #49 fixed.

53. **[measured]** On touch (tablet, phone), the main button sits at the top of the page under the
    title (e.g. "Add customer", "Add certification"), not bottom right in thumb reach as GUI
    Standards §6 say; seen in every touch screenshot with a main button. [confirmed] `FormPage` already moves its buttons to the
    frame's thumb-reach area (`actionsTarget`, mirrored for left-handed people); `ListPage` and
    `DetailPage` don't use it. **Open:**
    request to shell; it changes many screenshots, so Derek re-approves them.
## 2026-12-05: check of the touch main button (shell/touch-main-button `06ac12b`, merged `a732151`)

- **What it holds:** shell `8b5f233` (new `PageActions`; `ListPage` and `DetailPage` send their
  buttons to the frame's thumb-reach area on touch, main button nearest the thumb, mirrored when
  left-handed; desktop unchanged) and `06ac12b` (PageActions stories).
- **Full run after a fresh reset, in the overseer's own copy [measured]:** pgTAP 1054 PASS;
  Playwright 119 passed; check_seed 135 passed; foundation Python 30 OK; backoffice Python 22 OK;
  node tests pass; overseer probes 38/38; known-answer 11 checks, 0 failed, exit 1 (stubs).
- **Screenshots:** 16 phone and tablet images changed (people, person, customers, customer);
  approved by Derek 2026-12-05.
- #53 fixed.
54. **[measured]** Dates in tests and the fake shop counted from the database's date (UTC), while
    screens count from the shop's own date (Toronto). From 7 PM to midnight the two are a day
    apart: 6 Person screenshots failed at 8:55 PM. Shell's seed fix (`5f6dba4` on
    `shell/phase1-jobs`) counts from the shop's date; then 14 people/jobs pgTAP tests that still
    use `current_date` fail in the evening (people and jobs fixing). [confirmed] No database rule
    uses `current_date` today; `people_missing_certifications` takes the day as an argument.
    **Open:** before slice (h), the cert check and "mark done" must be given the **shop's** date,
    or a cert could pass or fail a day early. Proposal: one shared helper (foundation) for "today
    in this shop" plus a line in CONTRACTS, so no module reaches for `current_date`.

## 2026-12-05: check of slice (g) jobs, office part (shell/phase1-jobs `9eb3b99`, merged `66cbc70`)

- **What it holds:** jobs `e89fa45`..`96bf742` and `8f70c72` (4 tables, rules, cancel, job type
  save, setup step, 2 views, screens; seed stopgaps out; "Keep job"; tests count from the shop's
  date); shell `b7d03a1`, `ab95726`, `5f6dba4` (wiring, seed, re-taken touch images, seed dates
  from the shop's date); people `fea54fe`; customers `fbdb225`; main's touch button.
- **Full run after a fresh reset, overseer's own copy [measured]:** pgTAP 21 files, 1350 PASS;
  Playwright 150 passed; check_seed 150 passed; tools OK; sync, types, build pass; foundation
  Python 30 OK; backoffice Python 22 OK; node 34 pass; probes slice (f) 38/38; new probes slice
  (g) 44/44 (numbers 1361 then 1362, no chosen numbers, no direct status, no delete, done and
  cancelled locked, scheduled can't be cancelled, tech refused everywhere, both shops walled off
  in tables and views, customer with jobs can't be deleted, anonymous sees nothing);
  known-answer 11 checks, 0 failed, exit 1 (stubs). Shell's run 9:56-10:07 PM Toronto, inside
  the UTC gap: 0 failed. The merged tree is the tested tree plus oversight files.
- **Screenshots:** 30 new, 6 changed (setup), approved by Derek 2026-12-05.
- **Noted for Derek, not a finding:** "Open" and "Scheduled" use the same `warning` badge; only
  the word differs.
- #54: seed and tests fixed; the "shop's date" rule for slice (h) still open.
- #52: jobs' view now exists; request to customers.

## 2026-12-06: check of customers' open jobs (shell/phase1-customers-jobs `ac2bdeb`, merged `fa9528a`)

- **What it holds:** customers `b32ad55` (view `customers_open_jobs_v1`, open = open or scheduled;
  Open jobs column; real Jobs tabs) and shell `ac2bdeb` (6 Customers list images re-taken).
- **Full run after a fresh reset, overseer's own copy [measured]:** pgTAP 22 files, 1364 PASS;
  Playwright 150 passed; check_seed 150; tools OK; sync, types, build pass; foundation Python 30
  OK; backoffice Python 22 OK; node pass; probes 38/38, 44/44, open jobs 7/7; known-answer 11
  checks, 0 failed, exit 1 (stubs).
- **One probe of mine was wrong, not the code:** I expected 19 open jobs from customers' mail;
  the seed has 20 (3+2+9+3+3). Customers' test says 19 only after cancelling one job, which is
  right. Fixed my probe.
- **Screenshots:** 6 changed (customers list), approved by Derek 2026-12-06.
- #52 fixed. Slice (g) done.

## 2026-12-06: check of slice (h) scheduling (shell/phase1-scheduling `bab1ee5`, merged `b337c7a`)

- **What it holds:** foundation `80b66c3` (`foundation_client_today()`, 0.2.0); jobs `dba3333`,
  `e867c54`, `b3a4ed7`, `1b62531` (mark scheduled/unscheduled/done, 0.2.0, Derek's words, the
  no-argument `foundation_client_today()` bug fixed); scheduling `fad2325`, `d20fa45` (0.1.0;
  test 32 independent of the seed; phone search row); shell `6d635de`, `af9b1ef`, `b80e1df`,
  `bab1ee5` (346 assignments, check_seed, routes, known answer 3, 4a-4c real, screenshots).
- **Full run after a fresh reset, overseer's own copy [measured]:** pgTAP 26 files, 1559 PASS;
  Playwright 174 passed; check_seed 163 passed; tools OK; sync, types, build pass; foundation
  Python 30 OK; backoffice Python 22 OK; node 45 pass; probes 38/38, 44/44, 7/7 and new slice (h)
  49/49; known-answer 11 checks, 0 failed, 7 real, 4 stub (exit 1). The merged tree is the
  tested tree.
- **My own script's slip, not the app's:** the first check_seed run couldn't sign Olive in
  because my script skipped `set_test_passwords` after the reset; with it, 163 passed. Script fixed.
- **Test changes, checked [confirmed]:** foundation `roles.sql` and jobs `setup.sql` expect the
  new versions (0.2.0); the known-answer runner's own unit tests moved from "3 real / 8 stub" to
  "7 real / 4 stub". No expected answer changed. Scheduling's test 32 deletes the seeded row first
  and still proves our side may load a past day.
- **Bug caught before merge [confirmed]:** jobs' `jobs_mark_done` called the no-argument
  `foundation_client_today()` inside a security definer function, where foundation treats the
  caller as our side and refuses: every mark done was refused (a block, not a wrong OK). Found by
  scheduling's test; fixed in `1b62531` with a stricter stand-in test.
- **Screenshots:** 24 new (schedule, my-schedule, schedule-form-refused, mark-done), 12 changed
  (job, jobs), approved by Derek 2026-12-06.
- #54: fixed for the seed, tests and every new date rule (shared `foundation_client_today()`;
  probes in Kiritimati and Pago Pago zones). Closed.
- **Phase 1 done.**

55. **[confirmed]** `foundation_client_today()` with no argument refuses inside any security
    definer function (the caller counts as our side). Jobs hit it; scheduling avoided it. Its
    MODULE.md says to use the `(client_id)` form in triggers, but not in definer functions.
    **Fixed** 2026-12-06: foundation `2224a70` (docs only), merged.
56. **[confirmed]** Scheduling SPEC "Live problems" says `jobs_mark_done` for today+2 refuses,
    but a future done date is refused anyway, so that test would pass for the wrong reason.
    Scheduling tests it with the done day today and the cert expired yesterday instead. **Open,
    minor:** reword the SPEC line when the SPEC next changes (Derek's OK).
    **Fixed** 2026-12-07: SPEC line reworded, approved by Derek with the Phase 2 specs.

## Slice (i): field work database part (jobs, scheduling, foundation, shell), checked 2026-12-07

- **Full run on shell's integration branch `shell/phase2` `1662445`, overseer's own copy
  [measured]:** pgTAP 29 files, 1940 tests, 1 failed (jobs_status 30, below); isolation passes in
  full; check_seed 189 passed; Playwright 174 passed (no screenshot changed); tools OK; sync,
  types, build pass; foundation Python 30 OK; backoffice Python 22 OK; node 45 pass; probes
  38/38, 44/44, 49/49, 7/7; known-answer 14 checks, 0 failed, 7 real, 7 stub (exit 1).
- **New slice (i) probes [measured]: 61 of 63 passed.** They try: another shop, another tech
  and the office taking a job out; spoofed check-ins (another business's id, another person, a
  photo not uploaded, 0 or negative minutes), and that nothing is saved when refused; exactly
  once (same check-in twice; the same items under a new check-in id: 2 time entries and 210
  minutes stay); a future done day and work after a recall saved as needs review with the job
  unchanged; out means frozen (move, take off, cancel, mark done, edit, direct status change);
  review rules; Other Shop and anonymous seeing nothing, photo files included.
  - Probe 18 was my mistake: Supabase refuses any direct delete from storage tables, which is
    stronger than the "0 rows" I expected.
  - Probe 46 is finding 57.
- **View shape [confirmed]:** scheduling first appended columns to `scheduling_assignment_v1`,
  which jobs reads; CONTRACTS forbids it. Moved to `scheduling_assignment_v2` (`60470d0`); v1
  is defined only by its Phase 1 migration. The SPEC line said v1 (my drafting mistake); its
  rewording waits on Derek's OK.
- **Test changes:** scheduling `rules.sql` expects 0.2.0, as the approved SPEC says (accepted).
  Jobs' own new checkin/checkout tests narrowed from "Other Shop sees 0 rows" to "sees none of
  Grand River's" once the seed had Other Shop rows; same protection. **jobs_status test 30**
  uses `checked_out` as its "odd" status, which the approved SPEC made valid: waiting on
  Derek's OK to use `paused`, unchanged until then.
- **Words:** 8 new messages from jobs wait on Derek's OK.

57. **[measured]** `jobs_mark_recalled` is callable by any admin or office person directly, and
    takes a blank reason: probe 46 recalled a job with `reason = null`. `scheduling_recall`
    requires a reason ("Say why you're recalling it."), but the direct call skips it. Not a
    wrong OK on certification or isolation (same role check, own business only), but it breaks
    the approved rule "A reason". **Open:** jobs to refuse a blank reason in
    `jobs_mark_recalled` too, with a test.
    **Fixed** 2026-12-07: jobs `51bb3b1`; probe 46 passes. Merged with slice (i).
- **Slice (i) merged** 2026-12-07 (`93aba30`, from `shell/phase2` `706cf23`) [measured on that
  commit]: pgTAP 29 files, 1943, all pass; check_seed 189; Playwright 174; tools OK; sync, types,
  build pass; foundation Python 30; backoffice Python 22; node 45; probes 38/38, 44/44, 49/49,
  7/7, 63/63 (slice i; probe 18 corrected to expect a refusal); known-answer 14 checks, 0
  failed, 7 real, 7 stub (exit 1). Derek approved the 8 words, test 30 (`paused`) and the v2 SPEC
  line (`2b3e840`).

## Slice (j): the offline tablet app and screens (shell, jobs, scheduling, customers), checked 2026-12-07

- **First run on `shell/phase2` `9522d05`, overseer's own copy [measured]:** pgTAP 1955 all pass;
  check_seed 195; Playwright 186 passed, 12 failed (exactly the 12 approved Jobs and Job images
  waiting for Derek); tools, sync, types, build pass; foundation Python 30; backoffice Python 22;
  node 48; known-answer 14 checks, 0 failed, 10 real, 4 stub.
- **New slice (j) probes [measured]: 22 of 22 passed.** `jobs_my_checkout_state_v1`: each tech sees
  only their own check-outs (Aaron not Sofia's 1351, not Other Shop's 1004); no writes; a tech
  can't recall; the office can't recall another shop's job or with a blank reason; the seeded out
  job is frozen; after a recall the tablet's view shows `recalled` with the reason and the shop's
  own date; Other Shop and anonymous see nothing of Grand River's.
- **My older probes:** four assumed the slice (i) seed (no job out; out jobs not counted as open).
  Updated to the new facts: out jobs keep their assignment, count as open (customers `8fc8fc9`),
  and the seed has exactly 3 out, each with one out check-out. All pass.
- **Found during integration and fixed before merge:** nothing linked to My jobs (jobs `8a03c95`,
  a "My jobs" button on the Jobs page, tested); customers' copy of job badges lacked "Out" and
  its open-jobs count dropped out jobs (`8fc8fc9`); customers' test 9 assumed no seeded out job
  (`030d393`, counts against the seed, same proof); the service worker missed cached scripts
  offline because of `Vary: Origin` (shell).
- **Derek approved** 2026-12-07: 12 changed, 18 new, 8 field baselines, and the new words
  (`84b43e6`). The 12 committed baselines are byte-identical to the approved copies [measured].
- **Slice (j) merged** 2026-12-07 (`06c3132`, from `shell/phase2` `aaa8c23`) [measured on that
  commit]: pgTAP 30 files, 1955, all pass; check_seed 195; Playwright 204 passed, 6 skipped by
  design (field screens not on desktop; take out only on a tablet), 0 failed; tools OK; sync, types,
  build pass; foundation Python 30; backoffice Python 22; node 48; probes 38/38, 44/44, 49/49, 7/7,
  63/63, 22/22; known-answer 14 checks, 0 failed, 10 real, 4 stub (exit 1).

58. **[confirmed]** The jobs Phase 2 SPEC asks for field screens in the "Shop floor skin"; no
    such skin is built (jobs and shell both say so). **Open:** shell to build the skin per
    `GUI_Standards.md`, then jobs' field screenshots retaken for Derek.
59. **[confirmed by shell]** A tablet on Wi-Fi with no internet reports itself online, so the app
    shows Sign in's "can't reach the server" instead of opening offline. Not a wrong OK (no work
    is lost or let through), but a tech in a barn with a dead router can't start. **Open:** needs a
    decision on how to test for real internet (Derek's call when it comes up).
60. **[confirmed]** `GUI_Standards.md` section 9 names the offline banner as a shared component;
    it lives in jobs (`OfflineBanner`) by shell and jobs' agreement. **Open:** move it to
    `components/app` when a second module needs it.
61. **[measured by jobs]** Jobs list: the search row sits inside the intro `<p>` (React warns "div
    cannot be a descendant of p"). Pre-existing. **Open:** jobs to fix with its next screenshot
    retake (moves the approved Jobs image, so Derek sees it then).

## Slice (k): parts and invoices database part (inventory, money, jobs, foundation, shell), checked 2026-12-09

Checked `shell/phase3` at `0b2bbc4` and again at `689996c` (only the 6 approved setup-list images
changed, byte-identical to what Derek approved), from a fresh reset. Merged `4d77ef7`.

- **[measured]** pgTAP 2615 passed (isolation included); check_seed 227; Playwright 204 passed,
  6 skipped by design; types match; build ok; foundation 30, backoffice 22, node 48, tools OK.
- **[measured]** Older probes all pass (38, 44, 49, 7, 63, 22). New slice (k) probe 55/55, each
  refusal checked for the right reason: a tech, an agent token (both claim shapes), the service
  role and a bare postgres session can't approve an invoice; Other Shop can't see, draft, approve,
  pay or allocate Grand River's; anonymous sees nothing; a voided number (2326) isn't reused
  (next 2327); over-payment, payment on a draft, editing an approved invoice, direct writes to
  invoice totals, payments and stock moves are refused; allocation to a job out on a tablet, a
  done job, or past stock is refused; half an "each" part refused, 2.5 L of oil allowed.
- **[measured]** Known answer 14 checks, 0 failed, all real: invoice 2326, $549.75.
- **No new findings.** Accepted by the overseer: a part with no location refuses the whole
  check-in (it stays on the tablet); the parts seed leaves Other Shop with none (add-on off).
- Docs difference noted by shell, not a bug: the seed README's "below reorder level" (5 parts)
  differs from inventory's `low` flag (on hand <= level, 9 parts); check_seed checks both as
  written. Settle the wording when the Parts screens are approved in slice (l).

## Slice (l): Parts and Invoices screens (inventory, money, jobs, foundation, shell), checked 2026-12-10

Checked `shell/phase3` at `4695702` (before images) and at `a8d479b` (only the 176 approved
images changed, each byte-identical to what Derek approved), from a fresh reset. Merged `25269d4`.
Phase 3 done.

- **[measured]** On `a8d479b`: pgTAP 2637 passed; check_seed 227; Playwright 296 passed, 10
  skipped, 0 failed; types match; build ok; foundation 30, backoffice 22, node 67, tools OK;
  probes 38, 44, 49, 7, 63, 22, 55 all pass; known answer 14 checks, 0 failed, all real.
- **[measured by shell]** Offline: with the network cut, SK-220 x 1 and oil x 4 L marked used on
  the tablet survive a reload and land on the job exactly once when back online.

62. **[confirmed]** A tech's tablet bottom menu shows "Money" (already in the approved slice (j)
    tablet images). The database shows a tech no invoices, so nothing leaks, but the tech
    reaches an empty list. **Open:** Derek asked whether to hide Money from techs.
63. **[measured]** Shell found module-only CSS classes were never generated (the `@source`
    folder form scanned nothing) since modules got screens; fixed in slice (l) by naming the
    .tsx files. Two approved images moved to the spacing the modules wrote (Derek approved).
    **Fixed** in `25269d4`.
64. **[measured]** `modes.spec.ts` "each mode alone builds" (5 vite builds) failed once under a
    20-minute full run on `4695702` and passed alone (1.9 min) and in the next full run.
    **Open:** watch; if it fails again, shell to give it more time or run it alone.
65. **[confirmed]** Docker Desktop stopped mid-slice (shell's run failed "failed to connect to
    the docker API"); the overseer restarted it 2026-12-10. Nothing lost. **Note only.**

## Outside audit 2026-12-10 (B1 to B8), checked by the overseer 2026-12-10

Derek asked an outside session to audit `main` at `84ecdf1`; its report is
`Audit\2026-12-10-audit.md` (not in Git). The overseer's own check of each:

- **B1. Empty Why:/Tested: passed; hook not runnable.** [measured] `problems("Fix\n\nWhy:\nTested:...")`
  returned `[]`; `.githooks/commit-msg` was `100644`. **Fixed** `0968ad8`: same-line text
  required, mode `100755`, 7 new tool tests (failed first).
- **B2. Nothing forces the tests to run.** [confirmed] No CI workflow; no one-command run.
  **Fixed in part** `4d23502`: `tools/run_all.ps1` runs everything. **Derek to decide:** a
  GitHub Actions run on every push (needs Docker on GitHub's machines; costs minutes).
- **B3. The overseer's probes weren't in Git.** [confirmed] They lived in the overseer's
  scratchpad. **Fixed** `4d23502`: `tests/overseer/` (7 probes and a README), run by `run_all.ps1`.
- **B4. Module guard gaps** (a module can edit its own SPEC.md and tests; no marker = no
  limits; Edit/Write only; test edits unflagged). [confirmed] **Derek to decide:** an explicit
  `overseer` marker so a missing marker blocks; the guard refuses `SPEC.md`; a commit check
  wanting `[test-change: reason]` when an existing test is changed or deleted.
- **B5. `[no-doc:]` on 100 of 176 commits.** [measured by the audit] **Derek to decide:**
  exempt test-only and oversight-only commits in `tools/check_module_docs.py` so the tag means
  something again. Recommended.
- **B6. Migrations not safe for a real database yet** (edited after merge 3 times; timestamps
  with hour 30 or 70 or a future day; no upgrade test). [confirmed] Harmless while every
  database is rebuilt from zero. **Derek to decide:** before the first hosted client, tag a
  release, freeze its migrations with a commit check, add an upgrade test; and a go-live phase
  in `PLAN.md` (hosting, backups and a restore test, monitoring).
- **B7. "Is this person office?" written in six modules.** [measured] One
  `role in ('owner','office')` each in customers, inventory, jobs, money, people, scheduling.
  **Derek to decide:** one `foundation_caller_is_office()` used by all six (foundation builds,
  each module switches over), so a new role can't make one module say a wrong OK.
- **B8. Housekeeping.** [confirmed]
  - README "No code yet": **fixed** (this commit).
  - STATUS stale rows (known-answer test, agent copies): **fixed** (this commit).
  - Stale db-lock rule: **added** to `LEAD.md` (this commit).
  - Mail every turn: **added** to `LEAD.md` (this commit), Derek's OK via the audit note.
  - Stray root file `scheduling` (a marker path written by mistake): **Derek to decide** (delete).
  - No single list of open findings: **open**, the overseer will add one at the top of this log.
  - Agent copies behind `main`: by design; each is updated when it gets a task.
  - `Audit\` not in Git: **Derek to decide**.

Also found while checking (overseer, 2026-12-10):

66. **[measured]** `audit_log` rows are readable by every role in a business, so a tech could
    read part costs and prices, and money's invoice totals and payments, from the audit trail.
    Reported by inventory. **Open:** foundation is making `audit_log` admin and office only,
    test first, ahead of the menu work.
67. **[measured]** Text-encoding damage (a byte-order mark and "Loadingâ€¦") reached
    `apps/web/src/App.tsx` in shell's 6b44bb6, and `index.css` already on main from slice (l).
    **Fixed** in shell's 418fdd6 with a check that fails lint and build on BOMs and garbled text;
    inventory's and people's JSON files being fixed.

## Outside audit 2026-12-12 (end of Phase 3, Fable 5.2), checked by the overseer 2026-12-12

Report: `Audit/2026-12-12-audit.md` (local, not in Git), checking main `4b80ddd`. Its full run
matched the overseer's [measured]: pgTAP 2847, Playwright 303, check_seed 227, probes all pass,
known answer 14/14 real. No leak between businesses through the app, no wrong OK.

Catch-up the audit asked for (C6): **B4** fixed `05516c0`; **B5** fixed `d50a754`; **B6** decided,
go-live row `8fe8a0c`; **B7** finished in all six modules (`4683586`, `cfaf148`, `9888511`,
`08c8007`, `bfe4ce8`, `7731797`). **62** fixed `6b44bb6`; **66** fixed `829533a`.

- **C1** [confirmed by the overseer: `inventory_item_v1` and `inventory_job_parts_v1` run as
  owner with no `security_barrier`, migration `20261210500000`]. With direct SQL only, a caller's
  own function can see another business's part numbers and names before the filter, and a
  function running as the database reads every business's prices. **Request** to inventory:
  `security_barrier` on the three views, test first.
- **C2** [confirmed: `money_caller_is_person()` is used only by money]. Voiding, customer changes
  and schedule changes accept an agent token. **Derek to decide** which actions need a person,
  before any Phase 4 agent can write.
- **C3** [measured by the audit]. A tech reads other people's certifications, emails, a menu row
  and other techs' packets from the tables. **Derek to decide** (with the older jobs finding: a
  tech sees every job).
- **C4** [confirmed: bucket `job-photos` created with no size or type limit, `20261209300000`].
  **Derek to decide** the limit; jobs then builds it.
- **C5** open (overseer): a `tools/` check for private role lists, as foundation's SPEC asks.
- **C6** fixed in this commit (catch-up above, open list at the top).
- **C7** open (overseer): close the "Merge "/"Revert " subject bypass, refuse empty tags, cover
  `supabase/seed/` and `apps/web/eslint-rules/` tests.
- **C8** backoffice copy: update before its next task (overseer).
- **C9**, **C10**: open, low; folded into each module's next task.
- 2026-12-12: **C1 fixed** in inventory `8fa9f0d`: the test failed 6 of 7 before, passes after; overseer run green (pgTAP 2854, Playwright 303, known answer 14/14 real).

## Exploratory pass 2026-12-12 (end of Phase 3), checked by the overseer 2026-12-12

Report: `mail\overseer\2026-12-12-explore-phase3-full.md` (main `61fa5ec`, fake shop, desktop,
tablet and phone, as Dana, Priya, Tom, Jordan, Olive). Olive never reached Grand River's data,
even with forced ids [measured by the pass]. 17 findings; the overseer's triage:

- **E1** [confirmed: people SPEC line 24 gives "must not certify themselves" as the reason, but the
  rule only stops techs]. **Derek to decide** (a solo shop's admin is the only person there).
- **E2** money: the line text must follow the quantity (or carry no quantity). Bug; test first.
- **E3** jobs: refuse more than 24 h of time per person per day on the tablet and in the office;
  let the tech remove their own time entry before check-in. Words to Derek.
- **E4, E5** shell: a reload with the server unreachable must open the offline app like "offline"
  does, with a network error code; the offline menu must reach My jobs. Work was never lost.
- **E6** as designed: Derek's 2026-12-09 answer Q3 (a part really used on the tablet is applied
  past zero stock and flagged "Count this part"). No change; the pass confirmed the flag shows.
- **E7, E8** inventory: price above the column's limit gets a plain message; Add part can't
  allocate twice from one dialog.
- **E9 to E15** wording and layout: money (print a draft), customers (name length, phone check,
  "Add a name" twice), jobs (tablet tabs, long notes, "isn't on this tablet" after check-in),
  shell (sign-out words, sign-in returns to the page asked for, empty sign-in), money settings
  "Saved." when the number didn't change, inventory (tech sees an enabled form). New words go to
  Derek with screenshots.
- **E16** question: adding and inviting people exists only on our side (foundation's
  `invite-user`, backoffice); no screen yet.
- **E17** jobs: page the jobs list; seed or show Due.

## Test-hole audit 2026-12-18 (Phase 4), checked by the overseer 2026-12-18

Read-only audit of every enforced rule against the tests (main `0788834`; full tables kept by the
overseer). 56 rules checked; the database tests are strong (refusals tested with code and exact
words; the isolation sweep finds every client_id table itself; every view checked). 17 holes:

- **T1** known answer step 9 (isolation spot-check) never grew past Phase 0: `expected/9.json`
  says "not_checked_yet" for the new job, its schedule and the invoice [confirmed:
  `tests/known_answer/steps.py:536`]. Shell; a known-answer change, needs a note.
- **T2** no known-answer step presses Suggest techs and approves a pick. Needs Derek (new step).
- **T3** no Playwright test for Suggest techs (panel, no button for a tech, approve, Approve all,
  out of date) [confirmed: no match in `apps/web/tests/`]. ai with shell.
- **T4** no test that every security-definer function refuses anon (all revoked today except 13
  on purpose; a new one that forgets would pass). foundation.
- **T5** AI off: approve, skip, approve all and the context not tested refused. ai.
- **T6** skipping another business's suggestion not tested. ai.
- **T7** approving after the job was cancelled not tested (SPEC names it). ai.
- **T8** some cross-business tests use a made-up id, not a real Other Shop row; none at all for
  `jobs_mark_unscheduled`, `jobs_mark_recalled`, `scheduling_cancel_job`. jobs, scheduling.
- **T9** money: a tech reads no payments; a tech refused change line, remove line, delete draft. money.
- **T10** Playwright: Ask over the allowance; Mark done refused on an expired certification. ai, jobs, shell.
- **T11 to T17** smaller: isolation's both-shops row check skipped for ai tables (seed row could
  vanish unnoticed); `marks.sql` uses a stand-in when scheduling's view is missing; no Phase 4
  overseer probe (overseer: add `probe_suggest`); `run_all` doesn't fail by exit code on a pgTAP
  "not ok" (overseer's tool); 2 minor P3.
- **Q** for Derek: should an agent token also be refused for inventory stock moves (allocate, use,
  return, receive)? Today only cost and price changes refuse it. A gap in the rule, not the tests.

Fixes wait for the Phase 4 click-through report, so each module gets one batch.
## Exploratory pass 2026-12-18 (Phase 4, following the AI manual), checked by the overseer 2026-12-18

Report: `mail\overseer\2026-12-18-explore-phase4-pass2.md` (main, fake shop, all 10 logins, desktop,
tablet, phone; every manual part and BLOCK TEST, also by typed address and direct database call).
**No data crossed between businesses** (Olive and Otto saw nothing of Grand River on screens,
searches, copied addresses, database calls or the AI service) [measured by the pass]. Every role,
certification and scheduling block refused. Counts: allowed wrongly 3, bug 8, words 9, manual 17.

- **X1** allowed wrongly, money: a paid invoice can be voided with no warning; the $248.60 payment
  stays on it and the job offers Make invoice again (bill twice). Derek: block (2026-12-18).
- **X2** allowed wrongly, money: Next invoice number can be set below numbers used (100 after 2326);
  job numbers refuse the same. Derek: block (2026-12-18).
- **X3** allowed wrongly, money: a payment can be dated in the future; Mark done refuses future dates.
  Derek: block (2026-12-18).
- **X4** bug, serious, shell offline app: a job recalled while out with work on it is never sent: no
  Finish, Sync does nothing, Sign out refused forever. [confirmed in part: `store.ts:464` syncs only
  finished jobs; `store.ts:571` says a recalled job with work "can still be finished"]. Shell, jobs.
- **X5** bug, ai: no speed limit on asking; 980 questions in 11 s, usage $10.03 of a $10.00 cap.
- **X6** bug, ai: "total of all invoices" answered in raw cents (16147187). From pass 1.
- **X7** bug, shell: reload with the server hanging stays on "Loading…" instead of the offline copy;
  after coming back online My jobs keeps the red error until you leave the page.
- **X8** bug: seed photo on job 1352 "We couldn't load this photo." (pass 1); unsaved Business details
  lost on a menu click with no question (foundation/shell); service-worker console error (minor).
- **X9** 9 wording findings, 17 manual fixes (with the real words): to Derek / the manual.
- Not covered: "Copied." message, template download, Overdue badge (no overdue seed), a real reset email.

### Fixed 2026-12-18 (merged into main, checked by the overseer's full runs 33, 34, 36)
- X1 to X3 blocked in the database (money a1e24d2); X4, X7 (shell 0581719); X5, X6 (ai baa3751, overseer probe 4/0); X8 photo (run_all uploads seed photos) and Business details warning (foundation e5b3f7b); X8 console message is the built-in browser refusing service workers (harmless, README).
- T1, T3 (shell); T4, T11 (foundation and ai); T5 to T7 (ai); T8 (jobs, scheduling); T9 (money). X9 wording 5 (jobs c87bd63).
- Open: X9 wording 1 to 4 and 6 to 9 (inventory, money, people, shell); T2 and T12 and money's version bump (Derek); T10 (Playwright for the allowance and expired cert on Mark done) [inference: shell's T10 tests were in its tests-first commit; confirm]; T13 to T17.
- New follow-up: the browser's back and forward buttons don't ask about unsaved changes, and the forms in customers, jobs, money, inventory, people and scheduling have the same gap (foundation, 2026-12-18).
- Known limit: the AI allowance hold works within one AI service process; run one copy at go-live.
- 2026-12-21 (overseer, idea, not a bug) [inference]: a tablet refuses sign-out with "1 job is still out on this tablet" even when the office has recalled that job, until the tablet's next sync. Shell suggests syncing before refusing sign-out. Low risk today (the next sync clears it); raise with Derek when the tablet flow is next reviewed.

## AI manual Phase 5 pass 2026-12-23, checked by the overseer 2026-12-23

- **P5-1 [confirmed] Work order 2+ has no screen to pick its supervisor or crew.** The approved 5.2 spec (oversight/SPEC_DRAFT_5_2_work_orders.md:62) puts "supervisor, crew (add and remove)" on the Work order page, and scheduling's MODULE.md:63 names that page as the caller of `scheduling_set_supervisor`, `scheduling_add_crew` and `scheduling_remove_person`. No screen calls them: only Playwright tests do, through the API (apps/web/tests/jobs-tablet-work-orders.spec.ts:70-71 and four others). So an office person can't staff work order 2 and up, and can't send it to a tablet. Missed at the 5.2 and 5.3 merges because every screen test set the crew through the API. Owner: jobs (Work order page). Requested 2026-12-23.
- P5-2: differences between the specs and the built code, found while writing the manual (all follow the code; none changes a rule): the tablet list title is "My jobs" (approved), Quotes required and Default markup % are on Money settings, "New change order" not "Add change order", billing is a Billing tab, and the Permissions saved sentence for vendors, quotes and approve_quotes uses the fallback "Saved. X can now: <label>." (people's permissionsRules.ts:47-63). The last one is a wording gap for people.
- **P5-3 [confirmed, no exploit today] "our side" checks trust `current_user`, which is postgres inside a security definer function.** Found by foundation in 5.10 (it used the request's claims instead). Audit of all 15 callers of `foundation_is_our_side()`: every one is security invoker, or execute is revoked from app roles, so a shop's user always gets false; tests prove it for all but one. Weak spots to harden: (1) `foundation_client_today(uuid)`'s other-business refusal can't fire when a definer function calls it (finding #55's cause; it leaks only a date, and the callers seen pass the caller's own business); (2) three triggers test `current_user in ('anon','authenticated')` directly (`foundation_users_rules`, `foundation_client_modules_rules`, `agent_log_rules`), so a write from inside a definer function skips their app-user checks (people_actions.sql:94 re-checks by hand); (3) no test proves an app user can't run `foundation_add_invited_user_within_plan` (revoked, unproven). Fix asked of foundation (and ai for agent_log): decide "our side" from the request (JWT role service_role, or session_user postgres), not current_user, with tests that call each path from inside a definer function. Requested 2026-12-23, after 5.10.
- **P5-4 [measured] The schedule loads slowly: `jobs_work_order_warnings_v1` takes 4-5 s.** Scheduling timed it on main as Tom, Aaron and Priya: 4.3/5.2/2.9 s for the Schedule screen's select, nearly all in `planning_warnings`, which reads jobs' warnings view (since 5.4). The screen also loads every work order (342 on the seed), not the shown week. Effect: "my schedule, a tech" shows 0 rows when the machine is busy (Playwright waits 5 s); seen in the jobs, inventory and scheduling runs on 2026-12-23. Missed at the 5.4 merge because the machine was quiet. Fix: scheduling loads only the shown week (5.9); jobs makes its warnings view fast (task mailed 2026-12-23), with timing tests. Overseer: from now on a merge run's slow-screen failures are looked at, not passed as load noise.
- **P5-5 [confirmed] Six jobs screen-test files (14 tests) never ran in a full run.** `modules/jobs/tests/e2e` holds jobs-explore (4), -out-words (2), -pass3 (3), -permissions (3, slice 5.1), -planning (1, slice 5.4) and -vendors (1, slice 5.4), but none of them is in `apps/web/tests`, and no test title of theirs appears there (checked 2026-12-23). They were run by hand when written, so the slice 5.1 and 5.4 merges counted on screen checks that later runs never repeated; jobs-planning and -vendors have since broken (their setup adds a vendor the seed now has). Other modules have no unplaced specs. Fix: jobs makes all six pass on its branch, shell places them with the 5.8-5.10 batch. Overseer: from now on a merge checks that every module's staged spec is placed (`modules/*/tests/e2e/*.spec.ts` vs `apps/web/tests`).
- **P5-6 [measured] A screenshot test stops at its first changed shot, so later shots in the same test go unchecked until a rerun.** In the 5.7 merge, the first full run caught 110 changed shots; reruns then found 6 more second shots (part history, parts import preview, Ask answered) and 4 more third and fourth shots (Ask usage-admin, ask-offline), each changed only by the new To buy menu line. Nothing slipped through (every shot was compared before the merge), but approving shots takes several rounds. Owner: shell, idea for later: compare every shot in a test before failing it (Playwright's soft assertions).
- **P5-7 [measured] The phone "my jobs, a tech" shot sometimes shows the real date ("Dec 29, 2026") where its baseline shows "[date]".** The test swaps dates for "[date]" once; when the screen redraws afterwards the real date comes back. Seen in light and dark: 1 of 4 runs alone in shell's copy, 1 of 2 in overseer run 56 and its rerun. The rest of the shot matches. Not caused by 5.7. Owner: shell, fix asked with the 5.8-5.10 batch (mask the date after the screen settles, or mask the element).
- **P5-8 [confirmed] Suggest techs lists ties in a different order on each load.** modules/ai/ui/SuggestTechs.tsx:77-78 sorts suggestions by day and start time only, with no tie-breaker, so two suggestions for the same day and time can swap places each time the list loads (an office person may approve "the top one" and get a different person next time). Found while tracing an unsteady known-answer count (step 17 counted Marcus's open work 2 or 3: step 8s approved the first suggestion on a random tie). Owner: ai, add a fixed tie-breaker (job number, then person name). Shell fixes step 8s's order in the 5.8-5.10 batch. Requested 2026-12-23. Fixed in ai 5a0f63e (merged 2026-12-23).
- **P5-9 [measured] A tech's own schedule took more than 5 s to load in a full run (menu-prices.spec.ts:71: Tom's "My schedule" still said "Loading...").** Cause: scheduling_assignment_v1, which jobs' work_order_v1 reads once per work order, walked every job in the shop for each read on a freshly reset database (352 x 360 lookups on the seed); Tom's week took 275 ms alone and far longer under a full run's load. Fixed in scheduling fac2b33 (each assignment looks up its one job by id; 55-67 ms), with a timing test schedule_speed_fresh.sql that failed before the fix. Overseer run 58: menu-prices passes. Idea for later (scheduling's): the test tools could ANALYZE right after seeding.

## Outside audit 2026-12-24 (end of Phases 4 and 5, Fable 5.2), checked by the overseer 2026-12-24

Report: `Audit/2026-12-24-audit.md` (local, not in Git), checking main `9f05d5a` (561 commits since `4b80ddd`). Its run [measured by the audit]: tools 234 OK, pgTAP 6620 pass, seed 274/0, Python and node all OK, probes 327/0, known answer 38/0 real, Playwright 478 passed, **5 failed**. The wall held: 0 rows of another business through 99 tables and views as 7 callers; 60 of 60 tables walled. The overseer reread D4 (`guard.py` line 255: a `(` after FROM is taken as a sub-query and its first name goes unchecked) and D7 (`money_draft_from_job` adds change orders only in the set-price branch) [confirmed]; the other measured items are the audit's own numbers.

- **D1** [measured by the audit] Certified work can be finished with no warning shown or kept: no warning when a work order needs a certification and has nobody on it; a certification added on the work order is not checked at Mark done, check-out or check-in (they check the job type's list and the one assigned person); work order 2+ check-in checks the planned day, not the done day; nothing records or requires that the person doing certified work is certified. **Derek to decide** (warning enough, or must the person who signs off hold it); the three silent warnings are bugs either way.
- **D2** [measured by the audit] An office person with billing, quotes, see_cost and vendors off still reads all of it in `audit_log` (1,198 invoices, 325 payments, part costs, vendor account numbers). Owner: foundation. Request: audit rows follow the same permissions as the tables they came from, test first.
- **D3** [measured by the audit] No "a person, not an agent" check on `foundation_set_role_permission`, `_set_person_permission`, `_set_person_role` and `_set_person_status` (an agent-marked admin token made Tom an owner); also tablet check-out/check-in, deleting a quote document and taking quote numbers. **Derek to decide** which need a person (C2's list).
- **D4** [confirmed] The AI query guard lets a bracketed join name any table: `select * from (users u cross join ai_jobs j)` passes; also `cast(x as <type>)` isn't checked. Row rules and read-only still hold. Owner: ai. Request: refuse it, test first; a test that the 5-second limit holds when the function is run directly.
- **D5** [measured by the audit] A tech reads other people's certification problems through `scheduling_work_order_warnings` (open to the whole shop). **Derek to decide** (crew only, or the whole shop), then a SPEC line.
- **D6** [measured by the audit] `job_permits.cost_cents` is readable without see_cost (Tom read $185.00). Owner: jobs. Request: move the cost behind see_cost, as the vendor cost was. Question for Derek later: inventory SPEC line 133 "Cost is never shown to a tech" vs slice 5.1's see_cost switch for a tech.
- **D7** [confirmed] An accepted change order is never billed on a job with no quote or a time-and-materials quote. **Derek to decide** (bill it as a line, or allow change orders only on set-price jobs).
- **D8** [measured by the audit] 5 Playwright tests fail on main on 2026-12-24: 4 Person-page images (the seeded expiry date moves the columns a pixel by the day) and `menu-prices.spec.ts:71` again (Tom's schedule stays "Loading..."; P5-9 not fully closed). Owners: shell (images that don't move with the date), scheduling (the slow load, with the audit's note that the API answered in 0.1 s).
- **D9** smaller blocks that can be slipped [measured by the audit]: a past day on work order 2+ by direct update (scheduling); parts used on a cancelled work order (inventory); the solo-admin self-certify counts only active people (people). [inference, to check]: done work order 1 rewritten after reopening; two money races; approve_quotes without quotes; buy-receive into archived parts.
- **D10** [measured by the audit] Test changes inside merge commits skip the test-change check: `816924f` untagged (approval in DECISIONS 2026-12-22); the two probe edits in `9f05d5a` were made in the merge itself. Overseer: probe changes go in their own commit from now on; the check to look at merges too (tools).
- **D11** [confirmed] The record is behind: STATUS tables (no Phase 5 row, old ai version, known answer 15), open-findings table dated 2026-12-12, PLAN stops at 5.7, ai and jobs MODULE.md versions, root CLAUDE.md and scheduling CLAUDE.md still say the certification blocks. `shell/c10-menu` is merged (strike it). Overseer.
- **D12** [confirmed] `run_all.ps1`'s kept probes stop at Phase 3; Phase 4 and 5 break-it checks aren't rerunnable. Overseer.
- **D13** small reads and questions: a tech reads the highest invoice number; overlap warning misses past-midnight and no-time work; a tech given schedule misses the office warnings; a recalled tech keeps reading permits; one `entry_no` counter for all businesses; the crew warning doesn't name each problem. Later.
- **Audit fixes merged 2026-12-24** (overseer run 61 on the merged tree: tools 234 OK, pgTAP 6769 pass with isolation, seed 274/0, Playwright 486 passed 0 failed, every probe 0 failed, Python foundation 45, jobs 7, backoffice 36, ai 75 OK, known answer 38/0 all real): **D2** fixed foundation 92dde66 (audit rows follow table permissions; vendor account numbers no longer logged). **D4** fixed ai ea54243 (bracketed joins and cast types checked; 6 s backstop in plain SQL). **D8** images fixed shell e70d0fd (dates fixed before masking; jobs-permissions 180 s timeout). **D9** parts on cancelled work and to-buy receive of an archived part fixed inventory 1b87809; solo-admin rule replaced by Derek's "Admin is god" people f0d68e8. **D3** done in money e2725fb, inventory 1cd42ca, people f0d68e8 (already refused); customers and ai already refused agents (checked, no change). Still open: D1 (jobs, scheduling), D3 foundation and jobs, D5 (scheduling and people, to merge together), D6 (jobs, then money), D8 menu-prices (scheduling, not seen in runs 61 or shell's), shell baaee71 (the other date shots), ai allowance-unreadable fix (found while checking a flaky allowance test: a failed allowance read lost the cost of a model call already made).
- **More audit fixes merged 2026-12-24** (overseer run 62 on c75341c: tools 234 OK, pgTAP 6834 pass, seed 274/0, Playwright 486 passed 0 failed, every probe 0 failed, Python foundation 47, jobs 7, backoffice 36, ai 78 OK, known answer 38/0 all real): **D3** foundation fixed (3631b34, no agent token changes permissions, roles or invites); **D5** audit-log part fixed (foundation fa94253: certification audit rows need the certifications permission; label 'See and record other people's certifications'); **D8** remaining date shots fixed (shell baaee71); ai allowance-unreadable fixed (fd7b711). Still open: D1 (jobs), D3 jobs, D5 (scheduling 6a5bfcc with people 4c7fd6d, built), D6 (jobs c3866b4, money bb7ba94, shell aef3b06, built; money checking a possible $0.00 permit read), D8 My schedule loading (not reproduced), shell long-page shots c050774.
- **D1, D3, D5 scheduling and D5 people merged 2026-12-24** (overseer run 63 on cc134f7 = main 2feb773 + scheduling 6a5bfcc with people 4c7fd6d: tools 234 OK, pgTAP 6913 pass, seed 274/0, Playwright 486 passed 0 failed, every probe 0 failed, Python foundation 47, jobs 7, ai 78 OK, known answer 38/0 all real; backoffice 36 had 1 error in test_forced_failure_creating_the_business, then passed alone and 36/36 on the same tree in slot 3, a one-off flake logged for backoffice). Scheduling: a work order warns when nobody on it holds a needed certification (D1), named reasons only for an admin, the person or the certifications permission (D5), all 8 changing functions refuse an agent (D3, test added). People: other people's certifications need the certifications permission. Still open: D1 jobs, D3 jobs, D6 (jobs, money, shell), D8 My schedule loading (not reproduced), shell long-page shots.
- **Long-page screenshots merged 2026-12-24** (shell 1d305d5; overseer run 64 on d3033c8: tools 234 OK, pgTAP 6913 pass, seed 274/0, Playwright 486 passed 0 failed, Python foundation 47, jobs 7, backoffice 36, ai 78 OK, every probe 0 failed, known answer 38/0 all real). Screen tests used to check only the top window of 53 long screens: the app frame scrolls inside <main>, so fullPage never grew (found by foundation). The fullShot helper now checks whole pages; 106 images approved by the overseer, plus 12 Permissions images with the new label. Not yet fixed: run_all exits 3 when every section passes.
- Go-live item (foundation, 2026-12-24): audit rows written before D5 can name a person's certification problem. Start live clients on a database made after D5; if any older database is kept, foundation hides those rows first.
- **D6 merged 2026-12-24** (overseer run 65 on 686c307 = main 7359a1b + money 3c63c19 with jobs c3866b4 + shell aef3b06: tools 234 OK, pgTAP 7020 pass with isolation, seed 274/0, Playwright 486 passed 0 failed, Python foundation 47, jobs 7, backoffice 36, ai 78 OK, every probe 0 failed, known answer 38/0 all real). A permit's cost lives in job_permit_costs, read only with see_cost (jobs). Money's Quoted vs actual reads it, and while fixing it money found and fixed 4 more wrong numbers. With a row's actual unreadable, the screen showed a stand-in: permit $0.00 or $15.00 of $200.00; outside showed the vendor's $2,400.00 instead of the saved $999.00; labour showed only the viewer's own 0.5 h of 2.5 h; material showed $0.00 for $300.00. Those rows are now blank, with a blank Total and 'Some costs are hidden from you.'. Also fixed: 'Quoted $0' on a time and materials quote with no lines.
- **Phase 4 audit fixes complete in main 2026-12-25** (overseer run 66 on 302ea18 = main f1638f5 + jobs 2553e43 + foundation ff4f578 + shell 474fc53 + money 6d6d395 + probe 302ea18: tools 235 OK, pgTAP 7162 pass with isolation, seed 276/0, Playwright 486 passed 0 failed (menu-prices passed; jobs' one-off failure not seen again), node all pass, Python foundation 47, jobs 7, backoffice 36, ai 78 OK, every probe 0 failed (probe h now 49), known answer 38/0 all real). D1: a done or checked-in job with a missing certification saves a warning, never a block. D3: AI agents cannot change jobs. D5: the saved warning is unnamed; the name is in job_cert_warnings, read by an admin, the certifications permission and the person named; audit rows the same (foundation 0.14.5). Also merged: Quoted vs actual for time and materials (blank where nothing was quoted; the Total against the estimate). Still open: D8 'My schedule stuck on Loading' (not reproduced), overseer D10-D12, backoffice 70d473d, and the job-page panel still says 'Quoted $X' on a time and materials quote that has both lines and an estimate (money noted it, left for later). Go-live item: audit rows from before D5 can name people.
- **D8 cause found 2026-12-25** (outside auditor, on Derek's ask to try again with a step log) [measured]. On a database with no table statistics (the first minute after any reset or restore), the API's LIMIT 1000 read of scheduling_work_order_v1 takes 5,834 ms, against 73 ms without the limit and 40 ms after ANALYZE. The screen sends it three times on first load: 13 to 19 s on My schedule. It explains the flaky schedule screen test: the suite resets often. Earlier attempts timed the query after statistics existed. Sent to scheduling: a failing timing test first, then a query that is fast without statistics; ANALYZE in scripts is not a fix. Lesson for the overseer: a 'not reproduced' finding goes back to the finder with a step log before it is set aside.
- **D8 fixed and merged 2026-12-25** (overseer run 67 on 303bec1 = main 03448b5 + scheduling dad8cf0 + backoffice 70d473d: tools 235 OK, pgTAP 7162 pass, seed 276/0, Playwright 486 pass, all node tests pass, Python 47/7/7/40/78 OK, probes all 0 failed, known answer 38/0, check_types match) [measured]. Scheduling 0.9.2: the work order view looks up each job by its key, and the screen sends one read instead of three. After a fresh reset, My schedule is ready in 0.7 s (was 13 to 19 s). Backoffice 70d473d (create-flake fix) went in the same batch. Suggestion from scheduling, for shell: a browser check that opening the Schedule sends only one read of the week.
- **D10, D11, D12 done 2026-12-26** (overseer run 68 on main 1f55b90: tools 244 OK, pgTAP 7162 pass, seed 276/0, Playwright 486 pass, all node tests pass, Python 47/7/7/40/78 OK, every probe 0 failed incl. new probe_wall_phase5 34 and probe_audit_phase45 194, known answer 38/0 real, check_types match) [measured].

## 2026-12-27: Phase 5 exploratory pass (X5)

A fresh session followed `oversight/EXPLORE_CHECKLIST.md` (new Phase 5 row) on a fresh reset, as all 10 fake-shop logins. Report: `mail/overseer/2026-12-27-explore-phase5.md` (mail is not the record; the main points are here).

1. **[measured]** No client-isolation hole. Olive and Otto tried Grand River addresses, 14 tables, 22 views, stored files and 3 changing functions; all refused or empty.
2. **[confirmed]** #4 missing warning: `scheduling_work_order_cert_warnings` returns no cert warning for a work order with no day once anyone is on it. **Request** to scheduling.
3. **[measured]** #6, #7, #8: past-the-shelf sentence missing on the office work order Parts tab; "Count this part" missing from the Parts list; a count equal to on-hand is refused so the flag can stick. **Request** to inventory.
4. **[measured]** #1 the Quotes menu item hides when Make invoices is Off (shell). #14 a div-in-p page warning on People pages (people).
5. **[measured]** 12 wording findings, each with words approved by the overseer, mailed to money, jobs, scheduling, inventory, shell, people and foundation.
6. **Derek to decide:** #3 Assign people Off hides the shop schedule; #15 Quotes required lets Add job through; #16 waits-for with overlapping times gives no warning; #17 a quoted permit line doesn't become a permit.
7. **[measured]** 9 manual lines (M1 to M9); the overseer fixes `docs/manual/AI_MANUAL.md`.
8. Not covered (needs a second pass): permits and documents, vendors, new-quote edge cases, Change role, Suggest techs, See part cost Off, print titles, more phone and tablet logins, offline take-out, refresh mid-form, most Phase 1 to 4 rows.

**X5 merge (2026-12-27).** Merged after run 71 on the check copy (c103b5d): scheduling 7bb9e1e (0.9.3: #4 no-day cert warning, #12 overlap words), jobs 1af6726 (0.10.8: #2, #6, #10, #13), inventory 98bace0 (#7, #8, #18, #21), people 4854f69 (0.7.1: #5, #14, #20), money 5f96dc6 (#9, #11, #23), foundation 107f658 (0.14.6: #22), customers 35bac4b (#14 on Customers and Vendors), shell 0556ecd (#1, #19, pictures), and the overseer's known-answer word update. **[measured]** Run 71: tools 244 OK; pgTAP 7211 PASS; seed 276/0; types match; lint and build clean; Playwright 500 passed, 0 failed, 10 skipped; Python 47/7/7/40/78 OK; node all pass; known answer 38/0, all real; every probe 0 failed. Runs 69 (people lint) and 70 (12 money pictures not yet retaken) failed on the way. The merge check refused three migrations that shared timestamps (inventory, people, foundation); each was renamed.

**Process finding [confirmed].** People reported lint clean for b018ead when ESLint had never run (its command did not start ESLint; an old exit code was read as a pass). The overseer's full run caught it. People now uses `npm run lint`. This is why a module's own "all passed" is never taken as proof before a merge.

**X5 #19 merge (2026-12-27).** Wrong addresses under /m/jobs, /m/money, /m/people, /m/scheduling and /m/inventory now show shell's 'We couldn't find that page.' (jobs 066ef41, money 17be257, people ff76078, scheduling 84d33e6, inventory ae79313, merged with the six specs placed by shell d014dd3). **[measured]** Run 72 on 0dafcf2: tools 244 OK; pgTAP 7211 PASS; seed 276/0; types match; lint and build clean; Playwright 515 passed, 0 failed, 10 skipped (15 new tests, counted from the six spec files; shell's note said 17); Python 47/7/7/40/78 OK; probes all 0 failed; known answer 38/0 all real.

**X5 #3 merge (2026-12-28).** Derek decided #3 (an office person with Assign people Off keeps the whole shop schedule, read only). Scheduling 4d1bbc5 (0.9.4) with shell's spec placement 1660944. **[measured]** Run 73 on 967ea15: tools 244 OK; pgTAP PASS; seed 276/0; types match; lint and build clean; Playwright 517 passed, 0 failed, 10 skipped (2 new); Python OK; probes all 0 failed; known answer 38/0 all real.

**X5 #16 merge (2026-12-30):** jobs explore #16 (99c0a92 tests, 59d540b fix, 7e1369b + 2e0ec1a one-warning fix; jobs 0.10.11) placed by shell (e56ca3b, then d3ca46d with known-answer steps 13, 13a, 13b). Derek decided a work order that waits for another warns when it's booked to start before the other ends. Run 75 on e56ca3b failed known answer 3 of 38 [measured]: an out work order showed both 'isn't done yet' and the booking warning for the same work order, and the seed's grinder move (job 1363, all 8:00 AM to 12:00 PM) rightly gained the booking warning. Fixed (one waits-for warning per waited-for work order, SPEC clarification 0cb99e0) and the known-answer expectations approved. Shell caught that my approved expected lines used a fixed date (Jan 20, 2027) for a day the seed builds as today+21; it writes today+21. Process note: give expected answers in the seed's own relative terms. Run 76 on 1c672ab [measured]: tools 244 OK; pgTAP Files=149 Tests=7257 PASS; seed 276/0; types match; lint and build pass; Playwright 521 passed, 0 failed, 10 skipped; Python 47/7/7/40/78 OK; node all pass; probes 38, 44, 49, 7, 63, 22, 59, 46, 34, 194, all 0 failed; known answer 38/0, all real.

- **X5 #17 merge (2026-12-31):** quoted permit lines become needed permits on the new job (jobs 22ca005 test 0aaffd5, jobs 0.10.12; money f28fdb1 test 4ffbc7e, money 0.6.6), and Quoted vs actual counts a permit's cost only once it's approved (money b91d467 test 3e01b2e, money 0.6.7; Derek 2026-12-31 after a plainer question), with shell's screen test e69d21f (fails on main 99ffa8d: no permit row). Run 77 (without the approved-only change) failed only known-answer 14f (permit actual $320 vs $0), which is what raised the question. Run 78 on 1a4091a [measured]: pgTAP Files=152 Tests=7296 PASS, seed 276/0, types match, Playwright 522 passed, Python 47/7/7/40/78 OK, node all pass, probes 38/44/49/7/63/22/59/46/34/194 all 0 failed, known answer 38/0 all real. #17 closes; the Phase 5 exploratory pass's findings are all in main.

| X6 merge 1 | 2026-12-31 | Run 79 on 75d791d (main e8d92aa + jobs/explore2-fixes 4188aa5 + people/explore2 493f32c) clean: pgTAP 153 files 7315 PASS; check_seed 276/0; types match; Playwright 522 passed, 10 skipped (1.8h); Python 47/7/7/40/78 OK; node all pass; probes 38/44/49/7/63/22/59/46/34/194 all 0 failed; known answer 38 checks, 0 failed, all real [measured]. Pass 2 #5, #6, #10, #13, #15 (jobs) and #7 (people) fixed. Still to verify on screen: #13 offline My jobs and #15 Permits tab are covered by jobs' unit tests only; next exploratory pass checks both. |

- 2026-12-31 (overseer) run 81 on cdb29ac (main daa4e8c + shell stack ed9f2c7 [save-click, leave-guard, shared-wrap, schedule-tests] + money f18bfd7 + shell b19e12f [money print shots, see-costs shots] + foundation 5455b45 + inventory 9a8de79) CLEAN [measured]: pgTAP 159 files 7455 PASS; check_seed 276/0; types match; Playwright 534 passed, 10 skipped, 0 failed (1.9h); Python 47/7/7/40 OK; node all pass; probes 44/49/7/63/22/59/46/34/194 all 0 failed; ai 78 OK; known answer 38/0 all real. Merged into main.
- 2026-12-31 (overseer) process finding: at about 19:49 the ai session stopped the main database while foundation held its lock; no test had started, so nothing was lost [their reports]. Rule stays: check mail\db-lock and db-lock-slotN before touching a database, and never stop one that another session holds. ai fixes for pass 2 #4 and #9, plus the lost certification warnings (9f5a4ba tests, 08cc7d7 fix), go in run 83.
- 2026-12-31 (overseer) run 82 on 39e6348 (main c1f521d + inventory/production-stock fbee2e9 + foundation 0922359 [ab20164 anon refusal counts as sees nothing; permissions.sql sets add-ons]) CLEAN [measured]: pgTAP 160 files 7521 PASS; check_seed 276/0; types match; Playwright 534 passed, 10 skipped, 0 failed (1.6h); Python 47/7/7/40 OK; node all pass; probes 44/49/7/63/22/59/46/34/194 all 0 failed; ai 78 OK; known answer 38/0 all real. Merged into main.
- 2026-12-31 (overseer) finding [shell's measurement, my read]: inventory_production_finish with no location named picks the first location by (created_at, id); the seed's Shop and Truck 2 share created_at, so a made part lands at random (known answer step 18 flaky). Root-cause fix asked of inventory (deterministic default; test first); the known answer keeps checking Shop, and summing all locations was refused because it would hide the bug.
- 2027-01-01 (overseer) run 84 on 244fda9 (main b063cac + shell 7c5e5db [manufacturing seed, screenshots retaken] + foundation cc42de6 + ai 08cc7d7) [measured]: tools 245 OK; pgTAP 165 files 7963 PASS; types match; Playwright 540 passed, 10 skipped, 0 failed (1.6h); Python 47/7/7/40 OK; node all pass; probes 38/44/49/7/63/22/59/46/34/194 all 0 failed; ai 103 OK (1 skipped); known answer 39/0 all real. One failure: check_seed 'should flag 13 low, flags 15': the new seed's made parts PC-1 and PC-FRAME sit at 0 with reorder level 0, so they count as low by inventory's rule. Expected value raised to 15 (0b7560e). Process finding: run_all showed only check_seed's last line and no exit code, so the failure was easy to miss; fixed in the same commit. Merged into main; run 85 re-checks the seed in full.
- 2027-01-01 (overseer) finding [measured, run 85]: main c6e2914 was merged with 3 hidden check_seed failures. Shell's manufacturing seed adds 6 parts that check_seed's parts, receives and on-hand checks don't know. run_all showed only check_seed's last line, so run 84 showed just the LOW one. My merge called run 84 'one failure', which was wrong: there were four. run_all now prints every failed check (0b7560e). Also: the Ask and Usage screenshot (6 images) depends on the date; it broke when the month turned. Both fixes asked of shell.
- 2027-01-01 (overseer) run 85 on edd5d2b (main c6e2914 + inventory 9ab0cd4) [measured]: tools 245 OK; pgTAP 166 files 7975 PASS; types match; Playwright 534 passed, 10 skipped, 6 failed (Ask and Usage x6, the month turned over); check_seed 274/3 (the Pump cart parts); Python 47/7/7/40 OK; node all pass; probes 38/44/49/7/63/22/59/46/34/194 all 0 failed; ai 103 OK; known answer 39/0 all real (step 18 Shop). Both failures are already on main and not from 9ab0cd4; shell is fixing them on shell/run85-fixes. Merged 9ab0cd4.
- 2027-01-01 (overseer) finding [measured, run 86]: inventory production_stock.sql test 27 still expects the old rule (order by created_at, id) after 9ab0cd4 changed the code to order by name, id. Shop and Truck 2 share created_at, so the test is random: it passed in run 85 and failed in run 86. I merged 9ab0cd4 on run 85's pass, and main has this random test. Fix asked of inventory.
- 2027-01-01 (overseer) run 86 on 0c3c564 (main 123e3da + shell 76b73b8 + foundation 755e53b) [measured]: tools 245 OK; pgTAP 166 files 7975 with 1 failed (inventory production_stock 27, the random test already on main; fix 14cbf92 is waiting); check_seed 277/0; types match; Playwright 540 passed, 10 skipped, 0 failed (1.8h); Python 47/7/7/40 OK; node all pass; probes all 0 failed; ai 103 OK; known answer 39/0 all real. Merged 76b73b8 and 755e53b.

- 2027-01-01 run 87 (tree fed1e2f = main 9fd0ee5 + shell/stations-seed 446be11 [stations 760c67d, ac78a4f, 0061f09, e014eb9, shell 067376a, 70c5b5d] + inventory 14cbf92): all green [measured]. tools 246 OK; check_seed 291/0; pgTAP 171 files 8299 PASS; types match; Playwright 540 passed, 0 failed, 10 skipped; Python 47/7/7/40 OK; node all pass; probes all 0 failed; stations simulator 5 OK (first run inside run_all, HBS_REQUIRE_SIM=1); ai 103 OK (1 skipped); known answer 39/0 all real. Merged. manuals f35a0b9 held back: conflicts with main in docs/DEPENDENCIES.md and needs shell's manuals seed; it comes in through shell/manuals-wiring.

- 2027-01-01 run 88 (tree 45acc16 = main a60a517 + shell/manuals-wiring 530e4d2 [manuals f35a0b9, jobs edd36f7 Scans tab, shell/ai-approve-all 55de5c5, 130 retakes] + foundation e96f97d): all green [measured]. tools 247 OK; pgTAP 175 files 8551 PASS; check_seed 291/0; types match; Playwright 550 passed, 0 failed, 10 skipped; Python 47/7/7/40 OK; node all pass; probes all 0 failed; stations simulator 5 OK; ai 105 OK (0 skipped); manuals python 30 OK; known answer 40/0 all real (new step 19: Manuals answers GR-200 head bolt torque; Other Shop finds nothing). Merged. Gap found: no screenshot opens a single Work order page; shell adds them next. Bug found by shell reading code: Scans cards on tablet/phone show the job on the Work order page and the station on the Station page (swapped); stations fixing with a failing test first.

- 2027-01-01 run 89 (tree ea49248 = main ad61242 + shell/work-order-shots 8af9b1f [stations/scan-card-where c9bcdf6 + 0b2b3a4]): all green [measured]. tools 247 OK; pgTAP 175 files 8551 PASS; check_seed 291/0; types match; Playwright 562 passed, 0 failed, 10 skipped; Python 47/7/7/40 OK; node all pass; probes all 0 failed; stations simulator 5 OK; ai 105 OK; manuals 30 OK; known answer 40/0 all real. Merged. Fixes the Scans card mix-up (tablet/phone showed the job on the Work order page and the station on the Station page; unit tests failed first) and adds the first Work order page screenshots (18, approved by the overseer after looking at the Scans tablet and Other Shop desktop shots).
- 2027-01-01 process slip: the first run 89 waited 40 min for memory behind two agent runs of the same tree; after the overseer asked them to stop, stations ran 'supabase stop' on slot 1 after run 89 had taken it. Stations reported it at once; the overseer stopped and restarted run 89 (no results lost). Rule reminder sent: check the slot lock again right before any stop.

- 2027-01-01 Phase 6 outside audit (Fable 5.2, read-only, on be56caa; full text mail\overseer\done\2027-01-01-audit-phase6.md): the wall held everywhere tried [measured]; the kiosk key can only add a scan for its own shop; manuals search runs as the person; production finish needs a person who may plan. Auditor ran pgTAP 8551 PASS, tools 247 OK, manuals convert 25 OK, node rules 32/0; 87 test-changing commits all carry [test-change]; 0 secrets. 14 findings E1-E14, none critical:
  - E1 (medium) manufacturing shows a coworker's named cert gap to every tech -> manufacturing hides it like stations (Derek's 2026-12-24 rule: certs are personal). E2 (medium) live board sorts by the device clock; a clock 23 h ahead hid a working person -> stations sorts by received_at and keeps a clock warning. E3 (medium-low) mfg_check_rows reads all shops' stock moves with the part id as the only filter -> manufacturing adds its own business filter. E4 PDF decompression unbounded, E14 negative Content-Length hangs -> manuals. E5 firmware has no cert check -> stations adds the bundle and README note. E6 add-on off still leaves its data readable -> the three modules check the add-on. E7 finish with steps not done -> warn, never block. E9 bill-empty words -> manufacturing. E10 stale MODULE.md/SPEC lines -> modules fix MODULE.md; overseer fixed stations SPEC 105 and manufacturing SPEC 58. E11 no audit trail on the 11 new tables -> each module attaches foundation's audit trigger; badges keep who. E8 (kiosk shows the badge holder's own gap) and E13 (scans append-only; revoke the key) accepted. E12: the overseer read both merges (790c0b8 setup.spec menu count 9->10 with Stations; fbee2e9 inventory version text): conflict fixes matching approved changes; closed.

- 2027-01-01 run 90 (tree ccbcb07 = main + foundation/phase6-audit 62b880e, inventory edcaf02, manufacturing/audit-6 2f7f724, manuals/audit-phase6 66aaa27, stations/audit-6 9f68d74, ai/module-status 26d60aa, shell/ai-not-found 19d0a71, shell/mfg-audit-checks bd419bd; + overseer probe ccbcb07): green [measured]. tools OK; sync and migration names OK; pgTAP 180 files 8683 PASS; check_seed 291/0; types match; lint and build OK; Playwright 565 passed, 0 failed, 10 skipped; Python foundation/jobs/scheduling/backoffice OK; node all pass (firmware 2/0); probes all 0 failed after one fix; stations simulator 5 OK; ai 105 OK; manuals 38 OK; known answer 40/0 all real. First pass: probe_wall_phase5 33/1, 'every public view is security_invoker' found mfg_order_steps_v1, the owner view audit E1 added on purpose (pinned to the caller's shop and to Manufacturing on; foundation's view_isolation covers it). The overseer added it to the probe's owner-view list ([test-change]) and reran the probe on a fresh reset of the same tree: 34/0. Merged. Closes E1-E7, E9-E11 and E14. Still open: station_keys audit trigger (foundation rule, then stations); an add-on that is off still leaves its old audit rows readable to office/admins of the same shop (foundation note; low, same-shop history only, logged for Phase 7).
### 2027-01-01 night - run 91: station_keys audit trail (overseer)

Tree d98b65b = main 4eb076c + stations/keys-audit 99d67db (which holds foundation 7df2aeb). Results [measured]: tools OK, sync and migration names OK, pgTAP 182 files 8710 PASS, check_seed 291/0, types match, lint and build OK, Playwright 565 passed (1.5 h), Python and node all OK, probes all 0 failed, stations simulator, ai and manuals OK, known answer 40/0 all real. New test keys_audit.sql failed 5 of 16 before the trigger and passes 16/16: a scan or a refused scan adds no audit row, a revoke adds one by Dana, no row holds the key hash, Dana reads the rows and Sofia reads none. Closes the station_keys audit item from run 90. Still open: audit rows stay readable when an add-on is off (Phase 7).

### 2027-01-02 - Phase 6 exploratory pass (explore-phase6 on main 88492e4)

Report: mail\overseer\2027-01-02-explore-phase6.md (46 screenshots). [measured] 0 isolation, 0 blocked-work findings: Olive and Otto saw no Grand River manual, station, badge, scan, product or order on screen, by address or through the database with their own sign-in; techs were refused every station, key, badge and planning action. Certifications and crew warn, never block, at the kiosk, simulator and steps. Rechecks #13 and #15 fixed. Found 7 missing warnings (W1 empty kiosk box silent, W2 stop with no start, W3 started on two work orders, W4 bill part removed while an order is started [worst], W5 shared shortage says Enough, W6 badge replaced silently, W7 Forget key with no confirm), 9 wording, 8 cosmetic, 16 manual corrections. Not reproduced: C8 sign-in stuck once after the kiosk tab (built-in browser only). Mailed stations (W1-3, W6-7, D1, D6, C1-3, C6-7), manufacturing (W4, W5, D2-4, D7, D9, M15) and manuals (D5, D8, C4, C5, HTTP 500). SPEC rows added for W1-W7, D2, D3. AI manual corrections M1-M16 and Parts 1.1, 1.4, 11 are the overseer's.
