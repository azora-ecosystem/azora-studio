#!/usr/bin/env bash
# Draws streets on sculpted land with Studio's own tools, as a person would, and reads the files after it: drawing,
# crossing, undoing, bending, moving, splitting, another type, a bridge, a grid, the bulldozer, a type of one's own, the
# squares of a streamed world, and old roads made into new ones; each time saved and opened again.
# Needs the window built first: tools/build-window.sh studio
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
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

# from STEP: the next step begins with the scene that STEP left.
from() { cp "$scratch/$1.azscene" "$project/scene.azscene"; }

# at X Z: the point of the window where that place of the flat land is seen.
at() {
    python3 - "$1" "$2" <<'P'
import math, sys
x, z = float(sys.argv[1]), float(sys.argv[2]) - 110
lean, up = math.radians(35), -70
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

studio drawn "$panel command roadPick street; wait 5; command roadMode Straight; move $(at -60 40); wait 5;
    click $(at -60 40); wait 5; move $(at 0 40); wait 5; move $(at 60 40); wait 20; click $(at 60 40); wait 20; $done
    command roadPick avenue; wait 5; command roadMode Straight; click $(at 20 -30); wait 5; move $(at 20 20); wait 5;
    move $(at 20 66); wait 20; click $(at 20 66); wait 20; $done"
studio undone "$panel command roadDraw -60 -40 0 -40; wait 20; command editUndo; wait 20;"
studio bent "$panel press $(at -30 40); wait 3; move $(at -30 42); wait 3; move $(at -30 58);
    wait 20; release; wait 20;"
from drawn
studio moved "$panel press $(at -60 40); wait 3; move $(at -58 38); wait 3; move $(at -60 0);
    wait 20; release; wait 20;"
from drawn
studio split "$panel shift 1; click $(at -30 40); shift 0; wait 20;"
from drawn
studio retyped "$panel command roadPick rural; wait 5; command roadMode Replace; click $(at -30 40); wait 20; $done"
from drawn
studio raised "$panel command roadRaise -60 40 9; wait 20; command roadSelect -30 40; command roadForm Bridge; wait 20;"
from drawn
studio removed "$panel command roadMode Bulldoze; click $(at 20 -10); wait 20; $done"
from drawn
studio grid "$panel command roadPick path; command roadGrid -400 -100 -400 -500 0 -500; wait 60;"
from drawn
studio gridUndone "$panel command roadPick path; command roadGrid -400 -100 -400 -500 0 -500; wait 60;
    command editUndo; wait 60;"
from drawn
studio emptied "$panel click 70 196; wait 10; command editDelete; wait 40;"
from drawn
studio filled "$panel click 70 196; wait 10; command editDelete; wait 40; command editUndo; wait 40;"
from drawn
studio hilly "$panel command roadPick street; command roadDraw -90 -60 10 -60; wait 60;"
from drawn
studio typed "$panel command roadSelect -30 40; wait 5; command sectionOpen; wait 20; command sectionCopy Our Street;
    wait 10; command sectionSelect 3; command sectionAdd Bike; wait 5; command sectionSet width 1.8; wait 5;
    command roadSelect -30 40; command roadReplace; wait 30;"
cp "$project/Roads/our-street.azon" "$scratch/our-street.azon"

# The same land in squares, which come and go around whoever looks: two of them are far from any end of the street.
project="$scratch/Squares"
cp -R "$scratch/Roads" "$project"
python3 - "$scratch/land.azscene" "$project/scene.azscene" <<'P'
import json, sys
scene = json.load(open(sys.argv[1]))
scene["entities"].append({"parent": -1, "components": {"Name": {"value": "World"}, "Transform": {},
    "WorldRecipe": {"width": 1024, "length": 1024, "cellSize": 128},
    "WorldPartition": {"loadRadius": 200, "unloadRadius": 330, "folder": "World", "authored": True,
                       "overview": False}}})
json.dump(scene, open(sys.argv[2], "w"))
P
studio squares "$panel command roadPick street; command roadDraw -450 40 450 60; wait 90;"
cp -R "$project/World" "$scratch/world"
studio squaresAgain "$panel command roadDraw -100 -60 -100 120; wait 60; command editUndo; wait 60;"
cp -R "$project/World" "$scratch/worldAgain"
studio squaresGone "$panel command roadRemove 0 50; wait 90;"
cp -R "$project/World" "$scratch/worldGone"
# Nobody can write into the squares of a world that was moved: a new road goes to the scene then.
rm -rf "$project/World"
python3 - "$project/scene.azscene" <<'P'
import json, sys
scene = json.load(open(sys.argv[1]))
for one in scene["entities"]:
    if "WorldPartition" in one["components"]: one["components"]["Transform"] = {"translation": [5, 0, 0]}
json.dump(scene, open(sys.argv[1], "w"))
P
studio movedWorld "$panel command roadPick street; command roadDraw -450 40 450 60; wait 90;"
mkdir -p "$project/World"
cp -R "$project/World" "$scratch/worldMoved"

# The old roads of a starter.
project="$scratch/Old"
cp -R "$ROOT/resources/project-browser/templates/3d-racing" "$project"
# And one that was only begun: with a single point it is no road yet, and cannot become one.
python3 - "$project/scene.azscene" <<'P'
import json, sys
scene = json.load(open(sys.argv[1]))
scene["entities"].append({"parent": -1, "components": {"Name": {"value": "Begun"}, "Transform": {}, "SplineRoad": {}}})
scene["entities"].append({"parent": len(scene["entities"]) - 1, "components": {"Transform": {}, "RoadPoint": {}}})
json.dump(scene, open(sys.argv[1], "w"))
P
studio old "$panel"
studio converted "$panel command roadsConvert; wait 120;"
from old
studio convertedUndone "$panel command roadsConvert; wait 120; command editUndo; wait 60;"

python3 - "$scratch" <<'P'
import json, os, sys

folder = sys.argv[1]

def scene(step): return json.load(open(f"{folder}/{step}.azscene"))["entities"]

class Net:
    def __init__(self, entities):
        parts = [one["components"] for one in entities]
        self.nodes = {one["RoadNode"]["key"]: one["Transform"]["translation"] for one in parts if "RoadNode" in one}
        self.streets = {one["RoadSegment"]["key"]: one for one in parts if "RoadSegment" in one}

    def types(self): return sorted(one["RoadSegment"]["type"].split("/")[-1] for one in self.streets.values())

    def at(self, x, z):
        near = [key for key, p in self.nodes.items() if abs(p[0] - x) < 1.5 and abs(p[2] - z) < 1.5]
        return near[0] if len(near) == 1 else None

    def arms(self, key): return sum((one["RoadSegment"]["start"] == key) + (one["RoadSegment"]["end"] == key)
                                    for one in self.streets.values())

    def between(self, a, b):
        for one in self.streets.values():
            if {one["RoadSegment"]["start"], one["RoadSegment"]["end"]} == {a, b}: return one

    def whole(self): return all(one["RoadSegment"][end] in self.nodes for one in self.streets.values()
                                for end in ("start", "end"))

def check(what, holds):
    print(("ok   " if holds else "FAIL ") + what)
    check.failed |= not holds
check.failed = False

def same(a, b): return a.nodes == b.nodes and a.streets == b.streets

drawn, undone, bent, moved, split, retyped, raised, removed, grid, gridUndone, emptied, filled, hilly, typed = (
    Net(scene(step)) for step in ["drawn", "undone", "bent", "moved", "split", "retyped", "raised", "removed", "grid",
                                  "gridUndone", "emptied", "filled", "hilly", "typed"])
west, cross = drawn.at(-60, 40), drawn.at(20, 40)
check("four clicks are two streets that cross in a node of four arms", len(drawn.streets) == 4 and len(drawn.nodes) == 5
      and drawn.whole() and cross is not None and drawn.arms(cross) == 4)
check("each has the type it was drawn with",
      drawn.types() == ["avenue.azon", "avenue.azon", "street.azon", "street.azon"])
check("their files are in the project", all(os.path.exists(f"{folder}/Roads/Roads/{name}.azon")
                                             for name in ["street", "avenue"]))
check("their heights are saved with them",
      all(len(one["RoadProfile"]["heights"]) > 4 for one in drawn.streets.values()))
check("opened again and saved they are as they were, and one undo takes back one street", same(undone, drawn))
a, b = (net.between(west, cross)["RoadSegment"] for net in [drawn, bent])
check("a street that is dragged bends, between the same nodes", bent.nodes == drawn.nodes
      and max(abs(v) for v in a["startHandle"] + a["endHandle"]) == 0
      and b["startHandle"][2] > 3 and b["endHandle"][2] > 3)
check("a node that is dragged goes, and takes its street along", abs(moved.nodes[west][2]) < 3
      and moved.between(west, cross) is not None and {k: v for k, v in moved.nodes.items() if k != west}
      == {k: v for k, v in drawn.nodes.items() if k != west})
middle = split.at(-30, 40)
check("a click with the shift key puts a node into a street", len(split.streets) == 5 and middle is not None
      and split.between(west, middle) is not None and split.between(middle, cross) is not None)
check("Replace makes one street another", retyped.types() == ["avenue.azon", "avenue.azon", "rural.azon", "street.azon"]
      and retyped.nodes == drawn.nodes)
bridge = raised.between(west, cross)
check("a raised node has a bridge to it", abs(raised.nodes[west][1] - drawn.nodes[west][1] - 9) < 0.1
      and bridge["RoadElevation"]["form"] in (2, "Bridge") and 1 in bridge["RoadProfile"]["holds"])
check("the bulldozer takes one street and leaves the others", len(removed.streets) == 3 and removed.whole()
      and removed.arms(cross) == 3)
check("a grid is many streets", len(grid.streets) > 60 and grid.whole())
check("and one undo", same(gridUndone, drawn))
check("deleting Roads in the tree takes all streets away", not emptied.streets and not emptied.nodes)
check("and one undo brings them all back", same(filled, drawn))
heights = hilly.between(hilly.at(-90, -60), hilly.at(10, -60))["RoadProfile"]["heights"]
check("a street goes over a hill as the land does", max(heights) > 1 and max(heights[0], heights[-1]) < 0.1)
ours = json.load(open(f"{folder}/our-street.azon"))
check("a type of one's own is a file with the strips one gave it", ours["name"] == "Our Street"
      and [one["use"] for one in ours["strips"]] == ["Sidewalk", "Curb", "Lane", "Lane", "Bike", "Curb", "Sidewalk"]
      and ours["strips"][4]["width"] == 1.8 and typed.types().count("our-street.azon") == 1)

def squares(name):
    cells = {}
    if not os.path.isdir(f"{folder}/{name}/roads"): return cells
    for file in sorted(os.listdir(f"{folder}/{name}/roads")):
        text = open(f"{folder}/{name}/roads/{file}", "rb").read()
        # A square that had something and has nothing any more has an empty file.
        if file.endswith(".azscene") and text: cells[file[:-8]] = Net(json.loads(text)["entities"])
    return cells

world, again, gone = squares("world"), squares("worldAgain"), squares("worldGone")
keys = {key for cell in world.values() for key in cell.streets}
check("a street of a world in squares is in every square it passes, once, and in none of the scene",
      len(keys) == 1 and {f"{column}-4" for column in range(8)} <= set(world)
      and all(cell.streets.keys() == keys for cell in world.values()) and not Net(scene("squares")).streets)
check("its nodes are where they stand", sorted(len(world[f"{column}-4"].nodes) for column in (0, 7)) == [1, 1]
      and sum(len(cell.nodes) for cell in world.values()) == 2)
check("one undo takes a street back out of every square", {k: v.streets for k, v in again.items()}
      == {k: v.streets for k, v in world.items()})
check("a street that is removed is gone from squares that nobody looked at", not gone)
check("a street of a world that was moved is in the scene, and in no square",
      len(Net(scene("movedWorld")).streets) == 1 and not squares("worldMoved"))

old, converted, back = scene("old"), scene("converted"), scene("convertedUndone")
def count(entities, name): return sum(name in one["components"] for one in entities)
new = Net(converted)
left = [one["components"]["Name"]["value"] for one in converted if "SplineRoad" in one["components"]]
check("old roads become streets of the network", count(old, "SplineRoad") > 1 and set(left) <= {"Begun"}
      and len(new.streets) > 50 and new.whole())
check("a road that is only begun stays, with its point", left == ["Begun"] and count(converted, "RoadPoint") == 1)
check("and one undo brings them back", back == old)
sys.exit(check.failed)
P
echo "PASS roads"
