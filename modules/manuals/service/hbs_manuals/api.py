"""Calls to the database API and file storage, as the person or as our side.

As the person: their own token with the PUBLIC key, so every row rule applies (the wall).
As our side: the service key, only to download the file and save what was read.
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
    def __init__(self, settings: Settings, timeout: float = 60.0) -> None:
        self._s = settings
        self._timeout = timeout

    def _raw(self, method: str, path: str, key: str, bearer: str, body: bytes | None = None,
             content_type: str = "application/json") -> tuple[int, bytes]:
        req = urllib.request.Request(f"{self._s.supabase_url}{path}", data=body, method=method,
                                     headers={"apikey": key, "Authorization": f"Bearer {bearer}",
                                              "Content-Type": content_type})
        try:
            with urllib.request.urlopen(req, timeout=self._timeout) as resp:
                return resp.status, resp.read()
        except urllib.error.HTTPError as exc:
            with exc:
                return exc.code, exc.read()
        except (urllib.error.URLError, OSError) as exc:
            raise ApiError(0, "unreachable", type(exc).__name__) from None

    def _json(self, method: str, path: str, key: str, bearer: str, body: object = None) -> object:
        status, raw = self._raw(method, path, key, bearer, json.dumps(body).encode() if body is not None else None)
        text = raw.decode("utf-8", "replace")
        try:
            parsed = json.loads(text) if text else None
        except ValueError:
            parsed = text
        if status >= 400:
            code = message = ""
            if isinstance(parsed, dict):
                code = str(parsed.get("code") or parsed.get("statusCode") or "")
                message = str(parsed.get("message") or parsed.get("msg") or parsed.get("error") or "")
            raise ApiError(status, code, message)
        return parsed

    # -------------------------------------------------------------- as the person
    def person_id(self, token: str) -> str | None:
        try:
            user = self._json("GET", "/auth/v1/user", self._s.anon_key, token)
        except ApiError:
            return None
        return user.get("id") if isinstance(user, dict) else None

    def manual_as_person(self, token: str, manual_id: str) -> dict | None:
        """The manual if the person's own business has it (the wall decides), else None."""
        q = urllib.parse.urlencode({"id": f"eq.{manual_id}", "select": "id,file_path,status,failed_reason,pages"})
        rows = self._json("GET", f"/rest/v1/manuals?{q}", self._s.anon_key, token)
        return rows[0] if isinstance(rows, list) and rows else None

    # -------------------------------------------------------------- as our side
    def download(self, path: str) -> bytes | None:
        status, raw = self._raw("GET", f"/storage/v1/object/manuals/{urllib.parse.quote(path)}",
                                self._s.service_key, self._s.service_key)
        if status in (400, 404):
            return None
        if status >= 400:
            raise ApiError(status, "storage", "download failed")
        return raw

    def rpc_as_service(self, name: str, args: dict) -> object:
        return self._json("POST", f"/rest/v1/rpc/{name}", self._s.service_key, self._s.service_key, args)

    def processing_as_service(self) -> list[dict]:
        rows = self._json("GET", "/rest/v1/manuals?status=eq.processing&select=id,file_path",
                          self._s.service_key, self._s.service_key)
        return rows if isinstance(rows, list) else []
