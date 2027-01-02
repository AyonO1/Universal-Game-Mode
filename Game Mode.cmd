@echo off
title Universal Game Mode
if exist "%~dp0GameMode.ps1" goto run
echo Please extract the whole ZIP file first, then run this file again.
echo Right-click the ZIP and choose Extract All.
echo.
pause
exit /b 1
:run
if /i "%~1"=="text" goto text
if not exist "%~dp0GameMode.UI.ps1" goto text
start "" /min powershell -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0GameMode.UI.ps1"
exit /b 0
:text
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0GameMode.ps1" -Action Menu
echo.
pause
