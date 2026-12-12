#!/usr/bin/env bash
# Stage clean copies. Checking templates must never put build products in Studio resources.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
scratch="$(mktemp -d "${TMPDIR:-/private/tmp}/azora-starters.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
failed=0
for starter in "$ROOT"/resources/project-browser/templates/*; do
    name="$(basename "$starter")"
    cp -R "$starter" "$scratch/$name"
    AZORA_COMPILER_BIN="$AZORA_NATIVE_COMPILER" bash "$AZORA_ENGINE_HOME/tools/build.sh" "$scratch/$name" check || failed=1
done
exit "$failed"
