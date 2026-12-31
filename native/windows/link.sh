#!/usr/bin/env bash
set -euo pipefail
build=$1
runtime="$2/runtime"
root="$(cd "$(dirname "$0")/.." && pwd)"
driver="$runtime/src/vulkan"
pkg-config --atleast-version=2.0.18 sdl2
pkg-config --exists vulkan
read -ra flags <<< "$(pkg-config --cflags sdl2 vulkan)"
opt="${AZORA_STUDIO_OPTIMIZE:--O1}"
objects=()
for source in "$runtime/src/ffi/az_ffi.c" "$driver"/{driver,raster,audio,desktop,voice-unavailable}.c "$build/windows.ll"; do
    obj="$build/$(basename "$source").o"
    clang "$opt" -Wno-override-module -I"$runtime/vendor/stb" "${flags[@]}" -c "$source" -o "$obj"
    objects+=("$obj")
done
clang++ "$opt" -std=c++17 "$root/host/windows.cpp" "${objects[@]}" -lSDL2 -lvulkan-1 -lwinpthread \
    -lcomdlg32 -lole32 -luuid -lcomctl32 -lpsapi -luser32 -o "$build/azora-${AZORA_MODE:-studio}.exe"
