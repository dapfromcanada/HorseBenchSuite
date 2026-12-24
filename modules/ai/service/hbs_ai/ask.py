"""One question, start to end (modules/ai/SPEC.md, "In scope": the AI service).

  1. The question: 1-500 characters, or "Type a question." / "Keep the question under 500
     characters." (nothing asked, nothing logged).
  2. ai_check_ask() AS THE PERSON (their token): signed in, active, AI on, allowance left.
     Over the allowance: logged as 'over_allowance', cost 0, and the database's message shown.
  3. The model writes ONE query from the question and the catalog (ai_catalog).
  4. The guard checks it: refused -> logged 'refused', "I couldn't answer that one...".
  5. Our side holds the checked query (ai_hold_query) for this person only, for one minute.
  6. The person's own token runs it: GET ai_run_query = a READ ONLY transaction, 5 seconds,
     their row rules. Over 5 s or over 200 rows -> "That question is too big...". Nothing they
     can see (no rows, all empty, or the view refuses them) -> "I couldn't find anything you
     can see about that."
  7. The model words the answer from the rows, with money (columns ending _cents) as dollars:
     "$161,471.87", never "16147187" (AUDIT_LOG X6). Its text is shown, never run. The rows
     under "How I got this" stay as the query gave them.
  8. ai_log_question writes the one agent_log row with the tokens; the database works out the
     cost. If the log can't be written, the person gets no answer (everything is logged).

The speed limit and the allowance hold (budget.py, AUDIT_LOG X5): after step 2, a person past 10
model uses a minute is refused (MSG_TOO_FAST, nothing logged); before each model call its worst
cost is held, and a question the allowance can't cover is logged 'over_allowance' instead.

Every question that passes step 2 and the speed limit gets exactly one agent_log row. Text the person sees and the
log never hold a key: every secret the service has is scrubbed out first.
"""

from __future__ import annotations

import json
import re
import sys
from dataclasses import asdict, dataclass, field
from decimal import Decimal, InvalidOperation

from . import guard
from .budget import Budget, CantCheck, Refused
from .models import NONE, Model, ModelFailed
from .settings import Settings
from .supabase import Api, ApiError

MAX_QUESTION = 500
MAX_ROWS = 200

MSG_TYPE = "Type a question."
MSG_LONG = "Keep the question under 500 characters."
MSG_SIGN_IN = "Sign in to your business first."
MSG_AI_OFF = "AI help isn't turned on for this business."
MSG_REPHRASE = "I couldn't answer that one. Try asking it another way."
MSG_NOTHING = "I couldn't find anything you can see about that."
MSG_TOO_BIG = "That question is too big. Try narrowing it, for example to one month."
# Not in the SPEC; approved by Derek 2026-12-17 (docs/DECISIONS.md).
MSG_BROKEN = "AI help isn't working right now. Try again later."
# The speed limit (budget.py, AUDIT_LOG X5). Not in the SPEC; approved by Derek 2026-12-18 (docs/DECISIONS.md).
MSG_TOO_FAST = "You're asking too fast. Wait a minute, then try again."

UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
ALLOWANCE_PREFIX = "Your shop has used this month's AI allowance."
PASS_THROUGH = {MSG_SIGN_IN, MSG_AI_OFF}


@dataclass
class Result:
    """What the person gets. `message` is the answer or why not; `sql` and `rows` are for
    "How I got this" (answered only)."""
    status: str                   # answered, refused, over_allowance, no_answer, error, not_asked
    message: str
    sql: str | None = None
    rows: list[dict] | None = None
    log_id: str | None = None
    cost_tokens: tuple[int, int] = field(default=(0, 0))

    def public(self) -> dict:
        d = asdict(self)
        d.pop("cost_tokens")
        return d


def _dollars(value: object) -> object:
    if value is None or isinstance(value, bool):
        return value
    try:
        cents = Decimal(str(value))
    except InvalidOperation:
        return value
    if cents != cents.to_integral_value():
        return value
    sign = "-" if cents < 0 else ""
    return f"{sign}${abs(cents) / 100:,.2f}"


def money_as_dollars(rows: list[dict]) -> list[dict]:
    """Columns ending _cents become dollars, named without _cents ("total_cents": 16147187 ->
    "total": "$161,471.87"), unless that name is already in the row. Anything that isn't a
    whole number is left as it is. Other columns are untouched."""
    out: list[dict] = []
    for row in rows:
        new: dict = {}
        for key, value in row.items():
            if isinstance(key, str) and key.endswith("_cents") and len(key) > 6:
                money = _dollars(value)
                if money is value and value is not None:
                    new[key] = value
                    continue
                plain = key[:-6]
                new[plain if plain not in row else key] = money
            else:
                new[key] = value
        out.append(new)
    return out


def _log(text: str) -> None:
    print(f"ai service: {text}", file=sys.stderr)


class Asker:
    def __init__(self, settings: Settings, model: Model, api: Api | None = None,
                 budget: Budget | None = None) -> None:
        self.settings = settings
        self.model = model
        self.api = api or Api(settings)
        self.budget = budget or Budget(self.api)

    # -------------------------------------------------------------- helpers
    def scrub(self, text: str | None) -> str | None:
        if text is None:
            return None
        for secret in self.settings.secrets():
            text = text.replace(secret, "[hidden]")
        return text

    def catalog(self) -> tuple[str, set[str]]:
        rows = self.api.select_as_service(
            "ai_catalog?select=view_name,description,columns&order=view_name")
        lines: list[str] = []
        views: set[str] = set()
        for r in rows if isinstance(rows, list) else []:
            views.add(r["view_name"])
            lines.append(f"{r['view_name']}: {r['description']}")
            for c in r.get("columns") or []:
                lines.append(f"  - {c.get('name')}: {c.get('meaning')}")
        if not views:
            raise ApiError(0, "catalog", "the catalog is empty")
        return "\n".join(lines), views

    def write_log(self, client_id: str, user_id: str, question: str, status: str, *,
                  sql: str | None = None, row_count: int | None = None, answer: str | None = None,
                  reason: str | None = None, tokens: tuple[int, int] = (0, 0),
                  model: str | None = None) -> str:
        used = model if model is not None else (self.model.name if any(tokens) else None)
        new_id = self.api.rpc_as_service("ai_log_question", {
            "client_id": client_id, "user_id": user_id, "question": question, "status": status,
            "sql": self.scrub(sql), "row_count": row_count, "answer": self.scrub(answer),
            "reason": self.scrub(reason), "model": used,
            "input_tokens": tokens[0], "output_tokens": tokens[1]})
        return str(new_id)

    # -------------------------------------------------------------- one question
    def ask(self, token: str, question: str) -> Result:
        q = (question or "").strip()
        if not q:
            return Result("not_asked", MSG_TYPE)
        if len(q) > MAX_QUESTION:
            return Result("not_asked", MSG_LONG)
        if not token:
            return Result("not_asked", MSG_SIGN_IN)

        # 2. The person, the add-on and the allowance: as the person.
        try:
            rows = self.api.rpc_as_person(token, "ai_check_ask")
        except ApiError as e:
            if e.code == "53400" and e.message.startswith(ALLOWANCE_PREFIX):
                return self._over_allowance(token, q, e.message)
            if e.message in PASS_THROUGH:
                return Result("not_asked", e.message)
            if e.status in (401, 403) or e.code in ("42501", "PGRST301", "PGRST302"):
                return Result("not_asked", MSG_SIGN_IN)
            _log(f"ai_check_ask failed: HTTP {e.status} {e.code}")
            return Result("not_asked", MSG_BROKEN)
        if not isinstance(rows, list) or len(rows) != 1:
            return Result("not_asked", MSG_SIGN_IN)
        client_id, user_id = rows[0]["client_id"], rows[0]["user_id"]
        if not self.budget.admit(user_id):
            _log("a question refused: over the speed limit")
            return Result("not_asked", MSG_TOO_FAST)
        hold = self.budget.hold(client_id, token)
        try:
            return self._answer(token, q, client_id, user_id, hold)
        finally:
            hold.done()  # normally already dropped with the log row (settle)

    def _over_allowance(self, token: str, q: str, message: str) -> Result:
        user_id = self.api.person_id(token)
        if not user_id or not UUID.fullmatch(user_id):
            return Result("not_asked", MSG_SIGN_IN)
        found = self.api.select_as_service(f"users?select=client_id&id=eq.{user_id}")
        if not found:
            return Result("not_asked", MSG_SIGN_IN)
        if not self.budget.admit(user_id):
            return Result("not_asked", MSG_TOO_FAST)
        try:
            log_id = self.write_log(found[0]["client_id"], user_id, q, "over_allowance",
                                    reason="this month's allowance is used")
        except ApiError as e:
            _log(f"logging over_allowance failed: HTTP {e.status} {e.code}")
            return Result("error", MSG_BROKEN)
        return Result("over_allowance", message, log_id=log_id)

    def _answer(self, token: str, q: str, client_id: str, user_id: str, hold=None) -> Result:
        tin = tout = 0

        def finish(status: str, message: str, *, sql: str | None = None, rows: list | None = None,
                   row_count: int | None = None, answer: str | None = None,
                   reason: str | None = None) -> Result:
            def write() -> str:
                return self.write_log(client_id, user_id, q, status, sql=sql, row_count=row_count,
                                      answer=answer, reason=reason, tokens=(tin, tout))
            try:
                log_id = hold.settle(write) if hold is not None else write()
            except ApiError as e:
                _log(f"logging failed: HTTP {e.status} {e.code}")
                return Result("error", MSG_BROKEN)
            if status != "answered":
                sql, rows = None, None
            return Result(status, self.scrub(message), sql=self.scrub(sql), rows=rows,
                          log_id=log_id, cost_tokens=(tin, tout))

        # 3. The model writes one query.
        try:
            catalog_text, views = self.catalog()
        except ApiError as e:
            _log(f"reading the catalog failed: HTTP {e.status} {e.code}")
            return finish("error", MSG_BROKEN, reason="the catalog couldn't be read")
        try:
            reply = self.model.write_query(q, catalog_text, hold=hold)
        except Refused as e:
            return finish("over_allowance", e.message, reason="this month's allowance can't cover it")
        except CantCheck as e:
            return finish("error", MSG_BROKEN, reason=str(e))
        except ModelFailed as e:
            return finish("error", MSG_BROKEN, reason=str(e))
        tin, tout = tin + reply.input_tokens, tout + reply.output_tokens
        written = self.scrub(reply.text.strip()) or ""
        if written.upper().rstrip(".") == NONE or not written:
            return finish("no_answer", MSG_REPHRASE, reason="no view answers the question")

        # 4. The guard.
        try:
            sql = guard.check(written, views)
        except guard.Refused as r:
            return finish("refused", MSG_REPHRASE, sql=written, reason=f"guard: {r.reason}")

        # 5-6. Hold it for this person, then run it with their token, read-only.
        try:
            ticket = self.api.rpc_as_service("ai_hold_query", {"user_id": user_id, "sql": sql})
            result = self.api.rpc_as_person(token, "ai_run_query", {"ticket": ticket},
                                            read_only=True)
        except ApiError as e:
            if e.code == "57014":
                return finish("refused", MSG_TOO_BIG, sql=sql, reason="the query ran over 5 seconds")
            if e.code == "42501":
                return finish("no_answer", MSG_NOTHING, sql=sql, row_count=0,
                              reason="the person can't read that view")
            _log(f"running the query failed: HTTP {e.status} {e.code}")
            return finish("error", MSG_REPHRASE, sql=sql,
                          reason=f"the query failed ({e.code or e.status})")
        if not isinstance(result, list):
            return finish("error", MSG_REPHRASE, sql=sql, reason="the query gave no rows list")
        if len(result) > MAX_ROWS:
            return finish("refused", MSG_TOO_BIG, sql=sql, reason="more than 200 rows")
        if not result or all(v is None for r in result for v in r.values()):
            return finish("no_answer", MSG_NOTHING, sql=sql, row_count=len(result),
                          reason="nothing the person can see")

        # 7. The model words the answer. Shown, never run.
        try:
            worded = self.model.word_answer(q, sql, money_as_dollars(result), hold=hold)
        except Refused as e:
            return finish("over_allowance", e.message, sql=sql, row_count=len(result),
                          reason="this month's allowance can't cover it")
        except CantCheck as e:
            return finish("error", MSG_BROKEN, sql=sql, row_count=len(result), reason=str(e))
        except ModelFailed as e:
            return finish("error", MSG_BROKEN, sql=sql, row_count=len(result), reason=str(e))
        tin, tout = tin + worded.input_tokens, tout + worded.output_tokens
        answer = self.scrub(worded.text.strip()) or MSG_REPHRASE
        return finish("answered", answer, sql=sql, rows=result, row_count=len(result),
                      answer=answer)


def result_json(result: Result) -> str:
    return json.dumps(result.public(), default=str)
