@echo off
setlocal
set "AZORA_STUDIO_FRAME_LIMIT=12"
set "AZORA_STUDIO_TRACE=1"
call "%~dp0Start.cmd" %* >"%TEMP%\Azora-Studio-smoke.log" 2>&1
set "result=%ERRORLEVEL%"
type "%TEMP%\Azora-Studio-smoke.log"
echo Azora Studio exit code %result%
exit /b %result%
