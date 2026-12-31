#!/usr/bin/env bash
# Shapes the land under streets with Studio's own brush, as a person would, and holds, locks, walls and lifts streets in
# the view, in the Road Profile and with commands, and reads the files after it: the streets go with the land, one undo
# brings back both, across the squares of a streamed world as well, and what is held is held; each time saved and
# opened again. Needs the window built first: tools/build-window.sh studio
set -euo pipefail
source "$(dirname "$0")/road-studio.sh"

# The brush at a place of the land, pressed for so many frames: brush X Z FRAMES
tool="click $(at 50 0); wait 10; command showLandscapeEditor; wait 20; command pluginUseTool; wait 5;"
brush() { echo "press $(at "$1" "$2"); wait $3; release; wait 30;"; }

# does STEP SCRIPT: does it, and keeps the land as well as the scene.
does() {
    studio "$1" "$2"
    cp -R "$project/Landscapes" "$scratch/$1.land"
}

# from STEP: the next step begins with the scene and the land that STEP left.
from() {
    cp "$scratch/$1.azscene" "$project/scene.azscene"
    command rm -rf "$project/Landscapes"
    cp -R "$scratch/$1.land" "$project/Landscapes"
}

# profile STEP ALONG HEIGHT: where in the window that is in the Road Profile, as it was drawn at the end of STEP.
profile() {
    python3 - "$scratch/$1.log" "$2" "$3" <<'P'
import sys
left, base, start, low, along, up = map(float, [line for line in open(sys.argv[1])
                                                if line.startswith("road profile")][-1].split()[2:])
print(round(left + (float(sys.argv[2]) - start) * along), round(base - (float(sys.argv[3]) - low) * up))
P
}

does drawn "$panel command roadPick street; wait 5; command roadDraw -90 40 90 40; wait 20;
    command roadDraw 60 -60 60 100; wait 20; command roadDraw -90 -300 90 -300; wait 40;"

sculpts() {
    # The brush goes to and fro along the street: a hill that is as wide as one is.
    does sculpted "$tool press $(at -30 40); wait 40; move $(at -10 40); wait 40; move $(at -60 40); wait 40;
        shot stroke; wait 14; move $(at -30 40); wait 40; release; wait 40;"
    # Opened and saved again it is as it was.
    does sculptedAgain ""
    does locked "$panel command roadLock -60 40 0 40; wait 20; $tool $(brush -30 40 60)"
    from sculpted
    does walled "$panel command roadBeyond Left Wall -60 40 0 40; wait 30;"
    does banked "$panel command roadBeyond Both Bank -30 40 0 40; wait 30;"
    does ruled "$panel command roadSelect -30 40; command roadBeyond Both Automatic; wait 30;"
}

undoes() {
    does sculptUndone "$tool $(brush -30 40 120) command editUndo; wait 40;"
    does sculptRedone "$tool $(brush -30 40 120) command editUndo; wait 40; command editRedo; wait 40;"
    does sculptRedoneAgain ""
    from drawn
    # The crossing goes up with the land under it, and with it three streets.
    does crossing "$tool $(brush 60 40 120)"
    from drawn
    python3 - "$project/scene.azscene" <<'P'
import json, sys
scene = json.load(open(sys.argv[1]))
# As a scene was before streets went with the land.
for one in scene["entities"]:
    for name in ("RoadHeight", "RoadLevel"): one["components"].pop(name, None)
json.dump(scene, open(sys.argv[1], "w"))
P
    cp "$project/scene.azscene" "$scratch/before.azscene"
    does older "$panel"
    does olderSculpted "$tool $(brush -30 40 120)"
}

holds() {
    # The arrow of a street stands where it was clicked: 30 pixels up are a few metres.
    local arrow; arrow=$(at -30 40 0.25 0.09)
    does pinned "$panel click $(at -30 40); wait 20; press $arrow; wait 3;
        move ${arrow% *} $((${arrow#* } - 10)); wait 3;
        move ${arrow% *} $((${arrow#* } - 30)); wait 20; shot lifting; wait 14; release; wait 30;"
    does pinnedAgain ""
    does pinUndone "$panel command roadPin -30 40 3; wait 20; command editUndo; wait 30;"
    local height; height=$(python3 -c "
import json
print([one['components']['HeightPin']['height'] for one in json.load(open('$scratch/pinned.azscene'))['entities']
       if 'HeightPin' in one['components']][0])")
    from pinned
    # A click on its arrow chooses the height that is held, and the key that deletes lets go of it.
    does letGo "$panel command roadSelect -30 40; wait 20;
        click $(at -30 40 "$(python3 -c "print($height + 0.25)")" 0.09);
        wait 20; command editDelete; wait 30;"
    from pinned
    does bent "$panel command roadBend -30 40 -30 55; wait 30;"
    from pinned
    does splitAt "$panel command roadSplit -50 40; wait 30;"
    from drawn
    does tooHigh "$panel command roadPin -30 40 60; wait 30;"
    from drawn
    does lifted "$panel command roadSelect -30 40; command roadRaise 3; wait 30;"
    does followed "$panel command roadSelect -30 40; command roadFollow; wait 30;"
    from drawn
    does problem "$panel command roadPin -30 40 7; wait 30; command roadProblem; wait 30;"
}

sides() {
    does seen "$panel command roadSelect -30 40; command roadPin -30 40 2; wait 20; command roadProfile; wait 60;"
    from drawn
    # The road is taken hold of in its profile where nothing holds it yet, and pulled up by three metres.
    local at; at=$(profile seen 60 2)
    does fromSide "$panel command roadSelect -30 40; command roadPin -30 40 2; wait 20; command roadProfile; wait 60;
        press $at; wait 3; move ${at% *} $((${at#* } - 8)); wait 3;
        move $(profile seen 60 4); wait 20; release; wait 30;"
    from drawn
    does stretch "$panel command roadSelect -30 40; command roadPin -30 40 2; wait 20; command roadProfile; wait 60;
        press $(profile seen 20 2.6); wait 3; move $(profile seen 40 2.6); wait 3;
        move $(profile seen 80 2.6); wait 5; release;
        wait 10; command roadLock; wait 30;"
    from drawn
    # The hill of the empty land is around -40 -60: from its one side one gets to the other without a climb.
    does level "$panel command roadSnap roads; command roadSnap angles; command roadSnap level;
        command roadMode Straight;
        click $(at -49 -56); wait 10; move $(at -34 -54); wait 5; move $(at -32 -54); wait 20;
        click $(at -32 -54); wait 20;
        $done"
}
together sculpts undoes holds sides

# The same land in squares: the streets there go from square to square, and so does the brush.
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
rm -rf "$project/World"
does squares "$panel command roadPick street; command roadDraw -450 40 450 60; wait 90;"
cp -R "$project/World" "$scratch/world"
does squaresSculpted "$tool press $(at -20 50); wait 40; move $(at 0 50); wait 40; move $(at 20 50); wait 40; release;
    wait 90;"
cp -R "$project/World" "$scratch/worldSculpted"
does squaresAgain "$panel wait 60;"
cp -R "$project/World" "$scratch/worldAgain"
does squaresUndone "$tool press $(at -20 50); wait 40; move $(at 20 50); wait 40; release; wait 40; command editUndo;
    wait 90;"
cp -R "$project/World" "$scratch/worldUndone"

PYTHONPATH="$ROOT/tests" python3 -B - "$scratch" <<'P'
import filecmp, json, os, sys
from roadfiles import Net, check, same, scene_of, said

folder = sys.argv[1]

def scene(step): return scene_of(folder, step)

class Land(Net):
    """The streets of a step, and what is set along them."""
    def __init__(self, step):
        super().__init__(scene(step))
        self.all = scene(step)
        parts = [one["components"] for one in self.all]
        self.pins = [one["HeightPin"] for one in parts if "HeightPin" in one]
        self.locks = [one["HeightLock"] for one in parts if "HeightLock" in one]
        self.banks = [one["RoadBank"] for one in parts if "RoadBank" in one]
        self.rules = {one["RoadNode"]["key"]: one.get("RoadHeight", {}).get("level")
            for one in parts if "RoadNode" in one}

    def heights(self, x, z, x2, z2):
        a, b = self.at(x, z), self.at(x2, z2)
        street = self.between(a, b)
        heights = street["RoadProfile"]["heights"]
        return heights if street["RoadSegment"]["start"] == a else heights[::-1]

    def main(self): return self.heights(-90, 40, 60, 40)

    def far(self): return self.between(self.at(-90, -300), self.at(90, -300))

def steepest(heights, length):
    step = length / (len(heights) - 1)
    return max(abs(b - a) / step for a, b in zip(heights, heights[1:]))

def nearly(a, b, off): return len(a) == len(b) and all(abs(x - y) <= off for x, y in zip(a, b))

def lands(a, b):
    files = lambda step: sorted(os.path.relpath(os.path.join(path, name), f"{folder}/{step}.land")
                                for path, _, names in os.walk(f"{folder}/{step}.land") for name in names)
    return files(a) == files(b) and all(filecmp.cmp(f"{folder}/{a}.land/{name}", f"{folder}/{b}.land/{name}", False)
                                        for name in files(a))

flat, up = Land("drawn"), Land("sculpted")
check("streets that are drawn go with the land", len(flat.streets) == 5 and set(flat.rules.values()) == {"Land"}
      and max(map(abs, flat.main())) < 0.05)
check("a street goes up with the land that is raised under it", max(up.main()) > 1.5
      and any("went along" in line for line in said(folder, "sculpted")))
check("no steeper than its type allows", steepest(up.main(), 150) < 0.1005)
check("a street that is far from the brush is as it was, to the letter", up.far() == flat.far())
check("opened and saved again it is as it was", Land("sculptedAgain").all == up.all)
undone, redone = Land("sculptUndone"), Land("sculptRedone")
check("one undo brings back the streets", undone.all == flat.all)
check("and the land", lands("sculptUndone", "drawn") and not lands("sculpted", "drawn"))
check("done again both are back, and stay so", max(redone.main()) > 0.5 and Land("sculptRedoneAgain").all == redone.all)
crossed = Land("crossing")
node = crossed.at(60, 40)
check("a crossing goes up with the land and takes its streets along", crossed.nodes[node][1] > 1
      and crossed.main()[-1] == crossed.nodes[node][1] and crossed.arms(node) == 4)
older, before = Land("older"), Land("before")
check("a scene of before opens as it was", older.all == before.all)
later = Land("olderSculpted")
check("and its streets go along once somebody sculpts under them", max(later.main()) > 0.5)

locked = Land("locked")
inside = lambda heights: heights[5:11]
check("a stretch that is locked stays as it was while the land there goes up", len(locked.locks) == 1
      and nearly(inside(locked.main()), inside(up.main()), 0.02))
walled, banked, ruled = Land("walled"), Land("banked"), Land("ruled")
check("a wall is set on one side, for a stretch", len(walled.banks) == 1
      and walled.banks[0]["kind"] in (0, "Wall") and walled.banks[0]["side"] in (0, "Left")
      and abs(walled.banks[0]["from"] - 30) < 1 and abs(walled.banks[0]["to"] - 90) < 1)
ends = sorted((one["side"], one["kind"], round(one["from"]), round(one["to"])) for one in banked.banks)
check("what is set over it takes its place there and nowhere else", len(ends) >= 2
      and sum(b - a for side, kind, a, b in ends if kind in (0, "Wall")) == 30)
check("and it is left to the rules again", not ruled.banks and ruled.main() == up.main())

pinned = Land("pinned")
check("an arrow that is pulled holds the street there", len(pinned.pins) == 1 and pinned.pins[0]["height"] > 1
      and abs(pinned.pins[0]["along"] - 60) < 4)
check("which goes through that height, no steeper than it may be",
      max(pinned.main()) > pinned.pins[0]["height"] - 0.3 and steepest(pinned.main(), 150) < 0.1045)
check("and is so when it is opened again", Land("pinnedAgain").all == pinned.all)
check("one undo takes it off", Land("pinUndone").all == pinned.all)
free = Land("letGo")
check("the key that deletes lets go of the chosen height, and leaves the street", not free.pins
      and len(free.streets) == 5 and nearly(free.main(), flat.main(), 0.05))
bent = Land("bent")
check("a held height stays with its street when that is bent", len(bent.pins) == 1
      and bent.pins[0]["height"] == pinned.pins[0]["height"] and abs(bent.pins[0]["along"] - 60) < 8)
parted = Land("splitAt")
check("and goes to the part that has its place when it is split", len(parted.streets) == 6 and len(parted.pins) == 1
      and abs(parted.pins[0]["along"] - (pinned.pins[0]["along"] - 40)) < 1)
check("what cannot be is refused with the reason, and nothing is another", Land("tooHigh").all == flat.all
      and any("from the land" in line for line in said(folder, "tooHigh")))
lifted, followed = Land("lifted"), Land("followed")
check("a street that is raised is held at both ends and between them", len(lifted.pins) == 1
      and nearly(lifted.main(), [3] * len(lifted.main()), 0.6) and list(lifted.rules.values()).count("Held") == 2)
check("and goes with the land again when it is told to", not followed.pins and set(followed.rules.values()) == {"Land"}
      and nearly(followed.main(), flat.main(), 0.05))
check("what is wrong is said, one after another", any("crest" in line.lower() or "hollow" in line.lower()
      or "steep" in line.lower() for line in said(folder, "problem")))

side = Land("fromSide")
check("a street is taken hold of in its profile", len(side.pins) == 1 and abs(side.pins[0]["height"] - 4) < 0.4)
part = Land("stretch")
check("a stretch that is chosen there is what is locked", len(part.locks) == 1
      and abs(part.locks[0]["from"] - 20) < 1.5 and abs(part.locks[0]["to"] - 80) < 1.5)
level = Land("level")
new = [level.nodes[key] for key in level.nodes if key not in flat.nodes]
check("a street along one height ends as high as it begins", len(new) == 2 and new[0][1] > 0.05
      and abs(new[0][1] - new[1][1]) < 0.1)

def squares(name):
    cells = {}
    for file in sorted(os.listdir(f"{folder}/{name}/roads")):
        text = open(f"{folder}/{name}/roads/{file}", "rb").read()
        if file.endswith(".azscene") and text: cells[file[:-8]] = Net(json.loads(text)["entities"])
    return cells

world, shaped = squares("world"), squares("worldSculpted")
def tops(cells): return {max(next(iter(cell.streets.values()))["RoadProfile"]["heights"]) for cell in cells.values()}
check("a street goes with the land in all the squares that it passes", len(shaped) == len(world) == 8
      and len(tops(shaped)) == 1 and min(tops(shaped)) > 1 and max(tops(world)) < 0.05)
check("and is so when it is opened again", {k: v.streets for k, v in squares("worldAgain").items()}
      == {k: v.streets for k, v in shaped.items()})
check("one undo brings it back in all of them", {k: v.streets for k, v in squares("worldUndone").items()}
      == {k: v.streets for k, v in shaped.items()})
sys.exit(check.failed)
P
echo "PASS road-land"
