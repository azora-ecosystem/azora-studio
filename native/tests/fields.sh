#!/usr/bin/env bash
# Inspector fields: Rgba alpha, Entity references and Array elements, with undo and save.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
BUILD="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
test -x "$BUILD/azora-studio" || { echo "Build Studio with tools/build-window.sh studio first" >&2; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/tmp}/azora-fields.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
cp -R "$ROOT/resources/project-browser/templates/3d-empty" "$scratch/Demo"
export AZORA_STUDIO_PROJECT="$scratch/Demo" AZORA_SHADER_DIR="$BUILD/shaders"
export AZORA_STUDIO_TRACE=1 AZORA_STUDIO_FRAME_LIMIT=1200
script="wait 90; command sceneSelect Daylight and clouds; \
command fieldSet Light3d color 3 0.4; command fieldDump Light3d color 3; \
command editUndo; command fieldDump Light3d color 3; \
command fieldSet Light3d color 3 0.4; \
command sceneSelect Camera; command componentAdd Player; \
command fieldEntitySet Player body Daylight and clouds; command fieldDump Player body; \
command fieldEntitySet Player body; command fieldDump Player body; \
command editUndo; command fieldDump Player body; \
command componentAdd RaceCourse; \
command fieldArrayAdd RaceCourse.posts; command fieldArrayAdd RaceCourse.posts; \
command fieldArraySet RaceCourse posts 0 12.5; command fieldArraySet RaceCourse posts 1 4; \
command fieldArrayMove RaceCourse.posts 0 1; command fieldDump RaceCourse posts 0 0; \
command fieldArrayRemove RaceCourse.posts 1; command fieldDump RaceCourse posts 0 0; \
command editUndo; command fieldDump RaceCourse posts 0 0; \
command fileSave; wait 20; quit"
AZORA_STUDIO_SCRIPT="$script" "$BUILD/azora-studio" > "$scratch/studio.log" 2>&1
if grep -E "script: no step|No command" "$scratch/studio.log"; then
    tail -40 "$scratch/studio.log" >&2
    exit 1
fi
# Reopen the saved project and dump the restored Entity and Array fields.
AZORA_STUDIO_SCRIPT="wait 90; command sceneSelect Camera; command fieldDump Player body; command fieldDump RaceCourse posts 0 0; command fieldDump Light3d color 3; quit" \
    "$BUILD/azora-studio" > "$scratch/reopen.log" 2>&1
python3 - "$scratch/studio.log" "$scratch/Demo/scene.azscene" "$scratch/reopen.log" <<'PY'
import json, sys
log = open(sys.argv[1]).read().splitlines()
alphas = [line for line in log if line.startswith("field Light3d color ")]
assert len(alphas) >= 2, alphas
assert abs(float(alphas[0].split()[-1]) - 0.4) < 0.001, alphas
assert abs(float(alphas[1].split()[-1]) - 1.0) < 0.001, alphas
entities = [line for line in log if line.startswith("entity Player body ")]
assert entities[0] == "entity Player body Daylight and clouds", entities
assert entities[1] == "entity Player body None", entities
assert entities[2] == "entity Player body Daylight and clouds", entities
arrays = [line for line in log if line.startswith("field RaceCourse posts ")]
sizes = [line for line in log if line.startswith("array RaceCourse posts ")]
assert arrays and abs(float(arrays[0].split()[3]) - 4.0) < 0.001, arrays
assert sizes[0].endswith(" 2"), sizes
assert sizes[1].endswith(" 1"), sizes
assert sizes[2].endswith(" 2"), sizes
scene = json.load(open(sys.argv[2]))
light = next(e for e in scene["entities"] if e["components"]["Name"]["value"] == "Daylight and clouds")
assert abs(light["components"]["Light3d"]["color"][3] - 0.4) < 0.001, light
camera = next(e for e in scene["entities"] if e["components"]["Name"]["value"] == "Camera")
names = [e["components"]["Name"]["value"] for e in scene["entities"]]
assert camera["components"]["Player"]["body"] == names.index("Daylight and clouds"), camera["components"]["Player"]
assert camera["components"]["RaceCourse"]["posts"] == [4.0, 12.5] or camera["components"]["RaceCourse"]["posts"] == [4, 12.5], camera["components"]["RaceCourse"]
reopen = open(sys.argv[3]).read().splitlines()
assert "entity Player body Daylight and clouds" in reopen, reopen
posts = [line for line in reopen if line.startswith("field RaceCourse posts ")]
assert posts and abs(float(posts[0].split()[3]) - 4.0) < 0.001, posts
sizes = [line for line in reopen if line.startswith("array RaceCourse posts ")]
assert sizes and sizes[0].endswith(" 2"), sizes
print("Inspector field checks passed")
PY
