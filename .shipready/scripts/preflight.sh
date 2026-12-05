#!/usr/bin/env bash
# shipready preflight (bash version; preflight.ps1 is the PowerShell equivalent).
#
# Runs against a project directory (default: current directory):
#   - gitleaks on the working tree and on the full git history (local binary)
#   - Semgrep CE, Trivy fs and hadolint (pinned Docker images, see images.env)
#   - the project's build, lint and test commands from shipready.json
# then writes preflight-report.md with one row per requirement in requirements.md.
#
# Usage: preflight.sh [TARGET_DIR] [--requirements FILE] [--report FILE]
# Exit codes: 0 = no fail and nothing that could not run (manual rows allowed)
#             1 = at least one requirement failed
#             2 = no failure, but at least one check could not run (or a setup error)
#            64 = bad arguments
set -u

usage() { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; }

target="."
requirements=""
report=""
while [ $# -gt 0 ]; do
  case "$1" in
    --requirements) requirements="${2:-}"; shift 2 ;;
    --report) report="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "unknown option: $1" >&2; usage >&2; exit 64 ;;
    *) target="$1"; shift ;;
  esac
done

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

target=$(cd "$target" 2>/dev/null && pwd) || { echo "target directory not found" >&2; exit 2; }

if [ -z "$requirements" ]; then
  if [ -f "$target/.shipready/requirements.md" ]; then
    requirements="$target/.shipready/requirements.md"
  else
    requirements="$here/../requirements.md"
  fi
fi
[ -f "$requirements" ] || { echo "requirements file not found: $requirements" >&2; exit 2; }
requirements=$(cd "$(dirname "$requirements")" && pwd)/$(basename "$requirements")
[ -n "$report" ] || report="$target/preflight-report.md"

# Images (version tag + digest) from images.env.
SEMGREP_IMAGE=""; TRIVY_IMAGE=""; HADOLINT_IMAGE=""
while IFS='=' read -r k v; do
  case "$k" in
    SEMGREP_IMAGE) SEMGREP_IMAGE=$(printf '%s' "$v" | tr -d '\r') ;;
    TRIVY_IMAGE) TRIVY_IMAGE=$(printf '%s' "$v" | tr -d '\r') ;;
    HADOLINT_IMAGE) HADOLINT_IMAGE=$(printf '%s' "$v" | tr -d '\r') ;;
  esac
done < "$here/images.env"

# Paths handed to Windows programs (docker.exe, gitleaks.exe) must be Windows paths under Git Bash.
native_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s\n' "$1"; fi
}
# Docker run with MSYS path conversion disabled, so "/src" is not rewritten under Git Bash.
drun() { MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' docker run --rm "$@"; }

tmp=$(mktemp -d 2>/dev/null || { d="${TMPDIR:-/tmp}/shipready-preflight.$$"; mkdir -p "$d"; echo "$d"; })
trap 'rm -rf "$tmp"' EXIT

cfg="$target/shipready.json"
has_cfg=0; cfg_error=""
if [ -f "$cfg" ]; then
  sr_json_get commands < "$cfg" >/dev/null; rc=$?
  case $rc in
    0) has_cfg=1 ;;
    3) cfg_error="no JSON parser (jq, Python or Node) to read shipready.json" ;;
    *) cfg_error="shipready.json is not valid JSON" ;;
  esac
fi
cfg_get() { [ $has_cfg -eq 1 ] && sr_json_get "$@" < "$cfg"; }

declare -A TOOL_STATUS TOOL_SUMMARY CMD_STATUS CMD_CMD
log() { printf '[preflight] %s\n' "$*" >&2; }
count_lines() { grep -c . "$1" 2>/dev/null || true; }

# ---------------------------------------------------------------- gitleaks
run_gitleaks() {
  local gl tmpl rc_dir rc_git n_dir n_git
  if ! gl=$(sr_find_gitleaks); then
    TOOL_STATUS[gitleaks]="could not run"; TOOL_SUMMARY[gitleaks]="gitleaks binary not found"; return
  fi
  tmpl=$(native_path "$here/gitleaks-findings.tmpl")
  log "gitleaks: working tree"
  ( cd "$target" && "$gl" dir . --redact --no-banner --no-color --log-level error --exit-code 3 \
      --report-format template --report-template "$tmpl" --report-path - ) \
      > "$tmp/gitleaks-tree.out" 2> "$tmp/gitleaks-tree.err"
  rc_dir=$?
  if git -C "$target" rev-parse --git-dir >/dev/null 2>&1; then
    log "gitleaks: git history"
    ( cd "$target" && "$gl" git . --redact --no-banner --no-color --log-level error --exit-code 3 \
        --report-format template --report-template "$tmpl" --report-path - ) \
        > "$tmp/gitleaks-history.out" 2> "$tmp/gitleaks-history.err"
    rc_git=$?
  else
    rc_git=nogit; : > "$tmp/gitleaks-history.out"
  fi
  n_dir=$(count_lines "$tmp/gitleaks-tree.out"); n_git=$(count_lines "$tmp/gitleaks-history.out")
  cat "$tmp/gitleaks-tree.out" "$tmp/gitleaks-history.out" | grep . > "$tmp/gitleaks.findings"
  if [ "$rc_dir" = 3 ] || [ "$rc_git" = 3 ]; then
    TOOL_STATUS[gitleaks]="fail"
  elif [ "$rc_dir" = 0 ] && [ "$rc_git" = 0 ]; then
    TOOL_STATUS[gitleaks]="pass"
  else
    TOOL_STATUS[gitleaks]="could not run"
  fi
  local hist="$n_git findings"
  [ "$rc_git" = nogit ] && hist="not a git repository"
  [ "$rc_git" != nogit ] && [ "$rc_git" != 0 ] && [ "$rc_git" != 3 ] && hist="error (exit $rc_git)"
  local tree="$n_dir findings"
  [ "$rc_dir" != 0 ] && [ "$rc_dir" != 3 ] && tree="error (exit $rc_dir)"
  TOOL_SUMMARY[gitleaks]="working tree: $tree; history: $hist"
}

# ---------------------------------------------------------------- docker tools
docker_ok=0
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then docker_ok=1; fi

run_semgrep() {
  if [ $docker_ok -ne 1 ]; then TOOL_STATUS[semgrep]="could not run"; TOOL_SUMMARY[semgrep]="Docker is not available"; return; fi
  log "semgrep: $SEMGREP_IMAGE"
  drun -v "$(native_path "$target"):/src:ro" -w /src "$SEMGREP_IMAGE" \
    semgrep scan --config p/default --metrics=off --error --emacs --quiet --disable-version-check \
    > "$tmp/semgrep.raw" 2> "$tmp/semgrep.err"
  local rc=$?
  # Keep path:line and rule only; the emacs format also echoes the source line, which may hold a secret.
  awk -F: 'NF>=4 {print $1 ":" $2 " " $4}' "$tmp/semgrep.raw" > "$tmp/semgrep.findings"
  case $rc in
    0) TOOL_STATUS[semgrep]="pass"; TOOL_SUMMARY[semgrep]="0 findings (ruleset p/default)" ;;
    1) TOOL_STATUS[semgrep]="fail"; TOOL_SUMMARY[semgrep]="$(count_lines "$tmp/semgrep.findings") findings (ruleset p/default)" ;;
    *) TOOL_STATUS[semgrep]="could not run"; TOOL_SUMMARY[semgrep]="semgrep exited $rc: $(tail -n 1 "$tmp/semgrep.err" | cut -c1-200)" ;;
  esac
}

run_trivy() {
  if [ $docker_ok -ne 1 ]; then TOOL_STATUS[trivy]="could not run"; TOOL_SUMMARY[trivy]="Docker is not available"; return; fi
  log "trivy fs: $TRIVY_IMAGE"
  drun -v "$(native_path "$target"):/src:ro" -v "$(native_path "$here"):/shipready:ro" \
    -v shipready-trivy-cache:/root/.cache/trivy "$TRIVY_IMAGE" \
    fs --scanners vuln,misconfig --severity HIGH,CRITICAL --exit-code 3 --no-progress --quiet \
    --format template --template @/shipready/trivy-findings.tpl /src \
    > "$tmp/trivy.raw" 2> "$tmp/trivy.err"
  local rc=$?
  grep . "$tmp/trivy.raw" > "$tmp/trivy.findings"
  case $rc in
    0) TOOL_STATUS[trivy]="pass"; TOOL_SUMMARY[trivy]="0 HIGH/CRITICAL findings (vuln, misconfig)" ;;
    3) TOOL_STATUS[trivy]="fail"; TOOL_SUMMARY[trivy]="$(count_lines "$tmp/trivy.findings") HIGH/CRITICAL findings (vuln, misconfig)" ;;
    *) TOOL_STATUS[trivy]="could not run"; TOOL_SUMMARY[trivy]="trivy exited $rc: $(grep -v '^$' "$tmp/trivy.err" | tail -n 1 | cut -c1-200)" ;;
  esac
}

run_hadolint() {
  local files=()
  while IFS= read -r f; do files+=("${f#./}"); done < <(
    cd "$target" && find . \( -name .git -o -name node_modules \) -prune -o -type f \
      \( -name Dockerfile -o -name 'Dockerfile.*' -o -name '*.Dockerfile' -o -name '*.dockerfile' \) -print | sort)
  : > "$tmp/hadolint.findings"
  if [ ${#files[@]} -eq 0 ]; then
    TOOL_STATUS[hadolint]="not-applicable"; TOOL_SUMMARY[hadolint]="no Dockerfile found"; return
  fi
  if [ $docker_ok -ne 1 ]; then TOOL_STATUS[hadolint]="could not run"; TOOL_SUMMARY[hadolint]="Docker is not available"; return; fi
  log "hadolint: ${#files[@]} Dockerfile(s)"
  drun -v "$(native_path "$target"):/src:ro" -w /src "$HADOLINT_IMAGE" hadolint --no-color "${files[@]}" \
    > "$tmp/hadolint.raw" 2>&1
  local rc=$?
  grep -E '^[^ ]+:[0-9]+ (DL|SC)[0-9]+ ' "$tmp/hadolint.raw" > "$tmp/hadolint.findings"
  local n; n=$(count_lines "$tmp/hadolint.findings")
  if [ $rc -eq 0 ]; then
    TOOL_STATUS[hadolint]="pass"; TOOL_SUMMARY[hadolint]="0 findings in ${#files[@]} Dockerfile(s)"
  elif [ $rc -eq 1 ] && [ "$n" -gt 0 ]; then
    TOOL_STATUS[hadolint]="fail"; TOOL_SUMMARY[hadolint]="$n findings in ${#files[@]} Dockerfile(s)"
  else
    TOOL_STATUS[hadolint]="could not run"; TOOL_SUMMARY[hadolint]="hadolint exited $rc: $(head -n 1 "$tmp/hadolint.raw" | cut -c1-200)"
  fi
}

# ---------------------------------------------------------------- project commands
run_project_command() {
  local name="$1" cmd rc
  if [ -n "$cfg_error" ]; then CMD_STATUS[$name]="could not run"; CMD_CMD[$name]="$cfg_error"; return; fi
  cmd=$(cfg_get commands "$name")
  if [ -z "$cmd" ]; then CMD_STATUS[$name]="not configured"; CMD_CMD[$name]=""; return; fi
  if sr_is_placeholder "$cmd"; then CMD_STATUS[$name]="placeholder"; CMD_CMD[$name]="$cmd"; return; fi
  CMD_CMD[$name]="$cmd"
  log "project $name: $cmd"
  ( cd "$target" && bash -c "$cmd" ) > "$tmp/cmd-$name.log" 2>&1
  rc=$?
  if [ $rc -eq 0 ]; then CMD_STATUS[$name]="pass"; else CMD_STATUS[$name]="fail"; fi
}

run_gitleaks
run_semgrep
run_trivy
run_hadolint
for c in build lint test; do run_project_command "$c"; done

# ---------------------------------------------------------------- evaluate requirements
rank() {
  case "$1" in
    fail) echo 5 ;; "could not run") echo 4 ;; manual) echo 3 ;; pass) echo 2 ;; *) echo 1 ;;
  esac
}
md_escape() { printf '%s' "$1" | sed 's/|/\\|/g' | tr '\n' ' '; }

eval_token() {
  # sets ts (status) and te (evidence) for token $1 of requirement $2; $3 = not-applicable reason
  local tok="$1" id="$2" na="$3"
  case "$tok" in
    gitleaks|semgrep|trivy|hadolint)
      ts="${TOOL_STATUS[$tok]}"; te="$tok: ${TOOL_SUMMARY[$tok]}" ;;
    cmd-build|cmd-lint|cmd-test)
      local n="${tok#cmd-}"
      case "${CMD_STATUS[$n]}" in
        pass) ts=pass; te="$n command passed" ;;
        fail) ts=fail; te="$n command failed" ;;
        "not configured") ts=fail; te="commands.$n not set in shipready.json" ;;
        placeholder) ts=fail; te="commands.$n is still a placeholder in shipready.json" ;;
        *) ts="could not run"; te="$n: ${CMD_CMD[$n]}" ;;
      esac ;;
    test)
      if [ -n "$na" ]; then ts="not-applicable"; te="not applicable: $na"; return; fi
      if [ -n "$cfg_error" ]; then ts="could not run"; te="$cfg_error"; return; fi
      if [ $has_cfg -ne 1 ]; then ts=fail; te="no shipready.json, so no test is mapped"; return; fi
      local tname tfile
      tname=$(cfg_get controls "$id" test); tfile=$(cfg_get controls "$id" file)
      if [ -z "$tname" ] || [ -z "$tfile" ]; then ts=fail; te="no test mapped in shipready.json controls.$id"; return; fi
      if sr_is_placeholder "$tname" || sr_is_placeholder "$tfile"; then ts=fail; te="controls.$id in shipready.json is still a placeholder"; return; fi
      if [ ! -f "$target/$tfile" ]; then ts=fail; te="mapped test file $tfile not found"; return; fi
      if ! grep -qF -- "$tname" "$target/$tfile"; then ts=fail; te="test $tname not found in $tfile"; return; fi
      case "${CMD_STATUS[test]}" in
        pass) ts=pass; te="test $tname in $tfile; test command passed" ;;
        fail) ts=fail; te="test $tname in $tfile; test command failed" ;;
        "not configured") ts=fail; te="test $tname in $tfile; commands.test not set" ;;
        placeholder) ts=fail; te="test $tname in $tfile; commands.test is still a placeholder" ;;
        *) ts="could not run"; te="test command could not run" ;;
      esac ;;
    manual)
      if [ -n "$na" ]; then ts="not-applicable"; te="not applicable: $na"; return; fi
      local ev=""; ev=$(cfg_get manual "$id")
      sr_is_placeholder "$ev" && ev=""
      ts=manual
      if [ -n "$ev" ]; then te="manual check; evidence: $ev"; else te="manual check; no evidence recorded in shipready.json manual.$id"; fi ;;
    *)
      ts="could not run"; te="unknown proof token '$tok'" ;;
  esac
}

rows=""
n_pass=0; n_fail=0; n_cnr=0; n_manual=0; n_na=0; n_total=0
while IFS= read -r line; do
  case "$line" in "| SR-"*) ;; *) continue ;; esac
  IFS='|' read -r _ id _req _asvs proof _how _ <<< "$line"
  id=$(printf '%s' "$id" | tr -d ' \r'); proof=$(printf '%s' "$proof" | tr -d ' \r`')
  na=""; [ $has_cfg -eq 1 ] && na=$(cfg_get notApplicable "$id")
  sr_is_placeholder "$na" && na=""   # a "<reason>" placeholder is not a reason
  final="not-applicable"; evidence=""
  IFS='+' read -r -a toks <<< "$proof"
  for tok in "${toks[@]}"; do
    ts=""; te=""
    eval_token "$tok" "$id" "$na"
    [ "$(rank "$ts")" -gt "$(rank "$final")" ] && final="$ts"
    evidence="${evidence:+$evidence; }$te"
  done
  n_total=$((n_total+1))
  case "$final" in
    pass) n_pass=$((n_pass+1)) ;; fail) n_fail=$((n_fail+1)) ;; "could not run") n_cnr=$((n_cnr+1)) ;;
    manual) n_manual=$((n_manual+1)) ;; *) n_na=$((n_na+1)) ;;
  esac
  rows="$rows| $id | $final | $proof | $(md_escape "$evidence") |
"
done < "$requirements"

if [ $n_total -eq 0 ]; then echo "no requirement rows (| SR-.. |) found in $requirements" >&2; exit 2; fi

if [ $n_fail -gt 0 ]; then result="FAIL"; code=1
elif [ $n_cnr -gt 0 ]; then result="INCOMPLETE (some checks could not run)"; code=2
else result="PASS (automated checks)"; code=0; fi
auto=$((n_pass + n_fail + n_cnr))

findings_block() {
  local title="$1" file="$2"
  [ "$(count_lines "$file")" -gt 0 ] || return 0
  printf '### %s\n\n```text\n' "$title"
  head -n 50 "$file"
  local n; n=$(count_lines "$file")
  [ "$n" -gt 50 ] && printf '... %s more lines\n' $((n-50))
  printf '```\n\n'
}

{
  printf '# Preflight report\n\n'
  printf -- '- Project: `%s`\n' "$(native_path "$target")"
  printf -- '- Generated (UTC): %s\n' "$(date -u '+%Y-%m-%d %H:%M:%S')"
  printf -- '- Requirements: `%s` (%s requirements)\n' "$(native_path "$requirements")" "$n_total"
  printf -- '- Runner: preflight.sh\n'
  printf -- '- Result: **%s**, exit code %s\n\n' "$result" "$code"
  printf '## Score\n\n| Status | Count |\n| --- | --- |\n'
  printf '| pass | %s |\n| fail | %s |\n| could not run | %s |\n| manual | %s |\n| not-applicable | %s |\n\n' \
    "$n_pass" "$n_fail" "$n_cnr" "$n_manual" "$n_na"
  printf 'Automated score: %s of %s automatically checkable requirements pass. %s requirements need a human check (manual); manual rows are never counted as pass.\n\n' "$n_pass" "$auto" "$n_manual"
  printf '## Requirements\n\n| ID | Status | Proof | Evidence |\n| --- | --- | --- | --- |\n%s\n' "$rows"
  printf '## Tool runs\n\n| Tool | Status | Summary |\n| --- | --- | --- |\n'
  for t in gitleaks semgrep trivy hadolint; do
    printf '| %s | %s | %s |\n' "$t" "${TOOL_STATUS[$t]}" "$(md_escape "${TOOL_SUMMARY[$t]}")"
  done
  for c in build lint test; do
    printf '| project %s | %s | %s |\n' "$c" "${CMD_STATUS[$c]}" "$(md_escape "${CMD_CMD[$c]:-not set in shipready.json}")"
  done
  printf '\nImages: `%s`, `%s`, `%s`.\n\n' "$SEMGREP_IMAGE" "$TRIVY_IMAGE" "$HADOLINT_IMAGE"
  printf '## Findings\n\nSecrets are redacted; only rule, file and line are shown.\n\n'
  findings_block "gitleaks" "$tmp/gitleaks.findings"
  findings_block "Semgrep CE" "$tmp/semgrep.findings"
  findings_block "Trivy fs" "$tmp/trivy.findings"
  findings_block "hadolint" "$tmp/hadolint.findings"
  for c in build lint test; do
    if [ "${CMD_STATUS[$c]}" = "fail" ]; then
      tail -n 30 "$tmp/cmd-$c.log" > "$tmp/cmd-$c.tail"
      findings_block "project $c (last 30 lines)" "$tmp/cmd-$c.tail"
    fi
  done
  printf '## What this report does not prove\n\n'
  printf -- '- Scanners find known patterns only. A pass does not prove the absence of design flaws such as missing authorization, broken business logic or an audit trail that records the wrong identity.\n'
  printf -- '- A `test` pass means a test with the mapped name exists and the suite passed, not that the test checks the control well. Run the security-reviewer agent and review the tests.\n'
  printf -- '- Manual rows need a named reviewer and dated evidence.\n'
  printf -- '- Trivy image scanning of built containers runs in CI, not in preflight.\n'
} > "$report"

log "report written to $(native_path "$report")"
log "result: $result (pass $n_pass, fail $n_fail, could not run $n_cnr, manual $n_manual, n/a $n_na)"
exit $code
