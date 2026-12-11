#!/usr/bin/env python3
"""Bake the racing starter's AZM1 meshes and AZC1 barriers with the Python standard library."""
from math import ceil, cos, dist, floor, hypot, pi, sin, sqrt
from pathlib import Path
import json
import struct

ROOT = Path(__file__).resolve().parents[1] / "resources/project-browser/templates/3d-racing"
OUT = ROOT / "Geometry"


def sub(a, b):
    return tuple(x - y for x, y in zip(a, b))


def unit(v):
    size = hypot(*v)
    return tuple(x / size for x in v)


def cross(a, b):
    x, y, z = a
    u, v, w = b
    return y*w - z*v, z*u - x*w, x*v - y*u


class Mesh:
    def __init__(self):
        self.data = bytearray()
        self.radius = 0

    def triangle(self, a, b, c):
        normal = cross(sub(b, a), sub(c, a))
        if hypot(*normal) < 1e-8:
            return
        normal = unit(normal)
        for point in (a, b, c):
            self.radius = max(self.radius, hypot(*point))
            self.data.extend(struct.pack("<6f", *point, *normal))

    def quad(self, a, b, c, d):
        self.triangle(a, b, c)
        self.triangle(c, d, a)

    def save(self, name):
        (OUT / (name + ".azmesh")).write_bytes(struct.pack("<4sf", b"AZM1", self.radius) + self.data)


def coupe():
    # Sections around the two suspension mounts. Cut arches into the sill,
    # leaving room for the tyre to move at full lock and under compression.
    body, cabin, glass = Mesh(), Mesh(), Mesh()
    axles = (-1.32, 1.28)
    stations = [-2.01, -1.99, -1.94, -1.87, -1.035, .973, 1.87, 1.94, 1.99, 2.01]
    # Extra cross sections along the doors support local side impacts.
    stations.extend(i*.133 for i in range(-5, 6))
    for axle in axles:
        stations.extend(axle + .49 * sin(i*pi/16) for i in range(-8, 9))
    rings = []
    for z in sorted(stations):
        bevel = max(0, abs(z) - 1.87)
        inset = .14 - sqrt(max(0, .14**2 - bevel**2))
        w, top = .956 - inset, .286 - inset
        base = -.408 + inset + .144 * max(0, min(1, (z-1.6)/.2))
        gap = min(abs(z - axle) for axle in axles)
        arch = -.304 + sqrt(max(0, .49**2 - gap**2)) if gap <= .49001 else base
        side = [(w-.085, base), (w-.028, base+.028), (w, base+.085)]
        if gap <= .49001:
            side = [(.56, base), (.56, arch), (w, arch)]
        side += [(w, top-.083), (w-.012, top-.04), (w-.04, top-.012), (w-.083, top)]
        # Continuous samples across the hood and trunk. Duplicates at
        # triangle seams must share exactly the same rest position.
        side[3:3] = [(w, side[2][1]+(side[3][1]-side[2][1])*j/4) for j in range(1, 4)]
        edge = side[-1][0]
        top_line = [(edge*(1-j/8), top) for j in range(1, 16)]
        bottom_line = [(side[0][0]*(j/8-1), base) for j in range(1, 16)]
        section = side + top_line + [(-x, y) for x, y in reversed(side)] + bottom_line
        rings.append([(x, y, z) for x, y in section])
    for a, b in zip(rings, rings[1:]):
        for i in range(len(a)):
            # Leave a real cabin opening inside the glazing. Keep the
            # perimeter under the pillars to support the rigid sill.
            if 11 <= i <= 24 and a[i][2] >= -1.035 and b[i][2] <= .973:
                continue
            body.quad(a[i-1], a[i], b[i], b[i-1])
    # A single triangle fan across a bumper cannot hold a localized dent.
    for ring in (rings[0][::-1], rings[-1]):
        inner = [(0, 0, ring[0][2])] * len(ring)
        for k in range(1, 6):
            outer = [(x*k/5, y*k/5, z) for x, y, z in ring]
            for i in range(len(ring)):
                body.quad(inner[i-1], outer[i-1], outer[i], inner[i])
            inner = outer

    # The glass occupies the centre of each face. The pillars share its
    # edges so that no two surfaces ever fight for the same depth.
    def corners(w, y, front, rear):
        return [(-w, y, front), (-w, y, rear), (w, y, rear), (w, y, front)]

    def mix(a, b, t):
        return tuple(v + (u-v)*t for v, u in zip(a, b))

    lower = corners(.816, .286, -1.075, 1.012)
    upper = corners(.676, .825, -.631, .631)
    for i in range(4):
        a, b, c, d = lower[i-1], lower[i], upper[i], upper[i-1]
        left, right = mix(a, d, .044), mix(b, c, .044)
        top_left, top_right = mix(a, d, .962), mix(b, c, .962)
        cabin.quad(a, b, right, left)
        cabin.quad(top_left, top_right, c, d)
        for lo, hi, part in [(0, .051, cabin), (.051, .949, glass), (.949, 1, cabin)]:
            part.quad(mix(left, right, lo), mix(left, right, hi),
                      mix(top_left, top_right, hi), mix(top_left, top_right, lo))
    for w, y, depth in [(.661, .857, .615), (.629, .873, .583)]:
        rim = corners(w, y, -depth, depth)
        for i in range(4):
            cabin.quad(upper[i-1], upper[i], rim[i], rim[i-1])
        upper = rim
    cabin.quad(*upper)
    body.save("blue-coupe")
    cabin.save("blue-coupe-roof")
    glass.save("blue-coupe-windows")


def steering():
    rim, spokes = Mesh(), Mesh()
    # Rim in the wheel's XY plane, with a round, closed tube section.
    def torus(a, b):
        r = .181 + .017*cos(b)
        return r*cos(a), r*sin(a), .017*sin(b)
    for i in range(48):
        a,b = i*pi/24, (i+1)*pi/24
        for j in range(10):
            c,d = j*pi/5, (j+1)*pi/5
            rim.quad(torus(a,c),torus(b,c),torus(b,d),torus(a,d))
        def hub(t, r, z):
            return r*cos(t),r*sin(t),z
        rim.triangle((0,0,.033), hub(a,.058,.033),hub(b,.058,.033))
        rim.quad(hub(a,.065,-.025),hub(b,.065,-.025),hub(b,.058,.033),hub(a,.058,.033))
    for angle in (-pi*.5, -.11, pi+.11):
        def tip(x,y,z):
            return x*cos(angle)-y*sin(angle), x*sin(angle)+y*cos(angle), z
        corners = [(0,-.041),(.18,-.013),(.18,.013),(0,.041)]
        for i in range(4):
            a,b = corners[i-1],corners[i]
            spokes.quad(tip(*a,-.012),tip(*b,-.012),tip(*b,.008),tip(*a,.008))
        spokes.quad(*(tip(x,y,.008) for x,y in corners))
    rim.save('steering')
    spokes.save('spokes')


def wheels():
    # Both faces have a closed hub. Local Y is the axle, as in Vehicle.
    tire, alloy = Mesh(), Mesh()
    profile = [(.311, -.48), (.365, -.522), (.455, -.485), (.492, -.38),
               (.5, -.28), (.5, .28), (.492, .38), (.455, .485), (.365, .522), (.311, .48)]
    for i in range(32):
        a, b = i*pi/16, (i+1)*pi/16

        def point(r, y, angle):
            return (r*cos(angle), y, r*sin(angle))

        for (r, y), (s, z) in zip(profile, profile[1:]):
            tire.quad(point(r, y, a), point(s, z, a), point(s, z, b), point(r, y, b))
        for side in (-1, 1):
            u, v = (a, b) if side > 0 else (b, a)
            hub = [(.322, .488), (.29, .522), (.26, .518), (.237, .46),
                   (.124, .455), (.088, .515), (0, .515)]
            for (r, y), (s, z) in zip(hub, hub[1:]):
                alloy.quad(point(r, y*side, u), point(s, z*side, u),
                           point(s, z*side, v), point(r, y*side, v))
    tire.save("tire")
    alloy.save("hub")


def road(entities, name):
    """Sample the scene's centred spline as in engine.roads.roadPolyline."""
    parent = next(i for i, e in enumerate(entities) if e["components"]["Name"]["value"] == name)
    style = entities[parent]["components"]["SplineRoad"]
    points = [e["components"] for e in entities if e["parent"] == parent and "RoadPoint" in e["components"]]
    knots = [p["Transform"]["translation"] for p in sorted(points, key=lambda p: p["RoadPoint"]["order"])]
    closed = style.get("closed", False)
    if closed:
        knots.append(knots[0])
    line = []
    for i, (b, c) in enumerate(zip(knots, knots[1:])):
        a, d = knots[max(i-1, 0)], knots[min(i+2, len(knots)-1)]
        if closed:
            a = knots[i-1] if i else knots[-2]
            d = knots[i+2] if i+2 < len(knots) else knots[1]
        length = dist(b[::2], c[::2])
        start = length / (length + dist(a[::2], b[::2]))
        end = length / (length + dist(c[::2], d[::2]))
        steps = ceil(length / style["sampleSpacing"])
        for j in range(steps):
            t = j / steps
            p = []
            for axis in range(3):
                u, v = (c[axis]-a[axis])*start, (d[axis]-b[axis])*end
                if axis == 1:
                    limit = (c[1]-b[1])*1.5
                    u, v = [max(min(0, limit), min(max(0, limit), m)) for m in (u, v)]
                p.append(b[axis] + (c[axis]-b[axis])*t*t*(3-2*t) + t*(1-t)*((1-t)*u - t*v))
            line.append(p)
    line.append(knots[-1])
    sections = []
    for i, (x, y, z) in enumerate(line):
        prev = line[i-1] if i else line[-2 if closed else 0]
        after = line[i+1] if i+1 < len(line) else line[1 if closed else -1]
        dx, dz = unit(sub(after[::2], prev[::2]))
        sections.append((x, y, z, -dz, dx))
    return sections, style["laneWidth"] * style["forwardLanes"] / 2 + style["shoulder"]


def offset(section, lateral, height):
    x, y, z, rx, rz = section
    return (x + lateral*rx, y + height, z + lateral*rz)


def extrusion(mesh, sections, left, right, low, high, bevel=.035):
    profile = [(left, low), (left, high-bevel), (left+bevel, high),
               (right-bevel, high), (right, high-bevel), (right, low)]
    rings = [[offset(s, x, y) for x, y in profile] for s in sections]
    for a, b in zip(rings, rings[1:]):
        for i in range(len(a)):
            mesh.quad(a[i-1], a[i], b[i], b[i-1])
    if sections[0] == sections[-1]:
        return
    for i in range(2, len(profile)):
        mesh.triangle(rings[0][0], rings[0][i], rings[0][i-1])
        mesh.triangle(rings[-1][0], rings[-1][i-1], rings[-1][i])


def collision(segments):
    # Vertical wall triangles are queried as segments by sweepSceneCollision.
    step = 6
    points = [p for pair in segments for p in pair]
    x, z = (floor(min(p[i] for p in points)) for i in (0, 2))
    nx, nz = (1 + floor((max(p[i] for p in points)-o)/step) for i, o in [(0, x), (2, z)])
    buckets = [[] for _ in range(nx*nz)]
    data = bytearray()
    for i, (a, b) in enumerate(segments):
        u, v = a[0], a[2]
        s, t = b[0], b[2]
        for col in range(floor((min(u, s)-x)/step), floor((max(u, s)-x)/step)+1):
            for row in range(floor((min(v, t)-z)/step), floor((max(v, t)-z)/step)+1):
                buckets[row*nx+col].append(i)
        # A rail above the underpass must only stop cars on its own level.
        low, high = min(a[1], b[1]) - .7, max(a[1], b[1]) + 1.13
        data.extend(struct.pack("<10f", u, low, v, s, low, t, u, high, v, 1))
    starts, indices = [0], []
    for bucket in buckets:
        indices.extend(bucket)
        starts.append(len(indices))
    heights = [p[1] for p in points]
    header = struct.pack("<4sHHii5f", b"AZC1", nx, nz, len(segments), len(indices),
                         x, z, step, min(heights)-.7, max(heights)+1.13)
    table = struct.pack(f"<{len(starts)+len(indices)}i", *starts, *indices)
    (OUT / "barriers.azcol").write_bytes(header + table + data)


def circuit():
    entities = json.loads((ROOT / "scene.azscene").read_text())["entities"]
    line, edge = road(entities, "Race Course")
    walls, caps, retaining, band, deck = (Mesh() for _ in range(5))
    facing = Mesh()
    segments = []
    # Cut the physical AND visible rails at each closed exit. Short returns
    # run to the feet of the arrow panels, leaving the full road mouth open.
    closures, junctions, returns = [], [], []
    for entity in entities:
        c = entity["components"]
        if "RoadJunction" in c:
            junctions.append(c["Transform"]["translation"][::2])
        if c["Name"]["value"].startswith("Route closure "):
            pose = c["Transform"]
            x, _, z = pose["translation"]
            angle = pose["rotation"][1]*pi/180
            ends = [(x+cos(angle)*d, .12, z-sin(angle)*d) for d in (-5.64, 5.64)]
            closures.append(((x, z), ends))
            segments.append(tuple(ends))

    def barrier(run, sign):
        rail = [offset(s, sign*(edge-.13), 0) for s in run]
        segments.extend(zip(rail, rail[1:]))
        left, right = sorted((sign*(edge-.06), sign*(edge+.51)))
        # Breakable facing over the permanent load-bearing rail. Give the
        # cells a staggered seam so a dent breaks into irregular prisms.
        x = sign*(edge-.085)
        rings = []
        for i, (a, b) in enumerate(zip(run, run[1:])):
            # Subdivide along the existing planar face to keep debris small.
            split = .43 if i % 2 else .57
            for t, seam in [(0, .48), (split, .36 if i % 2 else .57)]:
                rings.append([tuple(u+(v-u)*t for u, v in zip(offset(a, x, h), offset(b, x, h)))
                              for h in (-.03, seam, .96)])
        rings.append([offset(run[-1], x, h) for h in (-.03, .48, .96)])
        for i, (a, b) in enumerate(zip(rings, rings[1:])):
            for j in range(2):
                points = [a[j], b[j], b[j+1], a[j+1]]
                if (i+j) % 2:
                    points = points[1:] + points[:1]
                facing.quad(*(points if sign < 0 else points[::-1]))
        inside, outside = sorted((sign*(edge+.01), sign*(edge+.51)))
        extrusion(walls, run, inside, outside, -1, .95)
        extrusion(caps, run, left-.045, right+.045, .95, 1.07)

    for sign in (-1, 1):
        gap = None
        start = 0
        for i, section in enumerate(line):
            point = offset(section, sign*(edge-.13), 0)
            opening = next((ends for center, ends in closures if dist(point[::2], center) < 8.15), None)
            if opening and not gap:
                barrier(line[start:i+1], sign)
                gap = opening
                returns.append((point, min(gap, key=lambda p: dist(point, p))))
            if gap and not opening:
                start = i-1
                last = offset(line[start], sign*(edge-.13), 0)
                returns.append((last, min(gap, key=lambda p: dist(last, p))))
                gap = None
        barrier(line[start:], sign)
    # Match the collision returns with raised concrete kerbs.
    segments.extend(returns)
    assert len(returns) == len(closures)*2, "each exit needs two returns"
    for a, b in returns:
        dx,dz = unit(sub(b[::2],a[::2]))
        run = [(*p,-dz,dx) for p in (a,b)]
        extrusion(walls, run, -.2, .2, -.4, .58)
        extrusion(caps, run, -.23, .23, .58, .69)
    assert line[0] == line[-1], "the race course must be closed"
    elevated = [i for i, s in enumerate(line) if s[1] > line[0][1] + .001]
    def supports(line, spacing):
        distance = spacing
        for a,b in zip(line,line[1:]):
            distance += dist(a[:3],b[:3])
            if distance < spacing or b[1] < 2.1:
                continue
            distance = 0
            x, y, z, rx, rz = b
            pair = [(x+rz*k, y, z-rx*k, rx, rz) for k in (-.88,.88)]
            for side in (-1, 1):
                extrusion(deck,pair,side*2.85-.84,side*2.85+.84,-y-.6,-1.03)
    if elevated:
        supports(line,15)
        extrusion(deck, line[elevated[0]-1:elevated[-1]+2], -edge-.46, edge+.46, -1.65, -.04)
    # A second tier wraps the infield. The high wall stops at the ramp.
    opening = line[:next(i for i, s in enumerate(line) if s[0] > 6 and s[2] < -12)]
    inside = line[:next(i for i, s in enumerate(line) if s[0] > 21 and s[2] < -12)]
    crest = [(x, y+.072*max(0, -z), z, rx, rz) for x, y, z, rx, rz in opening]
    extrusion(retaining, crest, -edge-1.6, -edge-.55, -3, 4.93)
    extrusion(band, crest, -edge-1.6, -edge-.55, 4.93, 5.83)
    extrusion(caps, crest, -edge-1.66, -edge-.49, 5.83, 5.98)
    extrusion(retaining, inside, edge+1.53, edge+2.25, -1, 2.03)
    extrusion(caps, inside, edge+1.48, edge+2.30, 2.03, 2.14)
    for entity in entities:
        name = entity["components"]["Name"]["value"]
        if name.startswith("Side road - ") or name == "Flyover":
            spur, width = road(entities, name)
            if name == "Flyover":
                supports(spur,6.25)
                extrusion(deck, spur, -width, width, -1.92, -.035)
            start = 0
            for i, point in enumerate(spur):
                mouth = any(dist(point[:3:2], center) < 10.1 for center in junctions)
                if mouth or i == len(spur)-1:
                    if i-start > 1:
                        for side in (-1, 1):
                            inner, outer = sorted((side*(width-.09), side*(width+.24)))
                            extrusion(walls, spur[start:i+1], inner, outer, -.9, .56)
                            extrusion(caps, spur[start:i+1], inner-.03, outer+.03, .56, .65)
                    start = i+1
    for mesh, name in [(facing, "barrier-facing"), (walls, "curved-outside-wall"), (caps, "outside-wall-coping"),
                       (retaining, "retaining-wall"), (band, "wall-band"), (deck, "viaduct")]:
        mesh.save(name)
    collision(segments)


if __name__ == "__main__":
    coupe()
    wheels()
    steering()
    circuit()
