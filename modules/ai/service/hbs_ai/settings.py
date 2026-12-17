"""The service's settings, from its environment only (modules/ai/SPEC.md: "The key stays ours").

Read from the process environment first, then from the repo's `.env` (gitignored, like the test
password). Nothing here is ever printed: `repr()` hides every key.

  SUPABASE_URL               the database API address; https unless 127.0.0.1 / localhost
  SUPABASE_ANON_KEY          the database's PUBLIC key (sent with the person's own token)
  SUPABASE_SERVICE_ROLE_KEY  our side's key: the catalog, holding the checked query, the log
  HBS_AI_MODEL               the model; default DEFAULT_MODEL below
  ANTHROPIC_API_KEY          the AI key; only the real model needs it (tests never do)
  HBS_AI_APP_URL             optional: the app's address, allowed to call the HTTP front
"""

from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[4]

# The one place the model's name is written. Change it with HBS_AI_MODEL, not in code.
DEFAULT_MODEL = "claude-opus-5-5"

LOCAL_HOSTS = {"127.0.0.1", "localhost"}


class SettingsError(Exception):
    """The service can't run: a setting is missing or wrong. The text names the setting only."""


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
    """https, or http only for this computer. No path, query or fragment."""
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
    model: str = DEFAULT_MODEL
    api_key: str = field(default="", repr=False)
    app_url: str = ""

    def secrets(self) -> list[str]:
        """Every secret this service holds, for scrubbing text before it leaves."""
        return [s for s in (self.api_key, self.service_key) if s]


def load(env: dict[str, str] | None = None, env_file: Path | None = None) -> Settings:
    file_values = read_env_file(env_file if env_file is not None else ROOT / ".env")
    source = dict(file_values)
    source.update({k: v for k, v in (env if env is not None else os.environ).items() if v})

    def need(name: str) -> str:
        value = (source.get(name) or "").strip()
        if not value:
            raise SettingsError(f"{name} is not set")
        return value

    model = (source.get("HBS_AI_MODEL") or DEFAULT_MODEL).strip()
    return Settings(
        supabase_url=check_api_url(need("SUPABASE_URL")),
        anon_key=need("SUPABASE_ANON_KEY"),
        service_key=need("SUPABASE_SERVICE_ROLE_KEY"),
        model=model,
        api_key=(source.get("ANTHROPIC_API_KEY") or "").strip(),
        app_url=(source.get("HBS_AI_APP_URL") or "").strip().rstrip("/"),
    )
