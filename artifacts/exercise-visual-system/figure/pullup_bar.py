"""A free-standing pull-up bar for the figure screen: two uprights, a straight grip bar and floor feet.
Blender -b -P pullup_bar.py -- <out.blend> <height of the grip bar> ; then export_stand.py <out folder> pullup_bar UBar,UFrame"""
import bpy, sys, bmesh, math
from mathutils import Matrix, Vector
out, H = sys.argv[sys.argv.index('--') + 1:][:2]; H = float(H); s = bpy.context.scene
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
W = .66                                                                # upright from the middle: clear of the elbows
def mesh(name, make, look):
    b = bmesh.new(); make(b); m = bpy.data.meshes.new(name); b.to_mesh(m); o = bpy.data.objects.new(name, m); s.collection.objects.link(o)
    f = bpy.data.materials.get(look) or bpy.data.materials.new(look); m.materials.append(f); return o
def box(b, c, size): r = bmesh.ops.create_cube(b, size=1.); bmesh.ops.transform(b, verts=r['verts'], matrix=Matrix.Translation(c) @ Matrix.Diagonal((*size, 1)))
def frame(b):
    for x in (-W, W):
        box(b, (x, .0, (H + .06) / 2), (.06, .06, H + .06)); box(b, (x, .0, .03), (.07, 1.10, .06))      # upright, foot
        for y in (-.53, .53): box(b, (x, y, .032), (.078, .07, .064))
    box(b, (0, .50, .03), (2 * W, .06, .05))                           # floor beam behind, out of the way of the feet
def grip(b): bmesh.ops.create_cone(b, cap_ends=True, segments=40, radius1=.0145, radius2=.0145, depth=2 * W, matrix=Matrix.Translation((0, 0, H)) @ Matrix.Rotation(math.pi / 2, 4, 'Y'))
F, G = mesh('UFrame', frame, 'EVS_Frame'), mesh('UBar', grip, 'EVS_Metal')
v = F.modifiers.new('b', 'BEVEL'); v.width = .006; v.segments = 3; v.limit_method = 'ANGLE'; bpy.context.view_layer.objects.active = F; F.select_set(True); bpy.ops.object.modifier_apply(modifier='b')
for o in (F, G):
    for q in o.data.polygons: q.use_smooth = True
    o.data.set_sharp_from_angle(angle=.6)
bpy.ops.wm.save_as_mainfile(filepath=out)
