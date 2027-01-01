@echo off
setlocal
call "%~dp0Environment.cmd"
"%~dp0azora-launcher.exe"
exit /b %errorlevel%
