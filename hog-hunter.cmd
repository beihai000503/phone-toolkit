@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0hog-hunter.ps1" %*
echo.
echo ---- done, press any key ----
pause
