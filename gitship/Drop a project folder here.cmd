@echo off
if "%~1"=="" (
  echo Drag a project folder onto this file.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0gitship.ps1" menu -Path "%~1"
echo.
pause
