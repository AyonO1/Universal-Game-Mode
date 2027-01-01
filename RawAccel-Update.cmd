@echo off
title Universal Game Mode - Raw Accel update
if exist "%~dp0GameMode.ps1" goto run
echo Please extract the whole ZIP file first, then run this file again.
echo Right-click the ZIP and choose Extract All.
echo.
pause
exit /b 1
:run
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0GameMode.ps1" -Action UpdateRawAccel
echo.
pause
