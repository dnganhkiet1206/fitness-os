"""The cable machine for the figure screen, hand-made: a tower with a weight stack and an arm that carries the cable over two wheels, a seat with
thigh pads, and the bars that hang on the cable. The upper part of the stack is a model of its own: the app lifts it as the cable is pulled.
Blender -b -P cable_tower.py -- <out.blend> ; then export_stand.py <out folder> <key> <objects>:
  cable_tower TFrame,TMetal,TStack | cable_load LStack,LMetal | lat_seat SPad,SFrame | lat_bar BBar,BGrip | cable_bar CBar,CGrip
  row_tower RFrame,RMetal,RStack | row_seat GPad,GPlate,GFrame | v_handle VBar,VGrip | v_bar WBar,WGrip | low_tower QFrame,QMetal,QStack | curl_bar UBar,UGrip"""
import bpy, sys, bmesh, math
from mathutils import Matrix, Vector as V
out = sys.argv[sys.argv.index('--') + 1]; s = bpy.context.scene
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
PULL, TOP, COL, WHEEL = 0., 2.165, -.95, .055         # the cable leaves the front wheel above y = PULL; height of its level part; the stack hangs at y = COL
N, T, GAP, LOW = 14, .030, .0025, .11                  # plates: how many, how thick, gap, height of the lowest
LIFT = 6                                               # how many of them are lifted


def mesh(name, make, look, bevel=0.):
    b = bmesh.new(); make(b); bmesh.ops.recalc_face_normals(b, faces=b.faces); m = bpy.data.meshes.new(name); b.to_mesh(m); o = bpy.data.objects.new(name, m); s.collection.objects.link(o)
    m.materials.append(bpy.data.materials.get(look) or bpy.data.materials.new(look))
    if bevel: v = o.modifiers.new('b', 'BEVEL'); v.width = bevel; v.segments = 3; v.limit_method = 'ANGLE'; bpy.context.view_layer.objects.active = o; bpy.ops.object.select_all(action='DESELECT'); o.select_set(True); bpy.ops.object.modifier_apply(modifier='b')
    for q in m.polygons: q.use_smooth = True
    m.set_sharp_from_angle(angle=.6); return o
def box(b, c, size): r = bmesh.ops.create_cube(b, size=1.); bmesh.ops.transform(b, verts=r['verts'], matrix=Matrix.Translation(c) @ Matrix.Diagonal((*size, 1)))
def rod(b, p, q, r, n=28): p, q = V(p), V(q); bmesh.ops.create_cone(b, cap_ends=True, segments=n, radius1=r, radius2=r, depth=(q - p).length, matrix=Matrix.Translation((p + q) / 2) @ (q - p).to_track_quat('Z', 'Y').to_matrix().to_4x4())


def tower(b):
    for x in (-.19, .19): box(b, (x, COL, (TOP + .05) / 2), (.05, .07, TOP + .05))
    box(b, (0, COL, TOP + .055), (.43, .08, .06)); box(b, (0, COL, .03), (.62, .09, .06))
    box(b, (0, (COL + PULL) / 2 - .02, TOP + .053), (.06, PULL - COL + .06, .06))                     # the arm above the head
    box(b, (0, (COL - .06) / 2 - .02, .025), (.07, -COL - .02, .05))                                  # floor beam towards the seat
    for y in (PULL - WHEEL, COL + WHEEL):
        for x in (-.017, .017): box(b, (x, y, TOP - .028), (.006, .05, .125))
def tower_metal(b):
    for x in (-.075, .075): rod(b, (x, COL, .05), (x, COL, TOP + .03), .0095)
    for y in (PULL - WHEEL, COL + WHEEL): rod(b, (-.012, y, TOP - WHEEL), (.012, y, TOP - WHEEL), WHEEL - .003, 48); rod(b, (-.026, y, TOP - WHEEL), (.026, y, TOP - WHEEL), .010)
    rod(b, (0, PULL - WHEEL, TOP), (0, COL + WHEEL, TOP), .0032, 12)
def plates(k0, k1):
    def make(b):
        for k in range(k0, k1): box(b, (0, COL, LOW + (k + .5) * T + k * GAP), (.285, .105, T))
    return make
top = LOW + N * (T + GAP)
def load_metal(b): rod(b, (0, COL, top - .03), (0, COL, top + .05), .013); rod(b, (.0, COL + .05, LOW + (N - LIFT + .5) * (T + GAP)), (.0, COL + .085, LOW + (N - LIFT + .5) * (T + GAP)), .009)      # stem of the stack, and the pin
def seat_pad(b): box(b, (0, .05, .425), (.36, .40, .060)); [rod(b, (x * .045, -.175, .676), (x * .300, -.175, .676), .052, 40) for x in (-1, 1)]
def seat_frame(b): box(b, (0, .06, .21), (.07, .10, .38)); box(b, (0, .05, .385), (.20, .30, .022)); box(b, (0, -.02, .025), (.07, .56, .05)); box(b, (0, .25, .025), (.46, .07, .05)); box(b, (0, -.215, .36), (.044, .044, .66)); box(b, (0, -.195, .676), (.05, .07, .05)); rod(b, (-.31, -.175, .676), (.31, -.175, .676), .012)
def bar(b):
    for x in (-1, 1): rod(b, (0, 0, 0), (x * .455, 0, 0), .0135); rod(b, (x * .4535, 0, 0), (x * .600, 0, -.062), .0135)
    for x in (-.4535, .4535): bmesh.ops.create_uvsphere(b, u_segments=28, v_segments=16, radius=.0135, matrix=Matrix.Translation((x, 0, 0)))      # the bend, closed
    rod(b, (0, 0, 0), (0, 0, .050), .010); rod(b, (-.022, 0, 0), (.022, 0, 0), .020)
def bar_grip(b):
    for x in (-1, 1): rod(b, (x * .270, 0, 0), (x * .425, 0, 0), .0148); rod(b, (x * .480, 0, -.011), (x * .602, 0, -.063), .0155)
def short(b):
    rod(b, (-.290, 0, 0), (.290, 0, 0), .0135); rod(b, (0, 0, 0), (0, 0, .050), .010); rod(b, (-.022, 0, 0), (.022, 0, 0), .020)
    for x in (-1, 1): rod(b, (x * .290, 0, 0), (x * .298, 0, 0), .019)
def short_grip(b):
    for x in (-1, 1): rod(b, (x * .155, 0, 0), (x * .286, 0, 0), .0148)
def slope(b, x, p, q, r): t = math.radians(22); rod(b, (x * p * math.cos(t), 0, -p * math.sin(t)), (x * q * math.cos(t), 0, -q * math.sin(t)), r)      # vpush.py: the arms of the V bar slope down and outwards
def wbar(b):
    for x in (-1, 1): slope(b, x, 0, .226, .0135); slope(b, x, .226, .234, .020); slope(b, x, .088, .095, .019)
    bmesh.ops.create_uvsphere(b, u_segments=28, v_segments=16, radius=.0205, matrix=Matrix.Translation((0, 0, 0))); rod(b, (0, 0, 0), (0, 0, .050), .010)
def wbar_grip(b):
    for x in (-1, 1): slope(b, x, .095, .226, .0148)
RTOP, LOWY, LOWZ, HIGHY = 1.60, -.830, .710, -.9175          # the low cable for rowing: top of the fall, the low wheel, the small wheel on top
def row_tower(b):
    for x in (-.19, .19): box(b, (x, COL, RTOP / 2), (.05, .07, RTOP))
    box(b, (0, COL, RTOP + .03), (.43, .09, .06)); box(b, (0, COL, .03), (.62, .09, .06)); box(b, (0, COL + .045, LOWZ), (.43, .02, .05))
    for x in (-.018, .018): box(b, (x, LOWY - .040, LOWZ), (.006, .125, .045))
def row_metal(b):
    for x in (-.075, .075): rod(b, (x, COL, .05), (x, COL, RTOP + .01), .0095)
    rod(b, (-.012, LOWY, LOWZ), (.012, LOWY, LOWZ), WHEEL - .003, 48); rod(b, (-.027, LOWY, LOWZ), (.027, LOWY, LOWZ), .010); rod(b, (-.010, HIGHY, RTOP), (.010, HIGHY, RTOP), .0295, 40)
    rod(b, (0, LOWY - WHEEL, LOWZ), (0, HIGHY + .0325, RTOP), .0032, 12)
ANK, SLOPE, SOLE = V((.125, -.738, .290)), math.radians(62), .088                                      # the foot plates lie under the soles of cablerow.py
def row_pad(b): box(b, (0, .09, .390), (.30, .56, .060))
def row_plates(b):
    toe, up = V((0, -math.cos(SLOPE), math.sin(SLOPE))), V((0, math.sin(SLOPE), math.cos(SLOPE)))
    for x in (-1, 1):
        r = bmesh.ops.create_cube(b, size=1.); c = V((x * (ANK.x + .012), ANK.y, ANK.z)) - up * (SOLE + .011) + toe * .055; bmesh.ops.transform(b, verts=r['verts'], matrix=Matrix.Translation(c) @ Matrix((( 1, 0, 0), (0, -toe.y, up.y), (0, -toe.z, up.z))).to_4x4() @ Matrix.Diagonal((.135, .300, .022, 1)))
def row_frame(b):
    toe, up = V((0, -math.cos(SLOPE), math.sin(SLOPE))), V((0, math.sin(SLOPE), math.cos(SLOPE))); c = V((0, ANK.y, ANK.z)) - up * (SOLE + .036) + toe * .03
    box(b, (0, .09, .350), (.18, .46, .022)); box(b, (0, .22, .18), (.07, .07, .33)); box(b, (0, .22, .025), (.46, .07, .05)); box(b, (0, -.10, .18), (.06, .06, .33)); box(b, (0, -.49, .025), (.07, 1.45, .05))
    box(b, (0, c.y, c.z), (.36, .035, .035)); box(b, (0, c.y - .01, c.z / 2), (.055, .055, c.z))
def v_bar(b):
    t = math.radians(20); a = V((0, -math.sin(t), math.cos(t))); eye = V((0, -.070, 0))
    for x in (-1, 1):
        for q in (-1, 1): p = V((x * .082, 0, 0)) + a * q * .066; rod(b, eye, p, .0062, 20); bmesh.ops.create_uvsphere(b, u_segments=24, v_segments=14, radius=.0128, matrix=Matrix.Translation(p))
        rod(b, V((x * .082, 0, 0)) - a * .066, V((x * .082, 0, 0)) + a * .066, .0125)
    rod(b, (0, -.060, 0), (0, -.088, 0), .011)
def v_grip(b):
    t = math.radians(20); a = V((0, -math.sin(t), math.cos(t)))
    for x in (-1, 1): rod(b, V((x * .082, 0, 0)) - a * .058, V((x * .082, 0, 0)) + a * .058, .0148)
mesh('RFrame', row_tower, 'EVS_Frame', .006); mesh('RMetal', row_metal, 'EVS_Metal'); mesh('RStack', plates(0, N - LIFT), 'EVS_Pad', .004); mesh('GPad', row_pad, 'EVS_Pad', .016); mesh('GPlate', row_plates, 'EVS_Pad', .004); mesh('GFrame', row_frame, 'EVS_Frame', .005); mesh('VBar', v_bar, 'EVS_Metal'); mesh('VGrip', v_grip, 'EVS_Pad', .002)
def curl_bar(b):
    rod(b, (-.290, 0, 0), (.290, 0, 0), .0135); rod(b, (0, 0, 0), (0, 0, -.050), .010); rod(b, (-.022, 0, 0), (.022, 0, 0), .020)      # the short bar with its eye below
    for x in (-1, 1): rod(b, (x * .290, 0, 0), (x * .298, 0, 0), .019)
mesh('UBar', curl_bar, 'EVS_Metal'); mesh('UGrip', short_grip, 'EVS_Pad', .002)
LOWZ = .160; mesh('QFrame', row_tower, 'EVS_Frame', .006); mesh('QMetal', row_metal, 'EVS_Metal'); mesh('QStack', plates(0, N - LIFT), 'EVS_Pad', .004)      # the rowing tower with its wheel just above the floor
mesh('TFrame', tower, 'EVS_Frame', .006); mesh('TMetal', tower_metal, 'EVS_Metal'); mesh('TStack', plates(0, N - LIFT), 'EVS_Pad', .004)
mesh('LStack', plates(N - LIFT, N), 'EVS_Pad', .004); mesh('LMetal', load_metal, 'EVS_Metal')
mesh('SPad', seat_pad, 'EVS_Pad', .016); mesh('SFrame', seat_frame, 'EVS_Frame', .005)
mesh('WBar', wbar, 'EVS_Metal', .001); mesh('WGrip', wbar_grip, 'EVS_Pad', .001)
mesh('CBar', short, 'EVS_Metal'); mesh('CGrip', short_grip, 'EVS_Pad', .002)
mesh('BBar', bar, 'EVS_Metal'); mesh('BGrip', bar_grip, 'EVS_Pad', .002)
print('TOWER load top', round(top + .05, 3)); bpy.ops.wm.save_as_mainfile(filepath=out)
