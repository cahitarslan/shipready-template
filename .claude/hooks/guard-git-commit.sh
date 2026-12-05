#!/usr/bin/env bash
# Claude Code PreToolUse hook (matcher "Bash").
# When the Bash command Claude is about to run contains a git commit, scan what that commit can
# include with gitleaks and block the command (exit 2) if anything is found.
#
# Input: hook JSON on stdin; this script reads tool_input.command and cwd.
# Exit codes (Claude Code semantics): 0 = let the command run; 2 = block it, stderr is shown to
# Claude as the reason.
#
# What is scanned, because the hook runs BEFORE the command:
#   1. staged changes            (plain "git commit")
#   2. unstaged tracked changes  ("git commit -a")
#   3. untracked, non-ignored files ("git add . && git commit")
# Fails closed: if gitleaks is missing or errors, the commit is blocked.
set -u

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

input=$(cat)

command=$(printf '%s' "$input" | sr_json_get tool_input command)
rc=$?
if [ $rc -ne 0 ]; then
  # No JSON parser or unparsable input: fall back to the raw payload so a commit is never missed.
  command="$input"
fi

# Any "git ... commit" invocation, including "git -C dir commit" and compound commands.
# A false positive only costs one gitleaks run.
if ! printf '%s' "$command" | grep -Eq '(^|[^[:alnum:]_./-])git([[:space:]]+[^[:space:];&|]+)*[[:space:]]+commit([^[:alnum:]-]|$)'; then
  exit 0
fi

workdir=$(printf '%s' "$input" | sr_json_get cwd 2>/dev/null)
[ -n "$workdir" ] || workdir="${CLAUDE_PROJECT_DIR:-$PWD}"
cd "$workdir" 2>/dev/null || cd "${CLAUDE_PROJECT_DIR:-$PWD}" || exit 0

root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0   # not a git repo: nothing to guard
cd "$root" || exit 0

gitleaks=$(sr_find_gitleaks) || {
  echo "shipready: blocked git commit because gitleaks is not installed or not on PATH. Install it (winget install --id Gitleaks.Gitleaks -e, or brew install gitleaks) or set SHIPREADY_GITLEAKS." >&2
  exit 2
}

LEAK=3          # exit code gitleaks uses when it finds leaks (set with --exit-code)
report=""
blocked=0

scan() {
  # $1 = label, rest = gitleaks arguments
  local label="$1"; shift
  local out code
  out=$("$gitleaks" "$@" --redact --no-banner --no-color --exit-code "$LEAK" --log-level warn 2>&1)
  code=$?
  if [ $code -eq "$LEAK" ]; then
    report="$report
--- $label: secrets found ---
$out"
    blocked=1
  elif [ $code -ne 0 ]; then
    report="$report
--- $label: gitleaks failed (exit $code) ---
$out"
    blocked=1
  fi
}

scan "staged changes" git --pre-commit --staged -v .
scan "unstaged tracked changes" git --pre-commit -v .

untracked=$(git ls-files --others --exclude-standard)
if [ -n "$untracked" ]; then
  while IFS= read -r f; do
    [ -f "$f" ] && scan "untracked file $f" dir -v "$f"
  done <<EOF
$untracked
EOF
fi

if [ $blocked -ne 0 ]; then
  {
    echo "shipready: git commit blocked by gitleaks. Remove the secret from the files (and from"
    echo "the index), load it from the secret store or environment instead, then retry."
    echo "If it is a false positive, add its fingerprint to .gitleaksignore and explain why in the commit."
    printf '%s\n' "$report"
  } >&2
  exit 2
fi
exit 0
