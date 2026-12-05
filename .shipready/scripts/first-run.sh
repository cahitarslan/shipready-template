#!/usr/bin/env bash
# First run on a machine, for a project that uses shipready: after "Use this template", after
# cloning, or called by scripts/new-project.sh. Safe to run again.
# Bash equivalent of .shipready/scripts/first-run.ps1; the steps are the same:
#   1. git init, only when the folder is not a git repository yet
#   2. commands.install from shipready.json, when set and not a "<...>" placeholder
#      (skip with --skip-install)
#   3. scripts/setup-secrets.sh, when the project has one (secrets live outside the working tree)
#   4. lefthook install
#   5. print the next steps, including anything in shipready.json that is still a placeholder
#
# Usage: bash .shipready/scripts/first-run.sh [--skip-install]
set -euo pipefail

install=1
case "${1:-}" in
  --skip-install) install=0 ;;
  "") ;;
  *) echo "usage: first-run.sh [--skip-install]" >&2; exit 64 ;;
esac

step() { echo "[first-run] $*"; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
dot_shipready=$(dirname "$here")
if [ "$(basename "$dot_shipready")" != .shipready ]; then
  echo "run this copy from a project: .shipready/scripts/first-run.sh (this one is the shipready source)" >&2
  exit 1
fi
root=$(dirname "$dot_shipready")
cd "$root"
# shellcheck source=lib.sh
. "$here/lib.sh"

# 1. Git.
if ! git rev-parse --git-dir >/dev/null 2>&1; then
  step "git init"
  git init --quiet --initial-branch=main
fi

# shipready.json values; "<...>" placeholders count as not set.
project_command() {
  local v=""
  [ -f shipready.json ] && v=$(sr_json_get commands "$1" < shipready.json 2>/dev/null || true)
  sr_is_placeholder "$v" && v=""
  printf '%s' "$v"
}

# 2. Dependencies.
cmd=$(project_command install)
if [ $install -ne 1 ]; then
  step "install skipped (--skip-install)"
elif [ -n "$cmd" ]; then
  step "install: $cmd"
  bash -c "$cmd" || { echo "the install command failed: $cmd" >&2; exit 1; }
else
  step "no commands.install in shipready.json; install dependencies yourself"
fi

# 3. Local secrets.
if [ -f scripts/setup-secrets.sh ]; then
  step "creating local secrets (scripts/setup-secrets.sh)"
  bash scripts/setup-secrets.sh
else
  step "no scripts/setup-secrets.sh; nothing to generate"
fi

# 4. Git hooks.
if lefthook_bin=$(sr_find_lefthook); then
  step "lefthook install"
  "$lefthook_bin" install
else
  echo "warning: lefthook not found; install it (winget install --id evilmartians.lefthook -e, or brew install lefthook), then run 'lefthook install'" >&2
fi
if ! command -v gitleaks >/dev/null 2>&1; then
  echo "warning: gitleaks is not on PATH, so the pre-commit hook will fail. Install it and open a new terminal." >&2
fi

# 5. Next steps.
todo=""
for name in build lint test; do
  [ -n "$(project_command "$name")" ] || todo="$todo  - set commands.$name in shipready.json
"
done
if [ -f shipready.json ] && grep -q '"test": *"<' shipready.json; then
  todo="$todo  - map a named test to each requirement under controls in shipready.json
"
fi
if [ -f SPEC.md ] && grep -qF '<project or feature name>' SPEC.md; then
  todo="$todo  - fill in SPEC.md and CLAUDE.md
"
fi

step "done"
if [ -n "$todo" ]; then printf 'Still to do before preflight can pass:\n%s' "$todo"; fi
echo "Next:"
[ -f compose.yaml ] && echo "  docker compose up --build -d"
echo "  bash .shipready/scripts/preflight.sh      (or: pwsh .shipready/scripts/preflight.ps1)"
echo "  Writing a stack pack for another technology: .shipready/docs/STACK-PACK-GUIDE.md"
