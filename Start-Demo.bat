@echo off
rem Test run without a router: signal values are simulated - ping, speed test and problem check are real
rem Runs without a console window (conhost --headless, Windows 10 1903 or newer). Everything stays in this folder.
start "" conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0PINGdBm.ps1" -Demo
