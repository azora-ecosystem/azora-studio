@echo off
setlocal
if not defined MSYS2_ROOT set "MSYS2_ROOT=C:\msys64"
if not exist "%MSYS2_ROOT%\usr\bin\bash.exe" (
  echo Installing MSYS2 for optional development tools. Follow the installer prompts.
  winget install --id MSYS2.MSYS2 --exact
)
if not exist "%MSYS2_ROOT%\usr\bin\bash.exe" (
  echo Install MSYS2 or set MSYS2_ROOT to its directory and rerun Setup.cmd.
  exit /b 1
)
set "MSYSTEM=CLANG64"
set "CHERE_INVOKING=1"
"%MSYS2_ROOT%\usr\bin\bash.exe" --login -c "pacman -S --needed git python make mingw-w64-clang-x86_64-toolchain mingw-w64-clang-x86_64-SDL2 mingw-w64-clang-x86_64-glslang mingw-w64-clang-x86_64-vulkan-headers mingw-w64-clang-x86_64-vulkan-loader"
exit /b %errorlevel%
