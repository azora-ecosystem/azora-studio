#!/usr/bin/env bash
# Draws streets in the view, puts a map into the scene and saves it, and reads the file that the map is in: it has the
# streets and nodes of the scene as they are now, is written again only when they are others, and is there for every
# scene that has a map and for none that has not. Needs the window built first: tools/build-window.sh studio
set -euo pipefail
source "$(dirname "$0")/road-studio.sh"

# does STEP SCRIPT: does it, and keeps the project's maps as well as the scene.
does() {
    studio "$1" "$2"
    mkdir -p "$scratch/$1.maps"
    if [ -d "$project/Maps" ]; then cp -pR "$project/Maps/." "$scratch/$1.maps/"; fi
}

does drawn "$panel command roadPick street; wait 5; command roadDraw -90 40 90 40; wait 20;
    command roadDraw 0 -60 0 100; wait 40;"
does mapped "command addMap; wait 5;"
does opened ""
does more "$panel command roadPick street; wait 5; command roadDraw 60 -60 60 100; wait 40;"
does undone "$panel command roadPick street; wait 5; command roadDraw -60 -60 -60 100; wait 40; command editUndo; wait 30;"

PYTHONPATH="$ROOT/tests" python3 -B - "$scratch" <<'P'
import json, os, sys
folder = sys.argv[1]
from roadfiles import check

def sheet(step):
    path = f"{folder}/{step}.maps/scene.azon"
    return json.load(open(path)) if os.path.exists(path) else None

def written(step): return os.stat(f"{folder}/{step}.maps/scene.azon").st_mtime_ns
def streets(step): return [one for one in sheet(step)["lines"] if len(one["points"]) > 2]
def nodes(step): return [one for one in sheet(step)["lines"] if len(one["points"]) == 2]

check("a scene without a map has no file of one", sheet("drawn") is None)
check("a map is a file of the project", sheet("mapped") and sheet("mapped")["format"] == "azora-map")
scene = json.load(open(f"{folder}/mapped.azscene"))
maps = [one["components"]["WorldMap"] for one in scene["entities"] if "WorldMap" in one["components"]]
check("and the scene says which", len(maps) == 1 and maps[0]["sheet"] == "Maps/scene.azon")
check("a crossing is four streets", len(streets("mapped")) == 4)
ends = {tuple(round(v) for v in one["points"][:2]) for one in streets("mapped")} | \
       {tuple(round(v) for v in one["points"][-2:]) for one in streets("mapped")}
check("that are where they were drawn", ends == {(-90, 40), (90, 40), (0, -60), (0, 100), (0, 40)})
check("and end, or meet, in five places", len(nodes("mapped")) == 5)
check("what is as it was is not written again", written("opened") == written("mapped"))
check("another street is on the map", len(streets("more")) == 7 and written("more") != written("mapped"))
check("one that was undone is not", sheet("undone") == sheet("more") and written("undone") == written("more"))
sys.exit(check.failed)
P
echo "PASS maps"
