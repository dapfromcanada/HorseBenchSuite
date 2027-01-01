# MODULE: manuals

**Version:** 0.1.1 · **Status:** slice 6.1 built and merged in main (b55780d, with the fixes from f35a0b9); shell has wired `/m/manuals/*`, the seed and the e2e tests. 0.1.1 (Phase 6 audit fixes E4, E6, E10, E11, E14) on branch `manuals/audit-phase6`; one open request (foundation's audit rule) · **Last verified against code:** `manuals/audit-phase6` (2027-01-01)
**Owner of:** `manuals`, `manual_pages`, storage bucket `manuals` · **Depends on:** foundation (a997272: `foundation_caller_can('manuals')`)

Keep this file short: two pages at most. It describes what the code does now, not plans.

## What it does, in one sentence

A business uploads its equipment manuals as PDFs; our converter reads the text page by page, and
people search them (and ai answers questions from them) inside their own business only.

## Tables it owns

| Table | What one row is | Key columns |
| --- | --- | --- |
| `manuals` | One uploaded PDF | `id`, `client_id`, `title` (1-120), `make`, `model` (60 max), `file_path` (`<client_id>/<id>.pdf`, set by the rule), `file_bytes` (1 to 50 MB), `pages`, `status` (processing, ready, failed), `failed_reason`, `archived_at`, `created_by` |
| `manual_pages` | The text of one page | `manual_id`, `client_id`, `page` (1+), `body`, `search` (generated English tsvector, GIN index); unique (`manual_id`, `page`) |

Both are behind `foundation_protect_table` (the client wall) and, since 0.1.1, a restrictive read
policy `manuals_module_on`: with Manuals off the app reads no rows. `manuals` keeps foundation's
audit trail (trigger `manuals_audit`: who added or archived a manual). `manual_pages` has none, on
purpose (overseer, 2027-01-01): only our converter writes pages, and a whole page per audit row
would bloat `audit_log`.

## What it reads from other modules

| View or function | Owner | Why |
| --- | --- | --- |
| `foundation_module_is_on('manuals')`, `foundation_caller_can('manuals')`, `foundation_current_client_id()` | foundation | Module switch, the "manuals" permission, own folder in the bucket |
| `foundation_protect_table`, `foundation_register_setup_step` | foundation | Wall and setup step |

## What it offers other modules

| View or function | Columns or inputs | Who uses it |
| --- | --- | --- |
| `manuals_search(q, max default 10)` | (`manual_id`, `title`, `make`, `model`, `page`, `snippet`, `body`, `rank`); any word matches, rank = words matched + ts_rank; only ready, unarchived; max clamped 1-50; snippet marks hits with chr(1)/chr(2); Manuals off gives the off words (42501) | ai (`POST /manuals/ask`, max 8); the search screen |
| `manuals_v1` | `id`, `client_id`, `title`, `make`, `model`, `pages`, `status`, `failed_reason`, `archived_at`, `created_by`, `created_at`, `updated_at` (no file path) | nobody yet |
| `manuals_setup_status()` | (`done`, `missing`) | `foundation_setup_overview()` (step "Manuals", optional, add-on) |
| `manuals_add(title, make, model, file_name, file_bytes)` → id; `manuals_set_archived(id, archived)` | | manuals' screens |
| `manuals_save_pages(id, pages text[])` → 'ready' or 'failed'; `manuals_mark_failed(id, reason)` | service_role only | the converter service |

## Rules it enforces

| Rule | Where | Test |
| --- | --- | --- |
| Manuals off: no add, archive, search, file read, or read of the tables and `manuals_v1` | `manuals_check_can_change`, `manuals_search`, bucket policies, policy `manuals_module_on` | manuals.sql |
| Only people with "manuals" add or archive | `manuals_check_can_change`, trigger `manuals_rules`, bucket add policy | manuals.sql |
| PDF only, 50 MB max; title 1-120, make/model 60 | `manuals_add`, `manuals_rules`, bucket config | manuals.sql, rules.test.ts |
| Only our side sets status, pages, file path; nobody deletes from the app | `manuals_rules`, `manuals_ours_only` | manuals.sql |
| Upload only into own folder, only for a manual still processing | bucket policy `manuals_files_add` | manuals.sql, manuals_isolation.sql |
| A PDF with no text (scanned) fails with words | `manuals_save_pages`, converter | manuals.sql, test_convert.py |
| A file whose streams unpack past 50 MB in all fails ("This file is too big to read."), never unpacked in full | `pdf_text` (`MAX_UNPACKED`, `TooBig`) | test_convert.py `CompressionBomb` |
| A Content-Length that's missing, negative, not a number or over the limit gets 400, unread | `server.py` | test_server_body.py |
| A business sees only its own manuals, pages, hits and files | wall, policies, security-invoker search/view | manuals_isolation.sql (40) |

## Converter service (`service/`)

Standard library only. `hbs_manuals.pdf_text` reads PDF text (Flate/LZW/A85/hex, object and
xref streams, ToUnicode, encodings, widths for spacing). `python -m hbs_manuals.convert [--json]
FILE` exits 0 ready, 2 failed, 3 could not run. `python -m hbs_manuals.server` (port 8788):
`POST /convert {manual_id}` with the person's token; `--pending` reads every processing manual.
Sample manuals for both fake shops: `service/sample/` (`make_sample.py --check`).

## Screens

| Screen | Layout | File in `ui/` |
| --- | --- | --- |
| Manuals (list, search with highlighted hits, Ask panel) | list | `ManualsPage.tsx` |
| Add manual (title, make, model, PDF; shows the read result) | form | `AddManual.tsx` |
| Manual (facts, Pages tab, `?page=N`, open PDF, Archive / Put back) | detail | `ManualDetail.tsx` |

Routes `ManualsRoutes` in `index.tsx` under `/m/manuals`. Rules and words in `rules.ts`.
The app's type check covers only `apps/web/src`, so `ui/tsconfig.check.json` checks these
screens: `cd apps/web; npx tsc -p ../../modules/manuals/ui/tsconfig.check.json`.

## Open requests

| Issue | From | What | Status |
| --- | --- | --- | --- |
| mail 2027-01-01 | manuals → foundation | Add `manuals` to `foundation_audit_rule` as 'office' (the overseer asked foundation for manuals only); until then foundation_audit_permissions.sql fails "every audited table has a rule" and only admins read its audit rows | sent |

## Known limits

- Scanned PDFs (pictures only) are not read; they fail with words. No OCR.
- Encrypted PDFs fail ("locked with a password").
- Picture streams (DCT, JPX, CCITT, JBIG2) aren't unpacked, so they don't count toward the 50 MB.

## Changes

- 2026-12-01: folder created, nothing built yet
- 2026-12-31: slice 6.1: tables, bucket, search, view, setup step, converter service, sample manuals, screens
- 2027-01-01: shell's notes: Manuals marked built (menu); make_sample.py without a BOM; the file-count test counts only its own file; sample_manuals.json kept LF
- 2027-01-01: 0.1.1, Phase 6 audit: E4 unpacking capped at 50 MB per file; E14 bad Content-Length refused; E6 off hides the tables; E11 audit trigger on manuals (not manual_pages, overseer); E10 open requests and known limits brought up to date
