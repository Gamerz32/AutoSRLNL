@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Uninstall-AutoSRLNL.ps1" -ResetD3DConfig %*
pause
