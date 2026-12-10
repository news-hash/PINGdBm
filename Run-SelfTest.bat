@echo off
rem Builds all windows, charts and a PDF with sample data (no window is shown) and reports OK/FAIL for every part
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0PINGdBm.ps1" -SelfTest
echo.
pause
