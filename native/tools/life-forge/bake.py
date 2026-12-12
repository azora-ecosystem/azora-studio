"""Bake the redistributable Life Forge portrait from MakeHuman CC0 source data.

Run with Python 3 and NumPy. See README.md for inputs and the AZP1 layout.
"""
import argparse
import struct
from pathlib import Path
import numpy as np

args = argparse.ArgumentParser()
args.add_argument('source', type=Path)
args.add_argument('output', type=Path)
options = args.parse_args()
root = options.source
rng = np.random.default_rng(42)
channels = ['eye-left-closure', 'eye-right-closure', 'eyebrows-left-up',
            'eyebrows-right-up', 'mouth-corner-puller', 'mouth-open', 'mouth-pursing']
lines = (root/'base.obj').read_text().splitlines()
xyz = np.array([[float(a) for a in line.split()[1:]] for line in lines if line.startswith('v ')])
tex = np.array([[float(a) for a in line.split()[1:3]] for line in lines if line.startswith('vt ')])
groups = {}
for line in lines:
    if line.startswith('g '):
        group = groups[line[2:]] = []
    if line.startswith('f '):
        group.append([[int(a)-1 for a in x.split('/')] for x in line.split()[1:]])


def delta(name):
    offsets = np.zeros_like(xyz)
    rows = np.loadtxt(root/(name+'.target'), ndmin=2)
    offsets[rows[:, 0].astype(int)] = rows[:, 1:]
    return offsets


def unit(a):
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-10)


def gauss(x, y):
    return np.exp(-x*x-y*y)


def refine(v, faces, smooth=True):
    """Catmull-Clark subdivision. The same linear map carries every blend shape."""
    ends = np.stack([faces, np.roll(faces, -1, 1)], axis=2)
    edges, ids, count = np.unique(np.sort(ends.reshape(-1, 2)), axis=0,
                                  return_inverse=True, return_counts=True)
    ids = ids.reshape(faces.shape)
    centers = v[faces].mean(axis=1)
    mid = v[edges].mean(axis=1)
    points = mid.copy()
    if smooth:
        s = np.zeros_like(mid)
        for k in range(4):
            np.add.at(s, ids[:, k], centers)
        inner = count == 2
        points[inner] = .5*mid[inner]+.25*s[inner]
        totals = np.zeros_like(v)
        deg = np.bincount(faces.ravel(), minlength=len(v))[:, None]
        for k in range(4):
            np.add.at(totals, faces[:, k], centers+2*mid[ids[:, k]])
        v = v.copy()
        ok = deg[:, 0] >= 3
        v[ok] += (totals[ok]/deg[ok]-3*v[ok])/deg[ok]
    new = np.stack([faces, len(v)+ids, np.broadcast_to(
        (len(v)+len(edges)+np.arange(len(faces)))[:, None], faces.shape),
        len(v)+np.roll(ids, 1, 1)], axis=2)
    return np.vstack([v, points, centers]), new.reshape(-1, 4)


def normals(v, f):
    result = np.zeros_like(v)
    n = np.cross(v[f[:, 2]]-v[f[:, 0]], v[f[:, 3]]-v[f[:, 1]])
    for i in range(4):
        np.add.at(result, f[:, i], n)
    return unit(result)


def occlusion(v, n, f):
    """Bake soft self-shadowing on the skin, before hair and eyeballs."""
    taps = np.zeros(len(v))
    total = taps.copy()
    samples = np.vstack([v, v[f].mean(axis=1), ((v[f]+v[np.roll(f, 1, axis=1)])*.5).reshape(-1, 3)])
    for i in range(80):
        a = i*2.39996323
        y = (i+.5)/40-1
        d = np.array([np.sqrt(1-y*y)*np.cos(a), y, np.sqrt(1-y*y)*np.sin(a)])
        right = unit(np.cross(d, [0, 1, 0]))
        x, y, z = (samples @ np.stack([right, np.cross(right, d), d]).T).T
        indices = ((x+240)/3).astype(int)*180+((y+240)/3).astype(int)
        depth = np.full(180*180, -1e5)
        np.maximum.at(depth, indices, z)
        weight = np.maximum(0, n @ d)
        taps += ((depth[indices]-z)[:len(v)] > 4)*weight
        total += weight
    value = 1-taps/np.maximum(total, 1e-5)
    for _ in range(3):
        data = np.zeros(len(v))
        np.add.at(data, f, value[f].mean(1)[:, None])
        value = data / np.maximum(1, np.bincount(f.ravel(), minlength=len(v)))
    return value


# Convert to millimetres, relative to the head joint. Include only the
# head and neck. The eyeballs below replace the original eye helpers.
xyz += .72*delta("caucasian-female-young")+.28*delta('asian-female-young')
xyz = (xyz-[0, 6.49, .45])*106
offsets = np.stack([delta(name)*106 for name in channels], axis=1)
faces = np.array(groups['body'])
use = (xyz[faces[:, :, 0], 1].mean(1) > -149) & (tex[faces[:, :, 1], 0].mean(1) > .20)
faces = faces[use]
raw, shape = refine(np.column_stack([xyz, offsets.reshape(len(xyz), -1)]), faces[:, :, 0])
uv, uvshape = refine(tex, faces[:, :, 1], False)
v = raw[:, :3]
n = normals(v, shape)
live, dense = np.unique(shape, return_inverse=True)
ao = np.ones(len(v))
ao[live] = occlusion(v[live], n[live], dense.reshape(-1, 4))
pairs, order = np.unique(np.stack([shape.ravel(), uvshape.ravel()], axis=1), axis=0, return_inverse=True)
p = pairs[:, 0]
# Remap the two UV tiles to the packed portrait atlas.
st = uv[pairs[:, 1]].copy()
st[:, 0] = (st[:, 0]-np.where(st[:, 0] < .6, .25, .625))/.375
st[:, 1] = 1-st[:, 1]
deltas = raw[:, 3:].reshape(len(v), len(channels), 3)
dn = np.stack([normals(v+deltas[:, i], shape)-n for i in range(len(channels))], axis=1)
verts, triangles, blends = [], [], []


def emit(pos, normal, uv, material, props, tris, move=None, turn=None, hair_axis=None):
    """AZP1 is rigid in head space. Three material parameters ride with each vertex."""
    block = np.zeros((len(pos), 16), dtype='<f4')
    block[:, :3] = pos*.001
    block[:, 3:6] = normal
    block[:, 6:8] = uv
    block[:, 8] = material
    block[:, 9:12] = props
    if material == 3:
        # The strand tangent drives two independent specular lobes.
        block[:, 12:15] = np.repeat(hair_axis.reshape(-1, 3), 2, axis=0)
        block[:, 15] = 120
    elif material == 1:
        block[:, 12:16] = [2.60, 2.32, .58, .24]
    elif material == 0:
        block[:, 12:16] = masks
    triangles.append(np.asarray(tris).reshape(-1, 3)+sum(len(b) for b in verts))
    verts.append(block)
    if move is not None:
        morph = np.zeros((len(pos), len(channels), 2, 4), dtype='<f4')
        morph[:, :, 0, :3] = move*.001
        if turn is not None:
            morph[:, :, 1, :3] = turn
        blends.append(morph)


def triangulate(quads):
    return quads[:, [0, 1, 2, 2, 3, 0]].reshape(-1, 3)


x, y, z = v[p].T
lips = gauss(x/23, (y+59)/8)*(z > 87)
def smooth(a, b, x):
    u = np.clip((x-a)/(b-a), 0, 1)
    return u*u*(3-2*u)


# Face map data belongs to this particular topology, not the runtime shader.
blush = gauss((abs(x)-39)/24, (y+23)/17)*smooth(42, 85, z)
brow_u = np.clip((abs(x)-12)/44, 0, 1)
brow_y = 16.9+5*np.sin(brow_u*2.98)-brow_u**4*4
brow = (1-smooth(.6, 4.7, abs(y-brow_y)))*smooth(10, 18, abs(x))*(1-smooth(48, 57, abs(x)))*smooth(46, 64, z)
scalp = np.clip(smooth(58, 76, y)+smooth(66, 84, -z), 0, 1)
hair_shadow = smooth(20, 66, -x)*smooth(28, 82, z)
mouth = (st[:, 1] > .89) & (z > 20)
masks = np.c_[blush, brow, scalp, hair_shadow]
emit(v[p], n[p], st, 0, np.c_[ao[p], lips, mouth],
     triangulate(order.reshape(-1, 4)), deltas[p], dn[p])


def strips(curve, width, facing, material, seed, shade, move=None):
    tangent = unit(np.gradient(curve, axis=1))
    across = unit(np.cross(tangent, facing))
    normal = unit(np.cross(across, tangent))
    # Width tapers per segment. The two sides have opposite winding.
    pos = curve[:, :, None, :]+across[:, :, None, :]*width[:, :, None, None]*np.array([-.5, .5])[None, None, :, None]
    count, samples = curve.shape[:2]
    grid = np.arange(count*samples*2).reshape(count, samples, 2)
    q = np.concatenate([grid[:, :-1], grid[:, 1:, ::-1]], axis=2).reshape(-1, 4)
    t = np.linspace(0, 1, samples)
    props = np.broadcast_to(np.stack(np.broadcast_arrays(t, seed[:, None], shade[:, None]), axis=2)[:, :, None, :], pos.shape)
    data = np.broadcast_to(np.array([[0, 0], [1, 0]]), pos.shape[:-1]+(2,))
    tris = triangulate(q)
    emit(pos.reshape(-1, 3), np.repeat(normal.reshape(-1, 3), 2, axis=0), data.reshape(-1, 2), material,
         props.reshape(-1, 3), np.vstack([tris, tris[:, ::-1]]),
         None if move is None else np.repeat(move, samples*2, axis=0), hair_axis=tangent)


# Tapered eyebrows glued to the skin triangles, with the same animated offsets.
for side in [-1, 1]:
    count = 570
    u = rng.uniform(0, 1, count)
    w = np.clip(rng.normal(0, 1, count),-1.6,1.65)
    h = np.clip(np.sin(u*np.pi)*2.1+1.15, .3, 3.2)
    cx = 12+u*42
    cy = 16+5*np.sin(u*np.pi*.95)-u**4*4+w*h*.49
    # Intersect the actual head, so hairs follow the slope of the brow.
    tris = triangulate(shape)
    tri = tris[np.all(v[tris, 2] > 45, axis=1) & np.all(v[tris, 1] > 6, axis=1) &
               np.all(v[tris, 1] < 37, axis=1) & np.all(v[tris, 0]*side > 0, axis=1)]
    a, b, c = v[tri].transpose(1, 0, 2)
    a, b, c = a[:, :2], b[:, :2], c[:, :2]
    inv = np.linalg.pinv(np.stack([b-a, c-a], axis=2))
    t = np.linspace(0, 1, 4)[None, :]
    xx = side*(cx[:, None]+t*(1.4+u*4.5)[:, None])
    yy = cy[:, None]+t*(1.8-u*3.1-w*.6)[:, None]+np.sin(t*np.pi)*.32
    poly = np.stack([xx, yy], axis=-1).reshape(-1, 2)
    bc = np.einsum('tij,ntj->nti', inv, poly[:, None, :]-a)
    bary = np.concatenate([1-bc.sum(-1, keepdims=True), bc], axis=-1)
    match = np.argmax(bary.min(-1), axis=-1)
    weights = bary[np.arange(len(match)), match]
    points = np.sum(v[tri[match]]*weights[:, :, None], axis=1).reshape(count, -1, 3)
    points[:, :, 2] += .22
    shift = np.sum(deltas[tri[match]]*weights[:, :, None, None], axis=1).reshape(count, -1, 7, 3)
    strips(points, rng.uniform(.15, .26, (count, 1))*(1-.98*t), [0, 0, 1], 2,
           rng.random(count), rng.uniform(.5, 1.35, count), shift.mean(1))

    for upper in [True, False]:
        group = groups['helper-'+('l' if side == 1 else 'r')+'-eyelashes-'+('2' if upper else '1')]
        ids = np.unique(np.array(group)[:, :, 0])
        ids = sorted(ids[:len(ids)//2], key=lambda i: abs(xyz[i, 0]))
        u = np.linspace(.035, .99, 98 if upper else 60)
        u += rng.uniform(-.004, .004, len(u))
        def interp(data):
            return np.stack([np.interp(u, np.linspace(0, 1, len(ids)), col) for col in data[ids].T], axis=1)
        root_pos = interp(xyz)
        shift = interp(offsets.reshape(len(xyz), -1)).reshape(-1, 7, 3)
        t = np.linspace(0, 1, 6)
        length = rng.uniform(3.8, 7.7, len(u))*(.48+.65*np.sin(u*2.3))*(1 if upper else .42)
        curve = root_pos[:, None, :]+np.stack([side*(u[:, None]-.25)*t,
                (.28*t+.49*t*t)[None, :]*np.full((len(u), 1), 1 if upper else -1),
                (t-.32*t*t)[None, :]*np.ones((len(u), 1))], 2)*length[:, None, None]
        curve[:, :, 1] += .7 if upper else -.3
        strips(curve, rng.uniform(.155, .31, (len(u), 1))*(1-.98*t), [0, 0, 1], 2,
               rng.random(len(u)), np.full(len(u), .47 if upper else 1.16), shift)

animated = sum(len(b) for b in verts)


def ellipsoid(center, size, material, detail, rings=32, columns=64):
    yaw, pitch = np.meshgrid(np.linspace(-np.pi, np.pi, columns+1), np.linspace(-np.pi/2, np.pi/2, rings+1))
    vec = np.stack([np.sin(yaw)*np.cos(pitch), np.sin(pitch), np.cos(yaw)*np.cos(pitch)], -1).reshape(-1, 3)
    q = np.arange(len(vec)).reshape(rings+1, columns+1)[:-1, :-1, None]+[0, 1, columns+2, columns+1]
    if material == 4:
        # Rounded incisal edges and a curved dental arch, behind the inner lip.
        vec = np.sign(vec)*abs(vec)**.26
    pos = center+size*vec
    if material == 4:
        pos[:, 2] -= .031*pos[:, 0]**2
    emit(pos, unit(vec/size), vec[:, :2], material, detail, triangulate(q.reshape(-1, 4)))


for sign in [-1, 1]:
    ellipsoid([30.15*sign, 2.1, 71.2], [16.4, 14.7, 13.4], 1, [sign, 0, 0])
# Tooth crowns are separate surfaces behind the lips.
for i in range(-3, 3):
    x = (i+.5)*7.0
    ellipsoid([x, -58.4+.001*x*x, 90.9], [3.53, 5.6, 2.2], 4, [0, 0, 0], 10, 12)


def cubic(a, b, c, d, t):
    return a*(1-t)**3+3*b*t*(1-t)**2+3*c*t*t*(1-t)+d*t**3


# Comb a family of tapered ribbons from a side part, back to the nape.
for side in [-1, 1]:
    count = 850
    u = np.linspace(0, 1, count)**1.39
    flyaway = rng.uniform(0, 1, count) < .24
    lift = 2.8+1.4*np.sin(u*56)+rng.uniform(0, 1.7, count)+flyaway*rng.normal(3.2, 1.6, count)
    z = 89-192*u
    rad = np.sqrt(np.maximum(.012, 1-((z-3)/102)**2))
    part = 26*(1-u) + rng.uniform(-3.1,3.1,count) + 2.8*np.sin(43*u)
    side_extent = side*rad*89
    height = rad*119+lift+4*np.exp(-u*16)
    ripple = np.sin(u*48)*1.3+rng.normal(0, .8, count)
    front = np.exp(-u*8)
    hem = -99+rng.normal(0, 1.15, count)+np.sin(u*5)*4-front*4+flyaway*rng.normal(1, 2.5, count)
    def row(x, y, z):
        return np.stack(np.broadcast_arrays(x, y, z), axis=1)[:, None, :]
    start = row(part, height+1, z)
    mid = row(side_extent+side*(5+lift+front*(-8 if side==-1 else 25)), 12+front, z+front*(13 if side==-1 else -48))
    end = row(side_extent+side*(front*16+lift-6), hem, z-front*(17 if side==-1 else 49))
    t = np.linspace(0, 1, 21)[None, :, None]
    top = cubic(start, row(part+side*rad*68, height+25-8*front, z+front*14),
                row(side_extent+side*(lift+front*5), height*.77-17*front, z+front*21), mid, t)
    bottom = cubic(mid, row(side_extent+side*(8+lift+front*(1 if side==-1 else 31)), -26, z-front*(9 if side==-1 else 76)),
                   row(side_extent+side*(lift+12+front*17), -82, z-front*(8 if side==-1 else 49)), end, t)
    paths = np.concatenate([top[:, :-1], bottom], axis=1)
    # Smooth the tangent through the shoulder of each arc.
    for _ in range(25):
        paths[:, 9:32] = .25*paths[:, 8:31]+.50*paths[:, 9:32]+.25*paths[:, 10:33]
    t = np.linspace(0, 1, paths.shape[1])[None, :]
    paths[:, :, 0] += ripple[:, None]*np.sin(t*7)+side*np.sin(u*19)[:, None]*3*t
    paths[:, :, 2] += ripple[:, None]*np.sin(t*4)+3*np.sin(u[:,None]*36)*np.sin(t*7)
    # Retain volume at the part, roll in toward the nape, then let a few fine
    # strands fall forward. Smooth strand groups preserve a coherent silhouette.
    phase = np.sin(u[:,None]*38)
    paths[:, :, 0] += 3*phase*np.sin(t*np.pi*1.6)**2
    paths[:, :, 0] += side*flyaway[:,None]*np.sin(t*5+u[:,None]*115)*3.2
    paths[:, :, 2] += side*flyaway[:,None]*np.sin(t*9+u[:,None]*132)*3.5
    width = np.where(flyaway, rng.uniform(.10, .29, count), rng.uniform(.65, 1.58, count))
    facing = unit((paths-[0, 0, 0])*[1, 1, .84])
    shade = rng.uniform(.83, 1.18, count)+.115*np.sin(47*u)+.1*np.sin(34*u)
    strips(paths, width[:, None]*(1-.98*t**11), facing, 3, rng.random(count), shade)
    # Wisps sweep over the outer temple and follow the cheek.
    front_paths = paths[:135:2].copy()
    a = rng.uniform(0, 1, (len(front_paths),1))
    fall = np.sin(t*np.pi)*a
    front_paths[:, :, 0] -= side*fall*(13 if side == -1 else 7)
    front_paths[:, :, 2] += fall*(9 if side == -1 else 6)
    front_paths[:, :, 1] -= np.sin(t*np.pi*1.3)*a*7
    strips(front_paths, (.13+.33*a)*(1-.99*t**6), unit(front_paths), 3,
           rng.random(len(a)), rng.uniform(.95,1.4,len(a)))

# The rear curtain connects the combs behind the ears. A few front
# wisps break up the hairline, with a different overshoot on each side.
for side in [-1, 1]:
    count = 108
    u = np.linspace(0, 1, count)
    a = side*u*1.1
    t = np.linspace(0, 1, 20)[None, :]
    envelope = .68+.32*np.sin(np.minimum(1.0, t*2.7)*np.pi/2)
    paths = np.stack([np.sin(a)[:, None]*(83+10*np.sin(t*np.pi))*envelope,
                      50-t*(147+rng.normal(0, 1.3, (count, 1))),
                      -(103+4*np.sin(t*np.pi))*np.cos(a)[:, None]*envelope], axis=2)
    strips(paths, np.ones((count, 1))*2.4*(1-.98*t**10), unit(paths*[1, 0, 1]), 3,
           rng.random(count), rng.uniform(.72, 1.17, count))

buffer = np.vstack(verts)
indices = np.vstack(triangles).astype('<u4').ravel()
assert np.isfinite(buffer).all() and np.isfinite(np.vstack(blends)).all()
assert indices.max() < len(buffer) and sum(len(b) for b in blends) == animated
with options.output.open('wb') as out:
    out.write(struct.pack('<4s5I', b'AZP1', len(buffer), len(indices), 1, 1, animated))
    buffer.tofile(out)
    indices.tofile(out)
    out.write(bytes((-indices.nbytes) % 16))
    np.eye(4, dtype='<f4').tofile(out)
    np.vstack(blends).tofile(out)
print(len(buffer), 'vertices,', len(indices)//3, 'triangles,', animated, 'animated vertices')
