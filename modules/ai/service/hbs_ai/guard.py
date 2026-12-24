"""The query guard (modules/ai/SPEC.md, "Read-only" and "Clean views only").

`check(sql, views)` returns the query, cleaned, or raises Refused. It is an ALLOW list: what it
doesn't know, it refuses ("when in doubt, block and say why").

Allowed: one SELECT (or WITH ... SELECT) over the views named in ai_catalog, using plain
single-quoted strings, numbers, the operators, the SQL words in KEYWORDS, the functions in
FUNCTIONS and the casts in TYPES. Refused, before anything runs:
- anything but one statement (a `;` other than one at the very end);
- comments (`--`, `/* */`), dollar quotes, double-quoted names, E'' / U&'' strings, `\\`, `?`;
- every word in BLOCKED (insert, update, delete, set, lock, for, into, table, ...) anywhere
  outside a string;
- any name in a FROM or JOIN place that isn't a catalog view (or a name made by WITH): tables,
  unknown views, other schemas, functions in FROM;
- any function not in FUNCTIONS, any schema-qualified function, anything starting `pg_`;
- three-part names, `information_schema`, reg* casts, and any letter that isn't plain ASCII
  outside a string.

The guard is one wall of three: the query also runs read-only, with a time limit, as the person
(their row rules), inside public.ai_run_query.
"""

from __future__ import annotations

import re
from dataclasses import dataclass

MAX_SQL = 4000


class Refused(Exception):
    """The query isn't run. `reason` is plain words for the log (never shown as-is to a person)."""

    def __init__(self, reason: str) -> None:
        super().__init__(reason)
        self.reason = reason


# SQL words a query may use that are not names, functions or relations.
KEYWORDS = frozenset("""
select distinct all as from where and or not in is null true false like ilike between
case when then else end group by having order asc desc nulls first last limit offset
join inner left right full outer cross natural on using union intersect except exists any some
with over partition filter within interval date time timestamp current_date current_timestamp
array rows range unbounded preceding following current row at zone escape similar to isnull notnull
year month day hour minute second week quarter dow doy epoch isodow values
""".split())

# Words refused anywhere outside a string: statements, and what changes or locks inside a SELECT
# (data-changing WITH, SELECT INTO, FOR UPDATE). Not words that are also catalog column names
# (e.g. `role`): test_ask checks every catalog column can be named.
BLOCKED = frozenset("""
insert update delete merge upsert create alter drop truncate grant revoke copy call do execute exec
prepare deallocate set reset show lock listen unlisten notify vacuum analyze analyse cluster reindex
refresh begin commit rollback abort savepoint discard into returning for nowait skip table
recursive import checkpoint declare fetch explain authorization session_user current_role
current_user system_user lateral only tablesample information_schema
""".split())

# Functions a query may call (by bare name only).
FUNCTIONS = frozenset("""
count sum avg min max coalesce nullif greatest least round floor ceil ceiling abs trunc
lower upper initcap trim btrim ltrim rtrim length char_length concat concat_ws left right
substring substr position replace split_part to_char to_date date_trunc date_part extract age
now make_date string_agg array_agg bool_and bool_or every row_number rank dense_rank cast
""".split())

# Types allowed after `::` or in cast(... as type).
TYPES = frozenset("""
int integer bigint smallint numeric decimal real float double precision text varchar char
date timestamp timestamptz interval boolean bool time
""".split())

CLAUSE_END = frozenset("where group having order limit offset window union intersect except".split())

_WORD = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
_NUMBER = re.compile(r"\d+(\.\d+)?([eE][+-]?\d+)?|\.\d+([eE][+-]?\d+)?")
_OPERATOR_CHARS = set("+-*/<>=!~%^|&#@:")


@dataclass
class _Tok:
    kind: str   # word, string, number, op, punct
    text: str   # words lower-cased


def _tokens(sql: str) -> list[_Tok]:
    out: list[_Tok] = []
    i, n = 0, len(sql)
    while i < n:
        c = sql[i]
        if c.isspace():
            i += 1
            continue
        if c == "'":
            if i > 0 and (sql[i - 1].isalnum() or sql[i - 1] in "_&"):
                raise Refused("a prefixed string (E'', U&'', B'', X'') isn't allowed")
            j = i + 1
            while True:
                k = sql.find("'", j)
                if k < 0:
                    raise Refused("a string isn't closed")
                if k + 1 < n and sql[k + 1] == "'":
                    j = k + 2
                    continue
                break
            out.append(_Tok("string", sql[i:k + 1]))
            i = k + 1
            continue
        if not c.isascii():
            raise Refused("a letter outside plain ASCII, outside a string")
        if c == "-" and sql.startswith("--", i) or c == "/" and sql.startswith("/*", i):
            raise Refused("comments aren't allowed")
        if c in '"$\\?`{};':
            raise Refused(f"the character {c!r} isn't allowed")
        m = _NUMBER.match(sql, i)
        if m and (c.isdigit() or c == "."  and i + 1 < n and sql[i + 1].isdigit()):
            if m.end() < n and (sql[m.end()].isalpha() or sql[m.end()] == "_"):
                raise Refused("a number runs into a name")
            out.append(_Tok("number", m.group()))
            i = m.end()
            continue
        m = _WORD.match(sql, i)
        if m:
            out.append(_Tok("word", m.group().lower()))
            i = m.end()
            continue
        if c in "(),.[]":
            out.append(_Tok("punct", c))
            i += 1
            continue
        if c in _OPERATOR_CHARS:
            j = i
            while j < n and sql[j] in _OPERATOR_CHARS:
                if sql.startswith("--", j) or sql.startswith("/*", j):
                    raise Refused("comments aren't allowed")
                j += 1
            out.append(_Tok("op", sql[i:j]))
            i = j
            continue
        raise Refused(f"the character {c!r} isn't allowed")
    return out


@dataclass
class _Frame:
    func: bool              # opened by a function call: FROM inside it is not a relation
    in_from: bool = False   # inside a FROM list (commas bring the next relation)
    expect_rel: bool = False
    in_with: bool = False   # top level, inside WITH a AS (...), b AS (...)
    expect_cte: bool = False
    bracket: str = ""       # the opener of this frame: ( or [
    cast: bool = False      # opened by cast(: the word after AS must be a type from TYPES


def check(sql: str, views: set[str] | frozenset[str]) -> str:
    """The query, cleaned (one trailing `;` and the outer spaces removed), or Refused."""
    if not isinstance(sql, str):
        raise Refused("no query")
    text = sql.strip()
    if text.endswith(";"):
        text = text[:-1].rstrip()
    if not text:
        raise Refused("no query")
    if len(text) > MAX_SQL:
        raise Refused(f"the query is over {MAX_SQL} characters")
    views = frozenset(v.lower() for v in views)
    toks = _tokens(text)

    if toks[0].kind != "word" or toks[0].text not in ("select", "with"):
        raise Refused("the query must start with SELECT (or WITH)")

    ctes: set[str] = set()
    pending_cte = ""  # a WITH name counts only after its own body: inside, the name means a table
    starts_with = toks[0].text == "with"
    stack = [_Frame(func=False, in_with=starts_with, expect_cte=starts_with)]
    for idx, tok in enumerate(toks):
        if idx == 0:
            continue
        prev = toks[idx - 1]
        nxt = toks[idx + 1] if idx + 1 < len(toks) else None
        frame = stack[-1]

        if tok.kind == "word":
            w = tok.text
            if w in BLOCKED:
                raise Refused(f"the word {w.upper()} isn't allowed")
            if w.startswith("pg_"):
                raise Refused(f"{w} (a system name) isn't allowed")
            if re.fullmatch(r"reg[a-z]+", w):
                raise Refused(f"{w} isn't allowed")
            after_dot = prev is not None and prev.kind == "punct" and prev.text == "."
            calls = nxt is not None and nxt.kind == "punct" and nxt.text == "("
            dotted = nxt is not None and nxt.kind == "punct" and nxt.text == "."

            if frame.cast and prev.kind == "word" and prev.text == "as":
                # cast(x AS type): the same type list as ::type, a bare name, no size.
                if w not in TYPES or dotted or calls:
                    raise Refused(f"the type {w} isn't allowed")
                continue
            if frame.expect_cte and len(stack) == 1:
                if w in KEYWORDS or calls or dotted:
                    raise Refused("WITH must be followed by a name, then AS (")
                if nxt is None or nxt.text != "as":
                    raise Refused("WITH names can't list columns; write name AS (...)")
                pending_cte = w
                frame.expect_cte = False
                continue
            if frame.expect_rel:
                if w not in views and w not in ctes:
                    raise Refused(f"{w} isn't one of the views the AI may read")
                if dotted or calls:
                    raise Refused(f"{w} must be named on its own")
                frame.expect_rel = False
                continue
            if after_dot:
                before = toks[idx - 2] if idx >= 2 else None
                if before is None or before.kind != "word":
                    raise Refused("a name after a dot must follow a name")
                three = idx >= 3 and toks[idx - 3].kind == "punct" and toks[idx - 3].text == "."
                if three or dotted:
                    raise Refused("names with more than one dot aren't allowed")
                if calls:
                    raise Refused("functions can't be named with a schema")
                continue
            if calls and w not in KEYWORDS:
                if w not in FUNCTIONS:
                    raise Refused(f"the function {w} isn't allowed")
                continue
            if prev is not None and prev.kind == "op" and prev.text == "::":
                if w not in TYPES:
                    raise Refused(f"the type {w} isn't allowed")
                continue
            if w in ("from", "join") and not frame.func:
                frame.in_from = True
                frame.expect_rel = True
                continue
            if w in CLAUSE_END and not frame.func:
                frame.in_from = False
                continue
            if w == "select" and len(stack) == 1 and frame.in_with:
                frame.in_with = False
            continue

        if tok.kind == "op":
            if "::" in tok.text and tok.text != "::":
                raise Refused("a cast must be written ::type")
            if tok.text == "::" and (nxt is None or nxt.kind != "word"):
                raise Refused("a cast must name a type")
            if frame.expect_rel:
                raise Refused("FROM must name a view")
            continue

        if tok.kind == "punct":
            p = tok.text
            if p in "([":
                is_func = p == "[" or (prev.kind == "word" and prev.text in FUNCTIONS)
                joined = False
                if frame.expect_rel:
                    if p == "[":
                        raise Refused("FROM must name a view")
                    frame.expect_rel = False
                    # A bracket in FROM is a sub-query (SELECT, WITH or VALUES first) or else a
                    # bracketed join, whose first name is checked like any other (audit D4).
                    joined = nxt is None or nxt.kind != "word" or nxt.text not in ("select", "with", "values")
                stack.append(_Frame(func=is_func, in_from=joined, expect_rel=joined))
                stack[-1].bracket = p
                stack[-1].cast = p == "(" and prev.kind == "word" and prev.text == "cast"
                continue
            if p in ")]":
                if len(stack) == 1 or stack[-1].bracket != {")": "(", "]": "["}[p]:
                    raise Refused(f"a {p} has no matching opener")
                if frame.expect_rel:
                    raise Refused("FROM must name a view")
                if frame.cast and prev.kind == "word" and prev.text == "as":
                    raise Refused("a cast must name a type")
                stack.pop()
                if len(stack) == 1 and pending_cte:
                    ctes.add(pending_cte)
                    pending_cte = ""
                continue
            if p == ",":
                if frame.expect_rel:
                    raise Refused("FROM must name a view")
                if frame.in_from and not frame.func:
                    frame.expect_rel = True
                elif frame.in_with and len(stack) == 1:
                    frame.expect_cte = True
                continue
            if p == ".":
                if prev is None or prev.kind != "word" or nxt is None or \
                        not (nxt.kind == "word" or (nxt.kind == "op" and nxt.text == "*")):
                    raise Refused("a dot must join two names")
                continue
            continue

        if frame.expect_rel:
            raise Refused("FROM must name a view")

    if len(stack) != 1:
        raise Refused("a ( isn't closed")
    if stack[0].expect_rel or stack[0].expect_cte:
        raise Refused("the query ends too early")
    if stack[0].in_with:
        raise Refused("WITH must end in a SELECT")
    return text
