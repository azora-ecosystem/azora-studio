"""What the tests of the road tools read out of the scenes that Studio saved."""
import json

def scene_of(folder, step): return json.load(open(f"{folder}/{step}.azscene"))["entities"]

class Net:
    def __init__(self, entities):
        parts = [one["components"] for one in entities]
        self.nodes = {one["RoadNode"]["key"]: one["Transform"]["translation"] for one in parts if "RoadNode" in one}
        self.streets = {one["RoadSegment"]["key"]: one for one in parts if "RoadSegment" in one}
        self.set = {one["RoadNode"]["key"]: one["RoadIntersection"] for one in parts if "RoadIntersection" in one}
        self.rings = {one["RoadNode"]["key"]: one["Roundabout"] for one in parts if "Roundabout" in one}

    def types(self): return sorted(one["RoadSegment"]["type"].split("/")[-1] for one in self.streets.values())

    def at(self, x, z):
        near = [key for key, p in self.nodes.items() if abs(p[0] - x) < 1.5 and abs(p[2] - z) < 1.5]
        return near[0] if len(near) == 1 else None

    def arms(self, key): return sum((one["RoadSegment"]["start"] == key) + (one["RoadSegment"]["end"] == key)
                                    for one in self.streets.values())

    def between(self, a, b):
        for one in self.streets.values():
            if {one["RoadSegment"]["start"], one["RoadSegment"]["end"]} == {a, b}: return one

    def tightest(self, street):
        """The least radius of the middle of [street], seen from above."""
        one = street["RoadSegment"]
        a, d = (self.nodes[one[end]] for end in ("start", "end"))
        b, c = ([p + h for p, h in zip(end, one[handle])] for end, handle in ((a, "startHandle"), (d, "endHandle")))
        least = float("inf")
        for i in range(201):
            t, s = i / 200, 1 - i / 200
            way = [3 * (s * s * (b[k] - a[k]) + 2 * s * t * (c[k] - b[k]) + t * t * (d[k] - c[k])) for k in (0, 2)]
            turn = [6 * (s * (c[k] - 2 * b[k] + a[k]) + t * (d[k] - 2 * c[k] + b[k])) for k in (0, 2)]
            across = abs(way[0] * turn[1] - way[1] * turn[0])
            if across > 1e-9: least = min(least, (way[0] ** 2 + way[1] ** 2) ** 1.5 / across)
        return least

    def arm(self, node, x, z):
        """What the street from [node] to the one at x z is called in the settings of [node]."""
        street = self.between(node, self.at(x, z))["RoadSegment"]
        return street["key"] + ("/start" if street["start"] == node else "/end")

    def settings(self, node):
        """What somebody set at [node], and nothing where nobody did."""
        text = self.set.get(node, {}).get("settings", "")
        return json.loads(text) if text else {}

    def whole(self): return all(one["RoadSegment"][end] in self.nodes for one in self.streets.values()
                                for end in ("start", "end"))

def check(what, holds):
    print(("ok   " if holds else "FAIL ") + what)
    check.failed |= not holds
check.failed = False

def same(a, b): return (a.nodes == b.nodes and a.streets == b.streets and a.set == b.set and a.rings == b.rings)

def said(folder, step):
    """What Studio told whoever sat before it in STEP, in its order."""
    return [line[6:].strip() for line in open(f"{folder}/{step}.log") if line.startswith("says: ")]
