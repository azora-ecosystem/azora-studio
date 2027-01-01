#!/usr/bin/env bash
# Cross-link the staged Windows IR without a Windows SDK or a JVM.
set -euo pipefail
cd "$(dirname "$0")/.."
build="${AZORA_STUDIO_BUILD_DIR:-$PWD/build/${AZORA_MODE:-studio}}/vulkan"
runtime="${AZORA_ENGINE_HOME:-$PWD/../../azora-engine}/runtime"
obj="$build/coff"
mkdir -p "$obj"
python3 windows/abi.py "$build/studio.ll" "$build/windows.ll"
target=(-target x86_64-windows-gnu)
clang -target x86_64-w64-windows-gnu -Wno-override-module -O0 -c "$build/windows.ll" -o "$obj/studio.obj"
zig c++ "${target[@]}" -std=c++17 -c host/windows.cpp -o "$obj/host.obj"
objects=("$obj/studio.obj" "$obj/host.obj")
voice="$runtime/build/windows-voice/libazora_voice.a"
AZORA_TARGET=windows AR=llvm-ar AZORA_CLANG="$PWD/windows/zig-cc.sh" bash "$runtime/voice/build.sh" "$(dirname "$voice")"
for file in "$runtime/src/ffi/az_ffi.c" "$runtime/src/vulkan"/{driver,desktop,raster,audio}.c; do
    objects+=("$obj/$(basename "$file").obj")
    zig cc "${target[@]}" -I"${SDL2_INCLUDE:?Set SDL2_INCLUDE to the SDL2 header directory}" \
        -I"${VULKAN_INCLUDE:?Set VULKAN_INCLUDE to the Vulkan include directory}" -I"$runtime/vendor/stb" \
        -c "$file" -o "$obj/$(basename "$file").obj"
done
# Only external API functions become imports. Engine symbols also start with vk.
llvm-nm --defined-only "${objects[@]}" | awk '{print $NF}' | LC_ALL=C sort -u > "$obj/defined"
llvm-nm -u "${objects[@]}" | awk '{print $NF}' | LC_ALL=C sort -u > "$obj/used"
LC_ALL=C comm -23 "$obj/used" "$obj/defined" > "$obj/imports"
for dll in SDL2 vulkan-1; do
    prefix=vk
    if [[ $dll == SDL2 ]]; then prefix=SDL_; fi
    { echo "LIBRARY $dll.dll"; echo EXPORTS; grep "^$prefix" "$obj/imports"; } > "$obj/$dll.def"
    llvm-dlltool -m i386:x86-64 -d "$obj/$dll.def" -l "$obj/$dll.lib"
done
root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/windows/exports.sh"
zig c++ "${target[@]}" "${objects[@]}" ${exports[@]+"${exports[@]}"} "$voice" "$obj"/{SDL2,vulkan-1}.lib -lcomdlg32 -lole32 -lgdi32 -lshell32 -luuid -lcomctl32 \
    -lpsapi -luser32 -o "$build/azora-${AZORA_MODE:-studio}.exe"
