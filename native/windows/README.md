# Azora Studio on Windows x64

This is a development build. The editor uses SDL2, Win32 and the Engine Vulkan driver.
It needs the x64 Microsoft Visual C++ runtime for glslang and a Vulkan graphics driver with vulkan-1.dll. The graphics SDK is unnecessary
for the portable build. Use a local drive, preferably a short ASCII path.

## Portable build

Extract the ZIP before starting Studio. Keep SDL2.dll, resources and shaders beside the executable.
Run Start.cmd or pass a project folder, for example `Start.cmd "D:\Games\My Project"`.
Smoke.cmd opens the browser for 12 frames and logs to %TEMP%\Azora-Studio-smoke.log.
Run it again with a project folder to exercise the editor. Check the exit code, logs
and visible frame contents. A successful link alone cannot qualify rendering.

Use Launcher.cmd for the version manager. Start.cmd opens Studio directly.
The archive includes azora.exe with its embedded standard library, LLVM-MinGW
with Python, Engine sources, runtime objects, speech library and Vulkan shaders.
No MSYS2 installation is needed for desktop projects. Use trusted projects and DLLs.
Keep all extracted folders together. Commands from the extracted directory include

```bat
Azora.cmd version
Azora.cmd "D:\Games\My Project" inspect
Azora.cmd "D:\Games\My Project" build
Azora.cmd "D:\Games\My Project" play
```

Play in Studio builds the project and presents game frames in the viewport.
Use Pause, Resume and Stop to control it. Play Last Build reuses the existing
executable. Game output is in .azora-build/play-in-editor.log.
Standalone builds are in .azora-build/vulkan-windows alongside SDL2 and shaders.
Settings, local versions and plugins live under %LOCALAPPDATA%\Azora Studio.

Git dependencies require git.exe on PATH. Astra requires a configured Codex CLI.
Setup.cmd installs optional MSYS2 tools for the Bash build path. Android also
requires the Android SDK, NDK and a configured device for deployment.
Release downloads require AZORA_STUDIO_CATALOG_URL pointing to an HTTPS catalog.json,
its detached .p7s signature and AZORA_WINDOWS_SIGNER_SHA256 for the trusted signer.
The development ZIP supplies no signed release service.
Long paths, non-ASCII paths and junctions are not qualified.

## Development on Windows

Install and update MSYS2 in C:\msys64 or set MSYS2_ROOT. Keep azora-lang,
azora-engine and azora-studio adjacent, with LF shell scripts. From Studio run

```bat
windows.cmd setup
windows.cmd all
windows.cmd smoke
windows.cmd launcher
windows.cmd launch "D:\Games\My Project"
```

Use compiler, build or build-launcher to rebuild individual components.
Use run or run-launcher to build and start. Keep MSYS2 for development DLLs.

## Cross build from macOS

Use the native Azora compiler, LLVM (clang, llvm-nm, llvm-dlltool), Zig 0.14.1,
Python 3, SDL2 and Vulkan headers. Run from native with LLVM on PATH.

```bash
export ROOT="$PWD"
source tools/toolchain-env.sh
bash ../../azora-lang/tools/build-windows.sh
AZORA_RENDERER=vulkan bash tools/build-window.sh studio
AZORA_RENDERER=vulkan bash tools/build-window.sh launcher
export SDL2_INCLUDE="$(brew --prefix sdl2)/include/SDL2"
export VULKAN_INCLUDE="$(brew --prefix vulkan-headers)/include"
bash windows/cross.sh
AZORA_MODE=launcher bash windows/cross.sh
export LLVM_MINGW=/path/to/llvm-mingw-20261215-ucrt-x86_64
export GLSLANG_WINDOWS=/path/to/glslang-16.7.0/bin/glslang.exe
export GLSLANG_LICENSE=/path/to/glslang-16.7.0/LICENSE.txt
bash windows/package.sh /path/to/SDL2.dll "$(brew --prefix sdl2)/LICENSE.txt"
```

Use the official SDL2 x64 runtime matching the headers. The archive is written to
build/studio/vulkan/Azora-Studio-Windows-x64.zip. Test on a real Windows machine
before distributing. The cross build creates import libraries from referenced API
names. Windows resolves those names against the installed driver and bundled SDL2.
