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
voice="$runtime/build/windows-voice/libazora_voice.a"
AR=llvm-ar AZORA_TARGET=windows bash "$runtime/voice/build.sh" "$(dirname "$voice")"
objects=()
for source in "$runtime/src/ffi/az_ffi.c" "$driver"/{driver,raster,audio,desktop}.c "$build/windows.ll"; do
    obj="$build/$(basename "$source").o"
    clang "$opt" -Wno-override-module -I"$runtime/vendor/stb" "${flags[@]}" -c "$source" -o "$obj"
    objects+=("$obj")
done
root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/windows/exports.sh"
clang++ "$opt" -std=c++17 "$root/host/windows.cpp" ${exports[@]+"${exports[@]}"} "${objects[@]}" "$voice" -lSDL2 -lvulkan-1 -lwinpthread \
    -lcomdlg32 -lole32 -lgdi32 -lshell32 -luuid -lcomctl32 -lpsapi -luser32 -o "$build/azora-${AZORA_MODE:-studio}.exe"

if [[ ${AZORA_MODE:-studio} == studio ]]; then
    cp /clang64/bin/SDL2.dll "$build/"
    cp -R "$root/resources/." "$build/resources/"
    echo 0.1.0-dev > "$build/studio-version"
    echo 1 > "$build/studio-build"
fi
