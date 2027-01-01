@echo off
setlocal
call "%~dp0Environment.cmd"
"%~dp0azora.exe" %*
exit /b %errorlevel%
