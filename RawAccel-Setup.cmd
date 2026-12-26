@echo off
title Universal Game Mode - Raw Accel setup
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0GameMode.ps1" -Action SetupRawAccel
echo.
pause
