@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0app-scan.ps1" %*
echo.
echo ---- done, press any key ----
pause
