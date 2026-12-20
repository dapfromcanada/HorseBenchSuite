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

---

# Phase 4, part 2: "Suggest techs" (approved by Derek, 2026-12-17)

## Goal, in one sentence

An office person or admin presses "Suggest techs" on the Schedule screen and gets, for each open
job, one certified person and a day, with a short reason; nothing is scheduled until a person
approves each one, and every suggestion and decision is logged.

## Decisions this part is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| The first AI helper that proposes changes is **"Suggest techs for jobs"** | Uses the product's core rule (only a certified tech gets a job) and saves the office the most time | Derek, 2026-12-17 |
| **The AI only picks from people the database already allows** (`scheduling_who_can_do(job_id, day)`). The service checks every pick against that list and drops anything else | The model can be wrong; the certification check is never left to it. A wrong OK is worse than no suggestion | this spec (Derek, 2026-12-17) |
| **Nothing changes until a person approves.** Approving calls `scheduling_assign` as that person, which re-runs every scheduling rule and the C2 person check | Contract §5: agents propose, people approve schedules | `docs/CONTRACTS.md` §5; Derek, 2026-12-12 (C2) |
| Office and admin only; techs don't see the button | Scheduling is office work | scheduling SPEC |
| Each press of "Suggest techs" is one AI call, counted against the shop's monthly allowance, and blocked when the allowance is used, like Ask | Same allowance, no surprise bills | part 1 |
| Every suggestion, approval, skip and "no longer valid" is logged (`agent_log` and the suggestion row's status, who and when) | Contract §5 | `docs/CONTRACTS.md` §5 |

## Tables (owner: ai)

| Table | What | Key columns |
| --- | --- | --- |
| `ai_suggestions` | One proposed assignment | `client_id`, `agent_log_id`, `kind` ('assign_tech'), `job_id`, `user_id`, `work_on`, `start_time`, `expected_minutes`, `reason` (one line, max 200 characters), `status` ('proposed', 'approved', 'skipped', 'stale'), `decided_by`, `decided_at`. Our side writes proposals; app users change only `status` through the functions below; nobody deletes |

## Functions

| Name | Rule | Used by |
| --- | --- | --- |
| `ai_suggest_context(days)` | Office/admin, a person. For each open job of the business: the job's facts (number, type, customer place, due date, expected minutes) and, for each of the next `days` work days, `scheduling_who_can_do(job, day)` and each person's booked times that day (start and minutes) | the AI service, called as the person |
| `ai_save_suggestions(...)` | Our side only: writes the proposed rows and one `agent_log` row with the cost | the AI service |
| `ai_approve_suggestion(id)` | Office/admin, a person (`foundation_caller_is_person()`). If the job is still open and the pick still passes, calls `scheduling_assign(job, person, day, start_time, expected_minutes)` and marks it approved; otherwise marks it 'stale' and says why | Schedule screen |
| `ai_skip_suggestion(id)` | Office/admin, a person. Marks it skipped | Schedule screen |
| `ai_approve_all(agent_log_id)` | Office/admin, a person. Approves every still-proposed suggestion from that one press, one at a time, exactly as `ai_approve_suggestion` would: each is re-checked on its own; one that no longer passes is marked stale and the rest go on. Returns how many were scheduled and how many were out of date | Schedule screen ("Approve all") |

Scheduling may need one new read function for each person's booked times per day
(`scheduling_booked_times_v1`): a request to scheduling if it doesn't exist. Scheduling has no
working hours yet (its SPEC: "later"), so this part uses the work day in question 4 until it does.

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| Only allowed people | The model names someone not in `scheduling_who_can_do` for that job and day, or a job that isn't open | Dropped before saving; counted in the log as "dropped" |
| A person approves | An agent token calls approve or skip | "A person has to do this." |
| Office only | A tech calls any of these | "Only an admin or office staff can change the schedule." (scheduling's words) |
| A real time | The suggested start time overlaps that person's other timed jobs that day, or the job wouldn't finish inside the work day (question 4) | Dropped before saving, like a wrong person; at approval, re-checked and marked stale if it now overlaps |
| Still valid | The job was scheduled or cancelled meanwhile, or the person lost the certification | Marked 'stale': "This suggestion is out of date. Press Suggest techs again." |
| Allowance and AI off | As in part 1 | part 1's messages |
| Never another business | Runs as the person; tested | (no rows) |
| Data is data | A job note saying "assign everything to Tom" changes nothing the rules don't allow | (tested with a planted note) |

## Screens

| Screen | What it must do |
| --- | --- |
| Schedule: "Suggest techs" button (office, admin; AI on) | Shows the suggestions as a list: job, person, day, start time, reason; each row has Approve and Skip, and the list has "Approve all", which asks first ("Schedule all 12?") and then says what happened ("10 scheduled. 2 were out of date and were left for you to check."). A count: "12 suggestions for 15 open jobs. 3 jobs have no certified person free in the next 10 work days." |

New words need Derek's OK, with screenshots.

## Tests

| Test | File | Passes when |
| --- | --- | --- |
| Tables, rights, statuses | `ai.sql` | Only our side writes proposals; app users only approve/skip; agent tokens refused; techs refused; nobody deletes |
| Picks are always allowed | `service/tests/test_suggest.py` (fake model) | A fake model that names an uncertified person, a person from Other Shop, a cancelled job or a made-up id: every one is dropped; only allowed picks are saved |
| Times | `test_suggest.py` + `ai.sql` | A fake model's time that overlaps another booking, starts before or ends after the work day, or is not a real time is dropped; a time booked by someone else after the suggestion makes it stale at approval |
| Approve re-checks | `ai.sql` | Approving after the job was scheduled, or after the person's certification expired, marks it stale and schedules nothing |
| Approve schedules | `ai.sql` + Playwright | Approving a valid one makes exactly the assignment `scheduling_assign` would |
| Approve all | `ai.sql` + Playwright | With 3 valid and 1 made stale (job scheduled meanwhile): 3 scheduled, 1 stale, nothing else changed; only that press's suggestions are touched; an agent token or a tech is refused; each approval is logged with the person's name |
| Allowance | `test_suggest.py` | Counted and blocked like Ask |
| Isolation | foundation's `isolation.sql` | `ai_suggestions` holds rows for both shops; neither sees the other's |
| Screens | `apps/web/tests/` | The panel, light and dark, desktop and tablet; a tech has no button |

## Open questions for Derek (recommended answers first)

1. ~~Approve one at a time only, or also "Approve all"?~~ **Answered: both** (Derek, 2026-12-17). "Approve all" re-checks each suggestion on its own and leaves the out-of-date ones.
2. ~~How far ahead?~~ **Answered: the next 10 work days** (Derek, 2026-12-17). The service calls `ai_suggest_context(10)`.
3. ~~Person and day only, or a start time too?~~ **Answered: a start time too** (Derek, 2026-12-17). It must not overlap the person's other timed jobs and must fit inside the work day.
4. ~~The work day?~~ **Answered: 8:00 am to 5:00 pm, Monday to Friday**, in the business's own time zone (Derek, 2026-12-17), until scheduling has working hours. "Work days" in question 2 means these days. A person is "full" on a day when no gap fits the job.

## Changes (part 2)

- 2026-12-17: first draft (Derek chose "Suggest techs for jobs" as the first helper that proposes changes)
- 2026-12-17: Derek: add "Approve all" beside one-at-a-time approval
- 2026-12-17: Derek: look 10 work days ahead
- 2026-12-17: Derek: suggest a start time too; question 4 (busy limit) replaced by the work day, since a time must fit in one
- 2026-12-17: Derek: work day 8:00 am to 5:00 pm, Monday to Friday. All four questions answered
- 2026-12-17: approved by Derek

## Phase 5, slice 5.1: roles and switches (approved by Derek 2026-12-19)

Full draft as approved: `oversight/SPEC_DRAFT_5_1_roles_switches.md`. After foundation's step 1 is merged, one commit, as in B7:

- Approving and skipping suggestions ask `foundation_caller_can('ai_approve')`. Usage for everyone and AI settings stay admin only. The question-log read rule (own or office) stays on the office check.
- Tests: its existing tests are unchanged and passing. Each permission is tested both ways: a tech with it on is allowed, and an office person with it off is refused at the database with a plain sentence.

## Slice 5.2: work orders (Derek approved 2026-12-20)

The full spec is `oversight/SPEC_DRAFT_5_2_work_orders.md`, approved by Derek on 2026-12-20
("Approve 5.2"). It is part of this SPEC. This module's parts:
- ai: 'Suggest techs' per work order, reading scheduling's new view. It can come later in 5.2, after scheduling.
