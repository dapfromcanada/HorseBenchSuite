"""Commit check: changing or deleting an existing test needs a stated reason.

Rule 6 in CLAUDE.md: never change or delete a test to make it pass unless Derek agrees the
expected answer was wrong. Outside audit B4 (2026-12-10) found 69 of 251 commits changed or
deleted test files with nothing to flag them. Derek decided: such a commit must carry
"[test-change: <reason>]" in its message, so every one is visible and can be checked.

Adding a new test file needs nothing. A revert is skipped only while Git is making it, as in
check_commit_message.py (outside audit C7). A merge Git is making is checked only for test
changes made in the merge itself: a test file that matches the merged-in branch was already
checked when the branch committed it (outside audit D10). The reason needs a real word: "[test-change: .]"
doesn't count. The fake shop's data in supabase/seed/ and test files anywhere under apps/web
count as tests too (C7).
Runs as a Git commit-msg hook (see .githooks/commit-msg).
Exit codes follow CONTRACTS.md: 0 pass, 2 fail (commit blocked), 3 could not run.
"""

from __future__ import annotations

import re
import subprocess
import sys

from check_commit_message import git_ops as read_git_ops, skipped

# A reason with at least one word of 3 letters or more.
TAG = re.compile(r"\[test-change:[^\]]*[A-Za-z]{3}[^\]]*\]", re.IGNORECASE)
# Test files: every module's tests, the app's tests and approved screenshots, and tests/.
# supabase/tests/ is left out: it holds generated copies of the modules' own test files.
TEST_PATH = re.compile(
    r"^(modules/[^/]+/(?:.*/)?tests/|apps/web/tests/|tests/"
    r"|apps/web/(?:.*/)?[^/]+\.(?:test|spec)\.[jt]sx?$"
    r"|supabase/seed/(?!README\.md$|data/README\.md$))"
)


def staged_changes() -> list[tuple[str, str]]:
    """(status letter, path) for each staged change, renames reported by their old path."""
    out = subprocess.run(
        ["git", "diff", "--cached", "--name-status", "-M"],
        capture_output=True, text=True, check=True,
    ).stdout
    changes = []
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) >= 2:
            changes.append((parts[0][:1], parts[1].replace("\\", "/")))
    return changes


def changed_tests(changes: list[tuple[str, str]]) -> list[str]:
    """Existing test files this commit changes, deletes or renames."""
    return sorted(path for status, path in changes if status in "MDR" and TEST_PATH.match(path))


def problems(message: str, changes: list[tuple[str, str]], git_ops: set[str] | None = None,
             from_parents: set[str] | None = None) -> list[str]:
    """Existing tests changed without a tag.

    In a merge Git is making, a test file that matches what the merged-in branch already has
    was checked when that branch committed it. Any other test change was made in the merge
    itself (a hand edit or a conflict fix), and needs the tag like any commit (outside audit
    D10, 2026-12-24: probe edits in 9f05d5a were made inside the merge). from_parents lists the
    test paths that match a merged-in branch; None (not known) keeps the old rule."""
    text = "\n".join(line for line in message.splitlines() if not line.startswith("#")).strip()
    if TAG.search(text):
        return []
    if skipped(text, git_ops):
        if from_parents is None or "MERGE_HEAD" not in (git_ops or set()):
            return []
        return [path for path in changed_tests(changes) if path not in from_parents]
    return changed_tests(changes)


def merge_heads() -> list[str]:
    """The commits being merged in, from MERGE_HEAD (one per line); empty when not merging."""
    path = subprocess.run(
        ["git", "rev-parse", "--git-path", "MERGE_HEAD"], capture_output=True, text=True, check=True
    ).stdout.strip()
    try:
        with open(path, encoding="utf-8") as f:
            return [line.strip() for line in f if line.strip()]
    except OSError:
        return []


def blob(spec: str) -> str | None:
    """The object id of a file in a commit or the index (":path"), or None if it isn't there."""
    out = subprocess.run(["git", "rev-parse", "-q", "--verify", spec], capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else None


def tests_from_parents(changes: list[tuple[str, str]], heads: list[str]) -> set[str]:
    """Changed test paths whose staged state matches one of the merged-in commits.

    A changed or deleted file counts as from the branch when the index holds the same content
    as that commit (or both have no such file). A renamed file is reported by its old path: it
    counts when the branch no longer has the old path either."""
    same = set()
    for path in changed_tests(changes):
        staged = blob(f":{path}")
        for head in heads:
            if blob(f"{head}:{path}") == staged:
                same.add(path)
                break
    return same


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print("check_test_changes: no commit message file given", file=sys.stderr)
        return 3
    try:
        message = open(argv[1], encoding="utf-8").read()
        changes = staged_changes()
        ops = read_git_ops()
        heads = merge_heads() if "MERGE_HEAD" in ops else []
        parents = tests_from_parents(changes, heads) if heads else None
    except (OSError, subprocess.CalledProcessError) as err:
        print(f"check_test_changes: could not run: {err}", file=sys.stderr)
        return 3
    found = problems(message, changes, ops, parents)
    if not found:
        return 0
    print("Commit blocked: it changes or deletes existing tests:", file=sys.stderr)
    for path in found[:20]:
        print(f"  - {path}", file=sys.stderr)
    if len(found) > 20:
        print(f"  ... and {len(found) - 20} more", file=sys.stderr)
    print('Say why in the message: "[test-change: reason]" (e.g. "Derek approved the new images",', file=sys.stderr)
    print('"the expected answer was wrong, Derek agreed 2026-12-10"). See CLAUDE.md, Testing rule 6.', file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
