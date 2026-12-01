# Start a warm Claude Code session for one module, limited to that module's files (Windows).
#   .\tools\session.ps1 jobs      -> a "jobs" session
#   .\tools\session.ps1           -> a lead session (no limit), for work across modules
# Run from the repo root.
param([string]$Module = "")
if ($Module) {
    if (-not (Test-Path "modules/$Module/MODULE.md")) {
        Write-Error "No module called '$Module' (modules/$Module/MODULE.md is missing)."
        exit 3
    }
    $env:OPS_MODULE = $Module
} else {
    Remove-Item Env:OPS_MODULE -ErrorAction SilentlyContinue
}
claude
