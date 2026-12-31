"""Build the figure and render it from several sides. Blender -b -P figure/view.py -- outdir h [azimuths] [z dist tag]"""
import bpy, sys, math, os, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.dont_write_bytecode = True
import numpy as np, sculpt
from mathutils import Vector as V
a = sys.argv[sys.argv.index('--') + 1:]; out, h = a[0], float(a[1])
az = [float(x) for x in a[2].split(',')] if len(a) > 2 else [-90, -45, 0, 45, 90]
cz, dist, tag = (float(a[3]), float(a[4]), a[5]) if len(a) > 5 else (.9, 5.6, 'full')
cx = float(a[6]) if len(a) > 6 else 0
t = time.time(); org, h, F = sculpt.field(h); F = sculpt.smooth(F, 1); print('field', F.shape, round(time.time() - t, 1))
import openvdb as vdb
g = vdb.FloatGrid(.06); g.copyFromArray(F); g.transform = vdb.createLinearTransform(h)
P, Q = g.convertToQuads(0.0)[:2]; P = P + org
bpy.ops.wm.read_factory_settings(use_empty=True)
me = bpy.data.meshes.new('Figure'); me.from_pydata(P.tolist(), [], Q[:, ::-1].tolist()); me.update(); me.polygons.foreach_set('use_smooth', [True] * len(me.polygons))
b = bpy.data.objects.new('Figure', me); s = bpy.context.scene; s.collection.objects.link(b); print('mesh', len(P), 'height', P[:, 2].min(), P[:, 2].max())
if P is not None:
    c = P.mean(0); n0 = me.polygons[0]
    vol = sum((V(P[q[0]]).dot(V(P[q[2]]).cross(V(P[q[1]])))) for q in Q[::50]); 
    if vol < 0: me.flip_normals()
m = bpy.data.materials.new('m'); m.use_nodes = True; p = [x for x in m.node_tree.nodes if x.type == 'BSDF_PRINCIPLED'][0]
p.inputs['Base Color'].default_value = (.16, .16, .17, 1); p.inputs['Roughness'].default_value = .45; me.materials.append(m)
s.render.engine = 'BLENDER_EEVEE'; s.eevee.taa_render_samples = 16; s.view_settings.view_transform = 'AgX'
w = bpy.data.worlds.new('w'); s.world = w; w.use_nodes = True
for n in w.node_tree.nodes:
    if n.type == 'BACKGROUND': n.inputs[0].default_value = (.02, .02, .021, 1)
def area(loc, tgt, x, y, e):
    l = bpy.data.lights.new('a', 'AREA'); l.shape = 'RECTANGLE'; l.size = x; l.size_y = y; l.energy = e; o = bpy.data.objects.new('a', l); s.collection.objects.link(o); o.location = loc; o.rotation_euler = (V(tgt) - V(loc)).to_track_quat('-Z', 'Y').to_euler(); return o
cam = bpy.data.objects.new('c', bpy.data.cameras.new('c')); s.collection.objects.link(cam); s.camera = cam; cam.data.lens = 85
s.render.resolution_x, s.render.resolution_y = (560, 1000) if tag == 'full' else (800, 800)
for i, z in enumerate(az):
    r = math.radians(z); u = V((math.cos(r), math.sin(r), 0)); sd = V((-u.y, u.x, 0)); T = V((cx, 0, cz)); B = V((0, 0, .9))
    cam.location = T + u * dist; cam.rotation_euler = (-u).to_track_quat('-Z', 'Y').to_euler()
    L = [area(B + u * 1.4 + sd * 2.2 + V((0, 0, 1.6)), B, 1, 1.6, 150), area(B - u * 1.4 - sd * 1.9 + V((0, 0, .8)), B, .5, 2.4, 130), area(B + V((0, 0, 1.9)), B, 1.2, .8, 40), area(B + u * 2 - sd * 2.4, B, 1, 2, 14)]
    s.render.filepath = f'{out}/{tag}-{i}.png'; bpy.ops.render.render(write_still=True)
    for l in L: bpy.data.objects.remove(l)
