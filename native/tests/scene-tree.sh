#!/usr/bin/env bash
# Scene Tree filter: type a name fragment, keep matching rows and their ancestors,
# clear to restore the tree, and never write the filter into the scene.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
BUILD="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
test -x "$BUILD/azora-studio" || { echo "Build Studio with tools/build-window.sh studio first" >&2; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/tmp}/azora-scene-tree.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
cp -R "$ROOT/resources/project-browser/templates/3d-empty" "$scratch/Demo"
export AZORA_STUDIO_PROJECT="$scratch/Demo" AZORA_SHADER_DIR="$BUILD/shaders"
export AZORA_STUDIO_TRACE=1 AZORA_STUDIO_FRAME_LIMIT=800
# press/release focuses the filter field; type enters the fragment the way a user would.
script="wait 90; command sceneTreeDump; \
press 80 90; wait 1; release; wait 2; type Camera; wait 2; command sceneTreeDump; \
command sceneTreeFilter wall; command sceneTreeDump; \
press 80 90; wait 1; release; wait 2; type ; wait 1; command sceneTreeFilter ; command sceneTreeDump; \
command fileSave; wait 20; quit"
AZORA_STUDIO_SCRIPT="$script" "$BUILD/azora-studio" > "$scratch/studio.log" 2>&1
if grep -E "script: no step|No command" "$scratch/studio.log"; then
    tail -40 "$scratch/studio.log" >&2
    exit 1
fi
python3 - "$scratch/studio.log" "$scratch/Demo/scene.azscene" <<'PY'
import json, sys
log = open(sys.argv[1]).read().splitlines()
dumps = []
current = None
for line in log:
    if line.startswith("scene-tree filter "):
        if current is not None:
            dumps.append(current)
        current = {"filter": line, "rows": []}
    elif current is not None and line.startswith("scene-tree "):
        current["rows"].append(line[len("scene-tree "):])
if current is not None:
    dumps.append(current)
assert len(dumps) >= 4, dumps
full, camera, wall, cleared = dumps[0], dumps[1], dumps[2], dumps[3]
assert "Camera" in full["rows"] and "Left wall" in full["rows"] and "Tiled floor" in full["rows"], full
assert camera["rows"] == ["Camera"], camera
assert "Left wall" in wall["rows"] and "Right wall" in wall["rows"] and "Back wall" in wall["rows"], wall
assert "Camera" not in wall["rows"] and "Tiled floor" not in wall["rows"], wall
assert cleared["rows"] == full["rows"], (cleared, full)
scene = json.load(open(sys.argv[2]))
assert "sceneFilter" not in json.dumps(scene)
names = [e["components"]["Name"]["value"] for e in scene["entities"]]
assert "Camera" in names and "Left wall" in names
print("Scene Tree filter checks passed")
PY
