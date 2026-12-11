#!/usr/bin/env bash
# Run from any directory. The test drives the real template without a window.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
TEMPLATE="$ROOT/resources/project-browser/templates/3d-racing"
TEMP_ROOT="$(mktemp -d "${TMPDIR:-/private/tmp}/azora-racing.XXXXXX")"
trap 'rm -rf "$TEMP_ROOT"' EXIT
mkdir -p "$TEMP_ROOT/RacingTest/src"
cp "$TEMPLATE/src/course.az" "$TEMP_ROOT/RacingTest/src/"
cp "$ROOT/tests/racing.az" "$TEMP_ROOT/RacingTest/src/main.az"
AZORA_SHADER_SCOPE=project AZORA_COMPILER_BIN="$AZORA_NATIVE_COMPILER" \
    bash "$AZORA_ENGINE_HOME/tools/build.sh" "$TEMP_ROOT/RacingTest" build
cd "$TEMPLATE"
"$TEMP_ROOT/RacingTest/.azora-build/RacingTest"
