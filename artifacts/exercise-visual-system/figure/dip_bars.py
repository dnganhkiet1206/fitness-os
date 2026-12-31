"""Free-standing parallel bars for the figure screen: two bars from front to back, each on two uprights, and floor feet.
Blender -b -P dip_bars.py -- <out.blend> <height of the bars> <bar from the middle> ; then export_stand.py <out folder> dip_bars DBar,DFrame"""
import bpy, sys, bmesh, math
from mathutils import Matrix, Vector
out, H, W = sys.argv[sys.argv.index('--') + 1:][:3]; H, W = float(H), float(W); s = bpy.context.scene
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
Y0, Y1 = -.46, .56                                                     # front and back upright: clear of the head at the bottom and of the feet behind
def mesh(name, make, look):
    b = bmesh.new(); make(b); m = bpy.data.meshes.new(name); b.to_mesh(m); o = bpy.data.objects.new(name, m); s.collection.objects.link(o)
    f = bpy.data.materials.get(look) or bpy.data.materials.new(look); m.materials.append(f); return o
def box(b, c, size): r = bmesh.ops.create_cube(b, size=1.); bmesh.ops.transform(b, verts=r['verts'], matrix=Matrix.Translation(c) @ Matrix.Diagonal((*size, 1)))
def frame(b):
    for x in (-W, W):
        for y in (Y0, Y1): box(b, (x, y, (H - .012) / 2), (.05, .05, H - .012))
        box(b, (x, (Y0 + Y1) / 2, .025), (.06, Y1 - Y0 + .30, .05))
        for y in (Y0 - .13, Y1 + .13): box(b, (x, y, .027), (.068, .06, .054))
    box(b, (0, Y0, .025), (2 * W, .05, .045))                          # one floor beam, in front of the feet
def grip(b):
    for x in (-W, W): bmesh.ops.create_cone(b, cap_ends=True, segments=40, radius1=.0145, radius2=.0145, depth=Y1 - Y0 + .12, matrix=Matrix.Translation((x, (Y0 + Y1) / 2, H)) @ Matrix.Rotation(math.pi / 2, 4, 'X'))
F, G = mesh('DFrame', frame, 'EVS_Frame'), mesh('DBar', grip, 'EVS_Metal')
v = F.modifiers.new('b', 'BEVEL'); v.width = .006; v.segments = 3; v.limit_method = 'ANGLE'; bpy.context.view_layer.objects.active = F; F.select_set(True); bpy.ops.object.modifier_apply(modifier='b')
for o in (F, G):
    for q in o.data.polygons: q.use_smooth = True
    o.data.set_sharp_from_angle(angle=.6)
bpy.ops.wm.save_as_mainfile(filepath=out)
