"""One press of "Suggest techs", start to end (modules/ai/SPEC.md "Phase 4, part 2").

  1. ai_suggest_context(10) AS THE PERSON (their token, a read-only GET): office or admin, a
     person (not an agent's token), AI on. It lists each open job, the people scheduling allows
     for it on each of the next 10 work days (scheduling_who_can_do), and who is booked when.
  2. ai_check_ask() as the person: the allowance. Used up -> the press is logged
     'over_allowance' (cost 0) and the database's message shown; the model is not called.
  3. The model picks: one person, day and start time per job, as JSON. Text only; never run.
  4. The service keeps only picks from the lists it gave: the job was shown, the day is in that
     job's list and the person is listed for that job on that day (the certification check is
     scheduling's, never the model's), a real time that fits the work day with the job's
     expected minutes, no overlap with a booked timed job or another pick, each job once, a
     reason. Everything else is dropped and counted.
  5. ai_save_suggestions (our side) checks the kept picks again, saves them as 'proposed' and
     writes the one agent_log row with the cost and every drop (the service's and its own).
     If that can't be written, the person sees no suggestions (everything is logged).

Nothing is scheduled here: a person approves each suggestion on the Schedule screen.
"""

from __future__ import annotations

import json
import re
import sys
from dataclasses import asdict, dataclass

from .ask import (ALLOWANCE_PREFIX, MSG_AI_OFF, MSG_BROKEN, MSG_SIGN_IN, MSG_TOO_FAST, UUID)
from .budget import Budget, CantCheck, Refused
from .models import Model, ModelFailed
from .settings import Settings
from .supabase import Api, ApiError

DAYS = 10
MAX_REASON = 200
TIME = re.compile(r"^([01]?\d|2[0-3]):([0-5]\d)$")

# The database's words, shown as they are (scheduling's and foundation's).
MSG_OFFICE = "Only an admin or office staff can change the schedule."
MSG_PERSON = "A person has to do this."
PASS_THROUGH = {MSG_SIGN_IN, MSG_AI_OFF, MSG_OFFICE, MSG_PERSON}


def _log(text: str) -> None:
    print(f"ai service: {text}", file=sys.stderr)


def _plural(n: int, one: str, many: str) -> str:
    return f"{n} {one if n == 1 else many}"


def count_sentence(saved: int, open_jobs: int, no_one_free: int) -> str:
    """SPEC: "12 suggestions for 15 open jobs. 3 jobs have no certified person free in the next
    10 work days." (the second sentence only when there are such jobs)."""
    text = f"{_plural(saved, 'suggestion', 'suggestions')} for {_plural(open_jobs, 'open job', 'open jobs')}."
    if no_one_free:
        verb = "has" if no_one_free == 1 else "have"
        text += (f" {_plural(no_one_free, 'job', 'jobs')} {verb} no certified person free"
                 f" in the next {DAYS} work days.")
    return text


@dataclass
class SuggestResult:
    status: str                    # suggested, over_allowance, error, not_asked
    message: str
    agent_log_id: str | None = None
    saved: int = 0
    dropped: int = 0
    open_jobs: int = 0
    no_one_free: int = 0

    def public(self) -> dict:
        return asdict(self)


def _minutes(hhmm: str) -> int:
    h, m = hhmm.split(":")[:2]
    return int(h) * 60 + int(m)


class Plan:
    """What the person was shown (the context), as lookups for checking the model's picks."""

    def __init__(self, context: dict) -> None:
        wd = context.get("work_day") or {}
        self.starts = _minutes(wd.get("starts", "08:00"))
        self.ends = _minutes(wd.get("ends", "17:00"))
        self.jobs: dict[str, dict] = {}
        for job in context.get("jobs") or []:
            days = {d["day"]: {p["user_id"] for p in d.get("people") or []} for d in job.get("days") or []}
            self.jobs[str(job["job_id"])] = {"minutes": job.get("expected_minutes"), "days": days}
        self.busy: dict[tuple[str, str], list[tuple[int, int]]] = {}
        for b in context.get("booked") or []:
            if b.get("start_time") and b.get("minutes") is not None:
                s = _minutes(b["start_time"])
                self.busy.setdefault((str(b["user_id"]), b["day"]), []).append((s, s + int(b["minutes"])))

    def overlaps(self, user: str, day: str, s: int, e: int) -> bool:
        return any(bs < e and be > s for bs, be in self.busy.get((user, day), []))

    def has_a_slot(self, job_id: str) -> bool:
        """Some listed person, some listed day, has a free gap the job's length (booked jobs
        only). Jobs with no expected minutes have no slot: a time can't be checked."""
        job = self.jobs[job_id]
        need = job["minutes"]
        if need is None:
            return False
        for day, people in job["days"].items():
            for user in people:
                t = self.starts
                for s, e in sorted(self.busy.get((user, day), [])):
                    if t + need <= s:
                        break
                    t = max(t, e)
                if t + need <= self.ends:
                    return True
        return False

    def keep(self, picks: object) -> tuple[list[dict], int, list[str]]:
        """The picks that are on the lists given, and how many were dropped and why."""
        kept: list[dict] = []
        reasons: list[str] = []
        dropped = 0
        if not isinstance(picks, list):
            return [], 0, []
        taken_jobs: set[str] = set()
        mine: dict[tuple[str, str], list[tuple[int, int]]] = {}
        for p in picks:
            why = self._problem(p, taken_jobs, mine)
            if why:
                dropped += 1
                if why not in reasons:
                    reasons.append(why)
                continue
            job_id, user, day = str(p["job_id"]), str(p["user_id"]), str(p["work_on"])
            s = _minutes(p["start_time"])
            e = s + int(self.jobs[job_id]["minutes"])
            taken_jobs.add(job_id)
            mine.setdefault((user, day), []).append((s, e))
            kept.append({"job_id": job_id, "user_id": user, "work_on": day,
                         "start_time": f"{s // 60:02d}:{s % 60:02d}",
                         "reason": " ".join(str(p["reason"]).split())[:MAX_REASON]})
        return kept, dropped, reasons

    def _problem(self, p: object, taken_jobs: set[str], mine: dict) -> str | None:
        if not isinstance(p, dict):
            return "not a pick"
        job_id, user, day = str(p.get("job_id", "")), str(p.get("user_id", "")), str(p.get("work_on", ""))
        if job_id not in self.jobs:
            return "not one of the open jobs shown"
        if job_id in taken_jobs:
            return "the same job twice"
        job = self.jobs[job_id]
        if day not in job["days"]:
            return "not one of the days shown"
        if user not in job["days"][day]:
            return "not on scheduling's list for that job and day"
        start = p.get("start_time")
        if not isinstance(start, str) or not TIME.match(start.strip()):
            return "not a real time"
        if job["minutes"] is None:
            return "no expected time"
        s = _minutes(start.strip())
        e = s + int(job["minutes"])
        if s < self.starts or e > self.ends:
            return "outside the work day"
        if self.overlaps(user, day, s, e):
            return "overlaps a booked job"
        if any(bs < e and be > s for bs, be in mine.get((user, day), [])):
            return "clashes with another suggestion"
        reason = p.get("reason")
        if not isinstance(reason, str) or not reason.strip():
            return "no reason"
        return None


class Suggester:
    def __init__(self, settings: Settings, model: Model, api: Api | None = None,
                 budget: Budget | None = None) -> None:
        self.settings = settings
        self.model = model
        self.api = api or Api(settings)
        self.budget = budget or Budget(self.api)

    def scrub(self, text: str) -> str:
        for secret in self.settings.secrets():
            text = text.replace(secret, "[hidden]")
        return text

    def _save(self, client_id: str, user_id: str, status: str, *, picks: list[dict] | None = None,
              tokens: tuple[int, int] = (0, 0), service_dropped: int = 0,
              service_reasons: list[str] | None = None) -> dict:
        rows = self.api.rpc_as_service("ai_save_suggestions", {
            "client_id": client_id, "user_id": user_id, "status": status,
            "model": self.model.name if any(tokens) else None,
            "input_tokens": tokens[0], "output_tokens": tokens[1],
            "picks": picks or [], "service_dropped": service_dropped,
            "service_reasons": service_reasons or []})
        if not isinstance(rows, list) or len(rows) != 1:
            raise ApiError(0, "save", "ai_save_suggestions gave no row")
        return rows[0]

    def suggest(self, token: str) -> SuggestResult:
        if not token:
            return SuggestResult("not_asked", MSG_SIGN_IN)

        # 1. What the person may see and choose from: as the person, read-only.
        try:
            context = self.api.rpc_as_person(token, "ai_suggest_context", {"days": DAYS}, read_only=True)
        except ApiError as e:
            if e.message in PASS_THROUGH:
                return SuggestResult("not_asked", e.message)
            if e.status in (401, 403) or e.code in ("42501", "PGRST301", "PGRST302"):
                return SuggestResult("not_asked", MSG_SIGN_IN)
            _log(f"ai_suggest_context failed: HTTP {e.status} {e.code}")
            return SuggestResult("not_asked", MSG_BROKEN)
        if not isinstance(context, dict):
            return SuggestResult("not_asked", MSG_BROKEN)
        plan = Plan(context)
        open_jobs = len(plan.jobs)
        no_one_free = sum(1 for j in plan.jobs if not plan.has_a_slot(j))

        # 2. The allowance.
        try:
            rows = self.api.rpc_as_person(token, "ai_check_ask")
        except ApiError as e:
            if e.code == "53400" and e.message.startswith(ALLOWANCE_PREFIX):
                return self._over_allowance(token, e.message)
            if e.message in PASS_THROUGH:
                return SuggestResult("not_asked", e.message)
            _log(f"ai_check_ask failed: HTTP {e.status} {e.code}")
            return SuggestResult("not_asked", MSG_BROKEN)
        if not isinstance(rows, list) or len(rows) != 1:
            return SuggestResult("not_asked", MSG_SIGN_IN)
        client_id, user_id = rows[0]["client_id"], rows[0]["user_id"]
        if not self.budget.admit(user_id):  # the speed limit (budget.py): nothing logged
            _log("a press refused: over the speed limit")
            return SuggestResult("not_asked", MSG_TOO_FAST)
        hold = self.budget.hold(client_id, token)
        try:
            return self._press(context, plan, client_id, user_id, open_jobs, no_one_free, hold)
        finally:
            hold.done()  # normally already dropped with the saved press (settle)

    def _press(self, context: dict, plan: "Plan", client_id: str, user_id: str, open_jobs: int,
               no_one_free: int, hold) -> SuggestResult:
        def logged(status: str, message: str, **kw) -> SuggestResult:
            try:
                row = hold.settle(lambda: self._save(client_id, user_id, status, **kw))
            except ApiError as e:
                _log(f"saving the press failed: HTTP {e.status} {e.code}")
                return SuggestResult("error", MSG_BROKEN)
            saved, dropped = int(row["saved"]), int(row["dropped"])
            if status == "suggested":
                message = count_sentence(saved, open_jobs, no_one_free)
            return SuggestResult(status, message, str(row["agent_log_id"]), saved, dropped,
                                 open_jobs, no_one_free)

        # Nothing to place: no model call, nothing to pay for; still logged.
        if not any(plan.has_a_slot(j) for j in plan.jobs):
            return logged("suggested", "")

        # 3. The model picks.
        try:
            reply = self.model.pick_techs(context, hold=hold)
        except Refused as e:
            return logged("over_allowance", e.message)
        except CantCheck as e:
            return logged("error", MSG_BROKEN, service_reasons=[str(e)])
        except ModelFailed:
            return logged("error", MSG_BROKEN)
        tokens = (reply.input_tokens, reply.output_tokens)
        try:
            picks = json.loads(self.scrub(reply.text))
        except ValueError:
            picks = None
        if not isinstance(picks, list):
            return logged("error", MSG_BROKEN, tokens=tokens, service_reasons=["the reply was not a list of picks"])

        # 4. Only picks from the lists given; 5. saved (and checked again) by the database.
        kept, dropped, reasons = plan.keep(picks)
        for k in kept:
            k["reason"] = self.scrub(k["reason"])
        return logged("suggested", "", picks=kept, tokens=tokens,
                      service_dropped=dropped, service_reasons=reasons)

    def _over_allowance(self, token: str, message: str) -> SuggestResult:
        user_id = self.api.person_id(token)
        if not user_id or not UUID.fullmatch(user_id):
            return SuggestResult("not_asked", MSG_SIGN_IN)
        found = self.api.select_as_service(f"users?select=client_id&id=eq.{user_id}")
        if not found:
            return SuggestResult("not_asked", MSG_SIGN_IN)
        if not self.budget.admit(user_id):
            return SuggestResult("not_asked", MSG_TOO_FAST)
        try:
            row = self._save(found[0]["client_id"], user_id, "over_allowance")
        except ApiError as e:
            _log(f"logging over_allowance failed: HTTP {e.status} {e.code}")
            return SuggestResult("error", MSG_BROKEN)
        return SuggestResult("over_allowance", message, str(row["agent_log_id"]))


def suggest_json(result: SuggestResult) -> str:
    return json.dumps(result.public(), default=str)
