#!/usr/bin/env python3
"""Build a crowd LOD and a looping applause palette from Azora's third-person Sam."""
from math import cos, sin, pi, sqrt
from pathlib import Path
import struct
import shutil

ROOT = Path(__file__).resolve().parents[1]
SAM = ROOT.parents[1] / 'azora-engine/templates/third-person/Characters/Sam'
OUT = ROOT / 'resources/project-browser/templates/3d-racing/Characters'
OUT.mkdir(exist_ok=True)


def sub(a, b):
    return tuple(x-y for x, y in zip(a, b))


def dot(a, b):
    return sum(x*y for x, y in zip(a, b))


def cross(a, b):
    x, y, z = a
    u, v, w = b
    return y*w-z*v, z*u-x*w, x*v-y*u


def unit(p):
    d = sqrt(dot(p, p))
    return tuple(x/d for x in p) if d > 1e-8 else (0, 1, 0)


def move(a, b, p):
    # Rotate the bind vector onto the target direction without scaling a bone.
    axis = cross(a, b)
    twice = cross(axis, cross(axis, p))
    return tuple(x+y+z/(1+dot(a, b)) for x, y, z in zip(p, cross(axis, p), twice))


def bone(start, end, pivot, target):
    a, b = unit(sub(end, start)), unit(sub(target, pivot))
    rotation = [move(a, b, v) for v in [(1,0,0), (0,1,0), (0,0,1)]]
    offset = sub(pivot, move(a, b, start))
    matrix = [value for col in rotation for value in (*col, 0)] + [*offset, 1]
    return matrix, tuple(x+y for x, y in zip(offset, move(a, b, end)))


def applause(t):
    identity = [int(i % 5 == 0) for i in range(16)]
    palette = [identity]
    spread = (1-cos(t))*.5
    for side in (-1, 1):
        shoulder = (side*.18, 1.444, .015)
        elbow = (side*.363, 1.20, .04)
        wrist = (side*.486, 1.072, .203)
        tips = (side*.54, .994, .369)
        upper, joint = bone(shoulder, elbow, shoulder,
                            (side*(.28+.106*spread), 1.435+.06*sin(t), .29))
        forearm, hand = bone(elbow, wrist, joint, (side*(.079+.258*spread), 1.637, .435))
        palm, _ = bone(wrist, tips, hand, (side*(.014+.33*spread), 1.806, .484))
        palette.extend((upper, forearm, palm))
    return palette


def simplify():
    raw = (SAM / 'body.azskin').read_bytes()
    magic, count, size, _, _ = struct.unpack_from('<4s4i', raw)
    assert magic == b'AZS1'
    clusters, values, mapping = {}, [], []
    for i in range(count):
        v = struct.unpack_from('<16f', raw, 20+i*64)
        # Cluster near-coincident vertices, keeping atlas seams and bone weights.
        key = tuple(round(v[j]*k) for j, k in zip((0,1,2,6,7), (33,33,33,28,28)))
        if key not in clusters:
            clusters[key] = len(values)
            values.append([0.0]*15+[0])
        idx = clusters[key]
        mapping.append(idx)
        row = values[idx]
        for j in range(8):
            row[j] += v[j]
        for j in range(4):
            joint = int(v[j+8])
            target = 0
            if joint in (10,30):
                target = 4 if joint == 10 else 1
            if joint in (28,49,11,31):
                target = 5 if joint in (11,28) else 2
            if 12 <= joint <= 27 or 32 <= joint <= 48:
                target = 6 if joint < 28 else 3
            row[target+8] += v[12+j]
        row[15] += 1
    data = bytearray()
    for row in values:
        point = [v/row[15] for v in row[:8]]
        point[3:6] = unit(point[3:6])
        joints = sorted(range(7), key=lambda k: -row[8+k])[:4]
        total = sum(row[8+j] for j in joints)
        data.extend(struct.pack('<16f', *point, *joints, *(row[8+j]/total for j in joints)))
    faces = struct.iter_unpack('<3I', raw[20+64*count:20+64*count+4*size])
    used = set()
    for tri in faces:
        face = tuple(mapping[i] for i in tri)
        if len(set(face)) == 3 and face not in used:
            used.add(face)
            data.extend(struct.pack('<3I', *face))
    data.extend(bytes(-len(data) % 16))
    for f in range(24):
        for matrix in applause(2*pi*f/24):
            data.extend(struct.pack('<16f', *matrix))
    header = struct.pack('<4s4i', b'AZS1', len(values), 3*len(used), 7, 24)
    (OUT / 'applause.azskin').write_bytes(header + data)
    shutil.copyfile(SAM / 'atlas.png', OUT / 'sam.png')
    print(f'Crowd LOD: {len(values)} vertices and {len(used)} triangles')


if __name__ == '__main__':
    simplify()
