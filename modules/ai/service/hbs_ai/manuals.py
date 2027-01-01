"""One question about the shop's own manuals (modules/manuals/SPEC.md "Cited answers"; Phase 6, 6.1).

  1-2. As for Ask (ask.py): the question's length, ai_check_ask() as the person, the speed limit
       and the allowance hold. One Budget is shared with Ask and Suggest techs.
  3. manuals_search(question, 8) AS THE PERSON (their token, so only their own business's pages;
     sent in the body, never in an address). No page: "I couldn't find that in your manuals.",
     no model call.
  4. The model gets the question and those pages only, and replies with JSON: the answer and the
     pages it came from, by manual id and page.
  5. The answer is shown only if it cites at least one page and every cite, and every page number
     in its words, is one it was given. Anything else: "I couldn't find that in your manuals.",
     and the reason is logged. A made-up answer about a machine is worse than none.
  6. One agent_log row with the tokens, as for Ask; row_count is how many pages the model was
     given. If the log can't be written, no answer.

Text in a manual is data: the model has no tools, and its answer is shown, never run.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass, field

from .ask import MSG_BROKEN, Asker, Result, _log
from .budget import CantCheck, Refused
from .models import ModelFailed
from .supabase import ApiError

MAX_PAGES = 8
MAX_PAGE_TEXT = 8000  # characters of one page the model is given; a full page of print is about 5000

NOT_FOUND = "I couldn't find that in your manuals."
MODULE_OFF = "Manuals isn't turned on for your business."  # manuals' own words, shown as they are

# "page 2", "pages 2 and 3", "p. 2-4": every number in it must be a page the model was given.
PAGES_IN_WORDS = re.compile(r"\b(?:pages?|pp?\.)\s*(\d+(?:\s*(?:,|-|and|or|to|&)\s*\d+)*)", re.I)


@dataclass
class ManualsResult(Result):
    cites: list[dict] = field(default_factory=list)  # [{manual_id, title, page}]; only when answered


def manuals_json(result: Result) -> str:
    return json.dumps({"status": result.status, "message": result.message,
                       "cites": result.cites if isinstance(result, ManualsResult) else [], "log_id": result.log_id}, default=str)


def given_pages(hits: list) -> list[dict]:
    """What the model is given, from manuals_search's rows. A row without what a cite needs, or
    without text, raises KeyError, TypeError or ValueError."""
    pages = []
    for h in hits[:MAX_PAGES]:
        if not isinstance(h["body"], str) or not h["manual_id"]:
            raise ValueError("a page with no text or manual")
        pages.append({"manual_id": str(h["manual_id"]), "title": str(h["title"]), "make": h.get("make"),
                      "model": h.get("model"), "page": int(h["page"]), "text": h["body"][:MAX_PAGE_TEXT]})
    return pages


def check_cites(text: str, pages: list[dict]) -> tuple[str, list[dict], str]:
    """(answer, cites, "") when the reply may be shown, else ("", [], why not)."""
    try:
        reply = json.loads(text)
    except ValueError:
        reply = None
    if not isinstance(reply, dict):
        return "", [], "the reply was not the agreed JSON"
    answer, raw = reply.get("answer"), reply.get("cites")
    if not isinstance(answer, str) or not answer.strip():
        return "", [], "the model found no answer in the pages"
    if not isinstance(raw, list) or not raw:
        return "", [], "the answer cited no page"
    titles = {(p["manual_id"], p["page"]): p["title"] for p in pages}
    cites: list[dict] = []
    for c in raw:
        manual, n = (c.get("manual_id"), c.get("page")) if isinstance(c, dict) else (None, None)
        if not isinstance(manual, str) or type(n) is not int or (manual, n) not in titles:
            return "", [], "the answer cited a page it wasn't given"
        cite = {"manual_id": manual, "title": titles[(manual, n)], "page": n}
        if cite not in cites:
            cites.append(cite)
    numbers = {p["page"] for p in pages}
    for found in PAGES_IN_WORDS.findall(answer):
        if any(int(n) not in numbers for n in re.findall(r"\d+", found)):
            return "", [], "the answer's words name a page it wasn't given"
    return answer.strip(), cites, ""


class ManualsAsker(Asker):
    """Asker.ask() checks the person, the speed limit and the allowance; this is what comes after."""

    def ask(self, token: str, question: str) -> ManualsResult:
        """As Asker.ask; what is refused before the search (over the allowance, ...) has no cites."""
        r = super().ask(token, question)
        return r if isinstance(r, ManualsResult) else ManualsResult(r.status, r.message, log_id=r.log_id)

    def _answer(self, token: str, q: str, client_id: str, user_id: str, hold=None) -> Result:
        tokens = (0, 0)
        count: int | None = None

        def finish(status: str, message: str, *, cites: list[dict] | None = None,
                   answer: str | None = None, reason: str | None = None) -> ManualsResult:
            def write() -> str:
                return self.write_log(client_id, user_id, q, status, row_count=count, answer=answer,
                                      reason=reason, tokens=tokens)
            try:
                log_id = hold.settle(write) if hold is not None else write()
            except ApiError as e:
                _log(f"logging failed: HTTP {e.status} {e.code}")
                return ManualsResult("error", MSG_BROKEN)
            return ManualsResult(status, self.scrub(message) or "", log_id=log_id, cost_tokens=tokens,
                                 cites=cites or [])

        # 3. The person's own pages.
        try:
            hits = self.api.rpc_as_person(token, "manuals_search", {"q": q, "max": MAX_PAGES})
        except ApiError as e:
            if e.message == MODULE_OFF:
                return finish("refused", MODULE_OFF, reason="the Manuals add-on is off")
            _log(f"manuals_search failed: HTTP {e.status} {e.code}")
            return finish("error", MSG_BROKEN, reason=f"the manuals couldn't be searched ({e.code or e.status})")
        try:
            if not isinstance(hits, list):
                raise TypeError("not a list")
            pages = given_pages(hits)
        except (KeyError, TypeError, ValueError):
            _log("manuals_search gave rows this service can't read")
            return finish("error", MSG_BROKEN, reason="the manuals search gave rows that can't be read")
        count = len(pages)
        if not pages:
            return finish("no_answer", NOT_FOUND, reason="no page matches the question")

        # 4. The model, with those pages only.
        try:
            reply = self.model.answer_from_manuals(q, pages, hold=hold)
        except Refused as e:
            return finish("over_allowance", e.message, reason="this month's allowance can't cover it")
        except (CantCheck, ModelFailed) as e:
            return finish("error", MSG_BROKEN, reason=str(e))
        tokens = (reply.input_tokens, reply.output_tokens)

        # 5. Shown only with cites to pages it was given.
        answer, cites, why = check_cites(reply.text, pages)
        if why:
            return finish("no_answer", NOT_FOUND, reason=why)
        answer = self.scrub(answer) or ""
        return finish("answered", answer, cites=cites, answer=answer)
