# Runs the whole test suite in one folder: the "any change is new software" check.
# Outside audit B2 and B3 (2026-12-10): before this, the full run and the overseer's probes lived
# only in the overseer's session; now anyone can rerun them.
#
#   .\tools\run_all.ps1                      # the folder this script is in (the repo root)
#   .\tools\run_all.ps1 -Folder .agent-copies\shell
#   .\tools\run_all.ps1 -Folder .agent-copies\shell -Slot auto   # a private test database
#
# Without -Slot: the main folder's own database; takes mail\db-lock (create-new only; waits while
# another session holds it) and always removes it.
# With -Slot 1, 2, 3, 4 or auto (Derek, 2026-12-12: three test slots; 2026-12-23: a fourth): the run gets its own local
# database (tools/slots.py: own name, own ports, own web ports) and takes mail\db-lock-slotN
# instead, so up to four runs go at once. auto takes the first free slot and waits if all four
# are busy. The folder's tools must follow the slot (HBS_* variables); a folder that doesn't is
# refused, never run against the wrong database. Needs Docker Desktop running. The Playwright test password comes from $env:HBS_TEST_PASSWORD
# or the folder's ignored .env (HBS_TEST_PASSWORD=...); it is never printed.
# Prints "== step" headers and each step's result lines; read them for "failed" / "FAIL".
param([string]$Folder = (Split-Path -Parent $PSScriptRoot), [string]$Slot = "")

$ErrorActionPreference = "Continue"
$Folder = (Resolve-Path $Folder).Path
$main = $Folder
while ($main -and -not (Test-Path (Join-Path $main "mail"))) { $main = Split-Path -Parent $main }
if (-not $main) { "run_all: can't find the main folder's mail\ for the db lock"; exit 3 }
$lock = Join-Path $main "mail\db-lock"
$container = "supabase_db_HorseBenchSuite"
if ($Slot -and $Slot -notin "1", "2", "3", "4", "auto") { "run_all: -Slot must be 1, 2, 3, 4 or auto"; exit 2 }
if ($Slot) {
  # A folder whose web tests still use fixed ports would hit another run's server: refuse.
  $pw = Get-Content (Join-Path $Folder "apps\web\playwright.config.ts") -Raw -ErrorAction SilentlyContinue
  if (-not ($pw -match "HBS_WEB_PORT")) { "run_all: this folder's tools don't follow test slots yet (apps/web/playwright.config.ts); run without -Slot"; exit 3 }
}
$docker = Join-Path $env:LOCALAPPDATA "Programs\DockerDesktop\resources\bin"
if (Test-Path $docker) { $env:PATH = "$docker;$env:PATH" }
if (-not $env:HBS_TEST_PASSWORD) {
  $envFile = Join-Path $Folder ".env"
  if (Test-Path $envFile) {
    $line = Get-Content $envFile | Where-Object { $_ -like "HBS_TEST_PASSWORD=*" } | Select-Object -First 1
    if ($line) { $env:HBS_TEST_PASSWORD = $line.Substring(18).Trim().Trim('"') }
  }
}

function Get-Lock {
  # Slot 4 only for a folder whose tools/slots.py knows it (older agent copies stop at 3).
  $four = (Get-Content (Join-Path $Folder "tools\slots.py") -Raw -ErrorAction SilentlyContinue) -match "SLOTS = \(1, 2, 3, 4\)"
  $choices = if ($Slot -eq "auto") { if ($four) { "1", "2", "3", "4" } else { "1", "2", "3" } } elseif ($Slot) { , $Slot } else { , "" }
  while ($true) {
    # Don't start another test database when memory is short (Derek, 2026-12-24: four runs at once
    # left 1.6 GB of 32 GB free and screen tests timed out). Each run needs about 4 to 5 GB.
    $freeGb = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
    if ($freeGb -lt 6) { "waiting: only {0:N1} GB of memory free (need 6)" -f $freeGb; Start-Sleep 60; continue }
    foreach ($n in $choices) {
      $path = if ($n) { Join-Path $main "mail\db-lock-slot$n" } else { Join-Path $main "mail\db-lock" }
      try {
        New-Item -ItemType File $path -ErrorAction Stop | Out-Null
        Set-Content $path "run_all $Folder $(Get-Date -Format s)"
        $script:lock = $path; $script:slotNo = $n; return
      } catch { }
    }
    "waiting for $(if ($Slot) { "a test slot" } else { "db-lock: $(Get-Content $lock -ErrorAction SilentlyContinue)" })"; Start-Sleep 60
  }
}

function Use-Slot([string]$n) {
  # Copy this folder's supabase/ into the slot, point every tool at it, start it if it's down.
  $lines = python (Join-Path $Folder "tools\slots.py") prepare $n --from $Folder
  if ($LASTEXITCODE -ne 0) { throw "slots.py prepare $n failed" }
  foreach ($l in $lines) { $k, $v = $l -split "=", 2; Set-Item "Env:$k" $v }
  $env:SUPABASE_WORKDIR = $env:HBS_SUPABASE_WORKDIR  # every `npx supabase` follows this
  $script:container = $env:HBS_DB_CONTAINER
  "== slot $n ($env:SUPABASE_WORKDIR, web $env:HBS_WEB_PORT)"
  # Restart so the slot's settings (ports, redirect links) are the ones just written.
  npx supabase stop 2>&1 | Out-Null
  npx supabase start 2>&1 | Select-Object -Last 1
  if ($LASTEXITCODE -ne 0) { throw "slot $n would not start" }
}

function Invoke-Probe([string]$name, [string]$pattern) {
  "== probe $name"
  Get-Content (Join-Path $Folder "tests\overseer\$name.sql") -Raw |
    docker exec -i $container psql -U postgres -d postgres -q 2>&1 |
    Select-String $pattern
}

Get-Lock
try {
  Set-Location $Folder
  if ($slotNo) { Use-Slot $slotNo }
  else {
    # The main database runs only when needed (Derek, 2026-12-23); tools/db_watch.ps1 stops it when idle.
    "== main database"; npx supabase start 2>&1 | Select-Object -Last 1
  }
  "== git"; git log --oneline -1; git status --short
  # The Supabase CLI must be the pinned one: a folder without node_modules makes npx fetch the
  # newest CLI, whose type generator marks some view columns differently (2026-12-17, 3.4.0 vs 3.7.0).
  $pin = (Get-Content package.json -Raw | ConvertFrom-Json).devDependencies.supabase
  if (-not (Test-Path node_modules\supabase)) { npm ci --no-audit --no-fund 2>&1 | Select-Object -Last 1 }
  $cli = (npx supabase --version 2>$null | Select-Object -First 1)
  "== supabase cli"; "pinned $pin, running $cli"; if ($cli -ne $pin) { "exit 2" } else { "exit 0" }
  # Print unittest's own summary (Ran / OK / FAILED): the last lines can be other output (shell, 2026-12-17).
  "== tools tests"; python -m unittest discover -s tests/tools 2>&1 | Select-String '^(Ran|OK|FAILED|FAIL:|ERROR:)'; "exit $LASTEXITCODE"
  "== sync check"; python tools/sync_modules.py --check; "exit $LASTEXITCODE"
  "== check_encoding"; python tools/check_encoding.py 2>&1 | Select-Object -Last 5; "exit $LASTEXITCODE"
  "== check_migration_names"; python tools/check_migration_names.py --tree 2>&1 | Select-Object -Last 5; "exit $LASTEXITCODE"
  "== db reset"; npx supabase db reset 2>&1 | Select-Object -Last 1
  "== set_test_passwords"; python tools/set_test_passwords.py 2>&1 | Select-Object -Last 1
  "== set_local_directory"; python tools/set_local_directory.py 2>&1 | Select-Object -Last 1
  # Print an exit line too: a "not ok" must show as a failure by code, not only in the text (T14, 2026-12-18).
  "== pgtap"; $pgOut = npx supabase test db 2>&1; $pgOut | Select-String 'Files=|Result|not ok|Failed'
  if (($pgOut | Select-String -SimpleMatch 'Result: PASS') -and -not ($pgOut | Select-String '^\s*not ok')) { "exit 0" } else { "exit 2" }
  # Every failed seed check and the exit code: run 84 showed only the last line and no exit (2027-01-01).
  "== check_seed"; $seedOut = python tools/check_seed.py 2>&1; $seedCode = $LASTEXITCODE
  $seedOut | Select-String '^\s+- |passed|failed|OK' | Select-Object -Last 30; "exit $seedCode"
  "== check_types"; & "C:\Program Files\Git\bin\sh.exe" tools/check_types.sh 2>&1 | Select-Object -Last 1; "exit $LASTEXITCODE"
  "== check_role_lists"; python tools/check_role_lists.py 2>&1 | Select-Object -Last 3; "exit $LASTEXITCODE"
  Set-Location apps\web
  if (-not (Test-Path node_modules)) { npm ci 2>&1 | Select-Object -Last 1 }
  # In a slot, the web app must point at the slot's database: write .env.local for this run.
  if ($slotNo -or -not (Test-Path .env.local)) { npm run env:local 2>&1 | Select-Object -Last 1 }
  "== lint"; npm run lint 2>&1 | Select-Object -Last 2; "exit $LASTEXITCODE"
  "== build"; $buildOut = npm run build 2>&1; $buildExit = $LASTEXITCODE; $buildOut | Select-Object -Last 1; "exit $buildExit"
  # A failed build leaves Playwright with no app: it waited 3 hours once (scheduling, 2026-12-17). Show the errors and skip it.
  if ($buildExit -ne 0) {
    $buildOut | Select-String 'error' | Select-Object -First 10 | ForEach-Object { "  $_" }
    "== playwright"; "skipped: the build failed"; "exit 2"
  } else {
    "== playwright"; npx playwright test --reporter=line 2>&1 | Select-String '^\s+\d+ (passed|failed|skipped|flaky|did not run)|^\s+\[[\w-]+\] '; "exit $LASTEXITCODE"
  }
  Set-Location $Folder
  foreach ($d in Get-ChildItem modules\*\tests -Directory -ErrorAction SilentlyContinue) {
    # Stations' simulator runs after the probes (below): here the passwords are gone, so it would skip.
    if ($d.Parent.Name -eq "stations") { continue }
    if (Get-ChildItem $d.FullName -Filter "test_*.py" -ErrorAction SilentlyContinue) {
      "== python $($d.Parent.Name)"; python -m unittest discover -s $d.FullName 2>&1 | Select-String '^(Ran|OK|FAILED|FAIL:|ERROR:)'
    }
  }
  "== backoffice python"; python -m unittest discover -s modules/backoffice/service/tests 2>&1 | Select-String '^(Ran|OK|FAILED|FAIL:|ERROR:)'
  "== node"; Get-ChildItem modules\*\tests\*.test.ts | ForEach-Object { "$($_.Name): " + ((node --test $_.FullName 2>&1 | Out-String) -replace '(?s).*?(pass \d+).*?(fail \d+).*', '$1 $2') }
  # The overseer's probes run on a fresh seed: reset again so Playwright's changes don't count.
  "== reset for probes"; npx supabase db reset 2>&1 | Select-Object -Last 1
  python tools/set_test_passwords.py 2>&1 | Out-Null; python tools/set_local_directory.py 2>&1 | Out-Null
  # A reset adds job_photos rows but no files; the folder is left on this seed, so upload them (jobs X8,
  # 2026-12-18). Not before pgTAP: a pgTAP test may count files in an empty bucket.
  "== seed_photo_files"; python tools/seed_photo_files.py --json 2>&1 | Select-Object -Last 1; "exit $LASTEXITCODE"
  Invoke-Probe "probe_slice_f" "FAIL|TOTAL"
  foreach ($p in "probe_slice_g", "probe_slice_h", "probe_open_jobs", "probe_slice_i", "probe_slice_j", "probe_slice_k", "probe_prices_menu", "probe_wall_phase5", "probe_audit_phase45") {
    Invoke-Probe $p "FAIL|PROBES|ERROR|WRONG|NAMED"
  }
  # Stations' device simulator (slice 6.2): the one test through the real API. It adds its own
  # stations, keys and badges, so it runs after the probes; HBS_REQUIRE_SIM=1 makes "not ready" a
  # failure (exit 5), never a skip (stations, 2027-01-01).
  if (Test-Path modules/stations/tests) {
    "== stations simulator"; $env:HBS_REQUIRE_SIM = "1"
    python -m unittest discover -s modules/stations/tests 2>&1 | Select-String '^(Ran|OK|FAILED|FAIL:|ERROR:)'; "exit $LASTEXITCODE"
    Remove-Item Env:HBS_REQUIRE_SIM -ErrorAction SilentlyContinue
  }
  # The ai service's tests sign in as the seeded people, so they run on the fresh seed too.
  if (Test-Path modules/ai/service/tests) {
    "== ai service python"; python -m unittest discover -s modules/ai/service/tests 2>&1 | Select-String '^(Ran|OK|FAILED|FAIL:|ERROR:)'
  }
  # The manuals converter's tests (slice 6.1) also use the fresh seed.
  if (Test-Path modules/manuals/service/tests) {
    "== manuals service python"; python -m unittest discover -s modules/manuals/service/tests 2>&1 | Select-String '^(Ran|OK|FAILED|FAIL:|ERROR:)'
  }
  "== known answer"; python tests/known_answer/run.py 2>&1 | Select-Object -Last 3; "exit $LASTEXITCODE"
  "== git status after"; git status --short
} finally {
  if ($slotNo) {
    # Stop the slot so an idle test database holds no memory (Derek, 2026-12-23: memory is short).
    # The next run starts it again anyway (Use-Slot stops and starts every time).
    npx supabase stop 2>&1 | Out-Null
    # Give the folder back its main-database settings for the agent's own use.
    foreach ($k in "SUPABASE_WORKDIR", "HBS_SUPABASE_WORKDIR", "HBS_WEB_PORT", "HBS_WEB_PORT_SELFHOSTED", "HBS_MAILPIT_URL", "HBS_DB_CONTAINER") { Remove-Item "Env:$k" -ErrorAction SilentlyContinue }
    Set-Location (Join-Path $Folder "apps\web"); npm run env:local 2>&1 | Out-Null
  }
  Set-Location $Folder
  Remove-Item $lock -ErrorAction SilentlyContinue
}
