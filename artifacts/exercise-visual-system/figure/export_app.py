"""Export the figure and one exercise for the iOS app.
Blender -b figure.blend -P export_app.py -- <outdir> <exercise id> <exercise module> <cache.npz>

figure_mesh.bin      triangles, muscle groups per vertex, logo UV: shared by every exercise
<id>_figure.bin      this exercise: K shapes per vertex (int16 position, int8 normal), K weights per frame,
                     joints for the guide lines, bar position, phases. vertex(t) = sum of weight_k(t) * shape_k
Both files: LZFSE of  b'AFG1' | uint32 header length | JSON header | data. Axes: y up, front +z, left +x, metres."""
import bpy, sys, os, importlib, json, subprocess, struct, hashlib
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.dont_write_bytecode = True
import numpy as np
from mathutils.kdtree import KDTree
from parts import PARTS, part
av = sys.argv[sys.argv.index('--') + 1:]; out, ex, mod, caches = av[0], av[1], av[2], av[3:]
SQ = importlib.import_module(mod); import functools; SQ.frame = functools.lru_cache(None)(SQ.frame)      # each frame is asked for up to four times
FPS = 24; BODY, ENDS, CLOTH, TOL = 29000, 12000, 5500, 5.5e-3      # 1 vertex in 1000 may be 5.5 mm off; the median error is about .1 mm
yup = lambda a: np.stack([a[..., 0], a[..., 2], -a[..., 1]], -1)

Z = [np.load(c) for c in caches]; here = []
for o in ('Figure', 'Shorts'): v = np.empty(len(bpy.data.objects[o].data.vertices) * 3); bpy.data.objects[o].data.vertices.foreach_get('co', v); here.append(v.reshape(-1, 3))
if not all('rest' in z and np.array_equal(z['rest'], np.concatenate(here)) for z in Z): sys.exit('EXPORT stopped: the skin was worked out for another build of the body; run rebuild.py')


def save(name, head, parts):
    blob = b''
    for k, a in parts.items():
        blob += b'\0' * (-len(blob) % 16); head[k] = [len(blob), int(a.size)]; blob += a.tobytes()
    h = json.dumps(head, separators=(',', ':')).encode(); h += b' ' * (-(len(h) + 8) % 16); raw = b'AFG1' + struct.pack('<I', len(h)) + h + blob
    p = os.path.join(out, name); open(p + '.raw', 'wb').write(raw); subprocess.run(['compression_tool', '-encode', '-a', 'lzfse', '-i', p + '.raw', '-o', p], check=True); os.remove(p + '.raw'); print('EXPORT', name, len(raw) // 1024, 'KB ->', os.path.getsize(p) // 1024, 'KB')


def pick(name, target):
    """Fewer triangles: which original vertices to keep, and the new triangles."""
    o = bpy.data.objects[name]; n = len(o.data.vertices); a = np.empty(n * 3); o.data.vertices.foreach_get('co', a); P = a.reshape(-1, 3)
    c = o.copy(); c.data = o.data.copy(); c.modifiers.clear(); c.parent = None; bpy.context.scene.collection.objects.link(c); ends = (np.abs(P[:, 0]) > .5) | (P[:, 2] > 1.55) | (P[:, 2] < .06)
    steps = [(np.ones(n, bool), target, n)]
    if name == 'Figure': mid = n - ends.sum() + ENDS; steps = [(ends, mid, n), (~ends, target, mid)]      # hands, feet and head have their own budget, so fine fingers never cost the trunk
    for k_, (who, to, of) in enumerate(steps):
        g = c.vertex_groups.new(name=f'g{k_}'); g.add(np.nonzero(who)[0].tolist(), 1, 'REPLACE'); m = c.modifiers.new('d', 'DECIMATE'); m.ratio = to / of; m.use_collapse_triangulate = True; m.vertex_group = g.name; m.vertex_group_factor = 1000
    e = c.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh(); q = np.empty(len(e.vertices) * 3); e.vertices.foreach_get('co', q); T = np.array([t.vertices[:] for t in e.polygons])
    k = KDTree(n); [k.insert(p, i) for i, p in enumerate(P)]; k.balance(); ix = np.array([k.find(p)[1] for p in q.reshape(-1, 3)]); T = ix[T]; T = T[(T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])]; u, inv = np.unique(T, return_inverse=True); print('EXPORT', name, 'ends', int(ends[u].sum()), 'rest', int((~ends)[u].sum()))
    if name == 'Figure' and (~ends)[u].sum() < 14000: sys.exit('EXPORT stopped: too few points left on the trunk and limbs')
    F = []
    for f in o.data.polygons:                      # quads as they are, larger faces as a fan
        v = f.vertices[:]; F += [(v[0], v[i], v[i + 1], v[min(i + 2, len(v) - 1)]) for i in range(1, max(len(v) - 1, 2), 2) if i + 1 < len(v)]
    F = np.array(F); return o, u, inv.reshape(-1, 3), F


def normals(X, F):
    n = np.cross(X[F[:, 2]] - X[F[:, 0]], X[F[:, 3]] - X[F[:, 1]]); N = np.zeros_like(X)
    for i in range(4): np.add.at(N, F[:, i], n)
    return N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-12)


def curve(x, Y, q):
    """Smooth curve through unevenly spaced keys, flat at both ends."""
    q = np.clip(q, x[0], x[-1]); i = np.clip(np.searchsorted(x, q, 'right') - 1, 0, len(x) - 2); d = np.zeros_like(Y); d[1:-1] = (Y[2:] - Y[:-2]) / (x[2:] - x[:-2])[:, None]
    h = (x[i + 1] - x[i])[:, None]; t = ((q - x[i])[:, None]) / h; return (2 * t ** 3 - 3 * t ** 2 + 1) * Y[i] + (t ** 3 - 2 * t ** 2 + t) * h * d[i] + (3 * t ** 2 - 2 * t ** 3) * Y[i + 1] + (t ** 3 - t ** 2) * h * d[i + 1]


def gentle(Y, seconds=.06):
    """The loop seen through a short window of time: no joint, hand or bar changes speed from one frame to the next. Skin, joints and bar go through
    the same window, so what a hand holds stays in the hand and a planted foot stays planted."""
    r = int(np.ceil(4 * seconds * FPS)); k = np.exp(-.5 * (np.arange(-r, r + 1) / FPS / seconds) ** 2); k /= k.sum()
    return sum(w_ * np.roll(Y, j, 0) for w_, j in zip(k, range(-r, r + 1)))


def soft(o, v):
    """The edge of a lit muscle drawn as one clean line: the labels step from point to point, which shows as teeth when zoomed in."""
    E = np.empty(len(o.data.edges) * 2, int); o.data.edges.foreach_get('vertices', E); a, b = E.reshape(-1, 2).T; n = len(v); d = np.bincount(E, minlength=n); v = v.astype(float); top = v.max()
    for _ in range(18): v = .5 * v + .5 * (np.bincount(a, v[b], n) + np.bincount(b, v[a], n)) / d
    return v * top / max(v.max(), 1e-6)


body, cloth = pick('Figure', BODY), pick('Shorts', CLOTH); nb = len(body[1]); n = nb + len(cloth[1])
groups = [a.name[4:] for a in body[0].data.attributes if a.name.startswith('lit_')]; lit = np.zeros((len(groups), n), np.uint8); uv = np.full((n, 2), -1, np.float32)
for o, u, lo in ((body[0], body[1], 0), (cloth[0], cloth[1], nb)):
    for i, g in enumerate(groups):
        if 'lit_' + g in o.data.attributes: v = np.empty(len(o.data.vertices), np.float32); o.data.attributes['lit_' + g].data.foreach_get('value', v); v = soft(o, v); lit[i, lo:lo + len(u)] = np.clip(v[u] * 255, 0, 255)
rest_ = np.concatenate([here[0][body[1]], here[1][cloth[1]]]); lit = np.vstack([lit] + [np.clip(part(g, rest_, lit[groups.index(w)].astype(float)), 0, 255).astype(np.uint8)[None] for g, w in PARTS.items()]); groups += list(PARTS)
v = np.empty(len(cloth[0].data.vertices) * 3, np.float32); cloth[0].data.attributes['logo'].data.foreach_get('vector', v); uv[nb:] = v.reshape(-1, 3)[cloth[1], :2]
tri = np.concatenate([body[2], cloth[2] + nb]).astype(np.uint16); key = hashlib.sha256(tri.tobytes()).hexdigest()[:16]
save('figure_mesh.bin', dict(schema=1, vertices=n, body_vertices=nb, body_indices=int(body[2].size), indices=int(tri.size), groups=groups, mesh=key), dict(triangles=tri, lit=lit, logo_uv=uv))

fr = np.concatenate([z['frames'] for z in Z]); od = np.argsort(fr); fr = fr[od].astype(float); X = [np.concatenate([z[k] for z in Z])[od].astype(float) for k in ('body', 'shorts')]
pos = np.concatenate([yup(X[0][:, body[1]]), yup(X[1][:, cloth[1]])], 1); nor = np.stack([np.concatenate([yup(normals(X[0][i], body[3]))[body[1]], yup(normals(X[1][i], cloth[3]))[cloth[1]]]) for i in range(len(fr))])
if not getattr(SQ, 'RETURNS', False): pos[-1], nor[-1] = pos[0], nor[0]                                                            # the loop closes
A = np.concatenate([pos.reshape(len(fr), -1), nor.reshape(len(fr), -1) * .06], 1); mean = A.mean(0); U, s, Vt = np.linalg.svd(A - mean, full_matrices=False)
for K in range(2, len(s) + 1):
    e = (U[:, :K] * s[:K]) @ Vt[:K] + mean - A; err = np.linalg.norm(e[:, :n * 3].reshape(len(fr), -1, 3), axis=-1)
    if np.percentile(err, 99.9) < getattr(SQ, 'TOL', TOL): break
W = np.concatenate([np.ones((len(fr), 1)), U[:, :K] * s[:K]], 1); B_ = np.concatenate([mean[None], Vt[:K]]); m = np.abs(W).max(0); W, B_ = W / m, B_ * m[:, None]
bp, bn = B_[:, :n * 3], B_[:, n * 3:] / .06; sp, sn = np.abs(bp).max(1), np.abs(bn).max(1)
phases, f = SQ.timeline(FPS)
KINDS = {'top', 'down', 'bottom', 'up', 'ready', 'open', 'pull', 'push', 'squeeze', 'close', 'together'}      # FigurePack.Phase.Kind in the app: with any other name it cannot read the file and falls back to the old viewer
assert {p[0] for p in phases} <= KINDS, f'{ex}: phase names unknown to the app: {sorted({p[0] for p in phases} - KINDS)}'
N = len(f); w = gentle(curve(fr, W, f)).astype(np.float32)
J = []                                             # joints and bar at the poses the skin was worked out for, then along the same curve: read frame by frame they ran ahead of the hands
for q in fr: i = int(q); a, b = (SQ.frame(j) for j in (i, i + 1)); t = q - i; r, H = SQ.rest, SQ.J; g = lambda M: [SQ.pt(M[b_], p) for b_, p in (('pelvis', H['hip']), ('thigh', H['knee']), ('calf', H['ankle']), ('ball', r['ball'][1]), ('spine_01', r['spine_01'][0]), ('spine_03', r['spine_03'][0]), ('neck_01', r['neck_01'][0]), ('clavicle', H['shoulder']), ('upperarm', H['elbow']), ('lowerarm', H['wrist']))]; J.append((np.array(g(a[0]) + [a[1]])) * (1 - t) + np.array(g(b[0]) + [b[1]]) * t)
names = ['hip', 'knee', 'ankle', 'toe', 'low', 'mid', 'neck', 'shoulder', 'elbow', 'wrist', 'bar']
if hasattr(SQ, 'grip'):                            # a band: 'bar' is its exit on the thumb side of the left fist, 'tail' the other side
    names.append('tail'); T_ = lambda i: np.array(SQ.grip(i)[2]); J = [np.concatenate([x, [T_(int(q)) * (1 - q % 1) + T_(int(q) + 1) * (q % 1)]]) for x, q in zip(J, fr)]
if hasattr(SQ, 'marks'):                           # a pair of dumbbells: two points .1 m from the middle of the left handle, towards the thumb and out of the palm
    names += ['bar_axis', 'bar_palm']; T_ = lambda i: np.array([SQ.marks(i)[0] + .1 * v for v in SQ.marks(i)[1:]]); J = [np.concatenate([x, T_(int(q)) * (1 - q % 1) + T_(int(q) + 1) * (q % 1)]) for x, q in zip(J, fr)]
J = np.array(J)
if not getattr(SQ, 'RETURNS', False): J[-1] = J[0]
J = yup(gentle(curve(fr, J.reshape(len(fr), -1), f)).reshape(N, -1, 3)).astype(np.float32)
nq = np.zeros((K + 1, n, 4), np.int8); nq[..., :3] = np.round(bn.reshape(K + 1, n, 3) / sn[:, None, None] * 127)
save(ex + '_figure.bin', dict(schema=1, exercise=ex, mesh=key, vertices=n, shapes=K + 1, fps=FPS, frames=N, joints=names, phases=phases, position_scale=(sp / 32767).tolist(), normal_scale=(sn / 127).tolist()),
     dict(positions=np.round(bp / sp[:, None] * 32767).astype(np.int16), normals=nq, weights=w, joint_track=J))
print('EXPORT shapes', K + 1, 'vertices', n, 'error mm p99.9 %.2f max %.2f' % (np.percentile(err, 99.9) * 1000, err.max() * 1000))
