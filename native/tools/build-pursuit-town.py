#!/usr/bin/env python3
"""Lay out the pursuit starter's town and write its scene, with the Python standard library."""
from pathlib import Path
import json
import random

ROOT = Path(__file__).resolve().parents[1] / "resources/project-browser/templates/3d-pursuit"

INNER, OUTER = 80, 240      # the streets, in metres from the middle of the town
CORNER = 35                 # how far before a corner of the outer street it begins to turn
KERB = 4.3                  # half of the width of a street
ROAD, JUNCTION, GROUND = .07, .03, -.03
WALLS = [(.79, .66, .52), (.70, .46, .37), (.82, .78, .70), (.55, .60, .64), (.74, .57, .41), (.62, .64, .57)]

entities = []


def number(value):
    return round(value, 3) + 0      # no minus zero


def add(name, at=(0, 0, 0), turn=(0, 0, 0), scale=(1, 1, 1), parent=-1, **components):
    """Adds an entity and answers its number, for its children."""
    pose = {key: [number(v) for v in values] for key, values in
            (("translation", at), ("rotation", turn), ("scale", scale))}
    entities.append({"parent": parent, "components": {"Name": {"value": name}, "Transform": pose, **components}})
    return len(entities) - 1


def paint(color, roughness=.65, **more):
    return {"color": [*color, 1], "roughness": roughness, **more}


def solid(name, at, size, color, turn=0, asset=None, roughness=.85):
    """A box that stands on the ground at [at] and stops whatever runs into it."""
    look = {"FusionMaterial": {"asset": asset}} if asset else {}
    add(name, (at[0], GROUND + size[1]/2, at[1]), (0, turn, 0), size, Mesh3d={"shape": "Cube"},
        StandardMaterial=paint(color, roughness), Collision={"shape": "Box"}, **look)


def slab(name, at, size, color):
    """A patch of ground that is only looked at."""
    add(name, (at[0], GROUND - .03, at[1]), scale=(size[0], .1, size[1]), Mesh3d={"shape": "Cube"},
        StandardMaterial=paint(color, .95))


def street(name, points, closed=False):
    asphalt = {"asset": "Materials/town-asphalt.az"}
    road = add(name, SplineRoad={"closed": closed, "shoulder": .8, "laneWidth": 3.5, "crossfall": 0,
                                 "friction": 1.15, "sampleSpacing": 2, "yellowCenterline": False},
               FusionMaterial=asphalt)
    for i, (x, z) in enumerate(points):
        add(f"Road Point {i+1}", (x, ROAD, z), parent=road, RoadPoint={"order": i})


def junction(x, z, kind, turn=0):
    add("Crossroads" if kind else "T junction", (x, JUNCTION, z), (0, turn, 0),
        RoadJunction={"kind": kind, "radius": 12, "carriageway": 8, "crosswalks": True, "trafficLights": kind == 1},
        FusionMaterial={"asset": "Materials/town-asphalt.az"})


def streets():
    near, far = INNER, OUTER - CORNER
    side = [(-OUTER, -far), (-OUTER, -near), (-OUTER, near), (-OUTER, far)]
    ring = []
    for _ in range(4):
        ring += side
        side = [(z, -x) for x, z in side]       # the next side, a quarter turn on
    street("Ring Road", ring, closed=True)
    for at, down, across in ((-INNER, "West Street", "North Street"), (INNER, "East Street", "South Street")):
        run = (-OUTER, -INNER, INNER, OUTER)
        street(down, [(at, z) for z in run])
        street(across, [(x, at) for x in run])
        for other in (-INNER, INNER):
            junction(at, other, 1)
        for edge in (-OUTER, OUTER):
            junction(at, edge, 0)
            junction(edge, at, 0)


def houses(rng):
    """Nine blocks. Between the houses there are lanes wide enough for a car, and yards that no street sees into."""
    kinds = ["yard", "halls", "yard", "towers", "park", "halls", "yard", "towers", "yard"]
    for i, kind in enumerate(kinds):
        x, z = (i % 3 - 1)*2*INNER, (i//3 - 1)*2*INNER
        if kind == "park":
            park(rng, x, z)
            continue
        slab("Pavement", (x, z), (2*INNER - 2*KERB,)*2, (.43, .43, .44))
        if kind == "yard":
            for k in range(9):
                if k == 4:
                    slab("Yard", (x, z), (34, 34), (.24, .33, .17))
                    continue
                size = (rng.choice((33, 35, 37)), rng.randint(3, 8)*3.4, rng.choice((33, 35, 37)))
                house(rng, (x + (k % 3 - 1)*47, z + (k//3 - 1)*47), size)
        elif kind == "halls":
            for k in range(4):
                size = (rng.choice((104, 112, 118)), rng.randint(2, 4)*3.4, 21)
                house(rng, (x + rng.choice((-6, 0, 6)), z + (k - 1.5)*35), size)
        else:
            for k in range(4):
                size = (rng.randint(38, 44), rng.randint(11, 19)*3.4, rng.randint(38, 44))
                house(rng, (x + (k % 2 - .5)*76, z + (k//2 - .5)*76), size)


def house(rng, at, size, name="House"):
    solid(name, at, size, rng.choice(WALLS), asset="Materials/town-facade.az")


def park(rng, x, z):
    slab("Lawn", (x, z), (2*INNER - 2*KERB,)*2, (.21, .34, .15))
    slab("Path", (x, z), (6, 148), (.58, .54, .46))
    slab("Path", (x, z), (148, 6), (.58, .54, .46))
    solid("Monument", (x, z), (5, 11, 5), (.66, .64, .60), turn=45)
    for i in range(34):
        while True:
            at = rng.uniform(-66, 66), rng.uniform(-66, 66)
            if min(abs(at[0]), abs(at[1])) > 8:
                break
        tree(rng, x + at[0], z + at[1])


def tree(rng, x, z):
    tall = rng.uniform(5.5, 8.5)
    solid("Tree", (x, z), (.5, tall*.6, .5), (.30, .21, .14))
    crown = tall*rng.uniform(.62, .78)
    green = rng.choice(((.17, .33, .11), (.22, .37, .13), (.14, .29, .13)))
    add("Crown", (x, GROUND + tall*.75, z), scale=(crown, tall*.72, crown), Mesh3d={"shape": "Sphere"},
        StandardMaterial=paint(green, .95))


def outskirts(rng):
    """Houses along the outer side of the ring road, the station among them, and a wall around it all."""
    away = OUTER + 27
    for side in range(4):
        for k in range(-3, 4):
            if side == 0 and abs(k) < 2:
                continue        # the station
            at, size = (k*62, away), (49, rng.randint(2, 6)*3.4, 28)
            for _ in range(side):
                at, size = (at[1], -at[0]), (size[2], size[1], size[0])
            house(rng, at, size)
        # A corner of the town, where the ring road turns.
        x, z = ((-1, -1), (1, -1), (1, 1), (-1, 1))[side]
        house(rng, (x*away, z*away), (30, rng.randint(6, 10)*3.4, 30))
    station()
    reach = 318
    for side in range(4):
        across = side % 2
        at = ((-1, 1)[side // 2]*reach, 0) if across else (0, (-1, 1)[side // 2]*reach)
        solid("Town wall", at, (1.2, 4, 2*reach) if across else (2*reach, 4, 1.2), (.52, .51, .50))


def station():
    slab("Station yard", (0, 262), (150, 34), (.35, .36, .38))
    solid("Station", (0, 291), (84, 11, 16), (.72, .75, .80), asset="Materials/town-facade.az")
    add("Station stripe", (0, 11.2, 291), scale=(85, 1, 17), Mesh3d={"shape": "Cube"},
        StandardMaterial=paint((.05, .16, .55), .4))


WHEELS = [(-.82, -1.32), (.82, -1.32), (-.82, 1.28), (.82, 1.28)]


def car(name, at, turn, color, roof=None, **components):
    """A car of the town. [turn] is where it faces, in degrees: 0 for north, 90 for west."""
    each = add(name, (at[0], ROAD, at[1]), (0, turn, 0), DrivenVehicle={},
               VehicleSetup={"sport": True, "powerScale": .84, "gripScale": .96, "brakeScale": .97,
                             "dampingScale": 1.08, "antiRollScale": 1.04},
               VehicleHandling={"pedalTime": .18, "steeringReduction": .22, "cornerThrottleCut": .68,
                                "rollLimit": .72, "restitution": .16, "wallFriction": .16, "handbrakeSlip": .65,
                                "gripRecovery": .54}, **components)
    body = add(name + " body", (0, .671, 0), parent=each,
               VehicleBody={"tire": "Geometry/tire.azmesh", "rim": "Geometry/hub.azmesh"})

    def part(label, mesh, tint, asset, **more):
        add(label, parent=body, Mesh3d={"shape": "Cube"}, StandardMaterial=paint(tint),
            FusionMaterial={"asset": asset}, MeshGeometry={"name": f"Geometry/{mesh}.azmesh"}, **more)

    part("Bodywork", "coupe", color, "Materials/town-paint.az",
         CrumpleZone3D={"thresholdJoules": 8500, "radius": 1.36, "maxDent": .39, "folding": .42,
                        "fixedHalfLength": 1.09, "fixedAbove": .28})
    part("Roof and pillars", "coupe-roof", roof or color, "Materials/town-paint.az")
    part("Smoked glass", "coupe-windows", (.135, .238, .398), "Materials/town-glass.az")
    if "Chaser" in components:
        for x, label, tint in ((-.3, "Red lamp", (.95, .06, .05)), (.3, "Blue lamp", (.06, .22, 1))):
            add(label, (x, .955, 0), scale=(.5, .13, .24), parent=body, Mesh3d={"shape": "Cube"},
                StandardMaterial=paint(tint, .3))
    wheels = add("Preview wheels", parent=body)
    for x, z in WHEELS:
        tire = add("Tire", (x, -.311, z), (0, 0, 90), (.72, .26, .72), wheels, Mesh3d={"shape": "Cube"},
                   StandardMaterial=paint((.038, .039, .043)), MeshGeometry={"name": "Geometry/tire.azmesh"})
        add("Alloy", parent=tire, Mesh3d={"shape": "Cube"}, StandardMaterial=paint((.13, .16, .2)),
            FusionMaterial={"asset": "Materials/vehicle-alloy.az"}, MeshGeometry={"name": "Geometry/hub.azmesh"})


def driver(pace, aggressiveness, **more):
    return {"RouteFollower": {"cutsCorners": False}, "DriverSkill": {"pace": pace, "aggressiveness": aggressiveness},
            "KeepDistance": {}, "Overtaking": {}, "Recovery": {}, **more}


def cars():
    lane = 1.75
    car("Player car", (INNER + lane, 40), 0, (.93, .30, .035), Quarry={})
    police = {"Chaser": {}, "Lookout": {"range": 160}, "Tailing": {}, "Blocking": {}, "Boxing": {}, "Ramming": {}}
    navy, white = (.035, .06, .13), (.90, .92, .94)
    for i, (at, turn) in enumerate([((-INNER + lane, 150), 0), ((-150, -INNER + lane), -90),
                                    ((OUTER - lane, -20), 180)]):
        car(f"Patrol {i+1}", at, turn, navy, white, **driver(.9, .7), **police, LaneFollower={"seed": i + 1})
    for i in range(6):
        car(f"Reserve {i+1}", (-25 + 10*i, 262), 0, navy, white, **driver(.92, .8), **police,
            OnCall={"distance": 130})
    for i, (at, turn, color) in enumerate([
            ((40, -INNER - lane), 90, (.80, .80, .78)), ((INNER - lane, -150), 180, (.11, .33, .20)),
            ((-40, INNER + lane), -90, (.42, .44, .47)), ((-OUTER + lane, 30), 0, (.75, .62, .16))]):
        car(f"Driver {i+1}", at, turn, color, **driver(.42, .1, LaneFollower={"seed": i + 20}))


def rules():
    add("Chase", Chase={"escapeTime": 15, "truce": 6, "heatPerSecond": 1, "heatPerHit": 6, "cooling": 2.5})
    levels = [dict(heat=0, chasers=2),
              dict(heat=25, chasers=4, blocking=1),
              dict(heat=60, chasers=5, blocking=1, boxing=2, roadblocks=24, barrier=2, opening=3.6),
              dict(heat=110, chasers=7, blocking=1, boxing=3, ramming=1, roadblocks=18, barrier=2, opening=3.2,
                   strips=True),
              dict(heat=180, chasers=9, blocking=2, boxing=3, ramming=2, roadblocks=13, barrier=3, strips=True)]
    for i, level in enumerate(levels):
        add(f"Level {i+1}", ChaseLevel={"number": i + 1, **level})


def main():
    rng = random.Random(23)
    add("Camera", (INNER + 9, 4.4, 57), (-9, 28, 0), Camera3d={"fov": 46, "near": .07, "far": 1600})
    add("Evening sun", turn=(-34, 57, 0),
        Light3d={"kind": "Directional", "color": [1, .93, .84, 1], "intensity": 1.3, "shadows": True},
        AetherSky={"hour": 17.4, "day": 12, "month": 6, "year": 2026, "latitude": 44, "longitude": 27, "timeZone": 2,
                   "sunIntensity": 2.1, "moonIntensity": .18, "exposure": .95, "groundAlbedo": .25, "dayMoon": False},
        AetherClouds={"coverage": .3, "cloudType": .8, "baseAltitude": 1500, "thickness": 1300, "density": .6,
                      "detail": .8, "quality": 1, "shadowStrength": .3},
        ExponentialHeightFog={"density": .0011, "heightFalloff": .014, "startDistance": 90, "maxOpacity": .4,
                              "color": [.71, .73, .80, 1]})
    add("Gravity", Gravity={"acceleration": [0, -9.81, 0]})
    add("Ground", (0, GROUND, 0), HeightfieldTerrain={"image": "Terrain/ground.pgm", "width": 1000, "length": 1000,
                                                    "elevation": 1, "gradeRoads": False},
        LandscapeCollision={"friction": .75}, StandardMaterial=paint((.36, .37, .35), .98))
    rules()
    cars()
    streets()
    houses(rng)
    outskirts(rng)
    lines = ",\n".join("    " + json.dumps(entity) for entity in entities)
    (ROOT / "scene.azscene").write_text('{"format":"azora-scene","version":2,"entities":[\n' + lines + "\n]}\n")
    print(f"{len(entities)} entities")


main()
