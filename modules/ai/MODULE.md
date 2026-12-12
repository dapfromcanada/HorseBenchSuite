# MODULE: ai

**Version:** 0.1.0 · **Status:** slice (m) built: database only (no service, no screens yet) ·
**Last verified against code:** the "Ask goes last in Setup" commit on `ai/phase4` (2026-12-12)
**Owner of:** `ai_settings`, `agent_log`, `ai_model_prices`, `ai_catalog` · **Depends on:** foundation

Keep this file short: two pages at most. It describes what the code does now, not plans.
Plans go in GitHub issues. Update it on every commit that changes this module.

## What it does, in one sentence

Holds each shop's monthly AI allowance, the log of every question asked (with its cost), what
each model costs, and the list of views the AI may query; checks a person may ask before any
model call. Registered as an add-on named "Ask", not marked built (the menu doesn't show it yet).

## Tables it owns

| Table | What one row is | Key columns |
| --- | --- | --- |
| `ai_settings` | One business's allowance (client data). Our side writes; app users read their own shop's row; no row = 0 | `client_id` (key), `monthly_allowance_cents` ≥ 0, `updated_at`; audited |
| `agent_log` | One question and what happened (client data). Our side adds; nobody changes or deletes; a tech reads only their own rows, office and admin all of their shop | `id`, `client_id`, `user_id`, `kind` ('question'), `question` (1–500, trimmed), `status`, `sql`, `row_count`, `answer`, `reason`, `model`, `input_tokens`, `output_tokens`, `cost_cents`, `month` (first of the business's month), `created_at` |
| `ai_model_prices` | What one model costs us (not client data; service_role reads, adds, changes; app roles nothing) | `model` (key), `input_cents_per_million`, `output_cents_per_million`. Row: `claude-opus-5-5` 400 / 2000 |
| `ai_catalog` | One view the AI may query (not client data; service_role reads; migrations write) | `view_name` (must end `_v1`), `description`, `columns` jsonb `[{name, meaning}]`. 16 views: business, people, certifications, customers, sites, equipment, open jobs, job types, jobs, check-outs, field work (notes), assignments, parts, parts on jobs, invoices |

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `foundation_current_client_id()`, `foundation_caller_is_office()`, `foundation_caller_is_admin()`, `foundation_module_is_on('ai')`, `foundation_client_today(client_id)`, `foundation_is_our_side()` | foundation | who is asking, the add-on, the business's month |
| `users` (inside ai's security definer functions and the log's insert check), `clients` (foreign key) | foundation | the person is active and in the business; names for usage |
| the 16 `*_v1` views in `ai_catalog` | foundation, people, customers, jobs, scheduling, inventory, money | only listed (names and columns); the service (slice n) queries them as the person |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `ai_check_ask()` | → `client_id`, `user_id`, `role`, `left_cents`; as the person | the AI service (slice n), before any model call |
| `ai_log_question(client_id, user_id, question, status, sql, row_count, answer, reason, model, input_tokens, output_tokens)` | → the row's id; cost from `ai_model_prices`, rounded up; service_role only | the AI service; the seed |
| `ai_my_usage()` | → `allowance_cents`, `used_cents`, `left_cents`, `resets_on`, `questions` (the shop's month) | the Ask page (slice o) |
| `ai_usage_by_person()` | → `user_id`, `full_name`, `questions`, `cost_cents` (admin only; others get no rows) | the Usage view (slice o) |
| `ai_setup_status()` | → `done`, `missing` | `foundation_setup_overview()` |
| `ai_question_v1` | `id`, `user_id`, `person_name`, `question`, `status`, `answer`, `reason`, `sql`, `row_count`, `cost_cents`, `month`, `created_at` (security invoker: own rows; office and admin all of the shop) | the Ask page history (slice o) |

## Rules it enforces

| Rule | Where (constraint, function, screen) | Test |
| --- | --- | --- |
| Signed in, active: "Sign in to your business first." | `ai_require_person` (in `ai_check_ask`, `ai_my_usage`, `ai_usage_by_person`) | `ai.sql` |
| AI is an add-on: "AI help isn't turned on for this business." | same | `ai.sql` (Other Shop) |
| Monthly allowance: "Your shop has used this month's AI allowance. It resets on <Month D>. Your admin can see the usage." (errcode 53400; at or over; the business's next month) | `ai_check_ask` | `ai.sql` |
| Only real questions: "Type a question." / "Keep the question under 500 characters." | `agent_log_rules` trigger (and a check constraint) | `ai.sql` |
| The log can't be edited: "The AI log can't be changed." (update or delete by anyone, our side too; any app add) | `agent_log_rules` trigger; no truncate for any API role | `ai.sql` |
| Allowance written only by our side: "Add-ons are turned on by HorseBenchSuite. Ask us to add it." | `ai_settings_rules` trigger | `ai.sql` |
| A tech reads only their own questions | restrictive policy `ai_log_own_or_office` | `ai.sql` |
| No price, no cost: a model without a price is refused (22023) | `ai_log_question` | `ai.sql` |
| The wall | `foundation_protect_table` on `ai_settings`, `agent_log` | foundation's `isolation.sql` (needs shell's seed rows and foundation's list change, requested 2026-12-12) |

## Screens

| Screen | Layout (list, detail, form, dashboard) | File in `ui/` |
| --- | --- | --- |
| (none yet: slice o) | | |

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| mail `shell/2026-12-12-ai-seed-slice-m.md` | ai → shell | seed: AI on for Grand River, `ai_settings` 1000 / 0, past questions both shops, the planted note | done: shell/phase3 `e8a9ba4`, not merged yet |
| mail `foundation/2026-12-12-ai-isolation-slice-m.md` | ai → foundation | `ai_model_prices`, `ai_catalog` on isolation.sql's "not client data" list | done: foundation/phase4 `5ee78c9`, not merged yet |

## Known limits

- Words not in the SPEC, approved by Derek 2026-12-12 (docs/DECISIONS.md): setup step title "Ask"
  and its route `/m/ai`; the setup-list line "Your shop has no AI allowance yet."; reusing
  foundation's "Add-ons are turned on by HorseBenchSuite. Ask us to add it." for app writes to
  `ai_settings`.
- The "Ask" setup step is optional and comes after every required step (foundation, inventory,
  jobs, money), so it is last in Setup and can start only once those are done. A new required
  step must be added to its `after` list; `ai.sql` fails until it is.
- `ai_usage_by_person` lists only people with questions this month.
- The allowance can't be changed from the app (SPEC: our side only for now).

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-12: slice (m): tables, functions, `ai_question_v1`, catalog, price, setup step; `ai.sql` (235 tests)
- 2026-12-12: the "Ask" setup step goes last (after every required step), migration `20261212180100_ai_setup_last.sql`; `ai.sql` 237 tests
