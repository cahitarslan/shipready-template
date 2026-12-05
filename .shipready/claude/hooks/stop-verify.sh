#!/usr/bin/env bash
# Claude Code Stop hook.
# Blocks Claude from finishing while the project's build or test command fails.
# The commands come from shipready.json at the project root:
#   { "commands": { "build": "...", "test": "..." } }
#
# Input: hook JSON on stdin (stop_hook_active, cwd, ...).
# Exit codes (Claude Code semantics): 0 = allow stopping; 2 = block, stderr goes back to Claude
# as the reason to keep working.
#
# Rules:
#   - stop_hook_active is true  -> exit 0. Claude is already continuing because of a Stop hook;
#     blocking again could loop forever. Claude Code also caps consecutive continuations.
#   - no shipready.json, or neither build nor test configured (missing or a "<...>" placeholder)
#     -> exit 0 (nothing to verify).
#   - inside git, the result is cached per working-tree fingerprint, so a Stop after a turn that
#     changed nothing does not rebuild. The cache lives in .git/shipready-stop-ok.
set -u

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

input=$(cat)

if printf '%s' "$input" | grep -Eq '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then
  exit 0
fi

root="${CLAUDE_PROJECT_DIR:-}"
if [ -z "$root" ]; then
  root=$(printf '%s' "$input" | sr_json_get cwd 2>/dev/null)
fi
[ -n "$root" ] || root="$PWD"
cd "$root" 2>/dev/null || exit 0
top=$(git rev-parse --show-toplevel 2>/dev/null) && [ -f "$top/shipready.json" ] && cd "$top"

cfg="$PWD/shipready.json"
[ -f "$cfg" ] || exit 0

build=$(sr_json_get commands build < "$cfg"); rc_b=$?
test_cmd=$(sr_json_get commands test < "$cfg"); rc_t=$?
if [ $rc_b -eq 3 ] || [ $rc_t -eq 3 ]; then
  echo "shipready stop hook: no JSON parser (jq, Python or Node) found; build/test not verified." >&2
  exit 0
fi
if [ $rc_b -eq 4 ] || [ $rc_t -eq 4 ]; then
  echo "shipready stop hook: shipready.json is not valid JSON. Fix it so build and test can be verified." >&2
  exit 2
fi
# "<...>" placeholders from the template count as not configured.
sr_is_placeholder "$build" && build=""
sr_is_placeholder "$test_cmd" && test_cmd=""
[ -n "$build$test_cmd" ] || exit 0

fingerprint=""
cache=""
if gitdir=$(git rev-parse --git-dir 2>/dev/null); then
  cache="$gitdir/shipready-stop-ok"
  fingerprint=$(
    {
      git rev-parse HEAD 2>/dev/null
      git diff HEAD 2>/dev/null || git diff --cached 2>/dev/null
      git ls-files --others --exclude-standard -z 2>/dev/null | xargs -0 -r git hash-object -- 2>/dev/null
      printf '%s\n%s\n' "$build" "$test_cmd"
    } | git hash-object --stdin
  )
  if [ -f "$cache" ] && [ "$(cat "$cache" 2>/dev/null)" = "$fingerprint" ]; then
    exit 0
  fi
fi

log=$(mktemp 2>/dev/null || echo "${TMPDIR:-/tmp}/shipready-stop.$$")
run_step() {
  local label="$1" cmd="$2"
  [ -n "$cmd" ] || return 0
  if ! bash -c "$cmd" >"$log" 2>&1; then
    {
      echo "shipready: the project $label command failed, so the work is not done."
      echo "Command: $cmd"
      echo "Fix the code (never weaken or skip a test to make it pass), then finish. Last 40 lines:"
      tail -n 40 "$log"
    } >&2
    rm -f "$log"
    exit 2
  fi
}

run_step build "$build"
run_step test "$test_cmd"
rm -f "$log"

[ -n "$cache" ] && [ -n "$fingerprint" ] && printf '%s' "$fingerprint" > "$cache"
exit 0
