@echo off
setlocal
set "AZORA_TARGET=windows"
set "AZORA_RENDERER=vulkan"
set "HOME=%USERPROFILE:\=/%"
set "AZORA_STUDIO_PREFERENCES=%LOCALAPPDATA:\=/%/Azora Studio"
set "AZORA_STUDIO_PROJECT="
if not "%~1"=="" set "AZORA_STUDIO_PROJECT=%~f1"
set "AZORA_STUDIO_PROJECT=%AZORA_STUDIO_PROJECT:\=/%"
if "%~1"=="" set "AZORA_STUDIO_PROJECT="
set "ROOT=%~dp0"
set "AZORA_STUDIO_RESOURCES=%ROOT:\=/%resources"
set "AZORA_SHADER_DIR=%ROOT:\=/%shaders"
pushd "%~dp0" || exit /b 1
azora-studio.exe
set "result=%ERRORLEVEL%"
popd
exit /b %result%
