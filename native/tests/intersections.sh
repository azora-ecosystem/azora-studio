#!/usr/bin/env bash
# Changes intersections with Studio's own tools, as a person would, and reads the files after it: selecting one on its
# pavement, the words of its bar, its corners and streets one by one, slip lanes, turn lanes, the median, roundabouts,
# which lane leads where; what happens to all that when a street is split, moved, drawn or taken away; each time saved
# and opened again. The network and its streets are the matter of roads.sh.
# Needs the window built first: tools/build-window.sh studio
set -euo pipefail
source "$(dirname "$0")/road-studio.sh"

studio crossing "$panel command roadPick avenue; wait 5; command roadDraw -140 0 140 0; wait 20;
    command roadPick street; command roadDraw 0 -120 0 120; wait 40; click $(at 3 3); wait 20;"
pick="$panel click $(at 3 3); wait 20;"
# While the pointer is on the bar that stays where it is, and goes to its own place only then.
aside="move $(at -60 60); wait 5;"

words() {
    studio slips "$pick click $(bar "Slip lanes" crossing); wait 30; $aside"
    studio slipsGone "$pick click $(bar "Slip lanes" slips); wait 30;"
    from crossing
    studio corners "$pick click $(bar "+" crossing); wait 20; click $(bar "+" crossing); wait 20;
        click $(bar "+" crossing); wait 20; command editUndo; wait 20; $aside"
    studio automatic "$pick click $(bar "Automatic" corners); wait 30;"
    from crossing
    studio toggled "$pick click $(bar "Turn lanes" crossing); wait 20; click $(bar "Curbs out" crossing); wait 20;"
    from crossing
    studio through "$pick click $(bar "Median through" crossing); wait 30;"
    from crossing
    studio bare "$pick click $(bar "Markings" crossing); wait 40; $aside"
    studio marked "$pick click $(bar "Markings" bare); wait 40; $aside"
}

# One corner and one street, and then the same intersection as a roundabout.
parts() {
    studio corner "$pick press $(at 6.7 9.6); wait 5; move $(at 8 11); wait 4; move $(at 10 13); wait 20; release;
        wait 30;"
    studio street "$pick command nodePart street 30 0; wait 5; command nodeSet waiting 2; command nodeSet length 40;
        command nodeSet taper 25; command editUndo; wait 30;"
    studio streetGone "$panel command roadRemove 80 0; wait 60;"
    studio forgotten "$pick command nodeForget; wait 40;"
    from street
    studio streetBack "$panel command roadRemove 80 0; wait 40; command editUndo; wait 40;"
    from street
    studio parted "$panel command roadSplit 70 0; wait 40;"
    from street
    studio squeezed "$panel command roadSplit 42 0; wait 40;"
    from street
    studio elsewhere "$panel command roadMove 0 0 6 8; wait 60;"
    from street
    studio round "$panel command roadMode Round; move $(at 3 3); wait 10; click $(at 3 3); wait 40; $done"
    studio roundNoMore "$panel command roadMode Round; move $(at 3 3); wait 10; click $(at 3 3); wait 40; $done"
}

# Roundabouts where there was no intersection or is no room, which lane leads where, and a world that is made.
others() {
    studio roundInStreet "$panel command roadSet ring 20; command roadSet ringLanes 1; command roadMode Round;
        move $(at -70 2); wait 10; click $(at -70 2); wait 40; $done"
    from crossing
    studio roundTight "$panel command roadDraw 24 -60 24 60; wait 40; command nodeRound 0 0 40; wait 40;"
    from crossing
    studio lanes "$pick click $(bar "Lanes…" crossing); wait 20;"
    studio connected "$pick command nodeLanes; wait 20; command laneConnect -14 9 3 -14; wait 40;"
    studio disconnected "$panel command roadSelect 0 0; wait 10; command laneDisconnect -14 9 3 -14; wait 40;"
    from crossing
    studio taken "$panel command roadSelect 0 0; wait 10; command laneDisconnect -14 9 -3 14; wait 40;"
    studio takenUndone "$panel command roadSelect 0 0; wait 10; command laneDisconnect -14 9 14 9; wait 40;
        command editUndo; wait 40;"
    studio freed "$panel command roadSelect 0 0; wait 10; command laneSelect -14 9; command laneAutomatic lane;
        wait 40;"
    from land
    studio recipe "wait 10; command entityAdd 0; wait 10; command componentAdd WorldRecipe; wait 20;"
}
together words parts others

PYTHONPATH="$ROOT/tests" python3 -B - "$scratch" <<'P'
import os, sys
from roadfiles import Net, check, said, same, scene_of

folder = sys.argv[1]
class Steps(dict):
    def __missing__(self, step):
        self[step] = Net(scene_of(folder, step))
        return self[step]
net = Steps()
def at(step, x=0, z=0): return net[step].settings(net[step].at(x, z))

plain = net["crossing"]
node = plain.at(0, 0)
east, west, north, south = (plain.arm(node, x, z) for x, z in [(140, 0), (-140, 0), (0, -120), (0, 120)])
check("streets that are drawn across each other meet, and nothing is set there",
      node is not None and plain.arms(node) == 4 and not plain.set and not plain.rings)

corners = at("slips").get("corners", [])
check("a word of the bar leads lanes round all four corners", len(corners) == 4
      and all(3 < one["slip"] < 8 for one in corners))
check("the same word takes them away again, and nothing is left of them", not net["slipsGone"].set)
check("+ makes the corners rounder by a metre each time, where it was, and each is one undo",
      net["corners"].set[node]["radius"] == 9 and at("corners") == {})
check("Automatic leaves all to the streets again", same(net["automatic"], plain))
arms = {one["arm"]: one for one in at("toggled")["arms"]}
check("without lanes to wait in, and with curbs that come forward", len(arms) == 4
      and all(one.get("builtOut") for one in arms.values()) and arms[east]["waiting"] == arms[west]["waiting"] == 0)
check("a median goes on through", at("through").get("closed") is True)
check("a word of the bar leaves it without paint, and paints it again", at("bare") == {"bare": True}
      and not net["marked"].set)

corner = at("corner")["corners"]
check("the mark of a corner drags that one alone", len(corner) == 1 and 12 < corner[0]["radius"] < 30
      and {corner[0]["from"], corner[0]["to"]} == {east, south} and net["corner"].set[node]["radius"] == -1)
kept = at("street")
check("a street has numbers of its own, and each is one undo", kept["corners"] == corner
      and kept["arms"] == [{"arm": east, "waiting": 2, "length": 40}])
check("what is set for a street outlasts it, and one is told", at("streetGone") == kept
      and net["streetGone"].arms(node) == 3 and any("kept" in one for one in said(folder, "streetGone")))
check("with the street back it is as it was", same(net["streetBack"], net["street"]))
check("Forget it clears that away, and only that", at("forgotten") == {})
parted = net["parted"]
names = {parted.arm(node, 70, 0), south}
check("a street that is split goes on having it", len(parted.streets) == 5
      and {at("parted")["corners"][0]["from"], at("parted")["corners"][0]["to"]} == names
      and at("parted")["arms"][0]["arm"] == parted.arm(node, 70, 0) and at("parted")["arms"][0]["waiting"] == 2)
check("one is told of what a split leaves no room for, and it is kept", at("squeezed")["arms"][0]["waiting"] == 2
      and any("room" in one for one in said(folder, "squeezed"))
      and not any("room" in one for one in said(folder, "parted")))
check("one that is moved keeps all of it", net["elsewhere"].at(0, 0) is None and at("elsewhere", 6, 8) == kept)

ring = net["round"]
check("a click makes a roundabout of it that keeps the settings", list(ring.rings) == [node]
      and ring.rings[node]["radius"] == -1 and at("round") == kept and ring.streets.keys() == plain.streets.keys())
check("the next takes it off, and they still hold", same(net["roundNoMore"], net["street"]))
made = net["roundInStreet"]
check("a click on a street puts one there, as large as was asked", len(made.streets) == 5
      and made.rings.get(made.at(-70, 0), {}).get("radius") == 20 and made.rings[made.at(-70, 0)]["lanes"] == 1)
check("there is none where it has no room, and one is told why", not net["roundTight"].rings
      and any("room" in one.lower() for one in said(folder, "roundTight")))

way = {"from": west, "fromLane": at("connected")["links"][0]["fromLane"], "to": north, "toLane": 0}
check("opening the lanes changes nothing", same(net["lanes"], plain))
check("a lane is led into one across the way", at("connected")["links"] == [way])
check("and no longer", not net["disconnected"].set)
taken = at("taken")["links"]
check("a way that the streets would have is taken from one lane", len(taken) == 1 and taken[0]["allowed"] is False
      and (taken[0]["from"], taken[0]["to"]) == (west, south))
check("that lane is left to the streets again", not net["freed"].set)
check("each is one undo", same(net["takenUndone"], net["taken"]))

recipes = [one["components"]["WorldRecipe"] for one in scene_of(folder, "recipe") if "WorldRecipe" in one["components"]]
check("a new world has streets of the network, with their types", len(recipes) == 1 and recipes[0]["network"] is True
      and all(os.path.exists(f"{folder}/of-others/Roads/{name}.azon")
              for name in ["main", "rural", "avenue", "street-parking", "street"]))
sys.exit(check.failed)
P
echo "PASS intersections"
