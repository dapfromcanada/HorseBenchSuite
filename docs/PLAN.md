# PLAN.md

The full business plan lives in the Claude doc (master copy):
https://claude.ai/artifact/QUE2kb3W7FukTkur8LUtfU
A snapshot is in `F:\Business Plan`. This file holds only the build order.

## Phases

| Phase | What | Done when |
| --- | --- | --- |
| 0. Foundation | Supabase project, `foundation` tables (clients, users, roles, plans, module versions), `client_id` and row rules, login, the directory, the fake test shop, the web app shell, the commit checks working | The isolation test passes, and the end-to-end test runs on stub modules |
| 1. Core you can demo | `people` (training matrix), `scheduling` with the cert check, `jobs`, `customers` | A job is scheduled only to a certified tech and completed end to end on the fake shop |
| 2. Field | Offline tablet work orders (PWA): check-out, offline work, check-in, recall | A job done fully offline syncs correctly |
| 3. Stock and money | `inventory`, then `money` (or QuickBooks/Xero sync) | Parts and invoices flow from a finished job |
| 4. AI | AI reports, agents with approvals, metering | Agents propose and a person approves, all logged |
| 5. Add-ons | `manuals`, `stations`, `manufacturing` | Each add-on's own known-answer test passes |

## The end-to-end known-answer test

Runs on the fake test shop from Phase 0, with stub modules at first:
a client signs up; a job is created; it is scheduled to a certified tech; checked out; done
offline; checked in; an invoice comes out. Each phase replaces stubs with real modules inside
a test that already passes.
