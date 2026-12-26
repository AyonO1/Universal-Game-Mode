@echo off
title Universal Game Mode
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0GameMode.ps1" -Action Restore
echo.
pause
