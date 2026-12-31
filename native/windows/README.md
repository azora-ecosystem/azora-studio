# Azora Studio on Windows x64

This is a development build. The editor uses SDL2, Win32 and the Engine Vulkan driver.
It needs a Vulkan graphics driver with vulkan-1.dll. The graphics SDK is unnecessary
for the portable build. Use a local drive, preferably a short ASCII path.

## Portable build

Extract the ZIP before starting Studio. Keep SDL2.dll, resources and shaders beside the executable.
Run Start.cmd or pass a project folder, for example `Start.cmd "D:\Games\My Project"`.
Smoke.cmd opens the browser for 12 frames and logs to %TEMP%\Azora-Studio-smoke.log.
Run it again with a project folder to exercise the editor. Check the exit code, logs
and visible frame contents. A successful link alone cannot qualify rendering.

The archive contains the editor and templates. Project compilation and Play need
a Windows-native Azora compiler, stdlib, Engine checkout and MSYS2 tools. Use the
development scripts for those features. Play targets a separate Vulkan window.
The macOS launcher, signed updates, viewport embedding, Cocoa assistant, recent
project persistence, speech and plugin build pipeline are outside this build.
Use trusted local projects. Long paths, non-ASCII paths and junctions are not qualified.

## Development on Windows

Install MSYS2 in C:\msys64 or set MSYS2_ROOT. Update MSYS2 first. Keep
azora-lang, azora-engine and azora-studio adjacent, with LF shell scripts.
Set AZORA_NATIVE_COMPILER to the full path of a compatible native azora.exe
supporting compile llvm and shader compilation. The default is
azora-lang\build\release\azora.exe. The setup command only installs MSYS2 dependencies.

From the Studio repository in cmd.exe run

```bat
windows.cmd setup
windows.cmd build
windows.cmd smoke
windows.cmd launch "D:\Games\My Project"
windows.cmd run "D:\Games\My Project"
```

Run rebuilds before launching. Launch uses an existing build. To link without
a local Azora compiler, copy windows.ll and the shaders directory from a prepared
build into native\build\studio\vulkan and run `windows.cmd link` after setup.
Keep MSYS2 available for its runtime DLLs.

## Cross build from macOS

Use the native Azora compiler, LLVM (clang, llvm-nm, llvm-dlltool), Zig 0.14.1,
Python 3, SDL2 and Vulkan headers. Run from native with LLVM on PATH.

```bash
export ROOT="$PWD"
source tools/toolchain-env.sh
AZORA_RENDERER=vulkan bash tools/build-window.sh studio
export SDL2_INCLUDE="$(brew --prefix sdl2)/include/SDL2"
export VULKAN_INCLUDE="$(brew --prefix vulkan-headers)/include"
bash windows/cross.sh
bash windows/package.sh /path/to/SDL2.dll "$(brew --prefix sdl2)/LICENSE.txt"
```

Use the official SDL2 x64 runtime matching the headers. The archive is written to
build/studio/vulkan/Azora-Studio-Windows-x64.zip. Test on a real Windows machine
before distributing. The cross build creates import libraries from referenced API
names. Windows resolves those names against the installed driver and bundled SDL2.
