@echo off
setlocal
if not defined MSYS2_ROOT set "MSYS2_ROOT=C:\msys64"
if not exist "%MSYS2_ROOT%\usr\bin\bash.exe" (
  echo Install MSYS2 or set MSYS2_ROOT to its directory.
  exit /b 1
)
set "MSYSTEM=CLANG64"
set "CHERE_INVOKING=1"
set "AZORA_WIN_PROJECT="
if not "%~2"=="" set "AZORA_WIN_PROJECT=%~f2"
pushd "%~dp0" || exit /b 1
"%MSYS2_ROOT%\usr\bin\bash.exe" --login native/windows/studio.sh "%~1" "%AZORA_WIN_PROJECT%"
set "result=%ERRORLEVEL%"
popd
exit /b %result%
