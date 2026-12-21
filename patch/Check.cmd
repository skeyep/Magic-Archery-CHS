@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Patch.ps1" -Mode Check
if errorlevel 1 echo Operation failed.
pause
