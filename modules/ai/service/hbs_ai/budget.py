"""The speed limit and the allowance, held while a question is running (AUDIT_LOG X5).

Before this, the allowance was checked once (ai_check_ask) and the cost written only at the end
(ai_log_question). Many questions at the same moment all passed the check before any was
counted: 980 in 11 s took Grand River to $10.03 of $10.00.

Now, in this service (the only way to the model):
- The speed limit: one person, at most `per_minute` model uses in any 60 seconds (questions and
  Suggest techs presses together). The next is refused with MSG_TOO_FAST before anything else:
  no model call, nothing logged. Refused tries don't count.
- The hold: right before each model call, the call's worst cost (every byte sent counted as a
  token, plus the reply's max_tokens, at the model's price) is held for its business. The call
  goes ahead only if this month's spend (read fresh from the database, as the person) plus
  everything held for that business still fits the allowance; else Refused is raised with the
  database's own allowance words. A question's hold is dropped in the same step (under the
  business's lock) as its agent_log row is written, so its cost is never counted twice or missed.

One business's holds are checked one at a time (a lock per business). This holds within one
service process, which is how the service runs. [Two processes would each keep their own holds.]
"""

from __future__ import annotations

import math
import threading
import time
from collections import defaultdict, deque
from dataclasses import dataclass, field
from datetime import date
from typing import Callable

from .supabase import ApiError

PER_MINUTE = 10
WINDOW = 60.0
ALLOWANCE_WORDS = "Your shop has used this month's AI allowance. It resets on {}. Your admin can see the usage."


class Refused(Exception):
    """The call would take the month past the allowance. `message` is what the person sees."""

    def __init__(self, message: str) -> None:
        super().__init__(message)
        self.message = message


class CantCheck(Exception):
    """The allowance or the model's price couldn't be read (an unreachable or overloaded API, or no
    price): the call doesn't go ahead. The caller ends the question as "error" and logs what it
    already spent, so that cost still counts (overseer 2026-12-24)."""


def date_words(iso: str) -> str:
    """"2027-01-01" -> "January 1" (as the database's ai_date_words)."""
    d = date.fromisoformat(str(iso)[:10])
    return f"{d:%B} {d.day}"


@dataclass(eq=False)  # each hold is its own, even with the same numbers
class Hold:
    """One question's or press's hold: millionths of a cent, for one business."""
    client_id: str
    token: str
    units: int = 0
    budget: "Budget | None" = field(default=None, repr=False)

    def cents(self) -> int:
        return math.ceil(self.units / 1_000_000)

    def before_call(self, model: str, max_in: int, max_out: int) -> None:
        """Called by the model right before it sends: hold the worst cost, or raise Refused."""
        if self.budget is not None:
            self.budget.grow(self, model, max_in, max_out)

    def settle(self, write):
        """Write the log row and drop the hold as one step for the business, so no other check
        sees the cost twice (in the database and held) or not at all."""
        if self.budget is None:
            return write()
        return self.budget.settle(self, write)

    def done(self) -> None:
        if self.budget is not None:
            self.budget.release(self)


class Budget:
    def __init__(self, api, per_minute: int = PER_MINUTE, clock: Callable[[], float] = time.monotonic) -> None:
        self.api = api
        self.per_minute = per_minute
        self.clock = clock
        self._lock = threading.Lock()
        self._recent: dict[str, deque[float]] = defaultdict(deque)
        self._client_locks: dict[str, threading.Lock] = defaultdict(threading.Lock)
        self._holds: dict[str, list[Hold]] = defaultdict(list)
        self._prices: dict[str, tuple[int, int]] = {}

    # -------------------------------------------------------------- the speed limit
    def admit(self, person: str) -> bool:
        with self._lock:
            now = self.clock()
            times = self._recent[person]
            while times and now - times[0] >= WINDOW:
                times.popleft()
            if len(times) >= self.per_minute:
                return False
            times.append(now)
            return True

    # -------------------------------------------------------------- the hold
    def hold(self, client_id: str, token: str) -> Hold:
        return Hold(client_id, token, budget=self)

    def price(self, model: str) -> tuple[int, int]:
        with self._lock:
            if model in self._prices:
                return self._prices[model]
        try:
            rows = self.api.select_as_service(
                f"ai_model_prices?select=input_cents_per_million,output_cents_per_million&model=eq.{model}")
        except ApiError as e:
            raise CantCheck(f"the model's price couldn't be read (HTTP {e.status} {e.code})") from None
        if not isinstance(rows, list) or len(rows) != 1:
            raise CantCheck("the model has no price")
        p = (int(rows[0]["input_cents_per_million"]), int(rows[0]["output_cents_per_million"]))
        with self._lock:
            self._prices[model] = p
        return p

    def grow(self, h: Hold, model: str, max_in: int, max_out: int) -> None:
        pin, pout = self.price(model)
        extra = max(0, max_in) * pin + max(0, max_out) * pout
        with self._client_locks[h.client_id]:
            left, resets_on = self._left(h.token)
            others = sum(x.cents() for x in self._holds[h.client_id] if x is not h)
            need = math.ceil((h.units + extra) / 1_000_000)
            if others + need > left:
                raise Refused(ALLOWANCE_WORDS.format(date_words(resets_on)))
            h.units += extra
            if h not in self._holds[h.client_id]:
                self._holds[h.client_id].append(h)

    def settle(self, h: Hold, write):
        with self._client_locks[h.client_id]:
            try:
                return write()
            finally:
                if h in self._holds[h.client_id]:
                    self._holds[h.client_id].remove(h)

    def release(self, h: Hold) -> None:
        with self._client_locks[h.client_id]:
            if h in self._holds[h.client_id]:
                self._holds[h.client_id].remove(h)

    def _left(self, token: str) -> tuple[int, str]:
        """This month's room, fresh, as the person (ai_my_usage: the shop's own numbers)."""
        try:
            rows = self.api.rpc_as_person(token, "ai_my_usage")
        except ApiError as e:
            raise CantCheck(f"the allowance couldn't be read (HTTP {e.status} {e.code})") from None
        if not isinstance(rows, list) or len(rows) != 1:
            raise CantCheck("the allowance couldn't be read (no usage row)")
        r = rows[0]
        return int(r["allowance_cents"]) - int(r["used_cents"]), str(r["resets_on"])
