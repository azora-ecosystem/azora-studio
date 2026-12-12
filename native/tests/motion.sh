#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
scratch="$(mktemp -d "${TMPDIR:-/private/tmp}/azora-motion.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/MotionTest/src"
cp "$ROOT/tests/motion.az" "$scratch/MotionTest/src/main.az"
templates="$ROOT/resources/project-browser/templates"
# Each starter is a self-contained project. Test the actual shipped module.
cp "$templates/2d-sidescroller/src/course.az" "$scratch/MotionTest/src/course.az"
for starter in 3d-sidescroller 2d-topdown 3d-topdown; do
    cmp "$templates/$starter/src/course.az" "$scratch/MotionTest/src/course.az"
done
AZORA_SHADER_SCOPE=project AZORA_COMPILER_BIN="$AZORA_NATIVE_COMPILER" \
    bash "$AZORA_ENGINE_HOME/tools/build.sh" "$scratch/MotionTest" build
cd "$ROOT/resources/project-browser/templates"
"$scratch/MotionTest/.azora-build/MotionTest"
