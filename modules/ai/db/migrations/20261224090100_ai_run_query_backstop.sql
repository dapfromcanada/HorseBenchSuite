-- ai: the 5-second limit holds in plain SQL too (outside audit 2026-12-24, finding D4).
--
-- ai_run_query has `set statement_timeout = '5s'`. The API starts that limit with the request,
-- so through the API a slow question stops at 5 s ("That question is too big..."). But a
-- function's own setting doesn't start a timer for a statement already running: called in plain
-- SQL, the same query ran on (the audit stopped it at 40 s).
--
-- Postgres 17 starts transaction_timeout as soon as it is set, so the function now also sets
-- 6 seconds as a backstop. Through the API the 5-second limit still answers first, with the same
-- words; anywhere else the query is stopped by 6 s and that connection is ended. When the
-- function returns, the setting goes back and the timer stops. A same-function setting only: no
-- table, view or rule changes, and nothing callers see, so the module version stays as it is.

alter function public.ai_run_query(uuid) set transaction_timeout = '6s';
