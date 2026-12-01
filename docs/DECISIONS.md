# DECISIONS.md

Dated list of choices and why. Add new ones at the bottom. Don't edit old ones; supersede them
with a new line that says what changed.

| Date | Decision | Why |
| --- | --- | --- |
| 2026-11-30 | Generic core for any small business; manufacturing and trades as add-ons | Core modules are the same everywhere; what differs is what's inside a job |
| 2026-11-30 | Supabase (Postgres) backend; one project per team client | Data ownership and isolation; exit kit is a plain database dump |
| 2026-11-30 | Solo clients share pod databases, 4 per project; same tables, `client_id` everywhere | ~$2.50 USD hosting per solo client; moving out is a row copy |
| 2026-11-30 | Add-only database changes; rows can be deleted | Older app versions keep working against newer databases |
| 2026-11-30 | Pricing: solo $25, 1–5 people $50, 6–10 people $75 (CAD) | Low entry price; add-ons carry growth |
| 2026-12-01 | Web-first: one TypeScript web app; Tauri desktop wrapper only if needed later | No installer for customers; no builds; one code base for office, tablet, phone |
| 2026-12-01 | Python for our own services and scripts | Fast to write; runs on our side |
| 2026-12-01 | GUI base: shadcn/ui on Tailwind, rules in `GUI_Standards.md` | Consistent screens, enforced by lint and screenshot tests |
| 2026-12-01 | One repo, 13 modules, one owner per table, module sessions limited to their own files | The Sidewalk pipeline drifted when rules relied on memory |
| 2026-12-01 | Commit messages need Why: and Tested:; MODULE.md updated with code | The commit is the detailed memory; the doc is the current picture |
| 2026-12-01 | Open core (proposed): core under FSL, hosting and add-ons paid | Free users test and spread the word; nobody can resell our hosting. Not final |
| 2026-12-01 | Modules are self-contained: everything a module owns lives in `modules/<name>/` (db, ui, service); `supabase/` holds generated copies made by `tools/sync_modules.py` | Derek: split modules felt messy. One folder per module is easier to follow, and the guard rule becomes simply "only your own folder" |
| 2026-12-01 | The session with no module is the overseer (`oversight/LEAD.md`): it tests, checks and reports, and never builds features | Someone has to check the modules against their docs and run every test; a session that also builds would be checking its own work |
| 2026-12-01 | Each module gets a `SPEC.md` (what to build and how it's tested) beside its `MODULE.md` (what is built now) | Mixing plans and current state in one file makes it unclear what really works; two files let the overseer compare them |
| 2026-12-01 | A session's module comes from a gitignored `.hbs-module` marker file at the root of its folder, then `OPS_MODULE`; neither means overseer. Each module later gets its own worktree folder (e.g. `E:\HBS-jobs`) | The Code tab opens a folder with no launcher script, so `OPS_MODULE` was never set and every session was unlimited |
| 2026-12-01 | Accounts are only approved: no public sign-up. We create each business and its owner gets an invite email. Paid sign-up (pay or card first) comes later in `backoffice` | Free open sign-up could cost real money (AI use, databases, storage, email) and attract bots; each client also needs its database set up. Testing is unaffected: it all runs locally |
| 2026-12-01 | The directory: a small list on our side, separate from client databases, of where each client lives (address, public key, plan, own or pod, app version, status). Every sign-in looks up the client there first. Built in Phase 0. No client business data and never an admin key | One place for sign-in, releases, billing and moving clients; built now so pods and moves need no app changes |
| 2026-12-01 | A record sent with another business's `client_id` is rejected with an error, never quietly fixed. A record with no `client_id` is filled in as normal | Quietly fixing it could file one business's work into another's without anyone knowing (e.g. offline work synced after someone from another business signs in on the same tablet). Rejected offline work stays on the device, flagged, never lost |
| 2026-12-01 | Fake shop invoices: 13% HST worked out on the invoice subtotal, rounded half up to the cent. The `money` module uses the same rule | One clear rule so the known-answer invoice total (54975 cents) can be checked exactly |
| 2026-12-01 | Every module owns its own setup (onboarding) step and a setup-done check; the app shell only puts them in order (`docs/CONTRACTS.md` §9) | Add-ons can set themselves up when bought; no module touches another's settings; features block with a plain message instead of running on guessed settings like 0% tax |
| 2026-12-01 | Modules are turned on per business, not installed. Every database has every module's tables; the app builds its menus from the modules turned on (`foundation_my_modules()`), and each module's functions refuse new work when it's off. Turning off deletes nothing | One app version for everyone; add-ons can be sold and switched on without installs or database differences; hiding screens alone wouldn't stop direct database calls |
| 2026-12-01 | Core modules (always on): foundation, customers, people, jobs, scheduling, money. Add-ons: inventory, reports, ai, manuals, stations, manufacturing, trade-specific quote builders | Every business takes a customer's call, does the work with someone at a set time, and gets paid; without money even a $25 solo client couldn't invoice. Add-ons are what only some trades need or what costs us to run (AI) |
| 2026-12-01 | The directory is owned by `backoffice` and written only by `backoffice_directory_write`, even locally. Creating a business is a backoffice Python script; inviting is the `invite-user` Edge Function; both call SQL helpers and are all or nothing | Invite emails need the Supabase Auth admin tools, which a database function can't use. One writer means moving the directory to its own project later changes nothing else |
