# apps/web

The app shell: menus, layout, login screen and routing for office, tablet (offline PWA) and
phone. React + TypeScript + Vite, shadcn/ui on Tailwind. Built to `/GUI_Standards.md`.

Module screens are NOT here: each module keeps them in `modules/<name>/ui/`, and the shell
imports them through a path alias (`@modules/<name>`). Shared components live in
`src/components/` (see `/GUI_Standards.md`).

## Two modes: hosted and self-hosted

The settings file (`.env.local`, gitignored; see `.env.example`) holds ONE of two pairs:

| Mode | Settings | Sign-in |
| --- | --- | --- |
| Hosted (our hosting) | `VITE_DIRECTORY_URL`, `VITE_DIRECTORY_KEY` | Asks `directory_lookup(email)` where the business lives, then signs in there |
| Self-hosted | `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY` | Straight to that one database; the directory is never called |

Both pairs, neither, half a pair, a bad address or a key that isn't the public key: `npm run dev`
and `npm run build` stop with a plain message (`src/lib/app-mode.ts`, run by `vite.config.ts`).
So a hosted build can never carry a database address.

**Hosted: how the app knows where you are.** It keeps no address of its own. Every address comes
from the directory, looked up by email: the typed email (Sign in, Forgot password), the email in
the saved session (every reload), or the email inside an invite or reset link's token (the link
carries no address). After a session appears, its email must match the email looked up, or it is
dropped. A business whose directory status isn't `active` stops at Sign in.

**Both modes, after sign-in:** `foundation_my_status()` picks the message when the row rules hide
everything: "This account is turned off. Ask your admin." or "This business's account is not
active. Contact HorseBenchSuite."

## Menu, Setup and module screens

- **The menu** is built after sign-in from `foundation_my_modules()` (`src/components/app/menu.ts`):
  Home, Setup (admins), then one item per row the database marks `in_menu`, with its name and
  order (Menu per person, Derek 2026-12-10). The database decides `in_menu`: Money follows the
  'billing' permission (slice 5.1, foundation dc9718b, DECISIONS 2026-12-19: a tech switched on
  for billing gets Money, an office person switched off doesn't), the admin's choices for that
  person, modules that are off or not built yet (Reports), and foundation, which never gets an
  item. There is no fixed module list in the app and one role rule: a person saved on this device
  before Menu per person has no `in_menu`, and opened offline a tech's menu still leaves out Money
  (audit C10, Derek 2026-12-17; that old copy can't tell an unbuilt module, which shows there
  until the next connection re-reads the list). Kept on purpose after slice 5.1 (overseer
  2026-12-19): it can only hide Money, never show it, so a tech switched on for billing goes
  without Money offline on such an old copy until the next connection. The menu is tidiness, not a lock: every module that's on, except
  foundation, still has its `/m/<code>` page and routes (`pageModules`, `WhenOn`), so a hidden
  module opens from a link. Business details is reached from Setup. Until a module has screens,
  its page says it isn't built yet. A module whose list lives elsewhere is named in
  `MODULE_HOMES` in `App.tsx` (customers: `/customers`): it changes only where the item goes,
  never which items show. On touch the bottom bar shows 4 items and "More".
- **Items under a module** (`under` in `buildMenu`): Money -> Quotes, Parts -> To buy, right after
  their module's item. Quotes follows `quotes`, not Money's 'billing' (explore phase 5 #1, overseer
  2026-12-27): with Money hidden from someone (Make invoices off) but Money on for the business,
  Quotes still shows in Money's place (`alone`). To buy still goes with Parts.
- **Wrong addresses** (explore phase 5 #19, words approved 2026-12-27): signed in, an address the
  app doesn't know shows "We couldn't find that page." with a link Home
  (`src/components/app/NotFound.tsx`), and the address stays as typed. `/settings` for someone with
  no Settings links says "Only an admin can change settings." with a link Home. Still sent Home
  without a message: `/m/<code>` for a module that's off or unknown, and the Vendors addresses
  without `vendors`. Each module's own fallback under `/m/<code>/...` is that module's route
  (shell asked each one by mail, 2026-12-27, to use `NotFound`).
- **Where you are:** an item stays marked on every page under its address (`/m/people/person/x`
  is People, `/customers/x` is Customers, `/setup/business-details` is Setup); Home only on `/`.
- **Setup** (`/setup`, admins) lists `foundation_setup_overview()`: each step's status, what's
  missing, and "Start" (or "Change" once done) only when the steps before it are done.
- **Module screens** come from `modules/<name>/ui/` through `@modules/<name>/ui`: foundation's
  Business details at `/setup/business-details`; people's screens under `/m/people/*` and jobs' under
  `/m/jobs/*` (their own routes); customers' 11 routes (`/customers`, `/sites/...`, `/equipment/...`). Signed in only,
  and only while the module is on (otherwise Home). Each screen limits itself by role; the
  database is the real lock. Because those folders have no `node_modules`
  above them, `vite.config.ts` (`resolve.dedupe`) and `tsconfig.app.json` (`paths`) point their
  packages at this folder, and `src/styles/index.css` (`@source`) scans them for classes. A module
  screen that needs another package adds it to both lists.
- Every signed-in route needs a signed-in person: signed out, every address goes to Sign in.
- **Shared layout pieces** (`src/components/app/`, each with stories): `ListPage` (with a
  `search` slot for `SearchRow`), `DetailPage` (title, badge, tabs, facts panel; first card on
  touch), `ConfirmDialog` (asks before deleting, names the thing), `StatusBadge` (`done`, `todo`,
  `danger` for "Expired", `neutral` for "Archived"), `ChoiceFields`, `FormPage`, `ErrorBox`.
  **The page's buttons** (main button last) go through `PageActions`: beside the title on desktop;
  on touch, in the bottom area above the menu, bottom right in thumb reach (bottom left when
  left-handed, `hbs.hand`) (§6). FormPage, ListPage and DetailPage all use it.

## The offline app (slice (j), jobs Phase 2 "The tablet")

- **Installs and opens with no signal.** `public/manifest.webmanifest` + `public/icon.svg` make it
  installable; `public/sw.js` keeps the app's own files (same origin only; nothing from the
  database, directory or storage) network-first, and every page address falls back to the saved
  `/` with no signal. `src/lib/offline/install.ts` registers it and hands it the files the first
  page already loaded, so one online visit is enough. A browser that refuses service workers (the
  Claude app's built-in browser does) logs "An unknown error occurred when fetching the script."
  itself; the app catches the refusal and works online as usual (X8; `sw-console.spec.ts` proves
  Chromium logs nothing).
- **Signed in with no signal.** `session.tsx` saves the person, business, role, modules and setup
  steps after each online sign-in (`hbs.offline-me`). Starting when the server can't be reached
  (no signal, or a device that says "online" on Wi-Fi with no internet: exploratory pass E4), and
  the session saved here is that same person's: the app opens signed in with
  `state.offline === true`. Nobody saved here: Sign in, "We can't reach the server", code
  SIGNIN-NETWORK. When the signal comes back it connects again from scratch (hosted: a fresh
  directory lookup); a device that said "online" all along is tried again every 20 s. A server
  that takes the request but never answers opens the saved copy after 6 s (`SLOW_START_MS`, X7);
  a late answer still switches to online. A real refusal or sign-out forgets the saved copy.
- **The menu offline.** While the device is offline or the app opened offline, Jobs opens My jobs
  (`/m/jobs/tablet`), since the office list needs the server (E5).
- **The offline store** (`src/lib/offline/`, `@/lib/offline`; shape agreed with jobs by mail
  2026-12-07): `useOffline()` (online, jobs, unsynced, syncing, lastSync), `takeOut`, `addTime`,
  `addNote`, `addPhoto` (shrunk to 2000 px long side, JPEG), `photoUrl`, `finish`, `syncNow`,
  `isPhone`, `deviceId`. `online` (and `useOnline()`) means the browser says online **and** the
  app is connected to the database, so screens reload when the connection comes back (X7). Kept in IndexedDB `hbs-offline` (jobs, photos, answers). Every item id is
  made on the device. Sync: photos to `job-photos` (`<client_id>/<job_id>/<id>.jpg`, "already
  exists" counts as uploaded), then `jobs_check_in`; the answer is saved and the local copies
  deleted in one IndexedDB write, never before. A refusal keeps everything. Recalls are read from
  jobs' `jobs_my_checkout_state_v1` at the start of each sync; work typed on a recalled job is then
  sent by itself, dated today on the device, and lands as needs review (X4: it used to sit "not
  synced" for ever and block sign-out). It syncs on app open, when the signal comes back, after
  Finish, and every 30 s while anything waits; one sync at a time across tabs (Web Locks).
- **Work orders on the tablet** (slice 5.3, Derek approved 2026-12-20): `takeOutWorkOrder(id)`
  takes one work order out (`jobs_check_out_work_order`; only its supervisor can, and jobs' refusal
  comes back word for word). It is kept by its check-out like a job, so time, parts, notes, photos,
  finish and sync work the same; two work orders of one job can be out on two tablets. The packet
  adds `work_order_id`, `work_order_number`, `work_order_title`, `work_order_notes`, `crew` (names
  only), `time_per_person` and `warnings`. `addTime(id, minutes, workOn, userId)`: `userId` is who
  the time is for (none = the supervisor; with "Time per person" off, send one line with none).
  Someone not on the work order isn't refused here: jobs saves it as needs review. Recalls of a
  work order are read from `jobs_my_work_order_checkout_state_v1`. `takeOut(jobId)` is unchanged
  (work order 1).
- **Sign-out is refused** while a job is still on the tablet or holds unanswered work
  (`signOutRefusal`, E13): a job still out: "1 job is still out on this tablet. Finish it in My
  jobs first."; finished work with no signal: "1 job isn't synced yet. Connect to the internet
  first."; finished work while online: "1 job isn't synced yet. Open My jobs to check it." (plurals
  and the E13 sentences are new wording, for Derek).
- The field screens themselves are jobs' (`/m/jobs/tablet`, inside `JobsRoutes`).

## Run it (local stack only)

From the repo root, once: `npm install` (pins the Supabase CLI), `npx supabase start`, copy
`.env.example` to `.env` and set `HBS_TEST_PASSWORD`. Then:

```
npx supabase db reset                 # migrations + the fake test shop
python tools/set_test_passwords.py    # every .test person gets HBS_TEST_PASSWORD
python tools/set_local_directory.py   # hosted mode: directory rows (local public key, never in Git)
cd apps/web
npm install
npm run env:local                     # hosted settings (default); or: npm run env:local -- --self-hosted
npm run dev                           # http://127.0.0.1:3000
```

Sign in as any fake-shop person, e.g. `priya.raman@grandriver.test`, with `HBS_TEST_PASSWORD`.
Emails (reset links) arrive in the local mail catcher: http://127.0.0.1:54324.
## Checks

| Command | What |
| --- | --- |
| `npm run build` | Lint (including the raw-colour rule), type check, production build |
| `npm run lint` | ESLint + `hbs/no-raw-styles` (`eslint-rules/`) + `scripts/check-css.mjs` + `scripts/check-encoding.mjs` (no BOM or garbled text in `src/` or `modules/*/ui/`) |
| `npm run test:lint-rule` | Tests for the raw-colour rule and the encoding check |
| `npm run typecheck` | TypeScript only |
| `npm run storybook` / `npm run build-storybook` | Component catalog: every story in light and dark |
| `npm run test:screens` | Screenshot tests: 4 screens × desktop, tablet, phone × light, dark |
| `npm run test:e2e` | Sign in/out, reset via the mail catcher, isolation, Auth rules (hosted copy) |
| `npm run test:modes` | Hosted vs self-hosted sign-in, links, not-active messages, the settings check |
| `npm test` | All Playwright suites. Starts a hosted copy on 3000 and a self-hosted copy on 3001 (settings in `.env.d/`, gitignored); resets the database and writes the directory rows before and after |

Approved screenshots live in `tests/screens.spec.ts-snapshots/`. Update them only on purpose
(`npx playwright test --project=screens-desktop --update-snapshots`) and say so in the report.
New or changed images need Derek's OK first (through the overseer); install exactly the approved
files, byte for byte.

**Test slots.** To run several full test runs at once, `tools/run_all.ps1 -Slot auto` (or `-Slot 1`
to `3`) gives a run its own database copy and sets `SUPABASE_WORKDIR`, `HBS_WEB_PORT`,
`HBS_WEB_PORT_SELFHOSTED` and `HBS_MAILPIT_URL`. The tests read them in `tests/ports.ts`: slot N
puts the hosted copy on 3000 + 10×N, the self-hosted copy on 3001 + 10×N, and the mail catcher on
54324 + 1000×N. `npx supabase` (keys, reset, `env:local`) follows `SUPABASE_WORKDIR` by itself.
With none of them set, everything is as above. People running the app never need these.

**The AI service in tests (Ask, slice o).** Playwright also starts the AI service's test copy
(`scripts/run-ai-service.mjs`: `python -m hbs_ai.server --fake`, fixed questions, no AI key, local
database only) on 8787, or 8787 + 10×N on slot N (`HBS_AI_PORT` overrides it), and points both app
copies at it with `VITE_HBS_AI_URL`. Only the hosted copy may call it. To ask questions by hand,
run the real service (`modules/ai/service/README.md`); the app looks for it at `VITE_HBS_AI_URL`,
default `http://127.0.0.1:8787`.

**A test stops at its first failed image.** Some tests take two (Part, then its History tab;
Import parts, then the preview). When a change hits both, the second never gets compared until
the first matches, so it shows up a round later (2026-12-12: 74 images, then 4 more). Before
sending a set of changed images, put the new ones into a scratch copy of the snapshots, rerun
the screen tests, and add anything that still fails.

**Write files with Python, Node or the editor, not Windows PowerShell 5.1.** Its `Get-Content`
reads UTF-8 as Windows-1252 and `Set-Content -Encoding utf8` adds a BOM, which garbled
"Loading…" in 2026-12-10; `npm run lint` now catches it.

## Where things are

| Path | What |
| --- | --- |
| `src/styles/tokens.css` | Every colour and size (§3). Skins are blocks of values; Standard only so far |
| `src/styles/index.css` | Tailwind, limited to the tokens (its own palette and scales are cleared) |
| `src/components/ui/` | shadcn-style controls: Button, Input, Label |
| `src/components/app/` | AppFrame (top bar, side menu, bottom bar with More), menu, FormPage, NotFound (with HomeLink), ChoiceFields (pick-one list, tick box), ListPage (table or cards), StatusBadge, ErrorBox |
| `src/lib/` | Settings check (`app-mode.ts`), connection and directory lookup (`supabase.ts`), session, links, theme, touch detection |
| `src/pages/` | Sign in, Forgot password, Set password, Home, Setup list, module page, Settings |
| `tests/` | Playwright: screenshots and end to end |
