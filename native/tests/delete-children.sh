#!/usr/bin/env bash
# Delete a parent with children: one undo restores the parent and child order.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
BUILD="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
test -x "$BUILD/azora-studio" || { echo "Build Studio with tools/build-window.sh studio first" >&2; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/tmp}/azora-delete-children.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
cp -R "$ROOT/resources/project-browser/templates/3d-empty" "$scratch/Demo"
export AZORA_STUDIO_PROJECT="$scratch/Demo" AZORA_SHADER_DIR="$BUILD/shaders"
export AZORA_STUDIO_TRACE=1 AZORA_STUDIO_FRAME_LIMIT=1000
script="wait 90; command sceneReparent Camera|Left wall; command sceneReparent Tiled floor|Left wall; \
command sceneSelect Left wall; command sceneHierarchyDump; \
command editDelete; command sceneHierarchyDump; \
command editUndo; command sceneHierarchyDump; \
command editRedo; command sceneHierarchyDump; \
command fileSave; wait 20; quit"
AZORA_STUDIO_SCRIPT="$script" "$BUILD/azora-studio" > "$scratch/studio.log" 2>&1
if grep -E "script: no step|No command" "$scratch/studio.log"; then
    tail -40 "$scratch/studio.log" >&2
    exit 1
fi
python3 - "$scratch/studio.log" <<'PY'
import sys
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
assert len(dumps) >= 4, dumps
before, deleted, undone, redone = dumps[0], dumps[1], dumps[2], dumps[3]
assert "tree Camera Left wall" in before and "tree Tiled floor Left wall" in before, before
assert before.index("tree Camera Left wall") < before.index("tree Tiled floor Left wall"), before
assert "tree Left wall -" not in deleted, deleted
assert "tree Camera -" in deleted and "tree Tiled floor -" in deleted, deleted
assert "tree Left wall -" in undone, undone
assert "tree Camera Left wall" in undone and "tree Tiled floor Left wall" in undone, undone
assert undone.index("tree Camera Left wall") < undone.index("tree Tiled floor Left wall"), undone
assert "tree Left wall -" not in redone, redone
assert "tree Camera -" in redone and "tree Tiled floor -" in redone, redone
print("Delete parent with children checks passed")
PY
