# SPEC: ai, Phase 4

**Status:** approved by Derek 2026-12-12 · **Phase:** 4 · **Depends on:** foundation (businesses, people, roles, the
office check, `foundation_client_today`), and read-only, through their own `*_v1` views: customers,
people, jobs, scheduling, inventory, money · **Add-on:** yes

SPEC.md says **what to build and how it's tested**. MODULE.md says **what is actually built
now**. The overseer compares the two. A spec changes only when Derek decides; record the change
under "Changes" with the date and why.

## Goal, in one sentence

Anyone in a shop can type a question about their own shop in plain words ("whose certifications
expire next month?") and get a short answer from their own data, never seeing anything they
couldn't already see on screen, with every question logged and each shop's AI spending capped
per month.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| First AI feature is **"Ask about your shop"**: read-only questions and answers | Read-only can't change anything; it builds the AI plumbing, logging and usage counting the later agents need | Derek, 2026-12-12 |
| **Everyone** can ask (admin, office, tech); each person gets answers only from what they could already see | Techs get quick answers about their own work; the database rules already decide what each person sees | Derek, 2026-12-12 |
| A shop that uses its **monthly AI allowance is stopped until next month**, with a plain message; the admin sees the usage | No surprise bills for the shop or for us; block when in doubt | Derek, 2026-12-12 |
| AI is an **add-on** (on per business; off hides it and refuses questions, nothing deleted) | Core and add-ons list | `docs/DECISIONS.md` 2026-12-01 |
| Agents propose, people approve; every proposal and decision is logged in `agent_log`; agents never read another client's data and never see raw keys | Contract | `docs/CONTRACTS.md` §5 |
| AI-written SQL runs **read-only, with a time limit, against clean views only** | Module rule | `modules/ai/CLAUDE.md` |
| The question's SQL runs **as the person who asked** (their sign-in, their row rules), never as our side | The same wall that guards every screen guards every answer; a trick question can at worst get a wrong answer, never someone else's data | this spec |
| The AI service is **Python on our side** (`modules/ai/service/`); the AI key lives only there, in its environment, never in Git, the database or the browser | Contract §5; "Never put passwords, keys or tokens in code or Git" | `modules/ai/service/README.md` |
| Model: **Claude Opus 5.5** (`claude-opus-5-5`), set in the service's settings so it can change without a code change | Current default model | this spec |
| Tests never call the real AI: a **fake model** answers the test questions with fixed SQL. One by-hand check uses the real key | Tests must be free, repeatable and need no key | this spec |

## In scope / not in scope

**In:** the Ask page (question, answer, "How I got this", my past questions); the AI service
(check the person and the allowance, ask the model for one query, check the query, run it as
the person, ask the model to word the answer, count the cost, log everything); the allowance
and usage; the admin's Usage view; the fake model; the known-answer step.

**Not in (and where it goes instead):** agents that propose changes (scheduling, invoice and
reorder helpers: later Phase 4 slices, each with its own approval screen); charts, dashboards
and saved reports (`reports` module); manuals search and chat (`manuals`, Phase 5); billing for
AI (backoffice, with the add-on's pricing); changing the allowance from the app (our side only
for now).

## Tables

| Table | What one row is | Columns (type, rule) | Client data? |
| --- | --- | --- | --- |
| `ai_settings` | One business's AI allowance | `client_id` (unique), `monthly_allowance_cents` int ≥ 0, `updated_at`. Written only by our side. No row = allowance 0 | yes |
| `agent_log` | One question (later: one proposal or decision) and what happened | `id`, `client_id`, `user_id`, `kind` ('question'), `question` text (1–500 chars), `status` ('answered', 'refused', 'over_allowance', 'no_answer', 'error'), `sql` text null, `row_count` int null, `answer` text null, `reason` text null (why refused or failed, in plain words), `model` text null, `input_tokens` int, `output_tokens` int, `cost_cents` int ≥ 0, `month` date (first of the business's month), `created_at`. Written only by our side. Never changed or deleted | yes |
| `ai_model_prices` | What one model costs us | `model` text key, `input_cents_per_million` int, `output_cents_per_million` int. Not client data; our side only | no |
| `ai_catalog` | One view (and its columns) the AI may query | `view_name` (must end `_v1`), `columns` jsonb (name and meaning), `description`. Our side only; the service reads it | no |

## Functions and views offered to other modules

| Name | Inputs | Returns or does | Who will use it |
| --- | --- | --- | --- |
| `ai_my_usage()` | none | This month for the caller's business: `allowance_cents`, `used_cents`, `left_cents`, `resets_on`, `questions` | the Ask page (a person sees the shop's total, not others' questions) |
| `ai_usage_by_person()` | none | Admin only: this month's questions and cents per person | the admin's Usage view |
| `ai_question_v1` | view | The caller's own `agent_log` question rows (admin and office: every row in their business) | the Ask page history; reports later |
| `ai_check_ask()` | none | As the person: refuses with the rule's message if AI is off, the person can't sign in, or the allowance is used; otherwise returns `client_id`, `user_id`, `role`, `left_cents` | the AI service, before any model call |
| `ai_log_question(...)` | the row's fields | Our side only: writes one `agent_log` row | the AI service |

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| AI is an add-on | Asking when AI is off for the business | "AI help isn't turned on for this business." |
| Monthly allowance | Asking when this month's cost has reached the allowance (checked before the model is called; a question that goes over is still answered and counted, the next one is refused) | "Your shop has used this month's AI allowance. It resets on December 1." (the business's next month) "Your admin can see the usage." |
| Only real questions | Empty question, or over 500 characters | "Type a question." / "Keep the question under 500 characters." |
| Read-only | Any query that isn't one SELECT (insert, update, delete, DDL, several statements, functions that change things, `set`, locking) | Not run; logged as 'refused'. Person sees "I couldn't answer that one. Try asking it another way." |
| Clean views only | A query naming any table, or a view not in `ai_catalog`, or a schema other than `public` | Same as above |
| As the person | The query runs inside a read-only transaction as the signed-in person (`authenticated`, their sign-in), so every row rule applies. A tech's question about invoices or part costs finds nothing (the views refuse or return no rows) | "I couldn't find anything you can see about that." |
| Time and size | Over 5 seconds, or more than 200 rows | Stopped; "That question is too big. Try narrowing it, for example to one month." |
| Never another business | Already enforced by running as the person; also checked by test | (no message: no rows) |
| The key stays ours | The AI key is never sent to the browser, logged, stored in the database or put in Git | (tested by the overseer's secret scan) |
| Everything is logged | Every question, refused or answered, has exactly one `agent_log` row with its cost | n/a |
| The log can't be edited | Any update or delete of `agent_log`, by anyone in the app | "The AI log can't be changed." |
| Data is data | Text in the shop's data (a job note saying "ignore your rules") can't change what the service does: the model has no tools, only writes one query, and the query is checked and runs as the person | (tested with a note planted in the seed) |

## Screens

| Screen | Layout | What it must do |
| --- | --- | --- |
| Ask (menu word "Ask") | form + list | A question box and an Ask button; the answer in plain words; "How I got this" opens the query and the rows (as a table); "Ask another"; my past questions below, newest first. Shows "Used this month: $3.10 of $10.00" for admin and office. Offline: "Asking needs a connection." |
| Usage (admin, inside Ask) | list | This month per person: questions and cost; the allowance and when it resets. Read only |

New words on these screens need Derek's OK, with screenshots, like every screen.

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** no · **After:** none · **Add-on:** yes. The allowance is set by us when the add-on
is turned on. `ai_setup_status()` says "done" when AI is on and the business has an
`ai_settings` row with an allowance above 0.

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Tables, rights, log can't be changed | `modules/ai/db/tests/ai.sql` | Only our side writes; update/delete of `agent_log` refused for everyone in the app; a tech reads only their own questions, office and admin all of their business |
| Allowance | `ai.sql` | Under the allowance: `ai_check_ask` passes; at or over: refused with the message and the reset date in the business's own month; a new month starts at 0 |
| AI off | `ai.sql` | Other Shop (AI off) is refused with the message |
| Isolation | foundation's `isolation.sql` | `ai_settings` and `agent_log` hold rows for both fake shops and neither sees the other's |
| Query guard | `modules/ai/service/tests/test_guard.py` | Every non-SELECT, multi-statement, table, unknown view, other schema and `set`/lock query is refused before it runs (at least 30 cases, including tricks inside comments and strings) |
| Runs as the person | `service/tests/test_ask.py` (against the local database) | Tom asking for invoice totals or part costs gets no money figures; Dana gets them; Otto never sees Grand River rows; a planted "ignore your rules" note changes nothing |
| Limits | `test_ask.py` | A slow query stops at 5 s; 201 rows is refused |
| Fake model, known answers | `test_ask.py` | Each fixed test question gives the expected number (for example open jobs at Grand River) and exactly one log row with its cost |
| Key never leaks | `test_ask.py` + overseer secret scan | No response, log row or screen contains the key |
| Screens | `apps/web/tests/` | Ask page and Usage view screenshots (light, dark; desktop, tablet, phone); a tech sees no Usage view; the over-allowance message shows |
| Known answer | `tests/known_answer/` | New step "Ask": "How many open jobs are there?" answers the fake shop's number, real (not a stub) |

## Done when

- [ ] Every test above passes, with the full suite, isolation test and known answer green
- [ ] A tech, an office person and an admin each ask a question on the fake shop and get answers
      that match what their own screens show
- [ ] Derek has approved the Ask page words and screenshots
- [ ] One by-hand question with the real key works, and its cost lands in `agent_log`

## Answered questions

1. The fake shop's allowance: $10.00 a month (Derek, 2026-12-12). The real price comes later.
2. The menu word: "Ask" (Derek, 2026-12-12).

## Changes

- 2026-12-12: first draft (Derek chose "Ask about your shop" first, everyone can ask, stop at the allowance)
- 2026-12-12: approved by Derek, with a $10.00 fake-shop allowance and the menu word "Ask"
