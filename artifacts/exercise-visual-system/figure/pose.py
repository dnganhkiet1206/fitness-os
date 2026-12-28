"""Render figure.blend in test poses. Blender -b figure.blend -P pose.py -- outdir shots.json"""
import bpy, sys, json, math, os, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.dont_write_bytecode = True
import numpy as np, flex
from mathutils import Vector as V, Matrix as M, Quaternion
out, js = sys.argv[sys.argv.index('--') + 1:][:2]; s = bpy.context.scene; b = bpy.data.objects['Figure']; sh = bpy.data.objects['Shorts']; r = bpy.data.objects['Rig']
def mat(name, c, ro):
    m = bpy.data.materials.new(name); m.use_nodes = True; p = [x for x in m.node_tree.nodes if x.type == 'BSDF_PRINCIPLED'][0]; p.inputs['Base Color'].default_value = (*c, 1); p.inputs['Roughness'].default_value = ro; return m, p
s.render.engine = 'BLENDER_EEVEE'; s.eevee.taa_render_samples = 32; s.view_settings.view_transform = 'AgX'
w = bpy.data.worlds.new('w'); s.world = w; w.use_nodes = True
bg = [n for n in w.node_tree.nodes if n.type == 'BACKGROUND'][0]
cam = bpy.data.objects.new('c', bpy.data.cameras.new('c')); s.collection.objects.link(cam); s.camera = cam; cam.data.lens = 85
def aim(name, to):
    p = r.pose.bones[name]; bpy.context.view_layer.update(); a = p.matrix.copy(); q = (a.to_3x3() @ V((0, 1, 0))).rotation_difference(V(to).normalized()).to_matrix().to_4x4(); h = a.translation.copy()
    p.matrix = M.Translation(h) @ q @ M.Translation(-h) @ a; bpy.context.view_layer.update()
def area(loc, tgt, x, y, e, c):
    l = bpy.data.lights.new('a', 'AREA'); l.shape = 'RECTANGLE'; l.size = x; l.size_y = y; l.energy = e; l.color = c; o = bpy.data.objects.new('a', l); s.collection.objects.link(o); o.location = loc; o.rotation_euler = (V(tgt) - V(loc)).to_track_quat('-Z', 'Y').to_euler(); return o
fx = flex.Flex({n.name[:-2] if n.name.endswith('_l') else n.name: (np.array(n.head_local), np.array(n.tail_local)) for n in r.data.bones if not n.name.endswith('_r')})
def refit(ob, goal, stages=7):
    """A copy of ob whose skin lies over the muscles in the pose `goal` (bone -> rotation), reached from rest in small stages."""
    n = len(ob.data.vertices); a = np.empty(n * 3); ob.data.vertices.foreach_get('co', a); P0 = a.reshape(-1, 3).copy()
    E = np.empty(len(ob.data.edges) * 2, int); ob.data.edges.foreach_get('vertices', E); E = E.reshape(-1, 2); q, last = P0.copy(), P0
    for i in range(1, stages + 1):
        for p in r.pose.bones: p.matrix_basis = Quaternion().slerp(goal[p.name], i / stages).to_matrix().to_4x4()
        bpy.context.view_layer.update(); ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()); me = ev.to_mesh(); me.vertices.foreach_get('co', a); PL = a.reshape(-1, 3).copy(); ev.to_mesh_clear(); M = {}
        for sd in 'lr':
            M[sd] = {}
            for b_ in r.pose.bones:
                if b_.name.endswith('_' + ('r' if sd == 'l' else 'l')): continue
                M[sd][b_.name[:-2] if b_.name.endswith('_' + sd) else b_.name] = np.array(b_.matrix @ b_.bone.matrix_local.inverted())
        q = flex.settle(fx, P0, q + PL - last, M, E, 5 if i == stages else 3); last = PL
    c = ob.copy(); c.data = ob.data.copy(); c.modifiers.clear(); c.parent = None; s.collection.objects.link(c); c.data.vertices.foreach_set('co', q.ravel()); c.data.update(); return c
for S in json.load(open(js)):
    for p in r.pose.bones: p.matrix_basis = M()
    white = S.get('skin') == 'white'
    b.hide_render = sh.hide_render = False
    m, p = mat('skin', (.50, .51, .53) if white else (.075, .076, .082), .42); b.data.materials.clear(); b.data.materials.append(m); nt = m.node_tree
    if S.get('lit'):
        add = None
        for n in S['lit']:
            a = nt.nodes.new('ShaderNodeAttribute'); a.attribute_name = 'lit_' + n
            if add is None: add = a.outputs['Fac']
            else:
                q = nt.nodes.new('ShaderNodeMath'); q.operation = 'MAXIMUM'; nt.links.new(add, q.inputs[0]); nt.links.new(a.outputs['Fac'], q.inputs[1]); add = q.outputs[0]
        ra = nt.nodes.new('ShaderNodeMapRange'); ra.inputs[1].default_value = .3; ra.inputs[2].default_value = .72; ra.interpolation_type = 'SMOOTHSTEP'; nt.links.new(add, ra.inputs[0])
        mx = nt.nodes.new('ShaderNodeMix'); mx.data_type = 'RGBA'; nt.links.new(ra.outputs[0], mx.inputs[0]); mx.inputs[6].default_value = p.inputs['Base Color'].default_value; mx.inputs[7].default_value = (.85, .13, .02, 1); nt.links.new(mx.outputs[2], p.inputs['Base Color'])
        e = nt.nodes.new('ShaderNodeMath'); e.operation = 'MULTIPLY'; e.inputs[1].default_value = .35; nt.links.new(ra.outputs[0], e.inputs[0]); p.inputs['Emission Color'].default_value = (1, .16, .02, 1); nt.links.new(e.outputs[0], p.inputs['Emission Strength'])
    c, _ = mat('cloth', (.012, .012, .014), .82); sh.data.materials.clear(); sh.data.materials.append(c)
    bg.inputs[0].default_value = (.36, .36, .37, 1) if white else (.02, .02, .021, 1)
    for n, to in S.get('aim', []): aim(n, to)
    made = []
    if S.get('flex', True):
        t0 = time.time(); bpy.context.view_layer.update(); goal = {p.name: p.matrix_basis.to_quaternion() for p in r.pose.bones}; made = [refit(b, goal, S.get('stages', 7)), refit(sh, goal, S.get('stages', 7))]; print('FLEX', S['name'], round(time.time() - t0, 1), 's')
    b.hide_render = sh.hide_render = bool(made)
    k = .42 if white else 1.15
    A = math.radians(S.get('az', -90)); u = V((math.cos(A), math.sin(A), 0)); sd = V((-u.y, u.x, 0)); T = V(S.get('at', (0, 0, .9))); Bc = V((T.x, T.y, .9)); cam.location = T + u * S.get('dist', 5.6) + V((0, 0, S.get('up', 0))); cam.rotation_euler = (T - cam.location).to_track_quat('-Z', 'Y').to_euler()
    L = [area(Bc + u * 1.4 + sd * 2.2 + V((0, 0, 1.6)), Bc, 1, 1.6, 190 * k, (1, .95, .9)), area(Bc - u * 1.4 - sd * 1.9 + V((0, 0, .8)), Bc, .5, 2.4, 190 * k, (.85, .92, 1)), area(Bc - u * 1.4 + sd * 1.9 + V((0, 0, .8)), Bc, .4, 2.2, 90 * k, (1, .9, .8)), area(Bc + V((0, 0, 1.9)), Bc, 1.2, .8, 45 * k, (1, 1, 1)), area(Bc + u * 2 - sd * 2.4, Bc, 1, 2, 24 * k, (1, 1, 1))]
    s.render.resolution_x, s.render.resolution_y = S.get('size', (560, 1000)); s.render.filepath = f"{out}/{S['name']}.png"; bpy.ops.render.render(write_still=True)
    for l in L + made: bpy.data.objects.remove(l)
