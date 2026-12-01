#!/bin/sh
# Start a warm Claude Code session for one module, limited to that module's files.
#   tools/session.sh jobs      -> a "jobs" session
#   tools/session.sh           -> a lead session (no limit), for work across modules
# Run from the repo root.
if [ -n "$1" ]; then
  if [ ! -f "modules/$1/MODULE.md" ]; then
    echo "No module called '$1' (modules/$1/MODULE.md is missing)." >&2
    exit 3
  fi
  OPS_MODULE="$1" exec claude
else
  exec claude
fi
