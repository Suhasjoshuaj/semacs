@echo off
rem install.cmd -- installs everything semacs needs on Windows (runs install.ps1).
rem Double-click it, or from a terminal:  install.cmd [-Skip rust,java] [-ConfigOnly] [-DryRun]
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
set rc=%errorlevel%
pause
exit /b %rc%
