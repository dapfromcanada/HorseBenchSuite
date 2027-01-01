"""The service's settings, from its environment, then the repo's gitignored `.env`. Nothing here
is ever printed: `repr()` hides the keys. The same names as the ai service.

  SUPABASE_URL               the database API address; https unless 127.0.0.1 / localhost
  SUPABASE_ANON_KEY          the database's PUBLIC key (sent with the person's own token)
  SUPABASE_SERVICE_ROLE_KEY  our side's key: download the file, save the pages
  HBS_MANUALS_APP_URL        optional: the app's address, allowed to call the HTTP front (CORS)
"""

from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[4]
LOCAL_HOSTS = {"127.0.0.1", "localhost"}


class SettingsError(Exception):
    """A setting is missing or wrong. The text names the setting only, never its value."""


def read_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    if not path.exists():
        return values
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        name, value = line.split("=", 1)
        values[name.strip()] = value.strip().strip('"').strip("'")
    return values


def check_api_url(url: str) -> str:
    parts = urlparse(url)
    host = (parts.hostname or "").lower()
    if parts.scheme not in ("http", "https") or not host or parts.query or parts.fragment \
            or parts.path not in ("", "/"):
        raise SettingsError("SUPABASE_URL must be an http(s) address with no path")
    if parts.scheme == "http" and host not in LOCAL_HOSTS:
        raise SettingsError("SUPABASE_URL must use https (http only for 127.0.0.1 or localhost)")
    return url.rstrip("/")


@dataclass(frozen=True)
class Settings:
    supabase_url: str
    anon_key: str = field(repr=False)
    service_key: str = field(repr=False)
    app_url: str = ""


def load(env: dict[str, str] | None = None, env_file: Path | None = None) -> Settings:
    source = dict(read_env_file(env_file if env_file is not None else ROOT / ".env"))
    source.update({k: v for k, v in (env if env is not None else os.environ).items() if v})

    def need(name: str) -> str:
        value = (source.get(name) or "").strip()
        if not value:
            raise SettingsError(f"{name} is not set")
        return value

    return Settings(
        supabase_url=check_api_url(need("SUPABASE_URL")),
        anon_key=need("SUPABASE_ANON_KEY"),
        service_key=need("SUPABASE_SERVICE_ROLE_KEY"),
        app_url=(source.get("HBS_MANUALS_APP_URL") or source.get("HBS_AI_APP_URL") or "").strip().rstrip("/"),
    )
