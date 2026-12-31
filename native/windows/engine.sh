#!/usr/bin/env bash
set -euo pipefail
engine="$(cygpath -u "$AZORA_ENGINE_HOME")"
project="$(cygpath -u "$1")"
export AZORA_COMPILER_BIN="$(cygpath -u "$AZORA_COMPILER_BIN")"
unset AZORA_SHADER_DIR AZORA_STUDIO_FRAME_LIMIT
case "$2" in
    android)
        export AZORA_TARGET=android ANDROID_SERIAL="$3"
        action=build
        if [[ -n "$3" ]]; then action=run; fi ;;
    shaders)
        out="$project/.azora-build/shaders"
        AZORA_SHADER_SCOPE=project bash "$engine/tools/shader-cook.sh" "$project" "$out" spv
        exec python3 "$engine/tools/vulkan-shaders.py" "$out/spirv" "$engine/packages" "$project" ;;
    inspect|run|build) action="$2" ;;
    *) exit 2 ;;
esac
exec bash "$engine/tools/build.sh" "$project" "$action"
