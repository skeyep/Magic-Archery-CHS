@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0patch\Patch.ps1" -Mode Install
if errorlevel 1 echo Operation failed.
pause
