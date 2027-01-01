# MODULE: ai

**Version:** 0.5.0 · **Status:** built and on main: Ask (in the menu), Suggest techs (on the Schedule), Usage, and Ask the manuals (Phase 6, slice 6.1: the service part here, the search and the screen in manuals) ·
**Last verified against code:** the second exploratory pass's fixes, on `ai/explore2-fixes` (2026-12-31)
**Owner of:** `ai_settings`, `agent_log`, `ai_model_prices`, `ai_catalog` · **Depends on:** foundation

Keep this file short: two pages at most. It describes what the code does now, not plans.
Plans go in GitHub issues. Update it on every commit that changes this module.

## What it does, in one sentence

Holds each shop's monthly AI allowance, the log of every question asked (with its cost), what
each model costs, and the list of views the AI may query; checks a person may ask before any
model call. The service (`service/hbs_ai/`, Python) answers one question: checks the person,
asks the model for one query, checks it with the guard, runs it read-only as the person, words
the answer, and logs it with its cost. Registered as an add-on named "Ask", marked built (migration
`20261217190000_ai_built.sql`), so "Ask" is in the menu where AI is on and the person's menu shows it.

## Tables it owns

| Table | What one row is | Key columns |
| --- | --- | --- |
| `ai_settings` | One business's allowance (client data). Our side writes; app users read their own shop's row; no row = 0 | `client_id` (key), `monthly_allowance_cents` ≥ 0, `updated_at`; audited |
| `agent_log` | One question and what happened (client data). Our side adds; nobody changes or deletes; a tech reads only their own rows, office and admin all of their shop | `id`, `client_id`, `user_id`, `kind` ('question'; 'suggest': one press of Suggest techs, question 'Suggest techs', `row_count` = suggestions saved, `reason` = 'dropped N: why'), `question` (1–500, trimmed), `status`, `sql`, `row_count`, `answer`, `reason`, `model`, `input_tokens`, `output_tokens`, `cost_cents`, `month` (first of the business's month), `created_at` |
| `ai_model_prices` | What one model costs us (not client data; service_role reads, adds, changes; app roles nothing) | `model` (key), `input_cents_per_million`, `output_cents_per_million`. Row: `claude-opus-5-5` 400 / 2000 |
| `ai_private.query_tickets` | One checked query held for one person for one minute (schema `ai_private`: no API exposes it, no API role reads it) | `id`, `user_id`, `sql` (1-4000), `created_at`; rows over an hour old are deleted on the next hold |
| `ai_suggestions` | One proposed assignment (client data; office and admin read, techs nothing; our side adds; app users decide once through the functions; nobody deletes) | `id`, `client_id`, `agent_log_id` → `agent_log`, `kind` ('assign_tech'), `job_id` → `jobs`, `user_id` → `users`, `work_on`, `start_time` (not null), `expected_minutes` (the job type's usual minutes), `reason` (1-200), `status` ('proposed', 'approved', 'skipped', 'stale'), `decided_by`, `decided_at` (both set exactly when decided), `created_at` |
| `ai_catalog` | One view the AI may query (not client data; service_role reads; migrations write) | `view_name` (must end `_v1`), `description`, `columns` jsonb `[{name, meaning}]`. 16 views: business, people, certifications, customers, sites, equipment, open jobs, job types, jobs, check-outs, field work (notes), assignments, parts, parts on jobs, invoices |

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `foundation_current_client_id()`, `foundation_caller_is_office()`, `foundation_caller_is_admin()`, `foundation_module_is_on('ai')`, `foundation_client_today(client_id)`, `foundation_is_our_side()` | foundation | who is asking, the add-on, the business's month |
| `users` (inside ai's security definer functions and the log's insert check), `clients` (foreign key) | foundation | the person is active and in the business; names for usage |
| the 16 `*_v1` views in `ai_catalog` | foundation, people, customers, jobs, scheduling, inventory, money | the service's query reads them as the person (`ai_run_query`) |
| `manuals_search(q, max)` | manuals | `POST /manuals/ask`, with the person's token: their own business's best 8 pages (`manual_id`, `title`, `make`, `model`, `page`, `body`). Columns agreed in manuals' SPEC 2026-12-31 |
| `auth.uid()` | Supabase | whose held query this is |
| `jobs_job_v1`, `jobs_job_type_v1`, `customers_customer_v1`, `customers_site_v1`, `scheduling_assignment_v1`, `scheduling_who_can_do(job_id, day)` | jobs, customers, scheduling | `ai_suggest_context`, as the person: open jobs, usual minutes, place, booked times, who may do each job each day |
| `jobs`, `job_types`, `assignments` (directly, filtered on the business, inside `ai_pick_problem` and the suggest functions only), `scheduling_assign` (as the approving person), `foundation_caller_is_person()` | jobs, scheduling, foundation | re-checks when saving and approving; approving schedules through scheduling's own function |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `ai_check_ask()` | → `client_id`, `user_id`, `role`, `left_cents`; as the person | the AI service, before any model call |
| `ai_hold_query(user_id, sql)` | → a ticket (uuid); service_role only | the AI service, after the guard |
| `ai_run_query(ticket)` | → the rows as JSON (at most 201); a signed-in person, their own ticket under a minute old, read-only only (25006 otherwise), 5 s, security invoker | the AI service, with the person's token, as a GET |
| The service: `POST /ask` (`service/hbs_ai/server.py`) | header `Authorization: Bearer <the person's token>`, body `{"question"}` → `{status, message, sql, rows, log_id}` | the Ask page (slice o) |
| `ai_log_question(client_id, user_id, question, status, sql, row_count, answer, reason, model, input_tokens, output_tokens)` | → the row's id; cost from `ai_model_prices`, rounded up; service_role only | the AI service; the seed |
| `ai_my_usage()` | → `allowance_cents`, `used_cents`, `left_cents`, `resets_on`, `questions` (the shop's month) | the Ask page (slice o) |
| `ai_usage_by_person()` | → `user_id`, `full_name`, `questions`, `cost_cents` (admin only; others get no rows) | the Usage view (slice o) |
| `ai_setup_status()` | → `done`, `missing` | `foundation_setup_overview()` |
| `ai_suggest_context(days)` | → JSON: `work_day` (08:00-17:00, Monday to Friday), `days` (the next 1-10 work days after the shop's today), `jobs` (each open job not on the schedule: `job_id`, `number`, `job_type`, `customer`, `place`, `due_on`, `expected_minutes`, `days` [{`day`, `people` [{`user_id`, `name`}]}] from `scheduling_who_can_do`), `booked` ({`user_id`, `name`, `day`, `start_time`, `minutes`}); a person, office or admin, AI on; security invoker | the AI service (slice q) |
| `ai_save_suggestions(client_id, user_id, status, model, input_tokens, output_tokens, picks, service_dropped, service_reasons)` | → `agent_log_id`, `saved`, `dropped` (the service's drops plus its own); service_role only; `picks` [{`job_id`, `user_id`, `work_on`, `start_time`, `reason`}]; the last two optional (migration `20261217210100_ai_suggest_service.sql`, ai 0.3.1) | the AI service |
| The service: `POST /suggest` (`service/hbs_ai/suggest.py`) | header `Authorization: Bearer <the person's token>`, no body → `{status, message, agent_log_id, saved, dropped, open_jobs, no_one_free}`; message: "12 suggestions for 15 open jobs. 3 jobs have no certified person free in the next 10 work days." | the Suggest techs panel |
| The service: `POST /manuals/ask` (`service/hbs_ai/manuals.py`) | header `Authorization: Bearer <the person's token>`, body `{"question"}` → `{status, message, cites: [{manual_id, title, page}], log_id}`; `cites` empty unless answered | the Manuals page's Ask panel |
| `SuggestTechs` (`ui/SuggestTechs.tsx`) | React panel, prop `onChanged` | scheduling's Schedule list (requested, mail 2026-12-17) |
| `ai_approve_suggestion(id)` → `status`, `message`; `ai_skip_suggestion(id)`; `ai_approve_all(agent_log_id)` → `scheduled`, `stale` | a person with `ai_approve` (approve and approve all: also scheduling's `scheduling_caller_can_change()`) | the Schedule screen (slice q) |
| `ai_suggestion_v1` | `id`, `agent_log_id`, `job_id`, `job_number`, `job_type_name`, `user_id`, `person_name`, `work_on`, `start_time`, `expected_minutes`, `reason`, `status`, `decided_by`, `decided_by_name`, `decided_at`, `created_at` (security invoker; office and admin) | the Schedule screen (slice q) |
| `ai_question_v1` | `id`, `user_id`, `person_name`, `question`, `status`, `answer`, `reason`, `sql`, `row_count`, `cost_cents`, `month`, `created_at` (security invoker: own rows; office and admin all of the shop) | the Ask page history (slice o) |

## Rules it enforces

| Rule | Where (constraint, function, screen) | Test |
| --- | --- | --- |
| Signed in, active: "Sign in to your business first." | `ai_require_person` (in `ai_check_ask`, `ai_my_usage`, `ai_usage_by_person`) | `ai.sql` |
| AI is an add-on: "AI help isn't turned on for this business." | same | `ai.sql` (Other Shop) |
| Monthly allowance: "Your shop has used this month's AI allowance. It resets on <Month D>. Your admin can see the usage." (errcode 53400; at or over; the business's next month) | `ai_check_ask` | `ai.sql` |
| Never past the allowance, even with many at once: right before each model call the service holds its worst cost (every byte sent as a token, plus the reply's max_tokens, at the model's price); this month's spend plus all held must fit, else the same allowance words and the question or press is logged 'over_allowance'. The hold is dropped as the log row is written, under one lock per business, in the one service process. If the allowance or the price can't be read, the call doesn't go ahead: the question or press ends 'error' ("AI help isn't working right now. Try again later.") and its log row carries the tokens already used, so that spend counts | `service/hbs_ai/budget.py` (`CantCheck`) | `test_phase4_fixes.py` (18 at once, room for 3: exactly 3 answered, spend = the allowance), `test_allowance_unreadable.py`; `tests/probe_allowance.py` (many rounds, with pauses and failing reads) |
| Speed limit: at most 10 model uses a minute per person (questions and Suggest techs presses together); the next: "You're asking too fast. Wait a minute, then try again." (not in the SPEC; approved by Derek 2026-12-18); no model call, nothing logged | `service/hbs_ai/budget.py` | `test_phase4_fixes.py` |
| Money in answers is in dollars: columns ending `_cents` reach the model as `total` `,471.87`; the rows under "How I got this" stay as the query gave them | `service/hbs_ai/ask.py` (`money_as_dollars`) | `test_phase4_fixes.py` |
| Invoice money counts approved invoices only: a void invoice never counts, a draft isn't billed yet. The fake's "What is the total of all invoices?" adds `where status = 'approved'` and names its column `approved_invoices_total_cents`, so "How I got this" shows what counts; the real model is told the same in its query rules and in the catalog's words for `money_invoice_v1` (migration `20261219090100`, words only, version stays 0.3.1) | `service/hbs_ai/fake_questions.py`, `models.py` (QUERY_RULES), `ai_catalog` | `test_void_invoices.py` (one void and one draft added for Grand River) |
| Only real questions: "Type a question." / "Keep the question under 500 characters." | `agent_log_rules` trigger (and a check constraint) | `ai.sql` |
| The log can't be edited: "The AI log can't be changed." (update or delete by anyone, our side too; any app add, also from inside a security definer function: `foundation_request_is_app()`, not current_user) | `agent_log_rules` trigger; no truncate for any API role | `ai.sql`, `ai_our_side.sql` |
| Allowance written only by our side: "Add-ons are turned on by HorseBenchSuite. Ask us to add it." (also from inside a definer function: `foundation_request_is_app()`) | `ai_settings_rules` trigger | `ai.sql`, `ai_our_side.sql` |
| A tech reads only their own questions | restrictive policy `ai_log_own_or_office` | `ai.sql` |
| No price, no cost: a model without a price is refused (22023) | `ai_log_question` | `ai.sql` |
| Read-only, clean views only: one SELECT over the catalog's views; refused queries are logged 'refused' and the person sees "I couldn't answer that one. Try asking it another way." | the guard (`service/hbs_ai/guard.py`, an allow list; a bracket after FROM is a sub-query or a bracketed join whose names are checked; `cast(x as type)` uses the type list) | `test_guard.py` (100+ cases), `test_guard_d4.py`, `test_ask.py` |
| As the person: their token, read-only, their row rules; nothing they can see → "I couldn't find anything you can see about that." | `ai_run_query` (security invoker; GET = read-only; refuses read-write) | `ai_run_query.sql`, `test_ask.py` (Tom: no invoice or part figures; Dana: both; Other Shop: never Grand River) |
| Time and size: over 5 s or over 200 rows → "That question is too big. Try narrowing it, for example to one month." | `ai_run_query` (`statement_timeout = 5s`, started by the API; `transaction_timeout = 6s`, a backstop that also stops a plain-SQL call and ends that connection; 201 rows max) and the service | `ai_run_query.sql`, `test_ask.py`, `test_run_query_limit.py` |
| Everything is logged: one `agent_log` row per question that passes the sign-in check (over the allowance too, cost 0); no log, no answer | the service (`ask.py`) | `test_ask.py` |
| Data is data: the model has no tools, writes one query before it sees any data; its answer is shown, never run | the service | `test_ask.py` (the planted note) |
| Ask the manuals: an answer is shown only with at least one cite, every cite (and every page number in its words) a page the model was given; anything else, or no page found: "I couldn't find that in your manuals." (no page found: no model call). Sign-in, AI on, allowance, speed limit (shared with Ask) and the log as for Ask: logged as a question, `row_count` = pages given, `reason` = why it wasn't shown. Manuals off: "Manuals isn't turned on for your business.", logged 'refused' | `manuals.py` (`check_cites`) | `test_manuals_ask.py` (a stand-in search), `test_manuals_real.py` (manuals' own search; skips only on a database without it) |
| The key stays ours: from the service's environment only; scrubbed from every answer, query and reason before they are shown or logged | `settings.py`, `ask.py` | `test_ask.py` (a made-up key never leaks) |
| Picks are always allowed: the service keeps only a job it showed, a day in that job's list and a person listed by `scheduling_who_can_do` for that job and day, a real HH:MM time inside the work day with the job's expected minutes, no overlap with a booked timed job or another pick, each job once, a reason (one line, at most 200 characters, keys scrubbed); every other pick dropped and counted in the log | `suggest.py` (`Plan.keep`), then `ai_save_suggestions` again | `test_suggest.py` (fake model: an uncertified person, Other Shop's person, a cancelled job, a made-up id, bad times, a model obeying "give everything to Tom") |
| Suggest techs, office only: "Only an admin or office staff can change the schedule." (scheduling's words); an agent's token: "A person has to do this." | `ai_require_scheduler` (pressing: `ai_suggest_context`) | `ai_suggest.sql` |
| Approve and skip ask `foundation_caller_can('ai_approve')` (slice 5.1; admin always, else the person's switch, the shop's default for the role, the built-in default: office on, tech off). Off for an office person: "You can't approve AI suggestions. Ask an admin to turn it on for you."; anyone else: "Only an admin or office staff can change the schedule.". Approve and Approve all book the job, so they also ask scheduling's `scheduling_caller_can_change()` first (an office person without it: "You can't change the schedule. Ask an admin to turn it on for you."; anyone else scheduling's words), so the suggestion stays Suggested instead of going out of date. Pressing and reading suggestions stay admin and office | `ai_require_approver` | `ai_approve_permission.sql` (26, both ways) |
| Only allowed picks are saved: the job is open and not on the schedule, the person an active member, one of the next 10 work days (Mon-Fri, after today), 08:00-17:00 with the job type's usual minutes, no overlap with the person's timed jobs or another pick of the press, a reason, each job once; the rest dropped and counted in the log | `ai_save_suggestions`, `ai_pick_problem` (certifications: the service keeps only `scheduling_who_can_do` people; approval re-checks) | `ai_suggest.sql` (13 kinds of bad pick) |
| A person approves; approving re-checks and schedules only through `scheduling_assign` (every scheduling rule); out of date (job scheduled or cancelled, a clashing timed job, the person turned off, any other refusal from scheduling): marked stale, "This suggestion is out of date. Press Suggest techs again.", nothing scheduled. A certification missing or expired is not out of date (slice 5.2, warn, never block): it is scheduled, and the approver gets scheduling's "Warning: ..." sentence (approve's message; `ai_suggestion_warnings` after Approve all), shown on the row | `ai_approve_suggestion`, `ai_approve_all` (each on its own), `ai_decide_one`, `ai_suggestion_warnings` | `ai_suggest.sql`, `ai_cert_warnings.sql` |
| Decided once, by a named person, never deleted: "This suggestion was already decided."; direct changes: "Use Suggest techs to change suggestions." (adding: our side only, by the request, `foundation_request_is_app()`; deciding: only as the owner, inside ai's own approve and skip functions) | `ai_suggestions_rules` trigger, check `ai_suggestions_decided`; no write rights for app users | `ai_suggest.sql`, `ai_our_side.sql` |
| A press costs like a question and counts against the allowance; usage's "questions" counts questions only | `ai_save_suggestions`, `ai_usage_by_person` | `ai_suggest.sql` |
| The wall | `foundation_protect_table` on `ai_settings`, `agent_log`, `ai_suggestions` | foundation's `isolation.sql` (with foundation's list change and shell's seed rows, being put together on shell/phase4) |

## Screens

| Screen | Layout (list, detail, form, dashboard) | File in `ui/` |
| --- | --- | --- |
| Ask (`/m/ai`, everyone): question box, Ask; the answer; "How I got this" (the query and its rows as a table); "Ask another"; my past questions newest first (`ai_question_v1`, own rows); admin and office: "Used this month: $3.10 of $10.00" (`ai_my_usage`); admin: "See usage"; offline: "Asking needs a connection." and Ask disabled; "AI help isn't working..." in the error box with Copy details | form, with a list under it | `AskPage.tsx` |
| Usage (`/m/ai/usage`, admin): this month per person, questions and cost (`ai_usage_by_person`), the allowance, used and reset day; anyone else: "Only an admin can see the usage." | list (read only) | `UsagePage.tsx` |

`index.tsx` exports `AiRoutes` (the shell wires `/m/ai/*`); `paths.ts`; `data.ts` (views,
functions, and `askService`, which posts the person's own token to the service at
`VITE_HBS_AI_URL`, default `http://127.0.0.1:8787`); `rules.ts` (words and checks; any reply the
service didn't word itself is shown as "AI help isn't working right now. Try again later.").
Tests: `tests/rules.test.ts` (Node). The service's test mode: `python -m hbs_ai.server --fake`
answers the fixed questions in `service/hbs_ai/fake_questions.py` (for the manuals: "What torque for the GR-200 head bolts?", only when the search finds the sample manual's page 2; refused unless the database is
on this computer), for the app's Playwright tests and the known-answer step "Ask".

## Open requests

- Playwright for Suggest techs (AUDIT_LOG T3): split proposed to shell by mail 2026-12-18.

| Issue | From | What | Status |
| --- | --- | --- | --- |
| mail `shell/2026-12-12-ai-seed-slice-m.md` | ai → shell | seed: AI on for Grand River, `ai_settings` 1000 / 0, past questions both shops, the planted note | done: shell/phase3 `e8a9ba4`, not merged yet |
| mail `foundation/2026-12-12-ai-isolation-slice-m.md` | ai → foundation | `ai_model_prices`, `ai_catalog` on isolation.sql's "not client data" list | done: foundation/phase4 `5ee78c9`, not merged yet |

## Known limits

- Ask the manuals: each page is cut at 8,000 characters before the model sees it. Manuals questions are ordinary `agent_log` questions, so they also show under "My past questions" on the Ask page. The cite check proves the page was given, not that the page says so: the screen links the page so the person can check.
- Slice 5.1: a tech switched on for `ai_approve` can skip by the database but has no screen for it (the panel is on the office's Schedule, and reading suggestions stays admin and office, as the SPEC says). Approving also needs the schedule permission, which scheduling switches over in its own step.
- Words not in the SPEC, approved by Derek 2026-12-12 (docs/DECISIONS.md): setup step title "Ask"
  and its route `/m/ai`; the setup-list line "Your shop has no AI allowance yet."; reusing
  foundation's "Add-ons are turned on by HorseBenchSuite. Ask us to add it." for app writes to
  `ai_settings`. Approved by Derek 2026-12-17 (docs/DECISIONS.md): "AI help isn't working right
  now. Try again later." (the service: the model or the database can't be reached, or the log
  can't be written).
- Why the checked query is held, not sent: the service's guard checks the model's query, our side
  holds it for that one person for a minute (`ai_hold_query`), and the person's own token runs it
  by ticket (`ai_run_query`). No SQL ever comes from the browser, and an app user can't run SQL of
  their own (overseer, 2026-12-17: keep it; tested in `ai_run_query.sql` and `test_ask.py`).
- The "Ask" setup step is optional and comes after every required step (foundation, inventory,
  jobs, money), so it is last in Setup and can start only once those are done. A new required
  step must be added to its `after` list; `ai.sql` fails until it is.
- `ai_usage_by_person` lists only people with questions this month.
- The allowance can't be changed from the app (SPEC: our side only for now).
- The service is standard-library Python, not FastAPI (overseer, 2026-12-17: no new installs). The
  real model has not been called (Derek's one by-hand question).
- Suggest techs words not in the SPEC: "This suggestion was already decided." and "Use Suggest techs to change suggestions." approved by Derek 2026-12-17 (docs/DECISIONS.md). The panel's new words ("Suggesting...", "Approve", "Skip", "Schedule all", "Cancel", column heads Job, Status, Person, Day, Start, Reason, Actions, badges "Suggested", "Approved", "Skipped", "Out of date") wait for Derek's OK with the screenshots. A press with no job that has a free slot calls no model and costs nothing (still logged). A model reply that isn't a list of picks is logged 'error' and shows "AI help isn't working right now. Try again later." Untimed assignments don't block a time (SPEC: "timed jobs"); a timed one with no expected minutes takes its job type's usual minutes, else the rest of the work day. The work day is fixed at 8:00-17:00 Monday to Friday until scheduling has working hours; "the next work days" start tomorrow. Shell's seed saves one press per shop (`shell/suggest-seed`), so foundation's isolation test has rows in both shops.
- Slice (o) is live on main (ce36b7c): shell wired `/m/ai/*`, `VITE_HBS_AI_URL` and the `--fake`
  service for Playwright; the `--fake` service also answers `/suggest` with the fake's earliest picks.
  ai is marked built (migration `20261217190000_ai_built.sql`, on main), so "Ask" is in the menu.

## Changes

- 2027-01-01: this file said Ask the manuals was waiting for `manuals_search`; it is on main (audit E10). Words only
- 2026-12-31: second exploratory pass: Schedule all pressed twice at once said "0 scheduled." after scheduling 7; now one press at a time goes through on the whole panel (Suggest techs, Approve, Skip, Schedule all) and the count is that press's (#4). After Approve all, a suggestion with two or more certification warnings showed none of them; every one shows now. While it works the confirm button keeps its own words (it said "Deleting…"). "I found 1 row." (#9). Tests `tests/e2e/ai-approve-all-once.spec.ts` (for shell to place), `service/tests/test_answer_words.py`
- 2026-12-31: Ask the manuals, Phase 6 slice 6.1 (`modules/manuals/SPEC.md`): `POST /manuals/ask`, `service/hbs_ai/manuals.py`, the model's `answer_from_manuals`, the fake's torque question; tests `test_manuals_ask.py`, `test_manuals_real.py`. No database change, version unchanged
- 2026-12-31: an unknown address under `/m/ai/` shows the shared "We couldn't find that page." instead of jumping to Ask (shell's request 2026-12-27); test `tests/e2e/ai-not-found.spec.ts`, for shell to place. This file's header brought up to 0.5.0 (audit D11)
- 2026-12-24: a failed allowance or price read (an overloaded API) no longer escapes `ask`/`suggest`: the question or press ends 'error' and is logged with the tokens already used (before, a failure right before the answer step lost a paid model call's cost). Probe `tests/probe_allowance.py`: 1,140 questions at once, the month never past the allowance; test `test_allowance_unreadable.py` (3)
- 2026-12-24: audit D4: the guard checks the names inside a bracketed join after FROM (`(users u cross join ai_jobs j)` passed before) and the type in `cast(x as type)`; `ai_run_query` gains `transaction_timeout = 6s` (migration `20261224090100_ai_run_query_backstop.sql`), so a plain-SQL call stops by 6 s, not only an API call at 5 s; tests `test_guard_d4.py` (2), `test_run_query_limit.py` (2)
- 2026-12-23: Ask counts each part once: inventory_item_v1 is one row per part per stock location, so the query rules (`models.py`) and the catalog's words (migration `20261223200100_ai_parts_once.sql`) tell the model to start from `select distinct id, cost_cents, price_cents`; the fake's fixed question "What do our parts cost?" does; test `service/tests/test_parts_once.py` (5); `test_ask.py`'s fake parts query changed to match
- 2026-12-23: Suggest techs keeps a fixed order: day, start time, job number, person name, then the suggestion's id (`orderSuggestions` in `ui/suggestRules.ts`), so tied suggestions no longer swap places between loads (AUDIT_LOG P5-8); test `tests/suggestOrder.test.ts` (3)
- 2026-12-23: our side from the request, not current_user (AUDIT_LOG P5-3): `agent_log_rules`, `ai_settings_rules` and adding to `ai_suggestions` use foundation's `foundation_request_is_app()`, so an app user is refused even inside a security definer function (migration `20261223120100_ai_our_side.sql`; same words; version unchanged); test `ai_our_side.sql`. `ai_settings_rules` and `ai_suggestions_rules` weren't in the request but had the same flaw
- 2026-12-20: slice 5.2, certifications warn, never block: approving a suggestion whose person's certification is missing or expired goes ahead (scheduling now saves it), and the approver sees scheduling's warning: `ai_approve_suggestion`'s message, and new `ai_suggestion_warnings(agent_log_id)` after Approve all; the panel shows it on the row instead of the reason. Migration `20261220150100_ai_cert_warnings.sql`, version 0.5.0; test `ai_cert_warnings.sql` (10); `ai_suggest.sql` tests 70-72 and 83 changed to the new rule
- 2026-12-19: slice 5.1: approve, skip and approve all ask `foundation_caller_can('ai_approve')` (`ai_require_approver`, migration `20261219190100_ai_approve_permission.sql`), version 0.4.0; the panel knows the two new refusal sentences; test `ai_approve_permission.sql` (26)
- 2026-12-19: money totals in Ask count approved invoices only (click-through pass 3: the invoice total counted void invoice 2327, $248.60): fake query, the model's query rules, the catalog's words for money_invoice_v1 (migration `20261219090100_ai_approved_invoices_only.sql`); test `test_void_invoices.py` (5)
- 2026-12-18: Phase 4 fix batch: X5 speed limit (10 a minute per person) and the allowance hold (`service/hbs_ai/budget.py`; no more going past the cap with many at once), X6 money in answers as dollars (`money_as_dollars`); tests `test_phase4_fixes.py` (12) and `db/tests/ai_suggest_refusals.sql` (33: T5 AI off, T6 another business, T7 the job cancelled, T11 seed rows in both shops)
- 2026-12-01: folder created, nothing built yet
- 2026-12-12: slice (m): tables, functions, `ai_question_v1`, catalog, price, setup step; `ai.sql` (235 tests)
- 2026-12-17: Derek approved "AI help isn't working right now. Try again later."; the held-query design and plain Python confirmed (overseer); comments match
- 2026-12-18: main (ai built, 0.2.1) merged into `ai/suggest-q`; migrations run built (0.2.1), then p (0.3.0), then q (0.3.1), so a fresh database is at 0.3.1, and `ai.sql` keeps main's built check
- 2026-12-17: `ai.sql` tests 204 and 205 count questions only (`kind = 'question'`), as `ai_question_v1` does, so shell's seeded Suggest techs presses don't count (shell's report)
- 2026-12-17: the panel's helper renamed `ui/suggestTechs.ts` → `ui/suggestRules.ts` (and its test), so `@modules/ai/ui/SuggestTechs` finds the panel on Windows, which ignores case and tries .ts before .tsx (scheduling's report)
- 2026-12-17: slice (q), Suggest techs: the service (`suggest.py`, `POST /suggest`, the model's `pick_techs`, the fake's `earliest_picks`), `ai_save_suggestions` counts the service's drops (migration `20261217210100_ai_suggest_service.sql`), the panel `ui/SuggestTechs.tsx` and its words and checks (now `ui/suggestRules.ts`); `test_suggest.py` (22), `tests/suggestRules.test.ts` (6)
- 2026-12-17: Derek approved "This suggestion was already decided." and "Use Suggest techs to change suggestions."
- 2026-12-17: slice (p), Suggest techs, the database part: `ai_suggestions`, `agent_log` kind 'suggest', `ai_suggest_context`, `ai_save_suggestions`, `ai_approve_suggestion`, `ai_skip_suggestion`, `ai_approve_all`, `ai_suggestion_v1`; usage counts questions only; version 0.3.0 (migration `20261217200100_ai_suggest_techs.sql`); `ai_suggest.sql` (86)
- 2026-12-17: slice (n): the service (`service/hbs_ai/`: settings, guard, models with a fake, database calls, ask, HTTP front), `ai_hold_query` / `ai_run_query` (migration `20261217140700_ai_run_query.sql`), version 0.2.0; `test_guard.py`, `test_ask.py`, `ai_run_query.sql`
- 2026-12-17: slice (o) screens: Ask and Usage (`ui/`), the service's `--fake` test mode (`fake_questions.py`, local only); `tests/rules.test.ts` (11), `test_fake_mode.py` (4)
- 2026-12-17: ai marked built (`foundation_mark_module_built('ai')`, migration `20261217190000_ai_built.sql`), version 0.2.1; `ai.sql` and `ai_run_query.sql` check it
- 2026-12-12: the "Ask" setup step goes last (after every required step), migration `20261212180100_ai_setup_last.sql`; `ai.sql` 237 tests
