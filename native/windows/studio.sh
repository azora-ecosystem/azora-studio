#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
action=${1:-run}
if [[ "$action" == setup ]]; then
    exec pacman -S --needed git python make mingw-w64-clang-x86_64-{toolchain,SDL2,glslang,vulkan-headers,vulkan-loader}
fi
export AZORA_RENDERER=vulkan AZORA_TARGET=windows
export AZORA_ENGINE_HOME="$(cygpath -u "${AZORA_ENGINE_HOME:-$ROOT/../../azora-engine}")"
export AZORA_LANG_HOME="$(cygpath -u "${AZORA_LANG_HOME:-$ROOT/../../azora-lang}")"
export AZORA_STDLIB="$(cygpath -m "${AZORA_STDLIB:-$AZORA_LANG_HOME/std}")"
export AZORA_NATIVE_COMPILER="$(cygpath -u "${AZORA_NATIVE_COMPILER:-$AZORA_LANG_HOME/build/windows/azora.exe}")"
if [[ $action == compiler ]]; then exec bash "$AZORA_LANG_HOME/tools/build-windows.sh"; fi
export AZORA_STUDIO_LIBRARY="$(cygpath -m "$LOCALAPPDATA/Azora Studio/Versions")"
export AZORA_STUDIO_PLUGINS="$(cygpath -m "$LOCALAPPDATA/Azora Studio/Plugins")"
export AZORA_CLANG="$(cygpath -m /clang64/bin/clang.exe)"
export AZORA_STUDIO_RESOURCES="$(cygpath -m "$ROOT/resources")"
export AZORA_BASH="$(cygpath -m /usr/bin/bash.exe)"
export AZORA_STUDIO_ENGINE_SCRIPT="$(cygpath -m "$ROOT/windows/engine.sh")"
export AZORA_STUDIO_PREFERENCES="$(cygpath -m "$LOCALAPPDATA/Azora Studio")"
export AZORA_STUDIO_PROJECTS="${AZORA_STUDIO_PROJECTS:-$(cygpath -m "$USERPROFILE/Documents/Azora")}"
export AZORA_MODE=studio
case "$action" in
    launcher|build-launcher|run-launcher) export AZORA_MODE=launcher ;;
esac
build="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/$AZORA_MODE}/vulkan"
export AZORA_STUDIO_IMPORT_LIB="$(cygpath -m "$ROOT/build/studio/vulkan/studio.lib")"
export AZORA_STUDIO_PORTABLE="$(cygpath -m "$ROOT/build/studio/vulkan")"
export AZORA_STUDIO_PROJECT=""
if [[ -n ${2:-} ]]; then
    export AZORA_STUDIO_PROJECT="$(cygpath -am "$2")"
    test -d "$AZORA_STUDIO_PROJECT" || { echo "Missing project folder: $2" >&2; exit 2; }
fi
case "$action" in
    link) exec bash windows/link.sh "$build" "$AZORA_ENGINE_HOME" ;;
    all)
        bash "$AZORA_LANG_HOME/tools/build-windows.sh"
        bash windows/studio.sh build
        exec bash windows/studio.sh build-launcher ;;
    build|run|build-launcher|run-launcher)
        if [[ ! -x "$AZORA_NATIVE_COMPILER" ]]; then bash "$AZORA_LANG_HOME/tools/build-windows.sh"; fi
        source tools/toolchain-env.sh
        bash tools/build-window.sh "$AZORA_MODE"
        if [[ "$action" == build || "$action" == build-launcher ]]; then exit 0; fi ;;
    smoke) export AZORA_STUDIO_FRAME_LIMIT=12 AZORA_STUDIO_TRACE=1 ;;
    launch|launcher) ;;
    *) echo "windows.cmd setup|compiler|all|build|link|run|launch|launcher|run-launcher|smoke [project]" >&2; exit 2 ;;
esac
export AZORA_SHADER_DIR="$(cygpath -m "$build/shaders")"
export AZORA_ENGINE_HOME="$(cygpath -m "$AZORA_ENGINE_HOME")"
if [[ -x "$AZORA_NATIVE_COMPILER" ]]; then
    export AZORA_NATIVE_COMPILER="$(cygpath -m "$AZORA_NATIVE_COMPILER")"
else
    export AZORA_NATIVE_COMPILER=""
fi
export AZORA_COMPILER_BIN="$AZORA_NATIVE_COMPILER"
export HOME="$(cygpath -m "$USERPROFILE")"
test -s "$build/shaders/spirv/scene.spv.stamp" && test -s "$build/azora-$AZORA_MODE.exe" || {
    echo 'Build Studio first with windows.cmd build' >&2; exit 1;
}
exec "$build/azora-$AZORA_MODE.exe"
