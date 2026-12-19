@echo off
cd /d "%~dp0"
python "%~dp0find_phone.py" %*
echo.
pause
