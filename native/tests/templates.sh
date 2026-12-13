#!/usr/bin/env bash
# Exercise New Project with the same createNativeProject() as the browser.
# By default check AND link every starter. --play instead lets Studio do
# the build on first Play, verifies frames actually reach the viewport and
# launches the standalone app with the same project and cached packages.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
mode="${1:---build}"
case "$mode" in
    --build|--play) ;;
    *) echo "usage: tests/templates.sh [--build|--play]" >&2; exit 2 ;;
esac
export AZORA_COMPILER_BIN="$AZORA_NATIVE_COMPILER"
bash "$ROOT/tools/build.sh"
scratch="$(mktemp -d "${TMPDIR:-/private/tmp}/azora-starters.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
if [[ "$mode" == --play ]]; then
    window="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
    test -x "$window/azora-studio" || { echo "Build Studio with tools/build-window.sh studio first" >&2; exit 1; }
    export AZORA_STUDIO_PROJECTS_SUITE=dev.azora.studio.templates.tests
    output="${AZORA_STUDIO_SHOTS:-}"
    export AZORA_STUDIO_SHOTS="$scratch/shots"
    mkdir -p "$AZORA_STUDIO_SHOTS"
    if [[ -n "$output" ]]; then mkdir -p "$output"; fi
fi

test_starter() {
    local starter="$1" name="$2" project="$scratch/New $2" trace="$scratch/$2.log"
    if [[ "$name" == 3d-racing ]]; then project="$scratch/New Ș$name"; fi
    AZORA_STUDIO_ACTION=template AZORA_STUDIO_PROJECT="$project" AZORA_STUDIO_TEMPLATE="$starter" \
        "$ROOT/build/azora-studio-services" || return 1
    bash "$AZORA_ENGINE_HOME/tools/build.sh" "$project" check || return 1
    if [[ "$mode" == --build ]]; then
        bash "$AZORA_ENGINE_HOME/tools/build.sh" "$project" build || return 1
        test -x "$project/.azora-build/New$name"
        return
    fi
    if ! AZORA_STUDIO_PROJECT="$project" AZORA_SHADER_DIR="$window/shaders" \
        AZORA_STUDIO_FRAME_LIMIT=16000 AZORA_STUDIO_TRACE=1 \
        AZORA_STUDIO_SCRIPT="wait 20; command runPlay; waitPlay 90; shot $name; wait 6; command runStop; wait 40; quit" \
        "$window/azora-studio" > "$trace" 2>&1 ||
        ! awk '/^script: published game frames / && $NF >= 90 {ok=1} END {exit !ok}' "$trace" ||
        ! test -s "$AZORA_STUDIO_SHOTS/$name.png"; then
        tail -60 "$trace" >&2
        if [[ -f "$project/.azora-build/play-in-editor.log" ]]; then
            tail -30 "$project/.azora-build/play-in-editor.log" >&2
        fi
        return 1
    fi
    AZORA_FRAME_LIMIT=100 AZORA_CAPTURE="80:$AZORA_STUDIO_SHOTS/$name-game.png" \
        bash "$AZORA_ENGINE_HOME/tools/build.sh" "$project" run || return 1
    test -s "$AZORA_STUDIO_SHOTS/$name-game.png" || return 1
    if [[ -n "$output" ]]; then
        cp "$AZORA_STUDIO_SHOTS/$name.png" "$AZORA_STUDIO_SHOTS/$name-game.png" "$output/"
    fi
}

failed=0
for starter in "$ROOT"/resources/project-browser/templates/*; do
    name="$(basename "$starter")"
    if test_starter "$starter" "$name"; then
        echo "PASS $name"
    else
        echo "FAIL $name" >&2
        failed=1
    fi
done
exit "$failed"
