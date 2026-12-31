#!/usr/bin/env bash
# Package the self-contained Zig build. Supply the official SDL2 x64 runtime.
set -euo pipefail
cd "$(dirname "$0")/.."
build="${AZORA_STUDIO_BUILD_DIR:-$PWD/build/studio}/vulkan"
test -s "$build/shaders/spirv/scene.spv.stamp"
stage="$(mktemp -d "$build/portable.XXXXXX")"
cp "$build/azora-studio.exe" "${1:?Pass the path to SDL2.dll}" "$stage/"
cp -R resources "$build/shaders" "$stage/"
cp windows/{Start,Smoke}.cmd "$stage/"
cp ../LICENSE "$stage/Azora-LICENSE.txt"
cp "${2:?Pass SDL2 LICENSE.txt}" "$stage/SDL2-LICENSE.txt"
cd "$stage"
zip -q -r "$stage.zip" . -x '*/.DS_Store' '*/._*'
mv "$stage.zip" "$build/Azora-Studio-Windows-x64.zip"
echo "$build/Azora-Studio-Windows-x64.zip"
