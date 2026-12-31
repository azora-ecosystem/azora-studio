#!/usr/bin/env bash
set -euo pipefail
build=$1 engine=$2
export AZORA_MODE=$3
export AZORA_COMPILER_BIN=$4
root="$(cd "$(dirname "$0")/.." && pwd)"
python3 "$root/windows/abi.py" "$build/studio.ll" "$build/windows.ll"
bash "$engine/tools/shader-cook.sh" "$build/project" "$build/shaders" spv
python3 "$engine/tools/vulkan-shaders.py" "$build/shaders/spirv" "$engine/packages" "$build/project"
if [[ ${MSYSTEM:-} != CLANG64 ]]; then
    echo "Windows IR and shaders prepared. Link on Windows using windows.cmd link." >&2
    exit 0
fi
exec bash "$root/windows/link.sh" "$build" "$engine"
