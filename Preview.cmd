@echo off
title Universal Game Mode
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0GameMode.ps1" -Action Start -DryRun
echo.
pause
