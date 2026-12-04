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
| `npm run lint` | ESLint + `hbs/no-raw-styles` (`eslint-rules/`) + `scripts/check-css.mjs` |
| `npm run test:lint-rule` | Tests for the raw-colour rule |
| `npm run typecheck` | TypeScript only |
| `npm run storybook` / `npm run build-storybook` | Component catalog: every story in light and dark |
| `npm run test:screens` | Screenshot tests: 4 screens × desktop, tablet, phone × light, dark |
| `npm run test:e2e` | Sign in/out, reset via the mail catcher, isolation, Auth rules (hosted copy) |
| `npm run test:modes` | Hosted vs self-hosted sign-in, links, not-active messages, the settings check |
| `npm test` | All Playwright suites. Starts a hosted copy on 3000 and a self-hosted copy on 3001 (settings in `.env.d/`, gitignored); resets the database and writes the directory rows before and after |

Approved screenshots live in `tests/screens.spec.ts-snapshots/`. Update them only on purpose
(`npx playwright test --project=screens-desktop --update-snapshots`) and say so in the report.

## Where things are

| Path | What |
| --- | --- |
| `src/styles/tokens.css` | Every colour and size (§3). Skins are blocks of values; Standard only so far |
| `src/styles/index.css` | Tailwind, limited to the tokens (its own palette and scales are cleared) |
| `src/components/ui/` | shadcn-style controls: Button, Input, Label |
| `src/components/app/` | AppFrame (top bar, side menu, bottom bar), FormPage, ErrorBox |
| `src/lib/` | Settings check (`app-mode.ts`), connection and directory lookup (`supabase.ts`), session, links, theme, touch detection |
| `src/pages/` | Sign in, Forgot password, Set password, Home |
| `tests/` | Playwright: screenshots and end to end |
