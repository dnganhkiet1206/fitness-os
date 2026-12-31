"""A plain flat bench without uprights, for dumbbell work: the pad of the barbell bench on a simple welded frame.
Blender -b <blend with the pad> -P plain_bench.py -- <pad object> <out.blend> ; then export_stand.py <out folder> plain_bench PPad,PFrame"""
import bpy, sys, bmesh
from mathutils import Matrix, Vector
pad, out = sys.argv[sys.argv.index('--') + 1:][:2]; s = bpy.context.scene; p = bpy.data.objects[pad]; p.name = 'PPad'
for o in list(bpy.data.objects):
    if o is not p: bpy.data.objects.remove(o)
b = bmesh.new()
def bar(c, size, tip=0.):
    r = bmesh.ops.create_cube(b, size=1.); bmesh.ops.transform(b, verts=r['verts'], matrix=Matrix.Translation(c) @ Matrix.Rotation(tip, 4, 'X') @ Matrix.Diagonal((*size, 1)))
bar((0, 0, .345), (.055, 1.02, .05))                                   # beam under the pad
for y, side in ((-.44, -1), (.44, 1)):
    bar((0, y, .185), (.055, .05, .31), side * .10); bar((0, y + side * .018, .030), (.42, .06, .05)); bar((0, y * .8, .368), (.24, .05, .008))      # leg, foot, plate that carries the pad
    for x in (-.205, .205): bar((x, y + side * .018, .026), (.022, .068, .052))      # rubber ends
m = bpy.data.meshes.new('PFrame'); b.to_mesh(m); o = bpy.data.objects.new('PFrame', m); s.collection.objects.link(o)
f = bpy.data.materials.get('EVS_Frame') or bpy.data.materials.new('EVS_Frame'); f.name = 'EVS_Frame'; m.materials.append(f)
v = o.modifiers.new('b', 'BEVEL'); v.width = .005; v.segments = 3; v.limit_method = 'ANGLE'; bpy.context.view_layer.objects.active = o; o.select_set(True); bpy.ops.object.modifier_apply(modifier='b')
for q in o.data.polygons: q.use_smooth = True
o.data.set_sharp_from_angle(angle=.6)
print('BENCH', [x.name for x in p.data.materials], len(o.data.vertices)); bpy.ops.wm.save_as_mainfile(filepath=out)
