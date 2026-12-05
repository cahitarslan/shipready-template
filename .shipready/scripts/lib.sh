#!/usr/bin/env bash
# Shared helpers for shipready bash scripts. Source it; do not run it.
# A copy of sr_json_get lives in core/claude/hooks/lib.sh so the Claude hooks work even when
# .shipready/ is absent. Keep the two in sync.

# sr_json_get KEY [KEY...] < file.json
# Prints the value at the given key path (strings raw, other values as JSON) or nothing when
# the path is missing or null. Uses jq, then Python, then Node, whichever works first.
# Exit status: 0 on success (including "missing"), 3 when no JSON parser is available,
# 4 when the input is not valid JSON.
sr_json_get() {
  local input
  input=$(cat)
  if command -v jq >/dev/null 2>&1; then
    local path="" k
    for k in "$@"; do path="$path\"$k\","; done
    path="[${path%,}]"
    printf '%s' "$input" | jq -r --argjson p "$path" \
      'getpath($p) | if . == null then empty elif type == "string" then . else tojson end' 2>/dev/null \
      || return 4
    return 0
  fi
  local py
  for py in python3 python py; do
    # The Windows Store "python3" alias exists but fails; test before trusting it.
    if command -v "$py" >/dev/null 2>&1 && "$py" -c "import json" >/dev/null 2>&1; then
      printf '%s' "$input" | "$py" -c '
import json, sys
try:
    v = json.load(sys.stdin)
except Exception:
    sys.exit(4)
for k in sys.argv[1:]:
    v = v.get(k) if isinstance(v, dict) else None
    if v is None:
        sys.exit(0)
print(v if isinstance(v, str) else json.dumps(v))
' "$@"
      return $?
    fi
  done
  if command -v node >/dev/null 2>&1; then
    printf '%s' "$input" | node -e '
let s = require("fs").readFileSync(0, "utf8"), v;
try { v = JSON.parse(s); } catch (e) { process.exit(4); }
for (const k of process.argv.slice(1)) {
  v = (v && typeof v === "object" && !Array.isArray(v)) ? v[k] : undefined;
  if (v === undefined || v === null) process.exit(0);
}
console.log(typeof v === "string" ? v : JSON.stringify(v));
' "$@"
    return $?
  fi
  return 3
}

# sr_find_gitleaks: prints the path of a usable gitleaks binary or returns 1.
# Order: $SHIPREADY_GITLEAKS, PATH, the winget Links folder, the winget package folder
# (winget adds the package folder to the user PATH, but shells started before the install
# do not see it).
sr_find_gitleaks() {
  if [ -n "${SHIPREADY_GITLEAKS:-}" ] && [ -x "$SHIPREADY_GITLEAKS" ]; then
    printf '%s\n' "$SHIPREADY_GITLEAKS"; return 0
  fi
  if command -v gitleaks >/dev/null 2>&1; then command -v gitleaks; return 0; fi
  local base="${LOCALAPPDATA:-}"
  if [ -n "$base" ]; then
    command -v cygpath >/dev/null 2>&1 && base=$(cygpath -u "$base")
    local c
    for c in "$base/Microsoft/WinGet/Links/gitleaks.exe" \
             "$base"/Microsoft/WinGet/Packages/Gitleaks.Gitleaks_*/gitleaks.exe; do
      if [ -x "$c" ]; then printf '%s\n' "$c"; return 0; fi
    done
  fi
  return 1
}

# sr_is_placeholder VALUE: true when VALUE is a template placeholder such as "<command ...>"
# (starts with "<" and ends with ">"). Placeholders count as "not configured": hooks skip them,
# preflight reports them as not set, never as pass.
sr_is_placeholder() {
  case "$1" in
    "<"*">") return 0 ;;
    *) return 1 ;;
  esac
}

# sr_find_lefthook: prints the path of a usable lefthook binary or returns 1 (same search order as
# sr_find_gitleaks, without an override variable).
sr_find_lefthook() {
  if command -v lefthook >/dev/null 2>&1; then command -v lefthook; return 0; fi
  local base="${LOCALAPPDATA:-}"
  if [ -n "$base" ]; then
    command -v cygpath >/dev/null 2>&1 && base=$(cygpath -u "$base")
    local c
    for c in "$base/Microsoft/WinGet/Links/lefthook.exe" \
             "$base"/Microsoft/WinGet/Packages/evilmartians.lefthook_*/lefthook.exe; do
      if [ -x "$c" ]; then printf '%s\n' "$c"; return 0; fi
    done
  fi
  return 1
}
