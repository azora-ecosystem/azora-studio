#!/usr/bin/env bash
# Deep duplicate: copy a parent with its children, save, undo once, redo.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
BUILD="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
test -x "$BUILD/azora-studio" || { echo "Build Studio with tools/build-window.sh studio first" >&2; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/tmp}/azora-duplicate.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
cp -R "$ROOT/resources/project-browser/templates/3d-empty" "$scratch/Demo"
export AZORA_STUDIO_PROJECT="$scratch/Demo" AZORA_SHADER_DIR="$BUILD/shaders"
export AZORA_STUDIO_TRACE=1 AZORA_STUDIO_FRAME_LIMIT=1200
script="wait 90; command sceneReparent Camera|Left wall; \
command sceneSelect Left wall; command editDuplicate; command sceneHierarchyDump; \
command fileSave; wait 20; \
command editUndo; command sceneHierarchyDump; \
command editRedo; command sceneHierarchyDump; \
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
copied, undone, redone = dumps[0], dumps[1], dumps[2]
assert "tree Left wall copy -" in copied, copied
assert "tree Camera Left wall copy" in copied, copied
assert not any(line.startswith("tree Left wall copy") for line in undone), undone
assert "tree Camera Left wall copy" in redone, redone
scene = json.load(open(sys.argv[2]))
names = [e["components"]["Name"]["value"] for e in scene["entities"]]
assert names.count("Left wall") == 1, names
assert names.count("Left wall copy") == 1, names
assert names.count("Camera") == 2, names
wall = names.index("Left wall copy")
cameras = [i for i,n in enumerate(names) if n == "Camera"]
assert any(scene["entities"][i]["parent"] == wall for i in cameras), scene["entities"]
print("Deep duplicate checks passed")
PY
