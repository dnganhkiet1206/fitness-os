"""Export equipment that stands still (bench, rack) for the iOS figure screen, as one model named EQ_<key>.
Blender -b <source.blend> -P export_stand.py -- <out folder> <key> <object names, comma separated>"""
import bpy, sys, os, math
from mathutils import Matrix as M
out, key, names = sys.argv[sys.argv.index('--') + 1:][:3]; s = bpy.context.scene; use = [bpy.data.objects[n] for n in names.split(',')]
root = bpy.data.objects.new('EQ_' + key, None); s.collection.objects.link(root)
for o in list(bpy.data.objects):
    if o is not root and o not in use: bpy.data.objects.remove(o)
for o in use:
    o.animation_data_clear(); o.constraints.clear()
    if o.name not in s.collection.objects: s.collection.objects.link(o)
    o.data = o.data.copy(); o.data.transform(M.Rotation(-math.pi / 2, 4, 'X') @ o.matrix_basis); o.matrix_basis = M()      # y up in the mesh itself: the app drops the model's own transform
    o.parent = root; o.hide_set(False); o.hide_render = False
LOOK = dict(EVS_Pad=((.030, .030, .033), .55, 0), EVS_Frame=((.055, .056, .060), .42, .35), EVS_Metal=((.62, .62, .64), .30, 1))      # plain colours only: no pictures to load
for name, (c, r, m) in LOOK.items():
    mt = bpy.data.materials.get(name)
    if not mt: continue
    mt.use_nodes = True; nt = mt.node_tree; nt.nodes.clear(); p = nt.nodes.new('ShaderNodeBsdfPrincipled'); q = nt.nodes.new('ShaderNodeOutputMaterial'); nt.links.new(p.outputs[0], q.inputs[0]); p.inputs['Base Color'].default_value = (*c, 1); p.inputs['Roughness'].default_value = r; p.inputs['Metallic'].default_value = m
bpy.ops.object.select_all(action='DESELECT'); root.select_set(True); [o.select_set(True) for o in use]
f = os.path.join(os.path.abspath(out), f'equipment_{key}.usdz')
bpy.ops.wm.usd_export(filepath=f, selected_objects_only=True, export_animation=False, export_lights=False, convert_world_material=False, export_materials=True, generate_preview_surface=True, root_prim_path='/Root')
print('STAND', f, os.path.getsize(f) // 1024, 'KB', [tuple(round(x, 2) for x in o.dimensions) for o in use])
