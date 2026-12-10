@echo off
rem Starts PINGdBm with read aloud (Windows voice). Keys: F1 help, F2 speed test, F3 result, F4 connection, F6 read aloud on/off.
start "" conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0PINGdBm.ps1" -Speak
