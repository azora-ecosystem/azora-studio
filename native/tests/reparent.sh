#!/usr/bin/env bash
# Scene Tree reparent: drag onto a row, drop on empty space, keep world pose,
# refuse cycles, undo/redo, save and reopen.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
BUILD="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
test -x "$BUILD/azora-studio" || { echo "Build Studio with tools/build-window.sh studio first" >&2; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/tmp}/azora-reparent.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
cp -R "$ROOT/resources/project-browser/templates/3d-empty" "$scratch/Demo"
export AZORA_STUDIO_PROJECT="$scratch/Demo" AZORA_SHADER_DIR="$BUILD/shaders"
export AZORA_STUDIO_TRACE=1 AZORA_STUDIO_FRAME_LIMIT=1400
# Rows in 3d-empty: Camera 120, Tiled floor 168, Left wall 192. Empty tree space ~280.
script="wait 90; command sceneSelect Camera; command sceneWorldDump; \
press 80 120; wait 1; move 80 192; wait 1; release; wait 2; \
command sceneSelect Camera; command sceneParentDump; command sceneWorldDump; \
command sceneReparent Left wall|Camera; \
command editUndo; command sceneSelect Camera; command sceneParentDump; command sceneWorldDump; \
command editRedo; command sceneSelect Camera; command sceneParentDump; \
press 80 192; wait 1; move 80 280; wait 1; release; wait 2; \
command sceneSelect Camera; command sceneParentDump; \
command fileSave; wait 20; quit"
AZORA_STUDIO_SCRIPT="$script" "$BUILD/azora-studio" > "$scratch/studio.log" 2>&1
if grep -E "script: no step|No command" "$scratch/studio.log"; then
    tail -40 "$scratch/studio.log" >&2
    exit 1
fi
python3 - "$scratch/studio.log" "$scratch/Demo/scene.azscene" <<'PY'
import json, sys
log = open(sys.argv[1]).read().splitlines()
worlds = [line for line in log if line.startswith("world Camera ")]
parents = [line for line in log if line.startswith("parent Camera ")]
assert len(worlds) >= 3, worlds
assert len(parents) >= 4, parents
def xyz(line):
    p = line.split()
    return tuple(float(n) for n in p[-3:])
start, after, undone = xyz(worlds[0]), xyz(worlds[1]), xyz(worlds[2])
assert all(abs(a-b) < 0.02 for a,b in zip(start, after)), (start, after)
assert all(abs(a-b) < 0.02 for a,b in zip(start, undone)), (start, undone)
assert parents[0] == "parent Camera Left wall", parents
assert parents[1] == "parent Camera -", parents
assert parents[2] == "parent Camera Left wall", parents
assert parents[3] == "parent Camera -", parents
assert any("Cannot parent" in line for line in log), log[-20:]
scene = json.load(open(sys.argv[2]))
names = [e["components"]["Name"]["value"] for e in scene["entities"]]
camera = scene["entities"][names.index("Camera")]
assert camera["parent"] == -1, camera
print("Scene Tree reparent checks passed")
PY
