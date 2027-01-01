@echo off
setlocal
call "%~dp0Environment.cmd"
set "AZORA_STUDIO_PROJECT="
if not "%~1"=="" set "AZORA_STUDIO_PROJECT=%~f1"
if defined AZORA_STUDIO_PROJECT set "AZORA_STUDIO_PROJECT=%AZORA_STUDIO_PROJECT:\=/%"
pushd "%~dp0" || exit /b 1
azora-studio.exe
set "result=%ERRORLEVEL%"
popd
exit /b %result%
