"""A flat bench standing crosswise for the hip thrust: the back leans on its long edge, which is at y = 0.
Blender -b --factory-startup -P thrust_bench.py -- <out.blend> ; then export_stand.py <out folder> thrust_bench TPad,TFrame"""
import bpy, sys, bmesh
from mathutils import Matrix, Vector
out = sys.argv[sys.argv.index('--') + 1]; s = bpy.context.scene
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
TOP, T, DEPTH, LONG = .400, .075, .29, 1.16                               # top of the pad (thrust.PAD), its thickness, how deep and how long


def box(name, parts, mat, width, seg):
    b = bmesh.new()
    for c, size in parts: r = bmesh.ops.create_cube(b, size=1.); bmesh.ops.transform(b, verts=r['verts'], matrix=Matrix.Translation(c) @ Matrix.Diagonal((*size, 1)))
    m = bpy.data.meshes.new(name); b.to_mesh(m); o = bpy.data.objects.new(name, m); s.collection.objects.link(o); m.materials.append(bpy.data.materials.new(mat))
    v = o.modifiers.new('b', 'BEVEL'); v.width = width; v.segments = seg; v.limit_method = 'ANGLE'; bpy.context.view_layer.objects.active = o; o.select_set(True); bpy.ops.object.modifier_apply(modifier='b')
    for q in o.data.polygons: q.use_smooth = True
    o.data.set_sharp_from_angle(angle=.6); o.select_set(False)


m = DEPTH / 2; under = TOP - T
box('TPad', [(Vector((0, m, TOP - T / 2)), (LONG, DEPTH, T))], 'EVS_Pad', .024, 5)
f = [(Vector((0, m, under - .028)), (LONG - .16, .06, .05))]
for x in (-.42, .42): f += [(Vector((x, m, (under - .03) / 2 + .02)), (.05, .05, under - .08)), (Vector((x, m, .030)), (.06, .40, .05))] + [(Vector((x, m + y, .026)), (.068, .022, .052)) for y in (-.20, .20)]
box('TFrame', f, 'EVS_Frame', .005, 3); print('BENCH ok'); bpy.ops.wm.save_as_mainfile(filepath=out)
