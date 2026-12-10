@echo off
setlocal
chcp 65001 >nul
cd /d "%~dp0"
echo == 1. KIEM TRA CU PHAP POWERSHELL ==
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Check-DrivePilot-Syntax.ps1"
if errorlevel 1 goto fail
echo.
echo == 2. SELF TEST OFFLINE (KHONG GOOGLE DRIVE / KHONG XOA) ==
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0DrivePilot.ps1" -SelfTest
if errorlevel 1 goto fail
echo.
echo ALL OFFLINE TESTS PASSED
timeout /t 0 >nul 2>&1 && pause
exit /b 0
:fail
echo FAILED. KHONG SU DUNG CHUC NANG XOA TREN DU LIEU THAT.
timeout /t 0 >nul 2>&1 && pause
exit /b 1
