#!/usr/bin/env bash
# What the tests of the road tools share: Studio is opened on a project with an empty square kilometre of land that is
# seen from above, does what a script says, saves, and is closed. Sourced by the tests, not run.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
window="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
test -x "$window/azora-studio" || { echo "Build Studio with tools/build-window.sh studio first" >&2; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/private/tmp}/azora-roads.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
shots="${AZORA_STUDIO_SHOTS:-$scratch/shots}"
mkdir -p "$shots"
export AZORA_STUDIO_SHOTS="$shots" AZORA_SHADER_DIR="$window/shaders"
export AZORA_STUDIO_PROJECTS_SUITE=dev.azora.studio.templates.tests AZORA_WINDOW_BEHIND=1
export AZORA_COMPILER_BIN="$AZORA_NATIVE_COMPILER" AZORA_STUDIO_FRAME_LIMIT=4000 AZORA_STUDIO_TRACE=1

# studio STEP SCRIPT: Studio opens $project, does SCRIPT, saves and closes; the scene it left is kept as STEP.
studio() {
    local script="wait 90; $2 shot $1; wait 9; command fileSave; wait 30; quit"
    if ! AZORA_STUDIO_PROJECT="$project" AZORA_STUDIO_SCRIPT="$script" \
        "$window/azora-studio" > "$scratch/$1.log" 2>&1; then
        tail -40 "$scratch/$1.log" >&2
        return 1
    fi
    if grep "script: no step\|No command" "$scratch/$1.log" >&2; then return 1; fi
    cp "$project/scene.azscene" "$scratch/$1.azscene"
}

# together GROUP...: the steps of those functions at the same time, each on a copy of $project of its own.
together() {
    local one failed=0 running=()
    for one in "$@"; do
        cp -R "$project" "$scratch/of-$one"
        ( project="$scratch/of-$one"; "$one" ) &
        running+=($!)
    done
    for one in "${running[@]}"; do wait "$one" || failed=1; done
    return $failed
}

# from STEP: the next step begins with the scene that STEP left.
from() { cp "$scratch/$1.azscene" "$project/scene.azscene"; }

# bar LABEL STEP: where that word of the bar at an intersection was at the end of STEP.
bar() {
    python3 - "$1" "$scratch/$2.log" <<'P'
import re, sys
shown = [line for line in open(sys.argv[2]) if line.startswith("road bar")][-1]
print(*re.search(r"\[" + re.escape(sys.argv[1]) + r"\*? (\d+ \d+)\]", shown).group(1).split())
P
}

# at X Z [Y [ARROW]]: the point of the window where that place is seen, on the flat land or Y metres above it; with an
# ARROW, the head of the one that stands there on a road and is so many times as long as it is far away.
at() {
    python3 - "$1" "$2" "${3:-0}" "${4:-0}" <<'P'
import math, sys
x, z, y, arrow = float(sys.argv[1]), float(sys.argv[2]) - 110, float(sys.argv[3]), float(sys.argv[4])
lean, up = math.radians(35), y - 70
up += arrow * math.sqrt(x * x + z * z + up * up)
ahead = up * -math.sin(lean) - z * math.cos(lean)
above = up * math.cos(lean) - z * math.sin(lean)
scale = 558 / 2 / math.tan(math.radians(53) / 2)
print(round(259 + 891 / 2 + x / ahead * scale), round(109 + 558 / 2 - above / ahead * scale))
P
}

# The empty starter without its room, seen from above, and a square kilometre of flat land with one hill, that Studio
# makes.
project="$scratch/Roads"
cp -R "$ROOT/resources/project-browser/templates/3d-empty" "$project"
python3 - "$project/scene.azscene" <<'P'
import json, sys
scene = json.load(open(sys.argv[1]))
scene["entities"] = [one for one in scene["entities"] if "Mesh3d" not in one["components"]]
scene["entities"][0]["components"]["Transform"].update(translation=[0, 70, 110], rotation=[-35, 0, 0])
json.dump(scene, open(sys.argv[1], "w"))
P
panel="command showRoads; wait 40;"
done="command roadMode; wait 3;"
studio land "command showLandscapeEditor; wait 60; command pluginCreate; wait 60; command pluginUseTool; wait 5;
    press $(at -40 -60); wait 80; release; wait 20; command pluginUseTool; wait 5;"
