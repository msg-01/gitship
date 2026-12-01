@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0gitship.ps1" install
echo.
pause
