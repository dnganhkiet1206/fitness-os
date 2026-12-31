"""Render cached frames with the bar. Blender -b figure.blend -P film.py -- shots.json"""
import bpy, sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [HERE, HERE + '/../stills']; sys.dont_write_bytecode = True
import numpy as np, logo
from parts import PARTS, part
from mathutils import Vector as V, Matrix as M
C = json.load(open(sys.argv[-1])); s = bpy.context.scene; b, sh = bpy.data.objects['Figure'], bpy.data.objects['Shorts']
MARK = HERE + '/../../../apps/ios/ASCND/Resources/Assets.xcassets/BrandMark.imageset/brand-mark-light.png'
for ob in (b, sh): ob.modifiers.clear(); ob.parent = None
for g in [g for g in C.get('lit', ()) if g in PARTS]:
    n = len(b.data.vertices); co, v = np.empty(n * 3), np.empty(n, np.float32); b.data.vertices.foreach_get('co', co); b.data.attributes['lit_' + PARTS[g]].data.foreach_get('value', v); b.data.attributes.new('lit_' + g, 'FLOAT', 'POINT').data.foreach_set('value', part(g, co.reshape(-1, 3), v).astype(np.float32))
def mat(name, c, ro, lit=(), glow=.35, hot=(.85, .13, .02), mark=False):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; p = [x for x in nt.nodes if x.type == 'BSDF_PRINCIPLED'][0]; p.inputs['Base Color'].default_value = (*c, 1); p.inputs['Roughness'].default_value = ro; add = None; col = None
    for n in lit:
        a = nt.nodes.new('ShaderNodeAttribute'); a.attribute_name = 'lit_' + n
        if add is None: add = a.outputs['Fac']
        else: q = nt.nodes.new('ShaderNodeMath'); q.operation = 'MAXIMUM'; nt.links.new(add, q.inputs[0]); nt.links.new(a.outputs['Fac'], q.inputs[1]); add = q.outputs[0]
    if add is not None:
        ra = nt.nodes.new('ShaderNodeMapRange'); ra.inputs[1].default_value = .3; ra.inputs[2].default_value = .72; ra.interpolation_type = 'SMOOTHSTEP'; nt.links.new(add, ra.inputs[0])
        mx = nt.nodes.new('ShaderNodeMix'); mx.data_type = 'RGBA'; nt.links.new(ra.outputs[0], mx.inputs[0]); mx.inputs[6].default_value = (*c, 1); mx.inputs[7].default_value = (*hot, 1); col = mx.outputs[2]
        e = nt.nodes.new('ShaderNodeMath'); e.operation = 'MULTIPLY'; e.inputs[1].default_value = glow; nt.links.new(ra.outputs[0], e.inputs[0]); p.inputs['Emission Color'].default_value = (1, .16, .02, 1); nt.links.new(e.outputs[0], p.inputs['Emission Strength'])
    if mark:
        a = nt.nodes.new('ShaderNodeAttribute'); a.attribute_name = 'logo'; t = nt.nodes.new('ShaderNodeTexImage'); t.image = bpy.data.images.load(MARK); t.extension = 'CLIP'; nt.links.new(a.outputs['Vector'], t.inputs['Vector'])
        mx = nt.nodes.new('ShaderNodeMix'); mx.data_type = 'RGBA'; nt.links.new(t.outputs['Alpha'], mx.inputs[0]); mx.inputs[6].default_value = (*c, 1); mx.inputs[7].default_value = (.72, .72, .74, 1)
        if col is not None: nt.links.new(col, mx.inputs[6])
        col = mx.outputs[2]
    if col is not None: nt.links.new(col, p.inputs['Base Color'])
    return m
b.data.materials.clear(); b.data.materials.append(mat('skin', (.075, .076, .082), .42, C.get('lit', ()))); sh.data.materials.clear(); sh.data.materials.append(mat('cloth', (.012, .012, .014), .82, [n for n in C.get('lit', ()) if 'lit_' + n in sh.data.attributes], .10, (.30, .045, .01), True))
bar = None
if C.get('cache'):
    Z = [np.load(x) for x in C['cache']]; fr = np.concatenate([z['frames'] for z in Z]); od = np.argsort(fr); fr = fr[od]; BO, SH, BR = (np.concatenate([z[k] for z in Z])[od] for k in ('body', 'shorts', 'bar'))
    with bpy.data.libraries.load(HERE + '/../back-squat/back_squat_master.blend') as (a, t): t.objects = [n for n in a.objects if n.startswith('Barbell')]
    bar = bpy.data.objects.new('BarRoot', None); s.collection.objects.link(bar)
    for ob in t.objects:
        s.collection.objects.link(ob) if ob.name not in s.collection.objects else None; ob.animation_data_clear(); ob.constraints.clear(); ob.parent = bar; ob.matrix_parent_inverse = M(); x = {'Barbell_Plate_L1': .705, 'Barbell_Plate_R1': -.705}.get(ob.name.split('.')[0], 0); ob.matrix_basis = M.Translation((x, 0, 0))
    bpy.context.view_layer.update(); logo.brand(MARK)
    if not C.get('bar', True):
        for ob in bar.children_recursive: ob.hide_render = True
if C.get('set'):                                  # things that stand still: {"blend": path from this folder, "objects": [...]}
    with bpy.data.libraries.load(os.path.join(HERE, C['set']['blend'])) as (a, t): t.objects = C['set']['objects']
    for ob in t.objects: s.collection.objects.link(ob)
if C.get('stand'):                                # a bench of the app: {"stand": path of its usdz}
    had = set(bpy.data.objects); bpy.ops.wm.usd_import(filepath=C['stand']); bpy.context.view_layer.update()
    for ob in [x for x in bpy.data.objects if x not in had]:
        if ob.type != 'MESH': continue
        q = M(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1))) @ ob.matrix_world; ob.parent = None; ob.matrix_world = q; ob.name not in s.collection.objects and s.collection.objects.link(ob)
    for ob in [x for x in bpy.data.objects if x not in had and x.type != 'MESH']: bpy.data.objects.remove(ob)
def app_model(path):
    """The meshes of one of the app's models, z up again."""
    had = set(bpy.data.objects); bpy.ops.wm.usd_import(filepath=path); bpy.context.view_layer.update(); new = [x for x in bpy.data.objects if x not in had]; keep = []
    for ob in new:
        if ob.type == 'MESH': q = M(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1))) @ ob.matrix_world; ob.parent = None; ob.matrix_world = q; ob.name not in s.collection.objects and s.collection.objects.link(ob); keep.append(ob)
    for ob in new:
        if ob.type != 'MESH': bpy.data.objects.remove(ob)
    return keep
cable = None
if C.get('cable'):                                # the exercise's cable machine, from its CABLE: {"cable": "pulldown"}; same rule as the app: the load rises by as much as the cable is pulled out
    import importlib; EX = importlib.import_module(C['cable']); cable = EX.CABLE; root = HERE + '/../../../apps/ios/ASCND/Resources/ExerciseDemos/equipment_'; at_ = V(cable.get('at', (0, 0, 0)))
    if not C.get('no_tower'):
        for ob in app_model(root + cable['tower'] + '.usdz'): ob.location += at_
    LOAD = [] if C.get('no_tower') else app_model(root + cable['load'] + '.usdz'); TOOL = app_model(root + cable['bar'] + '.usdz'); steel = mat('steel', (.35, .35, .36), .35); WIRE = []
    for ob in LOAD: ob.location += at_
    L0, T0 = [ob.location.copy() for ob in LOAD], [ob.location.copy() for ob in TOOL]
    for k in (0, 1): c_ = bpy.data.meshes.new('wire'); bm_ = __import__('bmesh').new(); __import__('bmesh').ops.create_cone(bm_, cap_ends=True, segments=16, radius1=.0032, radius2=.0032, depth=1.); bm_.to_mesh(c_); c_.materials.append(steel); w_ = bpy.data.objects.new('wire', c_); s.collection.objects.link(w_); WIRE.append(w_)
def pull(f):
    hook = lambda i: V(EX.frame(i)[1]) + V(cable['hook']); out = V(cable['pulley']) + at_; c = V(EX.frame(f)[1]); h = hook(f); up = max((out - h).length - (out - hook(0)).length, 0); load = V(cable['drop']) + at_; low = V((load.x, load.y, cable['top'] + up))
    for ob, q in zip(TOOL, T0): ob.location = q + c
    for ob, q in zip(LOAD, L0): ob.location = q + V((0, 0, up))
    for w_, p_, q_ in ((WIRE[0], h, out), (WIRE[1], low, load)): w_.matrix_world = M.Translation((p_ + q_) / 2) @ (q_ - p_).to_track_quat('Z', 'Y').to_matrix().to_4x4() @ M.Diagonal((1, 1, (q_ - p_).length, 1))
    WIRE[1].hide_render = bool(C.get('no_tower'))
band = None
if C.get('band'):                                 # the exercise's own band, drawn from its strip(): {"band": "pullapart"}
    import importlib; EX = importlib.import_module(C['band']); band = bpy.data.objects.new('Band', bpy.data.meshes.new('Band')); s.collection.objects.link(band); BM = mat('band', (.62, .60, .56), .55)
def draw(f):
    _, P, Q = EX.grip(f); X, Wd, wi, th = EX.strip(P, Q); N = np.cross(np.gradient(X, axis=0), Wd); N /= np.linalg.norm(N, axis=1, keepdims=True); n = len(X); k = 12; a = np.arange(k) / k * 2 * np.pi
    c, d_ = (np.sign(g(a)) * np.abs(g(a)) ** .5 for g in (np.cos, np.sin)); R = X[:, None] + Wd[:, None] * (wi[:, None] / 2 * c)[..., None] + N[:, None] * (th[:, None] / 2 * d_)[..., None]; V_, F_ = [], []
    for sg in (1, -1):
        o = len(V_); V_ += [(x * sg, y, z) for x, y, z in R.reshape(-1, 3)]; F_ += [(o + i * k + j, o + i * k + (j + 1) % k, o + (i + 1) * k + (j + 1) % k, o + (i + 1) * k + j)[::sg] for i in range(n - 1) for j in range(k)] + [tuple(range(o + (n - 1) * k, o + n * k))]
    me = bpy.data.meshes.new('Band'); me.from_pydata(V_, [], F_); me.materials.append(BM); me.shade_smooth(); band.data = me
pair = []
if C.get('dumbbells'):                            # the exercise's own pair, placed by its marks(): {"dumbbells": "curl"}
    import importlib; EX = importlib.import_module(C['dumbbells']); had = set(bpy.data.objects); bpy.ops.wm.usd_import(filepath=HERE + '/../../../apps/ios/ASCND/Resources/ExerciseDemos/equipment_%s.usdz' % getattr(EX, 'TOOL', 'dumbbell_12kg'))
    new = [x for x in bpy.data.objects if x not in had and x.type == 'MESH']; src = new[0]
    bpy.context.view_layer.update(); ms = [x.matrix_world.copy() for x in new]
    for x, m in zip(new, ms): x.data = x.data.copy(); x.data.transform(m); x.data.transform(M([[1, 0, 0, 0], [0, 0, -1, 0], [0, 1, 0, 0], [0, 0, 0, 1]])); x.parent = None; x.matrix_basis.identity()   # the file is y-up
    bpy.context.view_layer.update()
    if len(new) > 1: bpy.ops.object.select_all(action='DESELECT'); [x.select_set(True) for x in new]; bpy.context.view_layer.objects.active = src; bpy.ops.object.join()
    for g in (1, -1)[:1 if getattr(EX, "ONE", False) else 2]: x = bpy.data.objects.new("Dumbbell", src.data); s.collection.objects.link(x); pair.append((g, x))
    for x in set(bpy.data.objects) - had - {x for _, x in pair}: bpy.data.objects.remove(x)
def hold(f):
    c, a, p = EX.marks(f)
    for g, x in pair: q = np.array([g, 1, 1]); a_, p_ = a * q, p * q; m = np.eye(4); m[:3, 0], m[:3, 1], m[:3, 2], m[:3, 3] = a_, np.cross(p_, a_), p_, c * q; x.matrix_world = M(m.tolist())
def put(f):
    if band: draw(f)
    if cable: pull(f)
    if pair: hold(f)
    i = np.clip(np.searchsorted(fr, f), 1, len(fr) - 1); t = (f - fr[i - 1]) / (fr[i] - fr[i - 1]); a0, a1, a2, a3 = max(i - 2, 0), i - 1, i, min(i + 1, len(fr) - 1)
    cr = lambda X: .5 * (2 * X[a1] + (X[a2] - X[a0]) * t + (2 * X[a0] - 5 * X[a1] + 4 * X[a2] - X[a3]) * t ** 2 + (3 * X[a1] - X[a0] - 3 * X[a2] + X[a3]) * t ** 3)
    for ob, X in ((b, BO), (sh, SH)): ob.data.vertices.foreach_set('co', cr(X).astype(np.float32).ravel()); ob.data.update()
    bar.location = cr(BR)
s.render.engine = 'BLENDER_EEVEE'; s.eevee.taa_render_samples = C.get('samples', 24); s.view_settings.view_transform = 'AgX'; w = bpy.data.worlds.new('w'); s.world = w; w.use_nodes = True
bg = [n for n in w.node_tree.nodes if n.type == 'BACKGROUND'][0]; bg.inputs[0].default_value = (.02, .02, .021, 1)
fl = bpy.data.meshes.new('floor'); fl.from_pydata([(-9, -9, 0), (9, -9, 0), (9, 9, 0), (-9, 9, 0)], [], [(0, 1, 2, 3)]); fo = bpy.data.objects.new('floor', fl); s.collection.objects.link(fo); fm = mat('floor', (.0035, .0035, .0037), 1); fl.materials.append(fm); nt = fm.node_tree; [x for x in nt.nodes if x.type == 'BSDF_PRINCIPLED'][0].inputs['Specular IOR Level'].default_value = 0        # only a soft contact shadow: no lit disc, no horizon (Kiệt: not like a stage)
fm.surface_render_method = 'BLENDED'; g_ = nt.nodes.new('ShaderNodeNewGeometry'); ln = nt.nodes.new('ShaderNodeVectorMath'); ln.operation = 'LENGTH'; nt.links.new(g_.outputs['Position'], ln.inputs[0]); rg = nt.nodes.new('ShaderNodeMapRange'); rg.interpolation_type = 'SMOOTHSTEP'; rg.inputs[1].default_value = .3; rg.inputs[2].default_value = 1.7; rg.inputs[3].default_value = .8; rg.inputs[4].default_value = 0; nt.links.new(ln.outputs['Value'], rg.inputs[0]); nt.links.new(rg.outputs[0], [x for x in nt.nodes if x.type == 'BSDF_PRINCIPLED'][0].inputs['Alpha'])
def area(loc, tgt, x, y, e, c):
    l = bpy.data.lights.new('a', 'AREA'); l.shape = 'RECTANGLE'; l.size = x; l.size_y = y; l.energy = e; l.color = c; o = bpy.data.objects.new('a', l); s.collection.objects.link(o); o.location = loc; o.rotation_euler = (V(tgt) - V(loc)).to_track_quat('-Z', 'Y').to_euler(); return o
cam = bpy.data.objects.new('c', bpy.data.cameras.new('c')); s.collection.objects.link(cam); s.camera = cam; cam.data.lens = 85; s.render.resolution_x, s.render.resolution_y = C['size']
for S in C['shots']:
    A = math.radians(S['az']); u = V((math.cos(A), math.sin(A), 0)); sd = V((-u.y, u.x, 0)); T = V(S.get('at', (0, 0, .85))); Bc = V((0, 0, .9)); cam.location = T + u * S.get('dist', 7) + V((0, 0, S.get('up', .25))); cam.rotation_euler = (T - cam.location).to_track_quat('-Z', 'Y').to_euler()
    L = [area(Bc + u * 1.6 + sd * 2.4 + V((0, 0, 1.7)), Bc, 1, 1.6, 230, (1, .95, .9)), area(Bc - u * 1.6 - sd * 2.1 + V((0, 0, .8)), Bc, .5, 2.4, 230, (.85, .92, 1)), area(Bc - u * 1.6 + sd * 2.1 + V((0, 0, .8)), Bc, .4, 2.2, 110, (1, .9, .8)), area(Bc + V((0, 0, 1.9)), Bc, 1.2, .8, 50, (1, 1, 1)), area(Bc + u * 2 - sd * 2.4, Bc, 1, 2, 30, (1, 1, 1))]
    for k, f in enumerate(S['frames']):
        if bar: put(f)
        s.render.filepath = f"{C['out']}/{S['name']}-{k:03d}.png"; bpy.ops.render.render(write_still=True)
    for l in L: bpy.data.objects.remove(l)
