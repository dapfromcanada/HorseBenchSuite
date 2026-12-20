"""Check: no module keeps its own role list (outside audit C5, 2026-12-12).

foundation's SPEC ("Is this person office?"): every module's row rules and functions ask
foundation_caller_is_office() / foundation_caller_is_admin() instead of writing their own
role in ('owner', 'office'). Outside audit B7 (2026-12-10) switched every module over; this check
stops a private list coming back. It reads the LOCAL database as it is after every migration
(function bodies, row rules, views in public), so old add-only migrations that were later
replaced don't count.

Allowed: foundation's own functions (foundation_*), which are the one place roles are named, and
the exceptions in ALLOWED, each with its reason.

Exit codes follow CONTRACTS.md: 0 pass, 2 found (fix it, or add a reasoned exception with the
overseer), 3 could not run.
"""

from __future__ import annotations

import re
import sys
from typing import Callable, Iterable

from local_stack import CannotRun, local_sql

# "role" compared with a role name: role = 'owner', role in ('owner', 'office'), role <> 'tech'.
ROLE_LIST = re.compile(
    r"\brole\b\s*(?:=|<>|!=|\bin\b)\s*\(?\s*'(?:owner|office|tech|admin)'", re.IGNORECASE
)

ALLOWED = {
    # The "Techs can see part prices" switch is about techs only, not an office list (Derek,
    # 2026-12-10, modules/inventory/SPEC.md "Part prices and techs"). Since slice 5.1 (2026-12-19) the
    # switch is the techs' shop default for see_sale_prices, read in inventory_techs_see_prices.
    ("function", "inventory_techs_see_prices"):
        "tech-only prices switch (Derek 2026-12-10), now the techs' shop default for see_sale_prices (slice 5.1)",
}

QUERY = r"""
select 'function', p.proname, regexp_replace(pg_get_functiondef(p.oid), '\s+', ' ', 'g')
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.prokind in ('f', 'p')
union all
select 'policy', tablename || '.' || policyname,
       regexp_replace(coalesce(qual, '') || ' ' || coalesce(with_check, ''), '\s+', ' ', 'g')
from pg_policies where schemaname = 'public'
union all
select 'view', viewname, regexp_replace(definition, '\s+', ' ', 'g')
from pg_views where schemaname = 'public'
order by 1, 2;
"""


def findings(rows: Iterable[tuple[str, str, str]]) -> list[tuple[str, str]]:
    """(kind, name) of every function, row rule or view that names a role itself."""
    found = []
    for kind, name, text in rows:
        if kind == "function" and name.startswith("foundation_"):
            continue
        if (kind, name) in ALLOWED:
            continue
        if ROLE_LIST.search(text):
            found.append((kind, name))
    return found


def main(argv: list[str], run_sql: Callable[[str], list[list[str]]] = local_sql) -> int:
    try:
        rows = [tuple(r) for r in run_sql(QUERY) if len(r) == 3]
    except CannotRun as err:
        print(f"check_role_lists: could not run: {err}", file=sys.stderr)
        return 3
    if ("function", "foundation_caller_is_office") not in {(k, n) for k, n, _ in rows}:
        # Reading nothing is not a pass: an empty or half-reset database would look clean.
        print(f"check_role_lists: could not run: foundation_caller_is_office() is not in the database "
              f"({len(rows)} rows read); is it reset and migrated?", file=sys.stderr)
        return 3
    found = findings(rows)
    if not found:
        print(f"check_role_lists: no private role lists ({len(rows)} functions, row rules and views read; "
              f"{len(ALLOWED)} allowed exception).")
        return 0
    print("check_role_lists: these name a role themselves; use foundation_caller_is_office() or "
          "foundation_caller_is_admin() (foundation SPEC, outside audit B7/C5):", file=sys.stderr)
    for kind, name in found:
        print(f"  - {kind} {name}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
