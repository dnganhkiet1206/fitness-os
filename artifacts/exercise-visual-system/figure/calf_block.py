"""A low rubber-topped block for calf raises, its top 45 mm above the floor, the back edge 18 mm behind the balls of the feet.
Blender -b --factory-startup -P calf_block.py -- <out.blend> ; then export_stand.py <out folder> calf_block CTop,CBase"""
import bpy, sys, bmesh
from mathutils import Matrix
out = sys.argv[sys.argv.index('--') + 1]; s = bpy.context.scene
for o in list(bpy.data.objects): bpy.data.objects.remove(o)


def box(name, c, size, mat, width):
    b = bmesh.new(); bmesh.ops.create_cube(b, size=1.); b.transform(Matrix.Translation(c) @ Matrix.Diagonal((*size, 1))); m = bpy.data.meshes.new(name); b.to_mesh(m); o = bpy.data.objects.new(name, m); s.collection.objects.link(o)
    m.materials.append(bpy.data.materials.new(mat)); v = o.modifiers.new('b', 'BEVEL'); v.width = width; v.segments = 4; bpy.context.view_layer.objects.active = o; o.select_set(True); bpy.ops.object.modifier_apply(modifier='b')
    for q in o.data.polygons: q.use_smooth = True
    o.data.set_sharp_from_angle(angle=.6); o.select_set(False)


BACK, DEEP, WIDE, TOP = -.097, .22, .64, .045       # back edge; depth; width; top of the block
box('CTop', (0, BACK - DEEP / 2, TOP - .007), (WIDE, DEEP, .014), 'EVS_Pad', .005)
box('CBase', (0, BACK - DEEP / 2, (TOP - .012) / 2), (WIDE - .02, DEEP - .02, TOP - .012), 'EVS_Frame', .004)
print('BLOCK ok'); bpy.ops.wm.save_as_mainfile(filepath=out)
