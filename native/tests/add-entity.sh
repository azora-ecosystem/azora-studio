#!/usr/bin/env bash
# Add Entity: parent under the selection, root when nothing is selected, undo removes it.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
BUILD="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
test -x "$BUILD/azora-studio" || { echo "Build Studio with tools/build-window.sh studio first" >&2; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/tmp}/azora-add-entity.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
cp -R "$ROOT/resources/project-browser/templates/3d-empty" "$scratch/Demo"
export AZORA_STUDIO_PROJECT="$scratch/Demo" AZORA_SHADER_DIR="$BUILD/shaders"
export AZORA_STUDIO_TRACE=1 AZORA_STUDIO_FRAME_LIMIT=900
script="wait 90; command entityDeselect; command entityAdd; command sceneHierarchyDump; \
command sceneSelect Left wall; command entityAdd; command sceneHierarchyDump; \
command editUndo; command sceneHierarchyDump; \
command editRedo; command fileSave; wait 20; quit"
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
    if line.startswith("tree "):
        if current is None:
            current = []
        current.append(line)
    elif current is not None:
        dumps.append(current)
        current = None
if current is not None:
    dumps.append(current)
assert len(dumps) >= 3, dumps
rooted, parented, undone = dumps[0], dumps[1], dumps[2]
assert "tree Entity -" in rooted, rooted
assert "tree Entity Left wall" in parented, parented
assert "tree Entity Left wall" not in undone, undone
scene = json.load(open(sys.argv[2]))
names = [e["components"]["Name"]["value"] for e in scene["entities"]]
wall = names.index("Left wall")
added = [i for i,n in enumerate(names) if n == "Entity"]
assert any(scene["entities"][i]["parent"] == -1 for i in added), scene["entities"]
assert any(scene["entities"][i]["parent"] == wall for i in added), scene["entities"]
print("Add Entity parent checks passed")
PY
