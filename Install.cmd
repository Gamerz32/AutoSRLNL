@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Install-AutoSRLNL.ps1" %*
pause
