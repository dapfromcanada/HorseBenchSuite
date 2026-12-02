# apps/web

The app shell: menus, layout, login screen and routing for office, tablet (offline PWA) and
phone. React + TypeScript + Vite, shadcn/ui on Tailwind. Built to `/GUI_Standards.md`.

Module screens are NOT here: each module keeps them in `modules/<name>/ui/`, and the shell
imports them through a path alias (`@modules/<name>`). Shared components live in
`src/components/` (see `/GUI_Standards.md`).

## Run it (local stack only)

From the repo root, once: `npm install` (pins the Supabase CLI), `npx supabase start`, copy
`.env.example` to `.env` and set `HBS_TEST_PASSWORD`. Then:

```
npx supabase db reset                 # migrations + the fake test shop
python tools/set_test_passwords.py    # every .test person gets HBS_TEST_PASSWORD
cd apps/web
npm install
npm run env:local                     # writes .env.local: local API address + public anon key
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
| `npm run test:e2e` | Sign in/out, reset via the mail catcher, isolation, Auth rules |
| `npm test` | Both Playwright suites. Resets the local database before and after |

Approved screenshots live in `tests/screens.spec.ts-snapshots/`. Update them only on purpose
(`npx playwright test --project=screens-desktop --update-snapshots`) and say so in the report.

## Where things are

| Path | What |
| --- | --- |
| `src/styles/tokens.css` | Every colour and size (§3). Skins are blocks of values; Standard only so far |
| `src/styles/index.css` | Tailwind, limited to the tokens (its own palette and scales are cleared) |
| `src/components/ui/` | shadcn-style controls: Button, Input, Label |
| `src/components/app/` | AppFrame (top bar, side menu, bottom bar), FormPage, ErrorBox |
| `src/lib/` | Supabase client, session, theme (Match my computer / Light / Dark), touch detection |
| `src/pages/` | Sign in, Forgot password, Set password, Home |
| `tests/` | Playwright: screenshots and end to end |
