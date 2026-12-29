"""What the hand-made machines share: boxes, tubes and one mesh per material."""
import bpy, sys, bmesh, math
from mathutils import Matrix, Vector as V
out = sys.argv[sys.argv.index('--') + 1]; s = bpy.context.scene


def start():
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)


def mesh(name, make, look, bevel=0.):
    b = bmesh.new(); make(b); bmesh.ops.recalc_face_normals(b, faces=b.faces); m = bpy.data.meshes.new(name); b.to_mesh(m); o = bpy.data.objects.new(name, m); s.collection.objects.link(o)
    m.materials.append(bpy.data.materials.get(look) or bpy.data.materials.new(look))
    if bevel: v = o.modifiers.new('b', 'BEVEL'); v.width = bevel; v.segments = 3; v.limit_method = 'ANGLE'; bpy.context.view_layer.objects.active = o; bpy.ops.object.select_all(action='DESELECT'); o.select_set(True); bpy.ops.object.modifier_apply(modifier='b')
    for q in m.polygons: q.use_smooth = True
    m.set_sharp_from_angle(angle=.6); return o
def box(b, c, size): r = bmesh.ops.create_cube(b, size=1.); bmesh.ops.transform(b, verts=r['verts'], matrix=Matrix.Translation(c) @ Matrix.Diagonal((*size, 1)))
def rod(b, p, q, r, n=28): p, q = V(p), V(q); bmesh.ops.create_cone(b, cap_ends=True, segments=n, radius1=r, radius2=r, depth=(q - p).length, matrix=Matrix.Translation((p + q) / 2) @ (q - p).to_track_quat('Z', 'Y').to_matrix().to_4x4())




def turned_box(b, c, size, deg):
    """A box tipped back about the x axis."""
    r = bmesh.ops.create_cube(b, size=1.); bmesh.ops.transform(b, verts=r['verts'], matrix=Matrix.Translation(c) @ Matrix.Rotation(math.radians(-deg), 4, 'X') @ Matrix.Diagonal((*size, 1)))


def save(): bpy.ops.wm.save_as_mainfile(filepath=out)
