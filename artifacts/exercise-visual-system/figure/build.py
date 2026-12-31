"""Build the figure: mesh, shorts, skeleton, weights and lit-muscle masks -> figure.blend
Blender -b -P figure/build.py -- <out.blend> [grid]"""
import bpy, sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.dont_write_bytecode = True
import numpy as np, sculpt as K, openvdb as vdb
from mathutils import Vector as V
a = sys.argv[sys.argv.index('--') + 1:]; out, h = a[0], float(a[1]) if len(a) > 1 else .004
org, h, F = K.field(h); F = K.smooth(F, 2)
ax = [org[i] + np.arange(F.shape[i]) * h for i in range(3)]


def mesh(name, G):
    g = vdb.FloatGrid(.06); g.copyFromArray(G.astype(np.float32)); g.transform = vdb.createLinearTransform(h)
    P, Q = g.convertToQuads(0.0)[:2]; P = P + org
    me = bpy.data.meshes.new(name); me.from_pydata(P.tolist(), [], Q.tolist()); me.update()
    vol = sum(p.center.dot(p.normal) * p.area for p in me.polygons)
    if vol < 0: me.flip_normals()
    me.polygons.foreach_set('use_smooth', [True] * len(me.polygons))
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); return ob, P


bpy.ops.wm.read_factory_settings(use_empty=True)
body, P = mesh('Figure', F)
import bmesh
once = lambda x: list(dict.fromkeys(x))             # no repeats, order kept: a set would shuffle the points on every build and every app file would change


def detail(box, at, way, reach, fh=.0024, gap=.004):
    """Fingers and toes need a finer grid than the body: mesh that end again, without filling the
    gaps between the digits, and sew it on across the plane through `at` facing `way`."""
    lo, _, G = K.field(fh, box); full = K.skin(K.smooth(G, 3), fh); g = [lo[i] + np.arange(G.shape[i]) * fh for i in range(3)]
    X, Y, Z = np.meshgrid(*g, indexing='ij', sparse=True); t = np.clip(((X - at[0]) * way[0] + (Y - at[1]) * way[1] + (Z - at[2]) * way[2]) / reach, 0, 1); t = t * t * (3 - 2 * t)
    G = (full * (1 - t) + K.smooth(G, 1) * t).astype(np.float32); vg = vdb.FloatGrid(.06); vg.copyFromArray(G); vg.transform = vdb.createLinearTransform(fh); p, q = vg.convertToQuads(0.0)[:2]; p = p + lo
    for m in (1, -1):
        f_ = np.array([m, 1, 1]); a_, w_ = V(at * f_), V(np.array(way) * f_); me = body.data; bm = bmesh.new(); bm.from_mesh(me)
        near = [v for v in bm.verts if all(box[0][i] - .02 < (v.co[i] * f_[i]) < box[1][i] + .02 for i in range(3))]; near = set(near); fs = [x for x in bm.faces if all(v in near for v in x.verts)]
        geo = once(v for x in fs for v in x.verts) + once(e for x in fs for e in x.edges) + fs
        bmesh.ops.bisect_plane(bm, geom=geo, plane_co=a_, plane_no=w_, clear_outer=True); old = set(bm.verts)
        tmp = bpy.data.meshes.new('t'); Q = q if m == 1 else q[:, ::-1]; tmp.from_pydata((p * f_).tolist(), [], Q.tolist()); tmp.update()
        if (sum(x.center.dot(x.normal) * x.area for x in tmp.polygons) - sum(V(a_).dot(x.normal) * x.area for x in tmp.polygons)) < 0: tmp.flip_normals()
        bm.from_mesh(tmp); new = [v for v in bm.verts if v not in old]; mine = set(new); fs = [x for x in bm.faces if x.verts[0] in mine]
        bmesh.ops.bisect_plane(bm, geom=new + once(e for x in fs for e in x.edges) + fs, plane_co=a_ + w_ * gap, plane_no=w_, clear_inner=True)
        rim = [e for e in bm.edges if e.is_boundary]; rim = [e for e in rim if all(abs((v.co - a_).dot(w_)) < gap * 1.5 for v in e.verts)]
        bmesh.ops.bridge_loops(bm, edges=rim); bmesh.ops.remove_doubles(bm, verts=once(v for e in rim if e.is_valid for v in e.verts), dist=.0004)
        left = sum(e.is_boundary for e in bm.edges); bm.to_mesh(me); bm.free(); me.update(); me.polygons.foreach_set('use_smooth', [True] * len(me.polygons)); print('DETAIL', m, 'verts', len(me.vertices), 'open edges', left)


W_ = K.W; tip = W_ + K.d2 * .10
detail((tip - .125, tip + .125), W_ + K.d2 * .012, K.d2, .03)
detail((np.array([.09, -.225, -.012]), np.array([.235, -.055, .085])), np.array([.162, -.080, .03]), np.array([0, -1., 0]), .03)
P = np.empty(len(body.data.vertices) * 3); body.data.vertices.foreach_get('co', P); P = P.reshape(-1, 3)
# shorts: the body's own surface moved outwards, creases bridged, cut at the waist and mid-thigh
X, Y, Z = np.meshgrid(*ax, indexing='ij', sparse=True)
near = K.smooth(F, max(2, round(2 * (.016 / h) ** 2)))
cloth = np.minimum(F, near + .001) - .0065
waist = Z - (1.045 + .10 * (Y - .0) * .5)
leg = (.700 - .10 * (np.abs(X) - .12)) - Z
arms = np.abs(X) - .235
for cut in (waist, leg, arms): cloth = np.maximum(cloth, cut)
shorts, _ = mesh('Shorts', K.smooth(cloth, 1))
# skeleton
J = {k: V(v) for k, v in K.J.items()}; d, d2, o, f = V(K.d), V(K.d2), V(K.o), V(K.f); W = J['wrist']
B = [('pelvis', (0, .012, .96), (0, .006, 1.06), None), ('spine_01', (0, .006, 1.06), (0, .006, 1.19), 'pelvis'), ('spine_02', (0, .006, 1.19), (0, .014, 1.33), 'spine_01'),
     ('spine_03', (0, .014, 1.33), (0, .030, 1.50), 'spine_02'), ('neck_01', (0, .030, 1.50), (0, .010, 1.615), 'spine_03'), ('head', (0, .010, 1.615), (0, .010, 1.79), 'neck_01')]
for s, m in (('l', 1), ('r', -1)):
    q = lambda v: (v[0] * m, v[1], v[2])
    B += [(f'clavicle_{s}', q((.02, -.02, 1.470)), q(J['shoulder']), 'spine_03'), (f'upperarm_{s}', q(J['shoulder']), q(J['elbow']), f'clavicle_{s}'), (f'lowerarm_{s}', q(J['elbow']), q(W), f'upperarm_{s}'),
          (f'hand_{s}', q(W), q(W + d2 * .09), f'lowerarm_{s}'), (f'thigh_{s}', q(J['hip']), q(J['knee']), 'pelvis'), (f'calf_{s}', q(J['knee']), q(J['ankle']), f'thigh_{s}'),
          (f'foot_{s}', q(J['ankle']), q((.158, -.115, .022)), f'calf_{s}'), (f'ball_{s}', q((.158, -.115, .022)), q((.162, -.185, .016)), f'foot_{s}')]
    kn = [W + d2 * .090 + f * .029, W + d2 * .096 + f * .010, W + d2 * .092 - f * .010, W + d2 * .083 - f * .028]
    for n, c, sp, L in zip(('index', 'middle', 'ring', 'pinky'), kn, (.09, .03, -.04, -.12), (.088, .098, .091, .072)):
        u = V(d2 + f * sp).normalized(); p0 = c; par = f'hand_{s}'
        for i, (cv, r) in enumerate(((.16, .47), (.42, .30), (.68, .30))):
            p1 = p0 + V(u - o * cv).normalized() * L * r; B.append((f'{n}_0{i+1}_{s}', q(p0), q(p1), par)); par = f'{n}_0{i+1}_{s}'; p0 = p1
    t0 = W + d2 * .012 + f * .018 - o * .006; t1 = W + d2 * .058 + f * .040 - o * .008; u = V(d2 + f * .55 - o * .1).normalized(); t2 = t1 + u * .038; t3 = t2 + V(d2 + f * .18 - o * .15).normalized() * .038
    for i, (p0, p1) in enumerate(((t0, t1), (t1, t2), (t2, t3))): B.append((f'thumb_0{i+1}_{s}', q(p0), q(p1), f'hand_{s}' if i == 0 else f'thumb_0{i}_{s}'))
arm = bpy.data.armatures.new('Rig'); rig = bpy.data.objects.new('Rig', arm); bpy.context.scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig; rig.select_set(True); bpy.ops.object.mode_set(mode='EDIT')
for n, h0, t0, par in B:
    e = arm.edit_bones.new(n); e.head, e.tail = h0, t0; e.align_roll(V((0, -1, 0)) if not n.startswith(('foot', 'ball')) else V((0, 0, 1)))
    if par: e.parent = arm.edit_bones[par]
bpy.ops.object.mode_set(mode='OBJECT')
# weights: share by distance to each bone, only between bones that touch, then relaxed over the skin
import bmesh
names = [b[0] for b in B]; H0, T0 = np.array([list(b[1]) for b in B]), np.array([list(b[2]) for b in B])
side = np.array([0 if not n.endswith(('_l', '_r')) else (1 if n.endswith('_l') else -1) for n in names])
rad = np.array([.115 if n in ('pelvis', 'spine_01', 'spine_02', 'spine_03') else .06 if n in ('neck_01',) else .085 if n == 'head' else .05 if n[:4] in ('uppe', 'clav') else .075 if n[:5] == 'thigh' else .045 if n[:4] in ('calf', 'lowe') else .03 if n[:4] in ('foot', 'hand') else .02 if n[:4] == 'ball' else .009 for n in names])


def weights(P, E):
    D = np.empty((len(P), len(names)), np.float32)
    for i in range(len(names)):
        ab = T0[i] - H0[i]; t = np.clip(((P - H0[i]) @ ab) / (ab @ ab), 0, 1); D[:, i] = np.linalg.norm(P - H0[i] - t[:, None] * ab, axis=1) / rad[i]
        if side[i]: D[P[:, 0] * side[i] < -.004, i] = 99
    near = D.argmin(1); w = np.zeros_like(D); w[np.arange(len(P)), near] = 1
    deg = np.bincount(E.ravel(), minlength=len(P)).astype(np.float32)[:, None]
    n = round((.030 / h) ** 2 * 1.6)
    fine = np.isin(near, [i for i, x in enumerate(names) if x[:3] in ('ind', 'mid', 'rin', 'pin', 'thu', 'bal')])
    for it in range(n):
        acc = np.zeros_like(w)
        for c in range(w.shape[1]): acc[:, c] = np.bincount(E[:, 0], w[E[:, 1], c], len(P)) + np.bincount(E[:, 1], w[E[:, 0], c], len(P))
        nw = .5 * w + .5 * acc / deg
        w = np.where((fine & (it > 12))[:, None], w, nw)
    # the shoulder needs a wider share than the elbow or knee: relax it more, only around the joint
    for s_ in (1, -1):
        c = K.J['shoulder'] * (s_, 1, 1) + K.d * (s_, 1, 1) * .03
        m = np.clip(1.35 - np.linalg.norm(P - c, axis=1) / .13, 0, 1)[:, None]
        hip = np.clip(1.3 - np.linalg.norm(P - K.J['hip'] * (s_, 1, 1), axis=1) / .14, 0, 1)[:, None]; m = np.maximum(m, hip)
        ix = np.nonzero(m[:, 0])[0]; cols = np.nonzero(w[ix].max(0))[0]
        for _ in range(round((.042 / h) ** 2)):
            for c_ in cols:
                a_ = np.bincount(E[:, 0], w[E[:, 1], c_], len(P)) + np.bincount(E[:, 1], w[E[:, 0], c_], len(P)); w[:, c_] += m[:, 0] * .6 * (a_ / deg[:, 0] - w[:, c_])
    return w


def bind(ob):
    me = ob.data; n = len(me.vertices); co = np.empty(n * 3); me.vertices.foreach_get('co', co); E = np.empty(len(me.edges) * 2, int); me.edges.foreach_get('vertices', E)
    w = weights(co.reshape(-1, 3), E.reshape(-1, 2)); w[w < .01] = 0
    keep = np.argsort(-w, 1)[:, 4:]; np.put_along_axis(w, keep, 0, 1); w /= w.sum(1, keepdims=True)
    for i, nm in enumerate(names):
        g = ob.vertex_groups.new(name=nm); idx = np.nonzero(w[:, i])[0]
        for val in np.unique(np.round(w[idx, i], 2)):
            g.add(idx[np.round(w[idx, i], 2) == val].tolist(), float(val), 'REPLACE')
    m = ob.modifiers.new('Rig', 'ARMATURE'); m.object = rig; ob.parent = rig


bind(body); bind(shorts)
# lit-muscle masks: each vertex belongs to the band it was sculpted from
labels, lab = K.groups_at(P); lit = [n for n in labels if n not in ('torso', 'neck', 'head', 'bone', 'thigh', 'knee', 'tendon', 'shin', 'foot', 'arm', 'elbow', 'hand', 'forearm_core')]
E = np.empty(len(body.data.edges) * 2, int); body.data.edges.foreach_get('vertices', E); E = E.reshape(-1, 2); deg = np.bincount(E.ravel(), minlength=len(P))
for n in lit:
    v = (lab == labels.index(n)).astype(float)
    for _ in range(round((.007 / h) ** 2 * 2)): v = .5 * v + .5 * (np.bincount(E[:, 0], v[E[:, 1]], len(P)) + np.bincount(E[:, 1], v[E[:, 0]], len(P))) / deg
    at = body.data.attributes.new('lit_' + n, 'FLOAT', 'POINT'); at.data.foreach_set('value', v.astype(np.float32))
# the same muscles under the cloth, so a covered muscle still glows through the shorts
SP = np.empty(len(shorts.data.vertices) * 3); shorts.data.vertices.foreach_get('co', SP); SP = SP.reshape(-1, 3); _, sl = K.groups_at(SP)
E2 = np.empty(len(shorts.data.edges) * 2, int); shorts.data.edges.foreach_get('vertices', E2); E2 = E2.reshape(-1, 2); dg2 = np.bincount(E2.ravel(), minlength=len(SP))
for n in lit:
    v = (sl == labels.index(n)).astype(float)
    for _ in range(round((.014 / h) ** 2 * 2)): v = .5 * v + .5 * (np.bincount(E2[:, 0], v[E2[:, 1]], len(SP)) + np.bincount(E2[:, 1], v[E2[:, 0]], len(SP))) / dg2
    if v.max() > .05: shorts.data.attributes.new('lit_' + n, 'FLOAT', 'POINT').data.foreach_set('value', v.astype(np.float32))
# one printed logo, front of the left thigh above the hem: flat projection, stored so it moves with the cloth
cx, cz, wd = .158, .738, .040; t = np.radians(-28); u = ((SP[:, 0] - cx) * np.cos(t) - (SP[:, 1] + .095) * np.sin(t)) / wd + .5; v = (SP[:, 2] - cz) / wd + .5
front = (SP[:, 1] < -.01) & (SP[:, 0] > .05); uv = np.stack([np.where(front, u, 9), v, np.zeros(len(SP))], 1); shorts.data.attributes.new('logo', 'FLOAT_VECTOR', 'POINT').data.foreach_set('vector', uv.astype(np.float32).ravel())
co = P; hid = (co[:, 2] < 1.045 + .05 * co[:, 1] - .025) & (co[:, 2] > .700 - .10 * (np.abs(co[:, 0]) - .12) + .025) & (np.abs(co[:, 0]) < .225)
bm = bmesh.new(); bm.from_mesh(body.data); bm.verts.ensure_lookup_table(); bmesh.ops.delete(bm, geom=[bm.verts[i] for i in np.nonzero(hid)[0]], context='VERTS'); bm.to_mesh(body.data); bm.free()
print('BUILT', len(P), 'verts', len(shorts.data.vertices), 'shorts; lit:', lit)
bpy.ops.wm.save_as_mainfile(filepath=out, compress=True)
