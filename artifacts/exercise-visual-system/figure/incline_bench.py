"""An incline bench for dumbbell work: a flat seat and a long back pad at 45 degrees on a simple welded frame.
Blender -b --factory-startup -P incline_bench.py -- <out.blend> ; then export_stand.py <out folder> incline_bench IPad,IFrame"""
import bpy, sys, math, bmesh
from mathutils import Matrix, Vector
out = sys.argv[sys.argv.index('--') + 1]; s = bpy.context.scene
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
LEAN = math.radians(45); SEAT = .430; BACK = -.295                        # pad from upright; top of the seat; where the front of the back pad lies along its own normal, measured so that this figure rests on it
T = .072                                                                  # thickness of the pads
up, nrm = Vector((0, math.sin(LEAN), math.cos(LEAN))), Vector((0, math.cos(LEAN), -math.sin(LEAN)))      # up the pad; out of its back


def box(name, parts, mat, width, seg):
    b = bmesh.new()
    for c, size, tip in parts:
        r = bmesh.ops.create_cube(b, size=1.); bmesh.ops.transform(b, verts=r['verts'], matrix=Matrix.Translation(c) @ Matrix.Rotation(tip, 4, 'X') @ Matrix.Diagonal((*size, 1)))
    m = bpy.data.meshes.new(name); b.to_mesh(m); o = bpy.data.objects.new(name, m); s.collection.objects.link(o); m.materials.append(bpy.data.materials.new(mat))
    v = o.modifiers.new('b', 'BEVEL'); v.width = width; v.segments = seg; v.limit_method = 'ANGLE'; bpy.context.view_layer.objects.active = o; o.select_set(True); bpy.ops.object.modifier_apply(modifier='b')
    for q in o.data.polygons: q.use_smooth = True
    o.data.set_sharp_from_angle(angle=.6); o.select_set(False); return o


def bar(a, b, w=.05, h=.05):
    """A square tube from a to b in the plane of the bench."""
    a, b = Vector(a), Vector(b); v = b - a; return ((a + b) / 2, (w, v.length, h), math.atan2(v.z, v.y))


on = lambda t, depth: nrm * (BACK + depth) + up * t                    # a point of the back pad: t up the pad, depth behind its front
LOW, TOP = .345, 1.300                                                   # ends of the back pad, along `up`
mid = on((LOW + TOP) / 2, T / 2); seat0, seat1 = -.335, .035
pads = [(mid, (.29, TOP - LOW, T), math.pi / 2 - LEAN), (Vector((0, (seat0 + seat1) / 2, SEAT - T / 2)), (.31, seat1 - seat0, T), 0)]
box('IPad', pads, 'EVS_Pad', .024, 5)
b0, b1 = on(LOW + .06, T + .028), on(TOP - .16, T + .028); hinge = Vector((0, .02, SEAT - T - .030))
f = [bar(b0, b1), bar((0, seat0 + .04, SEAT - T - .026), (0, .16, SEAT - T - .026)), bar((0, -.17, SEAT - T - .03), (0, -.17, .05)), bar((0, -.20, .055), (0, .86, .055), .055, .05), bar((0, .60, .06), on(.80, T + .03)), bar((0, .10, .06), (0, .10, SEAT - T - .03))]
f += [((0, y, .030), (w, .06, .05), 0) for y, w in ((-.20, .46), (.86, .52))] + [((x, y, .026), (.022, .068, .052), 0) for y, w in ((-.20, .23), (.86, .26)) for x in (-w, w)]
box('IFrame', f, 'EVS_Frame', .005, 3); print('BENCH ok'); bpy.ops.wm.save_as_mainfile(filepath=out)
