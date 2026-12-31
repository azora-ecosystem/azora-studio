#!/usr/bin/env bash
# Draws streets on sculpted land with Studio's own tools, as a person would, and reads the files after it: drawing,
# crossing, undoing, bending, moving, splitting, another type, a bridge, a grid, the bulldozer, a type of one's own, the
# squares of a streamed world, and old roads and roundabouts made into new ones; each time saved and opened again.
# Needs the window built first: tools/build-window.sh studio
set -euo pipefail
source "$(dirname "$0")/road-studio.sh"

studio drawn "$panel command roadPick street; wait 5; command roadMode Straight; move $(at -60 40); wait 5;
    click $(at -60 40); wait 5; move $(at 0 40); wait 5; move $(at 60 40); wait 20; click $(at 60 40); wait 20; $done
    command roadPick avenue; wait 5; command roadMode Straight; click $(at 20 -30); wait 5; move $(at 20 20); wait 5;
    move $(at 20 66); wait 20; click $(at 20 66); wait 20; $done"
studio undone "$panel command roadDraw -60 -40 0 -40; wait 20; command editUndo; wait 20;"
studio bent "$panel press $(at -30 40); wait 3; move $(at -30 42); wait 3; move $(at -30 58);
    wait 20; release; wait 20;"
from drawn
studio pulled "$panel command roadPick street; command roadDraw 50 -40 90 -40; wait 60; press $(at 70 -40); wait 3;
    move $(at 70 -44); wait 3; move $(at 70 -130); wait 20; release; wait 20;"
from drawn
studio round "$panel command roadPick street; wait 5; command roadMode Curve; click $(at -60 -60); wait 5;
    move $(at -50 -60); wait 5; click $(at -40 -60); wait 5; move $(at -50 -50); wait 5; move $(at -58 -50); wait 20;
    shot tightest; wait 9; click $(at -58 -50); wait 20; $done"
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
    command sectionChoose coat Red; command sectionChoose sign BicycleArrow; wait 5; command sectionSet signEvery 25;
    command sectionSet wear 40; wait 5; command roadSelect -30 40; command roadReplace; wait 30;"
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
# Far from the course is a roundabout that three roads lead to, up to its edge, and one that no road leads to.
def place(x, z): return {"translation": [x, 0.07, z]}
for name, x in [("Roundabout", 3000), ("Alone", 3500)]:
    scene["entities"].append({"parent": -1, "components": {"Name": {"value": name}, "Transform": place(x, 3000),
        "RoadJunction": {"kind": 2, "radius": 16, "carriageway": 7, "crosswalks": False, "trafficLights": False}}})
for x, z in [(1, 0), (0, 1), (-1, 0)]:
    scene["entities"].append({"parent": -1, "components": {"Name": {"value": "Arm"}, "Transform": {},
        "SplineRoad": {}}})
    road = len(scene["entities"]) - 1
    for i, away in enumerate([16, 60, 120]):
        scene["entities"].append({"parent": road, "components": {"Transform": place(3000 + x * away, 3000 + z * away),
            "RoadPoint": {"order": i}}})
json.dump(scene, open(sys.argv[1], "w"))
P
studio old "$panel"
studio converted "$panel command roadsConvert; wait 120;"
from old
studio convertedUndone "$panel command roadsConvert; wait 120; command editUndo; wait 60;"

PYTHONPATH="$ROOT/tests" python3 -B - "$scratch" <<'P'
import json, math, os, sys
from roadfiles import Net, check, same, scene_of

folder = sys.argv[1]

def scene(step): return scene_of(folder, step)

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
pulled, round = Net(scene("pulled")), Net(scene("round"))
least = pulled.tightest(pulled.between(pulled.at(50, -40), pulled.at(90, -40)))
check(f"however far one pulls it, it is no tighter than a street may be: {least:.2f} m", 9.0 < least < 14.0)
curves = [one for key, one in round.streets.items() if key not in drawn.streets]
ends = [round.nodes[one["RoadSegment"][end]] for one in curves for end in ("start", "end")]
least = min([round.tightest(one) for one in curves], default=0)
check(f"a curve that is drawn too tight stays on the tightest arc instead: {least:.2f} m", len(curves) == 1
      and 9.0 < least < 14.0 and min(math.dist((p[0], p[2]), (-58, -50)) for p in ends) > 3)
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
# It is steep and only 20 m wide: a road that is not to throw anybody out of his seat goes up a little, and through it.
check("a street goes over a hill as far as a road can", max(heights) > 0.3 and max(heights[0], heights[-1]) < 0.1)
ours = json.load(open(f"{folder}/our-street.azon"))
check("a type of one's own is a file with the strips one gave it", ours["name"] == "Our Street"
      and [one["use"] for one in ours["strips"]] == ["Sidewalk", "Curb", "Lane", "Lane", "Bike", "Curb", "Sidewalk"]
      and ours["strips"][4]["width"] == 1.8 and typed.types().count("our-street.azon") == 1)
check("a strip has its colour, its sign and its wear, and their pictures come into the project",
      {name: ours["strips"][4][name] for name in ["coat", "sign", "signEvery", "wear"]}
      == {"coat": "Red", "sign": "BicycleArrow", "signEvery": 25, "wear": 0.4}
      and all(os.path.exists(f"{folder}/Roads/Textures/Decals/paint-{one}/surface.aztexture")
              for one in ["coat", "bicycle", "arrow", "turn-left", "turn-all"]))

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
check("the map of its lanes is beside its squares", os.path.exists(f"{folder}/world/roads/streets.azon"))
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
rings = [one["components"] for one in converted if "Roundabout" in one["components"]]
check("a roundabout becomes a node that is one, as large as it was, in which its roads meet", len(rings) == 1
      and rings[0]["Roundabout"]["radius"] == 16 and new.arms(rings[0]["RoadNode"]["key"]) == 3
      and rings[0]["Transform"]["translation"][::2] == [3000, 3000])
check("one that no road leads to stays as it is", [one["components"]["Name"]["value"] for one in converted
      if one["components"].get("RoadJunction", {"enabled": False}).get("enabled", True)] == ["Alone"])
check("and one undo brings them back", back == old)
sys.exit(check.failed)
P
echo "PASS roads"
