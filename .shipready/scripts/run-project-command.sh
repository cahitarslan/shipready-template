#!/usr/bin/env bash
# Runs one project command (build, lint, format, test, ...) defined in shipready.json:
#   { "commands": { "lint": "npm run lint", "test": "npm test" } }
# Used by lefthook so the hook config stays language-agnostic.
#
# Usage: run-project-command.sh <name>
# Exit status: the command's own status; 0 with a notice when the command is not configured or
# still a "<...>" placeholder (so a project can adopt shipready before it has, say, a formatter). Set
# SHIPREADY_REQUIRE_COMMAND=1 (CI does) to make a missing command an error instead.
# Override a hook in lefthook-local.yml when a project needs something different.
set -u

name="${1:-}"
if [ -z "$name" ]; then
  echo "usage: run-project-command.sh <name>" >&2
  exit 64
fi

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
cfg="$root/shipready.json"

if [ ! -f "$cfg" ]; then
  if [ "${SHIPREADY_REQUIRE_COMMAND:-0}" = "1" ]; then
    echo "shipready: no shipready.json at $root and SHIPREADY_REQUIRE_COMMAND=1" >&2
    exit 1
  fi
  echo "shipready: no shipready.json at $root; '$name' skipped"
  exit 0
fi

cmd=$(sr_json_get commands "$name" < "$cfg")
rc=$?
if [ $rc -eq 3 ]; then
  echo "shipready: cannot read shipready.json (install jq, Python or Node)" >&2
  exit 1
elif [ $rc -ne 0 ]; then
  echo "shipready: shipready.json is not valid JSON" >&2
  exit 1
fi

state="not set"
if [ -n "$cmd" ] && sr_is_placeholder "$cmd"; then state="still a placeholder"; cmd=""; fi
if [ -z "$cmd" ]; then
  if [ "${SHIPREADY_REQUIRE_COMMAND:-0}" = "1" ]; then
    echo "shipready: commands.$name is $state in shipready.json and SHIPREADY_REQUIRE_COMMAND=1" >&2
    exit 1
  fi
  echo "shipready: commands.$name is $state in shipready.json; skipped"
  exit 0
fi

echo "shipready: running $name: $cmd"
cd "$root" && bash -c "$cmd"
