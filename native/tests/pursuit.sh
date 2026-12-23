#!/usr/bin/env bash
# Run from any directory. The test plays the real template without a window.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
TEMPLATE="$ROOT/resources/project-browser/templates/3d-pursuit"
TEMP_ROOT="$(mktemp -d "${TMPDIR:-/private/tmp}/azora-pursuit.XXXXXX")"
trap 'rm -rf "$TEMP_ROOT"' EXIT
mkdir -p "$TEMP_ROOT/PursuitTest/src"
cp "$TEMPLATE/src/getaway.az" "$TEMP_ROOT/PursuitTest/src/"
cp "$ROOT/tests/pursuit.az" "$TEMP_ROOT/PursuitTest/src/main.az"
AZORA_SHADER_SCOPE=project AZORA_COMPILER_BIN="$AZORA_NATIVE_COMPILER" \
    bash "$AZORA_ENGINE_HOME/tools/build.sh" "$TEMP_ROOT/PursuitTest" build
cd "$TEMPLATE"
"$TEMP_ROOT/PursuitTest/.azora-build/PursuitTest"
