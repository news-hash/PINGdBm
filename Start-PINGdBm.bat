@echo off
rem Starts PINGdBm without installation (e.g. straight from the USB stick).
rem Runs without a console window (conhost --headless, Windows 10 1903 or newer). Everything stays in this folder.
start "" conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0PINGdBm.ps1"
