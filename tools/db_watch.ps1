# db_watch.ps1: stop local test databases nobody is using, so they hold no memory.
#
# Derek, 2026-12-23: "monitor the databases and control them, only spin them up when needed."
# The computer has 32 GB and each running database (main or slot) holds about 1.5 to 2.5 GB.
#
# A database is in use while its lock file exists (mail\db-lock for the main one,
# mail\db-lock-slotN for slot N): that is the rule every session already follows. A running
# database with no lock for -IdleMinutes in a row is stopped. Nothing is ever started here:
# run_all.ps1 starts the main database or a slot when a run needs it.
#
#   .\tools\db_watch.ps1                     # one pass: report, stop what has been idle long enough
#   .\tools\db_watch.ps1 -Loop -Hours 8      # check every -EveryMinutes for 8 hours
#
# The log is mail\db-watch.log in the main folder (gitignored, like all of mail\).
param([switch]$Loop, [double]$Hours = 8, [int]$EveryMinutes = 5, [int]$IdleMinutes = 10)

$main = Split-Path -Parent $PSScriptRoot
$log = Join-Path $main "mail\db-watch.log"
$docker = Join-Path $env:LOCALAPPDATA "Programs\DockerDesktop\resources\bin"
if (Test-Path $docker) { $env:PATH = "$docker;$env:PATH" }

$stacks = @(
  @{ Name = "main"; Project = "HorseBenchSuite"; Lock = "mail\db-lock"; Workdir = "" }
) + (1..4 | ForEach-Object {
  @{ Name = "slot$_"; Project = "HBS_slot$_"; Lock = "mail\db-lock-slot$_"; Workdir = ".slots\slot$_" }
})
$idleSince = @{}

function Write-Log([string]$text) {
  $line = "$(Get-Date -Format s) $text"
  Add-Content -Path $log -Value $line -Encoding utf8
  $line
}

function Test-Running([string]$project) {
  $names = docker ps --format "{{.Names}}" 2>$null
  return [bool]($names | Where-Object { $_ -eq "supabase_db_$project" })
}

function Stop-Stack($s) {
  Push-Location $main
  try {
    if ($s.Workdir) { $env:SUPABASE_WORKDIR = Join-Path $main $s.Workdir } else { Remove-Item Env:SUPABASE_WORKDIR -ErrorAction SilentlyContinue }
    npx supabase stop 2>&1 | Out-Null
    Write-Log "stopped $($s.Name) (no lock for $IdleMinutes minutes)"
  } finally {
    Remove-Item Env:SUPABASE_WORKDIR -ErrorAction SilentlyContinue
    Pop-Location
  }
}

function Invoke-Pass {
  foreach ($s in $stacks) {
    if (-not (Test-Running $s.Project)) { $idleSince.Remove($s.Name); continue }
    if (Test-Path (Join-Path $main $s.Lock)) { $idleSince.Remove($s.Name); continue }
    if (-not $idleSince.ContainsKey($s.Name)) { $idleSince[$s.Name] = Get-Date; Write-Log "$($s.Name) running with no lock; stop in $IdleMinutes minutes if still idle"; continue }
    if (((Get-Date) - $idleSince[$s.Name]).TotalMinutes -ge $IdleMinutes) {
      # Check the lock once more just before stopping: a run may have just taken it.
      if (-not (Test-Path (Join-Path $main $s.Lock))) { Stop-Stack $s }
      $idleSince.Remove($s.Name)
    }
  }
}

$until = (Get-Date).AddHours($Hours)
do {
  Invoke-Pass
  if (-not $Loop) { break }
  Start-Sleep -Seconds (60 * $EveryMinutes)
} while ((Get-Date) -lt $until)
if ($Loop) { Write-Log "watch ended after $Hours hours" }
