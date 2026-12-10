@echo off
rem Starts the demo with a visible console window: if something does not start, the error message stays visible
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -NoExit -File "%~dp0PINGdBm.ps1" -Demo -ShowConsole
