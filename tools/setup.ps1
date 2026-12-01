# setup.ps1: one-time setup for a new copy of HorseBenchSuite on Windows.
#
# What it does (and nothing else):
#   1. Copies templates\dot-claude\ to .claude\              (only files that aren't there yet)
#   2. Copies templates\github-issue-request.md to .github\ISSUE_TEMPLATE\request.md (only if missing)
#   3. Starts a Git repository if there isn't one, on branch "main"
#   4. Turns on the commit checks: git config core.hooksPath .githooks
#   5. Checks that Python is installed (the checks and the module guard need it)
#
# Safe by design: it never deletes, never overwrites an existing file, never commits or pushes.
# Run it again any time; it skips whatever is already done.
#
# Run from the repo folder (E:\HorseBenchSuite):
#   powershell -ExecutionPolicy Bypass -File tools\setup.ps1            (do it)
#   powershell -ExecutionPolicy Bypass -File tools\setup.ps1 -DryRun    (only show what it would do)
#   ... -UpdateClaudeFiles   replace the .claude files with newer ones from templates\dot-claude\.
#                            The old file is kept beside it as <name>.bak-<date> first.

param([switch]$DryRun, [switch]$UpdateClaudeFiles)

$ErrorActionPreference = "Stop"
$problems = 0

function Say($text) { Write-Host $text }
function Step($text) { Write-Host ""; Write-Host "== $text" -ForegroundColor Cyan }

# --- Make sure we are in the repo folder, so nothing lands in the wrong place ---
$root = (Get-Location).Path
foreach ($must in @("CLAUDE.md", "docs\CONTRACTS.md", "templates\dot-claude\settings.json")) {
    if (-not (Test-Path (Join-Path $root $must))) {
        Write-Host "Stopped: $must not found. Run this from the HorseBenchSuite folder, e.g.:" -ForegroundColor Red
        Write-Host "  cd E:\HorseBenchSuite"
        Write-Host "  powershell -ExecutionPolicy Bypass -File tools\setup.ps1"
        exit 3
    }
}
if ($DryRun) { Say "DRY RUN: nothing will be changed." }
Say "Repo folder: $root"

# --- Copy one file only if the target doesn't exist ---
function Copy-IfMissing($from, $to) {
    if (Test-Path $to) {
        Say "  skip (already there): $to"
        return
    }
    if ($DryRun) { Say "  would copy: $from -> $to"; return }
    $dir = Split-Path $to -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    Copy-Item -Path $from -Destination $to
    Say "  copied: $to"
}

# 1. .claude
Step "1. Claude Code settings and module guard (.claude\)"
$src = Join-Path $root "templates\dot-claude"
Get-ChildItem -Path $src -Recurse -File | ForEach-Object {
    $rel = $_.FullName.Substring($src.Length).TrimStart("\")
    $to = Join-Path $root (Join-Path ".claude" $rel)
    $same = (Test-Path $to) -and ((Get-FileHash $to).Hash -eq (Get-FileHash $_.FullName).Hash)
    if ($UpdateClaudeFiles -and (Test-Path $to) -and -not $same) {
        $backup = "$to.bak-" + (Get-Date -Format "yyyyMMdd-HHmmss")
        if ($DryRun) { Say "  would update: $to (old one kept as $backup)" }
        else {
            Copy-Item -Path $to -Destination $backup
            Copy-Item -Path $_.FullName -Destination $to -Force
            Say "  updated: $to (old one kept as $backup)"
        }
    } elseif ((Test-Path $to) -and -not $same) {
        Write-Host "  differs from template: $to (run with -UpdateClaudeFiles to update it)" -ForegroundColor Yellow
    } else {
        Copy-IfMissing $_.FullName $to
    }
}

# 2. .github issue template
Step "2. Request template (.github\ISSUE_TEMPLATE\request.md)"
Copy-IfMissing (Join-Path $root "templates\github-issue-request.md") (Join-Path $root ".github\ISSUE_TEMPLATE\request.md")

# 2b. The shared mailbox (gitignored, so a fresh copy needs its folders made)
Step "2b. Shared mailbox (mail\<who>\done\)"
$boxes = @("overseer", "shell") + (Get-ChildItem -Path (Join-Path $root "modules") -Directory | ForEach-Object { $_.Name })
foreach ($box in $boxes) {
    $done = Join-Path $root "mail\$box\done"
    if (Test-Path $done) { continue }
    if ($DryRun) { Say "  would make: mail\$box\done" }
    else { New-Item -ItemType Directory -Force -Path $done | Out-Null; Say "  made: mail\$box\done" }
}

# 3 and 4. Git
Step "3. Git repository"
$git = Get-Command git -ErrorAction SilentlyContinue
if (-not $git) {
    Write-Host "  Git is not installed. Install Git for Windows (https://git-scm.com), then run this again." -ForegroundColor Yellow
    $problems++
} else {
    if (Test-Path (Join-Path $root ".git")) {
        Say "  skip (already a Git repository)"
    } elseif ($DryRun) {
        Say "  would run: git init -b main"
    } else {
        git init -b main | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Host "  git init failed." -ForegroundColor Red; $problems++ }
        else { Say "  started a Git repository on branch main" }
    }

    Step "4. Commit checks (core.hooksPath = .githooks)"
    $current = ""
    if (Test-Path (Join-Path $root ".git")) { $current = (git config --get core.hooksPath) 2>$null }
    if ($current -eq ".githooks") {
        Say "  skip (already on)"
    } elseif ($DryRun) {
        Say "  would run: git config core.hooksPath .githooks"
    } elseif (Test-Path (Join-Path $root ".git")) {
        git config core.hooksPath .githooks
        Say "  commit checks turned on"
    }
}

# 5. Python
Step "5. Python (needed by the commit checks and the module guard)"
$py = $null
foreach ($name in @("python", "python3")) {
    try {
        $out = & $name --version 2>&1
        if ($LASTEXITCODE -eq 0 -and "$out" -match "Python 3") { $py = $name; Say "  found: $out ($name)"; break }
    } catch { }
}
if (-not $py) {
    Write-Host "  Python 3 not found. Install it from https://www.python.org (tick 'Add to PATH'), then run this again." -ForegroundColor Yellow
    Write-Host "  Note: the Microsoft Store 'python' shortcut doesn't count; it only opens the Store." -ForegroundColor Yellow
    $problems++
} elseif ($py -ne "python") {
    Write-Host "  Heads up: .claude\settings.json calls 'python'. Only '$py' works here, so the module guard won't run until 'python' works too." -ForegroundColor Yellow
    $problems++
}

# --- Summary ---
Step "Done"
if ($problems -eq 0) {
    Say "All set. Nothing was deleted or overwritten. Next: install Node.js 20+ and Docker Desktop for Phase 0."
    exit 0
} else {
    Say "$problems thing(s) need your attention above. Fix them and run this again; finished steps are skipped."
    exit 1
}
