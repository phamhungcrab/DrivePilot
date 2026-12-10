@echo off
setlocal
chcp 65001 >nul
title DrivePilot 4.4 - Google Drive / Windows
cd /d "%~dp0"
if not exist "%~dp0DrivePilot.ps1" (
  echo ERROR: Khong tim thay DrivePilot.ps1 cung thu muc.
  pause
  exit /b 1
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0DrivePilot.ps1" %*
set "exitcode=%ERRORLEVEL%"
echo.
if not "%exitcode%"=="0" echo DrivePilot exited with code %exitcode%.
echo Nhan phim bat ky de dong cua so...
pause >nul
exit /b %exitcode%
