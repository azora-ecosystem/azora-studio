#!/usr/bin/env bash
# Multi-select: Shift adds entities, inspector edits apply to the set, and one undo restores them.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
BUILD="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
test -x "$BUILD/azora-studio" || { echo "Build Studio with tools/build-window.sh studio first" >&2; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/tmp}/azora-selection.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
cp -R "$ROOT/resources/project-browser/templates/3d-empty" "$scratch/Demo"
export AZORA_STUDIO_PROJECT="$scratch/Demo" AZORA_SHADER_DIR="$BUILD/shaders"
export AZORA_STUDIO_TRACE=1 AZORA_STUDIO_FRAME_LIMIT=900
script="wait 90; command sceneSelect Camera; command sceneSelectionDump; \
shift 1; command sceneSelect Tiled floor; command sceneSelectionDump; shift 0; \
command fieldSet Transform translation 1 2.5; command sceneDump; \
command editUndo; command sceneDump; \
command fileSave; wait 20; quit"
AZORA_STUDIO_SCRIPT="$script" "$BUILD/azora-studio" > "$scratch/studio.log" 2>&1
if grep -E "script: no step|No command" "$scratch/studio.log"; then
    tail -40 "$scratch/studio.log" >&2
    exit 1
fi
python3 - "$scratch/studio.log" "$scratch/Demo/scene.azscene" <<'PY'
import json, sys
log = open(sys.argv[1]).read().splitlines()
sels = [line for line in log if line.startswith("selection")]
assert len(sels) >= 2, sels
assert sels[0].strip() == "selection Camera", sels[0]
assert "Camera" in sels[1] and "Tiled floor" in sels[1], sels[1]
dumps = [line for line in log if line.startswith("transform ")]
assert len(dumps) >= 4, dumps
# After the shared edit both Y values are 2.5; undo restores both.
edited = dumps[0:2]
undone = dumps[2:4]
assert all(abs(float(line.split()[-1]) - 2.5) < 0.001 for line in edited), edited
ys = {line[len("transform "):line.rfind(" ")]: float(line.split()[-1]) for line in undone}
assert abs(ys["Camera"] - 5.3) < 0.001, undone
assert abs(ys["Tiled floor"] + 0.5) < 0.001, undone
scene = json.load(open(sys.argv[2]))
print("Multi-select checks passed")
PY
