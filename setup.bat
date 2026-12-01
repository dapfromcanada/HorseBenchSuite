@echo off
rem Double-click or run from this folder. Runs tools\setup.ps1 (safe: no deletes, no overwrites).
rem Add -DryRun to only show what it would do:  setup.bat -DryRun
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\setup.ps1" %*
echo.
pause
