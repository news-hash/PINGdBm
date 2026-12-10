@echo off
rem Starts PINGdBm in the large high-contrast view (for people with low vision).
start "" conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0PINGdBm.ps1" -Big
