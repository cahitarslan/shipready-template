#!/usr/bin/env pwsh
<#
.SYNOPSIS
    First run on a machine, for a project that uses shipready: after "Use this template", after
    cloning, or called by scripts/new-project.ps1. Safe to run again.

.DESCRIPTION
    1. git init, only when the folder is not a git repository yet.
    2. Restores dependencies with commands.install from shipready.json, when it is set and not a
       "<...>" placeholder (skip with -SkipInstall).
    3. Runs the stack's local secret setup, scripts/setup-secrets.ps1, when the project has one.
       Secrets are written outside the working tree and never committed.
    4. lefthook install, so commits are scanned by gitleaks and checked by lint.
    5. Prints the next steps, including anything in shipready.json that is still a placeholder.
    Bash equivalent: .shipready/scripts/first-run.sh.

.EXAMPLE
    pwsh .shipready/scripts/first-run.ps1
#>
[CmdletBinding()]
param([switch]$SkipInstall)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

function Write-Step([string]$Message) { Write-Host "[first-run] $Message" }

$dotShipready = Split-Path -Parent $PSScriptRoot
if ((Split-Path -Leaf $dotShipready) -ne '.shipready') {
    throw 'run this copy from a project: .shipready/scripts/first-run.ps1 (this one is the shipready source)'
}
$root = Split-Path -Parent $dotShipready
Set-Location -LiteralPath $root

# 1. Git.
$null = & git rev-parse --git-dir 2>$null
if ($LASTEXITCODE -ne 0) {
    Write-Step 'git init'
    & git init --quiet --initial-branch=main
    if ($LASTEXITCODE -ne 0) { throw 'git init failed' }
}

# shipready.json values; "<...>" placeholders count as not set.
$cfg = @{}
if (Test-Path -LiteralPath 'shipready.json') { $cfg = Get-Content -LiteralPath 'shipready.json' -Raw | ConvertFrom-Json -AsHashtable }
function Get-ProjectCommand([string]$Name) {
    if ($cfg.Contains('commands') -and $cfg['commands'] -is [System.Collections.IDictionary] -and $cfg['commands'].Contains($Name)) {
        $v = [string]$cfg['commands'][$Name]
        if ($v -and $v -notmatch '^<.*>$') { return $v }
    }
    return ''
}

# 2. Dependencies.
$install = Get-ProjectCommand 'install'
if ($SkipInstall) { Write-Step 'install skipped (-SkipInstall)' }
elseif ($install) {
    Write-Step "install: $install"
    & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -Command $install | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "the install command failed (exit $LASTEXITCODE): $install" }
} else { Write-Step 'no commands.install in shipready.json; install dependencies yourself' }

# 3. Local secrets.
$setup = Join-Path $root 'scripts/setup-secrets.ps1'
if (Test-Path -LiteralPath $setup) {
    Write-Step 'creating local secrets (scripts/setup-secrets.ps1)'
    & $setup
} else { Write-Step 'no scripts/setup-secrets.ps1; nothing to generate' }

# 4. Git hooks.
function Find-Tool([string]$Name, [string]$WingetPackage) {
    $cmd = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    if ($env:LOCALAPPDATA) {
        # winget adds the package folder to the user PATH, but shells started before the install do not see it.
        $hit = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft/WinGet/Packages') -Directory -Filter "$WingetPackage*" -ErrorAction SilentlyContinue |
            ForEach-Object { Join-Path $_.FullName "$Name.exe" } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if ($hit) { return $hit }
    }
    return $null
}
$lefthook = Find-Tool 'lefthook' 'evilmartians.lefthook_'
if ($lefthook) {
    Write-Step 'lefthook install'
    & $lefthook install | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'lefthook install failed' }
} else {
    Write-Warning 'lefthook not found: install it (winget install --id evilmartians.lefthook -e), then run "lefthook install"'
}
if (-not (Get-Command gitleaks -CommandType Application -ErrorAction SilentlyContinue)) {
    Write-Warning 'gitleaks is not on PATH, so the pre-commit hook will fail. Install it (winget install --id Gitleaks.Gitleaks -e) and open a new terminal.'
}

# 5. Next steps.
$todo = [System.Collections.Generic.List[string]]::new()
foreach ($name in 'build', 'lint', 'test') { if (-not (Get-ProjectCommand $name)) { $todo.Add("set commands.$name in shipready.json") } }
$placeholders = @()
if ($cfg.Contains('controls') -and $cfg['controls'] -is [System.Collections.IDictionary]) {
    $placeholders = @($cfg['controls'].Keys | Where-Object { ([string]$cfg['controls'][$_]['test']) -match '^<.*>$' } | Sort-Object)
}
if ($placeholders.Count -gt 0) { $todo.Add("map a named test to each of $($placeholders -join ', ') in shipready.json controls") }
if ((Test-Path SPEC.md) -and (Select-String -LiteralPath SPEC.md -Pattern '<project or feature name>' -SimpleMatch -Quiet)) { $todo.Add('fill in SPEC.md and CLAUDE.md') }

Write-Step 'done'
if ($todo.Count -gt 0) {
    Write-Host 'Still to do before preflight can pass:'
    $todo | ForEach-Object { Write-Host "  - $_" }
}
Write-Host 'Next:'
if (Test-Path -LiteralPath 'compose.yaml') { Write-Host '  docker compose up --build -d' }
Write-Host '  pwsh .shipready/scripts/preflight.ps1      (or: bash .shipready/scripts/preflight.sh)'
Write-Host '  Writing a stack pack for another technology: .shipready/docs/STACK-PACK-GUIDE.md'
