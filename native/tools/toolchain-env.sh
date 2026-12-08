# Sourced by the native development and packaging scripts.
LANG_HOME="${AZORA_LANG_HOME:-$(cd "$ROOT/../../azora-lang" && pwd)}"
RELEASE="$LANG_HOME/build/release/azora"
DEBUG="$LANG_HOME/build/debug/azora"
if [ -z "${AZORA_NATIVE_COMPILER:-}" ]; then
    if [ -x "$RELEASE" ]; then AZORA_NATIVE_COMPILER="$RELEASE"; else AZORA_NATIVE_COMPILER="$DEBUG"; fi
fi
if [ ! -x "$AZORA_NATIVE_COMPILER" ]; then
    echo "No native compiler at $AZORA_NATIVE_COMPILER. Build it with ./build.sh in $LANG_HOME." >&2
    return 1
fi
export AZORA_NATIVE_COMPILER
export AZORA_STDLIB="${AZORA_STDLIB:-$LANG_HOME/std}"
export AZORA_ENGINE_HOME="${AZORA_ENGINE_DIR:-${AZORA_ENGINE_HOME:-$(cd "$ROOT/../../azora-engine" && pwd)}}"
export AZORA_STUDIO_RESOURCES="${AZORA_STUDIO_RESOURCES:-$ROOT/resources}"
