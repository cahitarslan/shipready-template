#!/usr/bin/env pwsh
<#
.SYNOPSIS
    shipready preflight (PowerShell 7 version; preflight.sh is the bash equivalent).

.DESCRIPTION
    Runs against a project directory (default: current directory):
      - gitleaks on the working tree and on the full git history (local binary)
      - Semgrep CE, Trivy fs and hadolint (pinned Docker images, see images.env)
      - the project's build, lint and test commands from shipready.json
    then writes preflight-report.md with one row per requirement in requirements.md.

    Exit codes: 0 = no fail and nothing that could not run (manual rows allowed)
                1 = at least one requirement failed
                2 = no failure, but at least one check could not run (or a setup error)

.EXAMPLE
    pwsh .shipready/scripts/preflight.ps1
    pwsh core/scripts/preflight.ps1 -Path D:\Projects\my-app
#>
[CmdletBinding()]
param(
    [string]$Path = '.',
    [string]$Requirements = '',
    [string]$Report = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

function Write-Log([string]$Message) { [Console]::Error.WriteLine("[preflight] $Message") }

$here = $PSScriptRoot
try { $target = (Resolve-Path -LiteralPath $Path).ProviderPath } catch { Write-Error "target directory not found: $Path"; exit 2 }

if (-not $Requirements) {
    $candidate = Join-Path $target '.shipready/requirements.md'
    $Requirements = if (Test-Path -LiteralPath $candidate) { $candidate } else { Join-Path $here '../requirements.md' }
}
if (-not (Test-Path -LiteralPath $Requirements)) { [Console]::Error.WriteLine("requirements file not found: $Requirements"); exit 2 }
$Requirements = (Resolve-Path -LiteralPath $Requirements).ProviderPath
if (-not $Report) { $Report = Join-Path $target 'preflight-report.md' }

# Images (version tag + digest) from images.env.
$images = @{}
foreach ($line in Get-Content -LiteralPath (Join-Path $here 'images.env')) {
    if ($line -match '^\s*([A-Z_]+)=(.+?)\s*$') { $images[$Matches[1]] = $Matches[2] }
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("shipready-preflight-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null

# ---------------------------------------------------------------- shipready.json
$cfgPath = Join-Path $target 'shipready.json'
$cfg = $null
$cfgError = ''
if (Test-Path -LiteralPath $cfgPath) {
    try { $cfg = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json -AsHashtable }
    catch { $cfgError = 'shipready.json is not valid JSON' }
}
function Get-Cfg([string[]]$Keys) {
    $v = $cfg
    foreach ($k in $Keys) {
        if ($v -is [System.Collections.IDictionary] -and $v.Contains($k)) { $v = $v[$k] } else { return '' }
    }
    if ($null -eq $v) { return '' }
    if ($v -is [string]) { return $v }
    return ($v | ConvertTo-Json -Compress -Depth 10)
}

function Test-Placeholder([string]$Value) {
    # A template placeholder such as "<command ...>" counts as not configured, never as pass.
    return $Value -match '^<.*>$'
}

function Invoke-Native {
    # Runs a native command; returns @{ Code; Out; Err } without throwing.
    param([string]$File, [string[]]$Arguments, [string]$WorkDir = $target)
    $outFile = Join-Path $tmp ([guid]::NewGuid().ToString('N') + '.out')
    $errFile = Join-Path $tmp ([guid]::NewGuid().ToString('N') + '.err')
    Push-Location -LiteralPath $WorkDir
    try {
        & $File @Arguments > $outFile 2> $errFile
        $code = $LASTEXITCODE
    } catch {
        $code = 127
        Set-Content -LiteralPath $errFile -Value $_.Exception.Message
    } finally { Pop-Location }
    $out = if (Test-Path $outFile) { @(Get-Content -LiteralPath $outFile) } else { @() }
    $err = if (Test-Path $errFile) { @(Get-Content -LiteralPath $errFile) } else { @() }
    return @{ Code = $code; Out = @($out | Where-Object { $_ -ne '' }); Err = $err }
}

$toolStatus = @{}; $toolSummary = @{}; $findings = [ordered]@{}
$cmdStatus = @{}; $cmdText = @{}; $cmdLog = @{}

# ---------------------------------------------------------------- gitleaks
function Find-Gitleaks {
    if ($env:SHIPREADY_GITLEAKS -and (Test-Path -LiteralPath $env:SHIPREADY_GITLEAKS)) { return $env:SHIPREADY_GITLEAKS }
    $cmd = Get-Command gitleaks -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    # winget adds the package folder to the user PATH, but shells started before the install do not see it.
    if ($env:LOCALAPPDATA) {
        $link = Join-Path $env:LOCALAPPDATA 'Microsoft/WinGet/Links/gitleaks.exe'
        if (Test-Path -LiteralPath $link) { return $link }
        $pkg = Get-ChildItem -Path (Join-Path $env:LOCALAPPDATA 'Microsoft/WinGet/Packages') -Filter 'gitleaks.exe' -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pkg) { return $pkg.FullName }
    }
    return $null
}

$gl = Find-Gitleaks
if (-not $gl) {
    $toolStatus.gitleaks = 'could not run'; $toolSummary.gitleaks = 'gitleaks binary not found'
} else {
    $tmpl = Join-Path $here 'gitleaks-findings.tmpl'
    $common = @('--redact', '--no-banner', '--no-color', '--log-level', 'error', '--exit-code', '3',
        '--report-format', 'template', '--report-template', $tmpl, '--report-path', '-')
    Write-Log 'gitleaks: working tree'
    $tree = Invoke-Native $gl (@('dir', '.') + $common)
    $isGit = (Invoke-Native git @('rev-parse', '--git-dir')).Code -eq 0
    if ($isGit) {
        Write-Log 'gitleaks: git history'
        $hist = Invoke-Native $gl (@('git', '.') + $common)
    } else { $hist = @{ Code = 'nogit'; Out = @(); Err = @() } }
    $findings['gitleaks'] = @($tree.Out) + @($hist.Out)
    if ($tree.Code -eq 3 -or $hist.Code -eq 3) { $toolStatus.gitleaks = 'fail' }
    elseif ($tree.Code -eq 0 -and $hist.Code -eq 0) { $toolStatus.gitleaks = 'pass' }
    else { $toolStatus.gitleaks = 'could not run' }
    $treeText = if ($tree.Code -in 0, 3) { "$($tree.Out.Count) findings" } else { "error (exit $($tree.Code))" }
    $histText = if ($hist.Code -eq 'nogit') { 'not a git repository' } elseif ($hist.Code -in 0, 3) { "$($hist.Out.Count) findings" } else { "error (exit $($hist.Code))" }
    $toolSummary.gitleaks = "working tree: $treeText; history: $histText"
}

# ---------------------------------------------------------------- docker tools
$dockerOk = $false
if (Get-Command docker -ErrorAction SilentlyContinue) {
    $dockerOk = (Invoke-Native docker @('info')).Code -eq 0
}

if (-not $dockerOk) {
    $toolStatus.semgrep = 'could not run'; $toolSummary.semgrep = 'Docker is not available'
} else {
    Write-Log "semgrep: $($images.SEMGREP_IMAGE)"
    $r = Invoke-Native docker @('run', '--rm', '-v', "${target}:/src:ro", '-w', '/src', $images.SEMGREP_IMAGE,
        'semgrep', 'scan', '--config', 'p/default', '--metrics=off', '--error', '--emacs', '--quiet', '--disable-version-check')
    # Keep path:line and rule only; the emacs format also echoes the source line, which may hold a secret.
    $findings['Semgrep CE'] = @($r.Out | ForEach-Object { $p = $_ -split ':'; if ($p.Count -ge 4) { "$($p[0]):$($p[1]) $($p[3])" } })
    switch ($r.Code) {
        0 { $toolStatus.semgrep = 'pass'; $toolSummary.semgrep = '0 findings (ruleset p/default)' }
        1 { $toolStatus.semgrep = 'fail'; $toolSummary.semgrep = "$($findings['Semgrep CE'].Count) findings (ruleset p/default)" }
        default { $toolStatus.semgrep = 'could not run'; $toolSummary.semgrep = "semgrep exited $($r.Code): " + (($r.Err | Select-Object -Last 1) -as [string]) }
    }
}

if (-not $dockerOk) {
    $toolStatus.trivy = 'could not run'; $toolSummary.trivy = 'Docker is not available'
} else {
    Write-Log "trivy fs: $($images.TRIVY_IMAGE)"
    $r = Invoke-Native docker @('run', '--rm', '-v', "${target}:/src:ro", '-v', "${here}:/shipready:ro",
        '-v', 'shipready-trivy-cache:/root/.cache/trivy', $images.TRIVY_IMAGE,
        'fs', '--scanners', 'vuln,misconfig', '--severity', 'HIGH,CRITICAL', '--exit-code', '3', '--no-progress', '--quiet',
        '--format', 'template', '--template', '@/shipready/trivy-findings.tpl', '/src')
    $findings['Trivy fs'] = @($r.Out)
    switch ($r.Code) {
        0 { $toolStatus.trivy = 'pass'; $toolSummary.trivy = '0 HIGH/CRITICAL findings (vuln, misconfig)' }
        3 { $toolStatus.trivy = 'fail'; $toolSummary.trivy = "$($r.Out.Count) HIGH/CRITICAL findings (vuln, misconfig)" }
        default { $toolStatus.trivy = 'could not run'; $toolSummary.trivy = "trivy exited $($r.Code): " + (($r.Err | Where-Object { $_ } | Select-Object -Last 1) -as [string]) }
    }
}

$dockerfiles = @(Get-ChildItem -LiteralPath $target -Recurse -File -Force -ErrorAction SilentlyContinue |
    Where-Object {
        ($_.Name -eq 'Dockerfile' -or $_.Name -like 'Dockerfile.*' -or $_.Name -like '*.Dockerfile' -or $_.Name -like '*.dockerfile') -and
        ($_.FullName -notmatch '[\\/](\.git|node_modules)[\\/]')
    } | ForEach-Object { [IO.Path]::GetRelativePath($target, $_.FullName) -replace '\\', '/' } | Sort-Object)
$findings['hadolint'] = @()
if ($dockerfiles.Count -eq 0) {
    $toolStatus.hadolint = 'not-applicable'; $toolSummary.hadolint = 'no Dockerfile found'
} elseif (-not $dockerOk) {
    $toolStatus.hadolint = 'could not run'; $toolSummary.hadolint = 'Docker is not available'
} else {
    Write-Log "hadolint: $($dockerfiles.Count) Dockerfile(s)"
    $r = Invoke-Native docker (@('run', '--rm', '-v', "${target}:/src:ro", '-w', '/src', $images.HADOLINT_IMAGE, 'hadolint', '--no-color') + $dockerfiles)
    $all = @($r.Out) + @($r.Err)
    $findings['hadolint'] = @($all | Where-Object { $_ -match '^[^ ]+:[0-9]+ (DL|SC)[0-9]+ ' })
    $n = $findings['hadolint'].Count
    if ($r.Code -eq 0) { $toolStatus.hadolint = 'pass'; $toolSummary.hadolint = "0 findings in $($dockerfiles.Count) Dockerfile(s)" }
    elseif ($r.Code -eq 1 -and $n -gt 0) { $toolStatus.hadolint = 'fail'; $toolSummary.hadolint = "$n findings in $($dockerfiles.Count) Dockerfile(s)" }
    else { $toolStatus.hadolint = 'could not run'; $toolSummary.hadolint = "hadolint exited $($r.Code): " + (($all | Select-Object -First 1) -as [string]) }
}

# ---------------------------------------------------------------- project commands
$shell = (Get-Process -Id $PID).Path
foreach ($name in 'build', 'lint', 'test') {
    if ($cfgError) { $cmdStatus[$name] = 'could not run'; $cmdText[$name] = $cfgError; continue }
    $c = if ($cfg) { Get-Cfg @('commands', $name) } else { '' }
    if (-not $c) { $cmdStatus[$name] = 'not configured'; $cmdText[$name] = ''; continue }
    if (Test-Placeholder $c) { $cmdStatus[$name] = 'placeholder'; $cmdText[$name] = $c; continue }
    $cmdText[$name] = $c
    Write-Log "project ${name}: $c"
    $r = Invoke-Native $shell @('-NoProfile', '-NonInteractive', '-Command', $c)
    $cmdLog[$name] = @($r.Out) + @($r.Err)
    $cmdStatus[$name] = if ($r.Code -eq 0) { 'pass' } else { 'fail' }
}

# ---------------------------------------------------------------- evaluate requirements
$rankOf = @{ 'fail' = 5; 'could not run' = 4; 'manual' = 3; 'pass' = 2; 'not-applicable' = 1 }
function ConvertTo-Cell([string]$s) { return ($s -replace '\|', '\|') -replace "`r?`n", ' ' }

function Get-TokenResult([string]$Token, [string]$Id, [string]$NotApplicable) {
    switch -Regex ($Token) {
        '^(gitleaks|semgrep|trivy|hadolint)$' { return @($toolStatus[$Token], "${Token}: $($toolSummary[$Token])") }
        '^cmd-(build|lint|test)$' {
            $n = $Token.Substring(4)
            switch ($cmdStatus[$n]) {
                'pass' { return @('pass', "$n command passed") }
                'fail' { return @('fail', "$n command failed") }
                'not configured' { return @('fail', "commands.$n not set in shipready.json") }
                'placeholder' { return @('fail', "commands.$n is still a placeholder in shipready.json") }
                default { return @('could not run', "${n}: $($cmdText[$n])") }
            }
        }
        '^test$' {
            if ($NotApplicable) { return @('not-applicable', "not applicable: $NotApplicable") }
            if ($cfgError) { return @('could not run', $cfgError) }
            if (-not $cfg) { return @('fail', 'no shipready.json, so no test is mapped') }
            $tname = Get-Cfg @('controls', $Id, 'test'); $tfile = Get-Cfg @('controls', $Id, 'file')
            if (-not $tname -or -not $tfile) { return @('fail', "no test mapped in shipready.json controls.$Id") }
            if ((Test-Placeholder $tname) -or (Test-Placeholder $tfile)) { return @('fail', "controls.$Id in shipready.json is still a placeholder") }
            $full = Join-Path $target $tfile
            if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { return @('fail', "mapped test file $tfile not found") }
            if (-not (Select-String -LiteralPath $full -SimpleMatch -Pattern $tname -Quiet)) { return @('fail', "test $tname not found in $tfile") }
            switch ($cmdStatus['test']) {
                'pass' { return @('pass', "test $tname in $tfile; test command passed") }
                'fail' { return @('fail', "test $tname in $tfile; test command failed") }
                'not configured' { return @('fail', "test $tname in $tfile; commands.test not set") }
                'placeholder' { return @('fail', "test $tname in $tfile; commands.test is still a placeholder") }
                default { return @('could not run', 'test command could not run') }
            }
        }
        '^manual$' {
            if ($NotApplicable) { return @('not-applicable', "not applicable: $NotApplicable") }
            $ev = if ($cfg) { Get-Cfg @('manual', $Id) } else { '' }
            if (Test-Placeholder $ev) { $ev = '' }
            if ($ev) { return @('manual', "manual check; evidence: $ev") }
            return @('manual', "manual check; no evidence recorded in shipready.json manual.$Id")
        }
        default { return @('could not run', "unknown proof token '$Token'") }
    }
}

$rows = [System.Collections.Generic.List[string]]::new()
$counts = [ordered]@{ 'pass' = 0; 'fail' = 0; 'could not run' = 0; 'manual' = 0; 'not-applicable' = 0 }
foreach ($line in Get-Content -LiteralPath $Requirements) {
    if ($line -notmatch '^\| SR-') { continue }
    $cells = $line.Split('|')
    $id = $cells[1].Trim()
    $proof = $cells[4].Trim().Trim('`')
    $na = if ($cfg) { Get-Cfg @('notApplicable', $id) } else { '' }
    if (Test-Placeholder $na) { $na = '' }  # a "<reason>" placeholder is not a reason
    $final = 'not-applicable'; $evidence = @()
    foreach ($tok in $proof.Split('+')) {
        $res = Get-TokenResult $tok.Trim() $id $na
        if ($rankOf[$res[0]] -gt $rankOf[$final]) { $final = $res[0] }
        $evidence += $res[1]
    }
    $counts[$final]++
    $rows.Add("| $id | $final | $proof | $(ConvertTo-Cell ($evidence -join '; ')) |")
}
$total = $rows.Count
if ($total -eq 0) { [Console]::Error.WriteLine("no requirement rows (| SR-.. |) found in $Requirements"); exit 2 }

if ($counts['fail'] -gt 0) { $result = 'FAIL'; $code = 1 }
elseif ($counts['could not run'] -gt 0) { $result = 'INCOMPLETE (some checks could not run)'; $code = 2 }
else { $result = 'PASS (automated checks)'; $code = 0 }
$auto = $counts['pass'] + $counts['fail'] + $counts['could not run']

$sb = [System.Text.StringBuilder]::new()
function Add-Line([string]$s = '') { [void]$sb.Append($s).Append("`n") }
function Add-Findings([string]$Title, $Lines) {
    $Lines = @($Lines | Where-Object { $_ })
    if ($Lines.Count -eq 0) { return }
    Add-Line "### $Title"; Add-Line; Add-Line '```text'
    $Lines | Select-Object -First 50 | ForEach-Object { Add-Line $_ }
    if ($Lines.Count -gt 50) { Add-Line "... $($Lines.Count - 50) more lines" }
    Add-Line '```'; Add-Line
}

Add-Line '# Preflight report'; Add-Line
Add-Line "- Project: ``$target``"
Add-Line "- Generated (UTC): $((Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss'))"
Add-Line "- Requirements: ``$Requirements`` ($total requirements)"
Add-Line '- Runner: preflight.ps1'
Add-Line "- Result: **$result**, exit code $code"; Add-Line
Add-Line '## Score'; Add-Line; Add-Line '| Status | Count |'; Add-Line '| --- | --- |'
foreach ($k in $counts.Keys) { Add-Line "| $k | $($counts[$k]) |" }
Add-Line
Add-Line "Automated score: $($counts['pass']) of $auto automatically checkable requirements pass. $($counts['manual']) requirements need a human check (manual); manual rows are never counted as pass."
Add-Line
Add-Line '## Requirements'; Add-Line; Add-Line '| ID | Status | Proof | Evidence |'; Add-Line '| --- | --- | --- | --- |'
$rows | ForEach-Object { Add-Line $_ }
Add-Line
Add-Line '## Tool runs'; Add-Line; Add-Line '| Tool | Status | Summary |'; Add-Line '| --- | --- | --- |'
foreach ($t in 'gitleaks', 'semgrep', 'trivy', 'hadolint') { Add-Line "| $t | $($toolStatus[$t]) | $(ConvertTo-Cell $toolSummary[$t]) |" }
foreach ($c in 'build', 'lint', 'test') {
    $txt = if ($cmdText[$c]) { $cmdText[$c] } else { 'not set in shipready.json' }
    Add-Line "| project $c | $($cmdStatus[$c]) | $(ConvertTo-Cell $txt) |"
}
Add-Line
Add-Line "Images: ``$($images.SEMGREP_IMAGE)``, ``$($images.TRIVY_IMAGE)``, ``$($images.HADOLINT_IMAGE)``."
Add-Line
Add-Line '## Findings'; Add-Line; Add-Line 'Secrets are redacted; only rule, file and line are shown.'; Add-Line
foreach ($k in $findings.Keys) { Add-Findings $k $findings[$k] }
foreach ($c in 'build', 'lint', 'test') {
    if ($cmdStatus[$c] -eq 'fail') { Add-Findings "project $c (last 30 lines)" (@($cmdLog[$c]) | Select-Object -Last 30) }
}
Add-Line '## What this report does not prove'; Add-Line
Add-Line '- Scanners find known patterns only. A pass does not prove the absence of design flaws such as missing authorization, broken business logic or an audit trail that records the wrong identity.'
Add-Line '- A `test` pass means a test with the mapped name exists and the suite passed, not that the test checks the control well. Run the security-reviewer agent and review the tests.'
Add-Line '- Manual rows need a named reviewer and dated evidence.'
Add-Line '- Trivy image scanning of built containers runs in CI, not in preflight.'

[IO.File]::WriteAllText($Report, $sb.ToString(), [Text.UTF8Encoding]::new($false))
Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue

Write-Log "report written to $Report"
Write-Log ("result: $result (pass {0}, fail {1}, could not run {2}, manual {3}, n/a {4})" -f $counts['pass'], $counts['fail'], $counts['could not run'], $counts['manual'], $counts['not-applicable'])
exit $code
