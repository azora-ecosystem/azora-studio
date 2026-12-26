#!/usr/bin/env bash
# Puts decals on a road and a wall with Studio's own tool, as a person would, and reads the scene file after it:
# placing, undoing, picking, moving, turning, sizing, changing the picture, deleting, saving and opening again.
# Needs the window built first: tools/build-window.sh studio
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
window="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
test -x "$window/azora-studio" || { echo "Build Studio with tools/build-window.sh studio first" >&2; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/private/tmp}/azora-decals.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
project="$scratch/Decals"
cp -R "$ROOT/resources/project-browser/templates/3d-racing" "$project"
shots="${AZORA_STUDIO_SHOTS:-$scratch/shots}"
mkdir -p "$shots"
export AZORA_STUDIO_PROJECT="$project" AZORA_STUDIO_SHOTS="$shots" AZORA_SHADER_DIR="$window/shaders"
export AZORA_STUDIO_PROJECTS_SUITE=dev.azora.studio.templates.tests AZORA_WINDOW_BEHIND=1
export AZORA_COMPILER_BIN="$AZORA_NATIVE_COMPILER" AZORA_STUDIO_FRAME_LIMIT=2000 AZORA_STUDIO_TRACE=1

# studio STEP SCRIPT: Studio does SCRIPT, saves and closes; the scene it left is kept as STEP.
studio() {
    if ! AZORA_STUDIO_SCRIPT="wait 90; $2 shot $1; wait 5; command fileSave; wait 30; quit" \
        "$window/azora-studio" > "$scratch/$1.log" 2>&1; then
        tail -40 "$scratch/$1.log" >&2
        return 1
    fi
    if grep "script: no step\|No command" "$scratch/$1.log" >&2; then return 1; fi
    cp "$project/scene.azscene" "$scratch/$1.azscene"
}

oil="command decalPick oil; command decalSet width 3; command decalSet length 3; click 760 520; wait 12;"
cracks="command decalPick cracks; command decalSet width 5; command decalSet length 5; click 560 330; wait 12;"
arrow="command decalPick arrow-ahead; command decalSet kind Laid; command decalSet width 1.5; command decalSet length 6;
    command decalSet turn 10; click 660 610; wait 12;"
away="command decalPutAway; wait 3;"

studio placed "command showDecals; wait 40; $oil $cracks $arrow $away"
studio undone "click 760 517; wait 5; command decalPick leaves; $away command decalAssign; wait 5;
    command editUndo; wait 5;"
studio moved "click 760 517; wait 5; command toolMove; wait 3; press 845 518; wait 2; move 875 518; wait 2;
    move 905 518; wait 2; release; wait 5;"
cp "$scratch/undone.azscene" "$project/scene.azscene"
studio turned "click 760 517; wait 5; command toolRotate; wait 3; press 790 552; wait 2; move 815 549; wait 2;
    move 835 543; wait 2; release; wait 5;"
cp "$scratch/undone.azscene" "$project/scene.azscene"
studio sized "click 760 517; wait 5; command toolScale; wait 3; press 856 520; wait 2; move 870 520; wait 2;
    move 886 520; wait 2; release; wait 5;"
cp "$scratch/undone.azscene" "$project/scene.azscene"
studio assigned "click 760 517; wait 5; command decalPick leaves; $away command decalAssign; wait 5;"
studio removed "click 660 610; wait 5; command editDelete; wait 5;"

python3 - "$scratch" <<'P'
import json, sys

def decals(step):
    scene = json.load(open(f"{sys.argv[1]}/{step}.azscene"))
    found = {}
    for entity in scene["entities"]:
        parts = entity["components"]
        if "Decal" in parts:
            found[parts["Name"]["value"]] = parts
    return found

def check(what, holds):
    print(("ok   " if holds else "FAIL ") + what)
    check.failed |= not holds
check.failed = False

placed, undone, moved, turned, sized, assigned, removed = (
    decals(step) for step in ["placed", "undone", "moved", "turned", "sized", "assigned", "removed"])
check("three clicks put down three decals, and the one under the pointer is not saved",
      sorted(placed) == ["Arrow Ahead", "Cracks", "Oil"])
check("on a road a decal lies flat", abs(placed["Oil"]["Transform"]["rotation"][0]) < 1)
check("on a wall it stands", abs(placed["Cracks"]["Transform"]["rotation"][0] - 90) < 5)
check("the kind, the size and the turn asked for are kept", placed["Arrow Ahead"]["Decal"]["kind"] == "Laid"
      and placed["Arrow Ahead"]["Transform"]["scale"] == [1.5, 1, 6]
      and abs(placed["Arrow Ahead"]["Transform"]["rotation"][1] - 10) < 0.1)
check("opened again and saved, every decal is as it was, and one undo takes back one change", undone == placed)
before, after = (step["Oil"]["Transform"]["translation"] for step in [undone, moved])
check("the handle moves a decal along the road, not off it",
      abs(after[0] - before[0]) > 0.3 and abs(after[1] - before[1]) < 0.01)
check("nothing else moved", all(moved[name] == undone[name] for name in ["Cracks", "Arrow Ahead"]))
before, after = (step["Oil"]["Transform"]["rotation"] for step in [undone, turned])
check("the ring turns it where it lies", abs(after[1] - before[1]) > 3 and abs(after[0] - before[0]) < 1)
before, after = (step["Oil"]["Transform"]["scale"] for step in [undone, sized])
check("the handle makes it wider and nothing else", after[0] > before[0] * 1.05 and after[1:] == before[1:])
check("the selected decal gets the picture in hand, and its name", "Leaves" in assigned and "Oil" not in assigned
      and assigned["Leaves"]["Decal"]["material"] == "Textures/Decals/leaves/surface.aztexture"
      and assigned["Leaves"]["Transform"] == undone["Oil"]["Transform"])
check("a click takes up a decal, and it can be deleted", sorted(removed) == ["Cracks", "Leaves"])
sys.exit(check.failed)
P
echo "PASS decals"
