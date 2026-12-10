# Runs the whole test suite in one folder: the "any change is new software" check.
# Outside audit B2 and B3 (2026-12-10): before this, the full run and the overseer's probes lived
# only in the overseer's session; now anyone can rerun them.
#
#   .\tools\run_all.ps1                      # the folder this script is in (the repo root)
#   .\tools\run_all.ps1 -Folder .agent-copies\shell
#
# Takes mail\db-lock (create-new only; waits while another session holds it) and always removes
# it. Needs Docker Desktop running. The Playwright test password comes from $env:HBS_TEST_PASSWORD
# or the folder's ignored .env (HBS_TEST_PASSWORD=...); it is never printed.
# Prints "== step" headers and each step's result lines; read them for "failed" / "FAIL".
param([string]$Folder = (Split-Path -Parent $PSScriptRoot))

$ErrorActionPreference = "Continue"
$Folder = (Resolve-Path $Folder).Path
$main = $Folder
while ($main -and -not (Test-Path (Join-Path $main "mail"))) { $main = Split-Path -Parent $main }
if (-not $main) { "run_all: can't find the main folder's mail\ for the db lock"; exit 3 }
$lock = Join-Path $main "mail\db-lock"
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
  while ($true) {
    try { New-Item -ItemType File $lock -ErrorAction Stop | Out-Null; Set-Content $lock "run_all $Folder $(Get-Date -Format s)"; return }
    catch { "waiting for db-lock: $(Get-Content $lock -ErrorAction SilentlyContinue)"; Start-Sleep 60 }
  }
}

function Invoke-Probe([string]$name, [string]$pattern) {
  "== probe $name"
  Get-Content (Join-Path $Folder "tests\overseer\$name.sql") -Raw |
    docker exec -i supabase_db_HorseBenchSuite psql -U postgres -d postgres -q 2>&1 |
    Select-String $pattern
}

Get-Lock
try {
  Set-Location $Folder
  "== git"; git log --oneline -1; git status --short
  "== tools tests"; python -m unittest discover -s tests/tools 2>&1 | Select-Object -Last 2
  "== sync check"; python tools/sync_modules.py --check; "exit $LASTEXITCODE"
  "== db reset"; npx supabase db reset 2>&1 | Select-Object -Last 1
  "== set_test_passwords"; python tools/set_test_passwords.py 2>&1 | Select-Object -Last 1
  "== set_local_directory"; python tools/set_local_directory.py 2>&1 | Select-Object -Last 1
  "== pgtap"; npx supabase test db 2>&1 | Select-String 'Files=|Result|not ok|Failed'
  "== check_seed"; python tools/check_seed.py 2>&1 | Select-Object -Last 1
  "== check_types"; & "C:\Program Files\Git\bin\sh.exe" tools/check_types.sh 2>&1 | Select-Object -Last 1; "exit $LASTEXITCODE"
  Set-Location apps\web
  if (-not (Test-Path node_modules)) { npm ci 2>&1 | Select-Object -Last 1 }
  if (-not (Test-Path .env.local)) { npm run env:local 2>&1 | Select-Object -Last 1 }
  "== lint"; npm run lint 2>&1 | Select-Object -Last 2; "exit $LASTEXITCODE"
  "== build"; npm run build 2>&1 | Select-Object -Last 1; "exit $LASTEXITCODE"
  "== playwright"; npx playwright test --reporter=line 2>&1 | Select-String '^\s+\d+ (passed|failed|skipped|flaky|did not run)|^\s+\[[\w-]+\] '; "exit $LASTEXITCODE"
  Set-Location $Folder
  foreach ($d in Get-ChildItem modules\*\tests -Directory -ErrorAction SilentlyContinue) {
    if (Get-ChildItem $d.FullName -Filter "test_*.py" -ErrorAction SilentlyContinue) {
      "== python $($d.Parent.Name)"; python -m unittest discover -s $d.FullName 2>&1 | Select-String '^(Ran|OK|FAILED)'
    }
  }
  "== backoffice python"; python -m unittest discover -s modules/backoffice/service/tests 2>&1 | Select-String '^(Ran|OK|FAILED)'
  "== node"; Get-ChildItem modules\*\tests\*.test.ts | ForEach-Object { "$($_.Name): " + ((node --test $_.FullName 2>&1 | Out-String) -replace '(?s).*?(pass \d+).*?(fail \d+).*', '$1 $2') }
  # The overseer's probes run on a fresh seed: reset again so Playwright's changes don't count.
  "== reset for probes"; npx supabase db reset 2>&1 | Select-Object -Last 1
  python tools/set_test_passwords.py 2>&1 | Out-Null; python tools/set_local_directory.py 2>&1 | Out-Null
  Invoke-Probe "probe_slice_f" "FAIL|TOTAL"
  foreach ($p in "probe_slice_g", "probe_slice_h", "probe_open_jobs", "probe_slice_i", "probe_slice_j", "probe_slice_k", "probe_prices_menu") {
    Invoke-Probe $p "FAIL|PROBES|ERROR|WRONG|NAMED"
  }
  "== known answer"; python tests/known_answer/run.py 2>&1 | Select-Object -Last 3; "exit $LASTEXITCODE"
  "== git status after"; git status --short
} finally {
  Set-Location $Folder
  Remove-Item $lock -ErrorAction SilentlyContinue
}
