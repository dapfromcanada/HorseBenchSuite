# SPEC: manuals, Phase 6 (slice 6.1)

**Status:** approved by the overseer 2026-12-31, under Derek's go-ahead of that morning ("answer all
the questions yourself for now"); Derek can change any of it later · **Phase:** 6 · **Depends on:**
foundation, ai (allowance, log, model calls), shell (routes)

SPEC.md says **what to build and how it's tested**. MODULE.md says **what is actually built
now**. The overseer compares the two. A spec changes only when Derek decides; record the change
under "Changes" with the date and why.

## Goal, in one sentence

A shop uploads its own equipment manuals as PDFs, and anyone in the shop can search them or ask a
question and get an answer that names the manual and page it came from.

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |
| Manuals is an add-on, built in Phase 6 | Derek 2026-12-01 and 2026-12-19 | `docs/PLAN.md` |
| Only each shop's own manuals are stored, searched and quoted | the wall between shops; module rule | `CLAUDE.md`, business plan |
| Slice 6.1 searches with Postgres full-text search, not embeddings | no embedding service is set up; full text is enough for page lookups and is testable offline. pgvector can come later without changing the screens | overseer 2026-12-31, `docs/DECISIONS.md` |
| Answers go through the ai module's service, allowance and log | one place for model calls, cost and the "everything is logged" rule | `modules/ai/SPEC.md` |
| An answer must cite a manual and page, or say it couldn't find it | a made-up answer about a machine is worse than none | overseer 2026-12-31 |
| Photos and "past fixes from closed jobs" wait for slice 6.2 | keep 6.1 small; both need more design | overseer 2026-12-31 |

## In scope / not in scope

**In:** upload a PDF manual (title, make, model), turn it into searchable pages on our side,
list, search, open a page, archive; ask a question and get a cited answer; the setup step; the fake
shop's sample manual.

**Not in (and where it goes instead):** photo questions and past fixes from closed jobs (6.2);
linking a manual to a customer's machine record (6.2, through a customers view); embeddings
(later); scanned PDFs with no text layer (refused with a message in 6.1; text recognition later);
the how-to manual for using HorseBenchSuite (that's `docs/manual/`, not this module).

## Tables

| Table | What one row is | Columns (type, rule) | Client data? |
| --- | --- | --- | --- |
| `manuals` | one uploaded manual | `id`, `client_id`, `title` text 1–120, `make` text ≤ 60, `model` text ≤ 60, `file_path` text (storage), `file_bytes` int ≤ 50 MB, `pages` int, `status` text ('processing', 'ready', 'failed'), `failed_reason` text, `archived_at`, `created_by`, `created_at`, `updated_at` | yes |
| `manual_pages` | the text of one page | `id`, `client_id`, `manual_id`, `page` int ≥ 1 (unique per manual), `body` text, `search` tsvector (generated, English) | yes |

Files live in a private storage bucket `manuals`, path `<client_id>/<manual_id>.pdf`, readable only by
people in that business.

## Functions and views offered to other modules

| Name | Inputs | Returns or does | Who will use it |
| --- | --- | --- | --- |
| `manuals_search(q text, max int)` | words to look for | the caller's own business's best pages: manual id, title, make, model, page, a short snippet, the page's full text (for the ai service, so a number isn't cut off), rank; a page matches on any of the words (more matches rank higher); archived manuals left out | the Manuals page; the ai service for answers |
| `manuals_setup_status()` | — | 'done' when the business has at least one ready manual, else 'not done' | foundation's setup list |
| `manuals_v1` (view) | — | the business's manuals (no file path) | ai catalog later |

## Rules to enforce

| Rule | Blocked case | Message |
| --- | --- | --- |
| Module on | the Manuals add-on is off for the business | "Manuals isn't turned on for your business." |
| Who uploads and archives | a person without the `manuals` switch (on by default for admin and office, off for techs) | "You can't add or archive manuals. Ask an admin to turn it on for you." |
| PDF only | another file type | "Upload a PDF." |
| Size | over 50 MB | "That file is too big. Keep it under 50 MB." |
| Text layer | a PDF with no readable text (scanned) | status 'failed': "We couldn't read any text in this PDF. Scanned manuals aren't supported yet." |
| Title | blank or over 120 characters | "Give the manual a title of 120 characters or fewer." |
| Make and model | over 60 characters | "Keep the make and model to 60 characters or fewer." |
| Own business only | reading, searching or opening another business's manual or file | nothing shown (not found) |
| Cited answers | the model's answer names no page from the search results it was given, or a page it wasn't given | the answer isn't shown: "I couldn't find that in your manuals." (logged) |
| Allowance and AI on | as in the ai module | the ai module's words |
| Archived | an archived manual is not searched or quoted; it can be put back | — |

Anyone in the business with the module on can list, search, open pages and ask.

## Screens

| Screen | Layout | What it must do |
| --- | --- | --- |
| Manuals (`/m/manuals`) | list | title, make, model, pages, status, added; a search box; Add manual (with the switch); Archived filter |
| Add manual | form | title, make, model, PDF file; shows "Processing…" until ready or failed with the reason |
| Manual page | detail | the manual's details, its page list, open the PDF at a page; Archive / Put back |
| Search results | list | manual, page, snippet with the words marked; click opens that page |
| Ask the manuals | chat panel on the Manuals page (desktop, tablet, phone) | a question box; the answer with "From: <title>, page N" links; "I couldn't find that in your manuals." when there's no cited answer; the cost shows in AI usage like any question |

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** no · **After:** foundation · **Add-on:** yes

| What the owner enters or imports | Saved in | Missing means (blocked feature and its message) |
| --- | --- | --- |
| at least one manual | `manuals` | Ask has nothing to search: "Add a manual first." |

`manuals_setup_status()` says "done" when: the business has at least one manual with status 'ready'
that isn't archived.

## Tests: how "done" is checked

| Test | File | Passes when |
| --- | --- | --- |
| Rules above, each tried and broken | `db/tests/manuals.sql` | every block and message as listed |
| Isolation | `db/tests/manuals_isolation.sql` and foundation's isolation test | Other Shop sees no Grand River manual, page, search hit or file, and the reverse |
| Search | `db/tests/manuals_search.sql` | the sample manual's "torque" page ranks first; archived manuals give no hits |
| Converter | `service/tests/test_convert.py` | a 3-page text PDF gives 3 pages with the right text; a scanned PDF fails with the reason; a non-PDF is refused |
| Cited answer | ai service tests with the fake model | a cited answer is shown with its page; an answer citing a page it wasn't given is replaced by "I couldn't find that in your manuals."; every question is logged and counted |
| Setup check | `db/tests/manuals.sql` | 'not done' for a new business, 'done' for the fake shop |
| Screens | e2e spec (shell places it) | Dana adds a PDF, sees it ready, searches "torque", opens page 2; a tech asks and sees the page link; a tech has no Add manual button |
| Known answer | `tests/known_answer/` new step | the fake shop's sample manual answers its fixed question with its page |

The fake shop gets one sample manual written for the test (no outside copyrighted text): "Grand
River Shop Compressor GR-200 Service Manual", 3 pages; page 2 holds "Torque the head bolts to 35 ft-lb."

## Done when

- [ ] Every test above passes, and the full suite and the isolation test pass
- [ ] MODULE.md describes what's built; DEPENDENCIES.md lists `manuals_search` and its readers
- [ ] The setup list shows the Manuals step for a business with the add-on on

## Open questions for Derek

1. The manuals AI allowance and top-up packs (the plan's "about 4 cents a question") use the shop's
   existing AI allowance in 6.1. Separate pricing later?

## Changes

- 2026-12-31: first version, approved by the overseer under Derek's go-ahead of 2026-12-31.
- 2026-12-31: `manuals_search` also returns each page's full text and matches on any word (ai's request: a snippet can cut off the number asked about; all-words matching found nothing for the torque question).
