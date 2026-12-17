"""Calls to the database API (PostgREST), as the person or as our side.

As the person: their own token (Authorization: Bearer <token>) with the PUBLIC key, so every
row rule applies. As our side: the service key, only for the catalog, holding the checked
query (ai_hold_query) and writing the log (ai_log_question).

Raw database messages never leave this file except as `ApiError.code` / `.message`, which the
caller maps to its own words.
"""

from __future__ import annotations

import json
import urllib.error
import urllib.parse
import urllib.request

from .settings import Settings


class ApiError(Exception):
    def __init__(self, status: int, code: str, message: str) -> None:
        super().__init__(f"HTTP {status} {code}: {message}")
        self.status, self.code, self.message = status, code, message


class Api:
    def __init__(self, settings: Settings, timeout: float = 30.0) -> None:
        self._s = settings
        self._timeout = timeout

    def _call(self, method: str, path: str, key: str, bearer: str, body: object = None) -> object:
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(f"{self._s.supabase_url}{path}", data=data, method=method,
                                     headers={"apikey": key, "Authorization": f"Bearer {bearer}",
                                              "Content-Type": "application/json",
                                              "Accept": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=self._timeout) as resp:
                raw = resp.read()
                status = resp.status
        except urllib.error.HTTPError as exc:
            raw, status = exc.read(), exc.code
        except (urllib.error.URLError, OSError) as exc:
            raise ApiError(0, "unreachable", type(exc).__name__) from None
        text = raw.decode("utf-8", "replace")
        try:
            parsed = json.loads(text) if text else None
        except ValueError:
            parsed = text
        if status >= 400:
            code = message = ""
            if isinstance(parsed, dict):
                code = str(parsed.get("code") or "")
                message = str(parsed.get("message") or parsed.get("msg") or "")
            raise ApiError(status, code, message)
        return parsed

    # -------------------------------------------------------------- as the person
    def rpc_as_person(self, token: str, name: str, args: dict | None = None,
                      read_only: bool = False) -> object:
        """read_only: a GET call, which the API runs in a READ ONLY transaction."""
        if read_only:
            query = urllib.parse.urlencode(args or {})
            return self._call("GET", f"/rest/v1/rpc/{name}?{query}", self._s.anon_key, token)
        return self._call("POST", f"/rest/v1/rpc/{name}", self._s.anon_key, token, args or {})

    def person_id(self, token: str) -> str | None:
        """The signed-in person's id, checked by the sign-in server; None for a bad token."""
        try:
            user = self._call("GET", "/auth/v1/user", self._s.anon_key, token)
        except ApiError:
            return None
        return user.get("id") if isinstance(user, dict) else None

    # -------------------------------------------------------------- as our side
    def rpc_as_service(self, name: str, args: dict) -> object:
        return self._call("POST", f"/rest/v1/rpc/{name}", self._s.service_key,
                          self._s.service_key, args)

    def select_as_service(self, path_and_query: str) -> object:
        return self._call("GET", f"/rest/v1/{path_and_query}", self._s.service_key,
                          self._s.service_key)
