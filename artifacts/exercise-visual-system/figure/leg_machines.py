"""Leg machines for the figure screen, hand-made: seats that stand still, and the part that turns or slides with the legs.
Blender -b -P leg_machines.py -- <out.blend> ; then export_stand.py <out folder> <key> <objects>:
  ext_seat XPad,XGrip,XFrame,XMetal | ext_lever LPad,LFrame,LMetal,LPlate   (the lever at its pivot: z along the shins, y towards their front)
  scurl_seat XPad,XGrip,XFrame,XMetal,TPad,TFrame   (seated leg curl: the same seat with a pad over the thighs; its lever is curl_lever)
  press_seat PPad,PGrip,PFrame,PMetal | press_sled SBoard,SFrame,SMetal,SPlates   (the sled at the middle of its foot plate: z up the rails)
  curl_bench CPad,CGrip,CFrame,CMetal | curl_lever KPad,KFrame,KMetal,KPlate   (as ext_lever, the roller behind the shins)"""
import bpy, sys, bmesh, math
from mathutils import Matrix, Vector as V
out = sys.argv[sys.argv.index('--') + 1]; s = bpy.context.scene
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


# leg extension: the numbers of legext.py
PIV, LEAN = V((0, -.368, .626)), 14; _a = math.radians(LEAN); N_, T_, O_ = V((0, math.cos(_a), -math.sin(_a))), V((0, math.sin(_a), math.cos(_a))), V((0, .06, .648)); GRIP, AX = V((.270, .015, .585)), V((0, -.85, .53)).normalized()
def ext_pad(b): box(b, (0, -.035, .525), (.42, .41, .070)); turned_box(b, O_ + N_ * (.121 + .034) + T_ * .285, (.36, .068, .56), LEAN)
def ext_grips(b):
    for x in (-1, 1): c = V((x * GRIP.x, GRIP.y, GRIP.z)); rod(b, c - AX * .062, c + AX * .066, .0150)
def ext_frame(b):
    box(b, (0, .0, .478), (.30, .34, .026)); box(b, (0, .08, .25), (.08, .08, .44)); box(b, (0, .14, .030), (.08, .78, .06)); box(b, (0, -.22, .030), (.52, .07, .06)); box(b, (0, .50, .030), (.52, .07, .06))
    turned_box(b, O_ + N_ * .215 + T_ * .13, (.07, .045, .62), LEAN); box(b, (0, .22, .35), (.06, .22, .05))
    box(b, (-.195, -.07, .478), (.10, .06, .026)); box(b, (-.236, -.235, .545), (.014, .34, .115)); r = bmesh.ops.create_cone(b, cap_ends=True, segments=40, radius1=.058, radius2=.058, depth=.016, matrix=Matrix.Translation((-.236, PIV.y, PIV.z)) @ Matrix.Rotation(math.pi / 2, 4, 'Y'))
def ext_metal(b):
    for x in (-1, 1):
        low = V((x * GRIP.x, GRIP.y, GRIP.z)) - AX * .070; rod(b, low, V((x * GRIP.x, GRIP.y, GRIP.z)) + AX * .070, .0125); rod(b, low, (low.x, low.y, .478), .0125); bmesh.ops.create_uvsphere(b, u_segments=24, v_segments=14, radius=.0125, matrix=Matrix.Translation(low))
        bmesh.ops.create_uvsphere(b, u_segments=24, v_segments=14, radius=.0125, matrix=Matrix.Translation((low.x, low.y, .478))); rod(b, (low.x, low.y, .478), (x * .13, low.y, .478), .0125)
    rod(b, (-.228, PIV.y, PIV.z), (-.290, PIV.y, PIV.z), .018)
TY, TZ = -.275, .757                                   # seated leg curl: the roller that holds the thighs down
def thigh_pad(b): rod(b, (-.222, TY, TZ), (.222, TY, TZ), .048, 48)
def thigh_frame(b):
    box(b, (.195, -.07, .478), (.10, .06, .026)); box(b, (.236, -.190, .525), (.014, .29, .10))
    for x in (-1, 1): box(b, (x * .240, TY, .655), (.018, .046, .240)); rod(b, (x * .229, TY, TZ), (x * .254, TY, TZ), .030, 40)
mesh('TPad', thigh_pad, 'EVS_Pad', .010); mesh('TFrame', thigh_frame, 'EVS_Frame', .004)
FAR, OUT, PEG = .325, .096, .215                       # the roller along the shins and in front of them; the plate's peg
def lever_pad(b): rod(b, (-.205, OUT, FAR), (.205, OUT, FAR), .046, 48)
def lever_frame(b):
    box(b, (-.262, 0, FAR / 2 - .02), (.026, .050, FAR + .09)); box(b, (-.262, OUT / 2, FAR), (.026, OUT + .05, .044)); rod(b, (-.249, 0, 0), (-.275, 0, 0), .046, 40)
def lever_metal(b): rod(b, (-.250, OUT, FAR), (.214, OUT, FAR), .012); rod(b, (-.275, 0, PEG), (-.372, 0, PEG), .0125); rod(b, (-.352, 0, PEG), (-.362, 0, PEG), .024)
def lever_plate(b): rod(b, (-.292, 0, PEG), (-.330, 0, PEG), .150, 96); rod(b, (-.286, 0, PEG), (-.336, 0, PEG), .040, 48)
mesh('XPad', ext_pad, 'EVS_Pad', .016); mesh('XGrip', ext_grips, 'EVS_Pad', .002); mesh('XFrame', ext_frame, 'EVS_Frame', .005); mesh('XMetal', ext_metal, 'EVS_Metal')
mesh('LPad', lever_pad, 'EVS_Pad', .010); mesh('LFrame', lever_frame, 'EVS_Frame', .005); mesh('LMetal', lever_metal, 'EVS_Metal'); mesh('LPlate', lever_plate, 'EVS_Pad', .008)


# 45-degree leg press: the numbers of legpress.py
_b = math.radians(60); PN, PT, PO = V((0, math.cos(_b) * 1., -math.sin(_b))), V((0, math.sin(_b), math.cos(_b))), V((0, .22, .44)); q_ = math.sqrt(.5); RAIL, OVER = V((0, -q_, q_)), V((0, q_, q_)); SIDE, LOW = .315, -.25
def slab(b, c, size, deg): turned_box(b, c, size, deg)
def press_pad(b): slab(b, PO + PN * .156 + PT * .43, (.40, .070, .92), 60); slab(b, PO + PN * .086 + PT * .775, (.26, .076, .20), 60); slab(b, PO - PT * .127 + PN * .02, (.40, .25, .064), 60)
def press_grips(b):
    ax = (-PN + PT * .30).normalized()
    for x in (-1, 1): c = PO - PT * .095 - PN * .030 + V((x * .285, 0, 0)); rod(b, c - ax * .062, c + ax * .066, .0150)
def beam(b, p, q, w, h):
    """A square tube between two points in one upright plane."""
    p, q = V(p), V(q); m = q - p; r = bmesh.ops.create_cube(b, size=1.); bmesh.ops.transform(b, verts=r['verts'], matrix=Matrix.Translation((p + q) / 2) @ Matrix.Rotation(math.atan2(m.z, m.y), 4, 'X') @ Matrix.Diagonal((w, m.length, h, 1)))
def press_frame(b):
    a, z = PO + RAIL * .12 + OVER * LOW, PO + RAIL * 1.42 + OVER * LOW
    for x in (-1, 1):
        beam(b, (x * SIDE, z.y - .03, .030), (x * SIDE, .86, .030), .06, .06); beam(b, (x * SIDE, z.y, .03), (x * SIDE, z.y, z.z + .01), .06, .06); beam(b, (x * SIDE, a.y, .03), (x * SIDE, a.y, a.z + .01), .06, .06)
        k = PO + PT * .62 + PN * .215; beam(b, (x * .13, k.y, .03), (x * .13, k.y, k.z), .05, .05); beam(b, PO + PN * .215 - PT * .12 + V((x * .13, 0, 0)), PO + PN * .215 + PT * .80 + V((x * .13, 0, 0)), .05, .045)
        s = PO - PT * .165 + PN * .10; beam(b, (x * .13, s.y, .03), (x * .13, s.y, s.z), .05, .05)
        for y in (s.y, k.y): box(b, (x * .22, y, .030), (.20, .06, .06))
    box(b, (0, s.y, .030), (.30, .06, .06)); box(b, (0, k.y, .030), (.30, .06, .06)); box(b, (0, z.y, .030), (SIDE * 2, .06, .06)); box(b, (0, z.y, z.z - .02), (SIDE * 2, .06, .06))
def press_metal(b):
    ax = (-PN + PT * .30).normalized()
    for x in (-1, 1):
        rod(b, V((x * SIDE, 0, 0)) + PO + RAIL * .10 + OVER * LOW, V((x * SIDE, 0, 0)) + PO + RAIL * 1.44 + OVER * LOW, .021)
        c = PO - PT * .095 - PN * .030 + V((x * .285, 0, 0)); low = c - ax * .070; rod(b, low, c + ax * .070, .0125); rod(b, low, (low.x, low.y, .05), .0125); bmesh.ops.create_uvsphere(b, u_segments=24, v_segments=14, radius=.0125, matrix=Matrix.Translation(low))
DOWN = -.338                                           # the rails under the middle of the foot plate; here y runs across the rails to the head, z up them
def sled_board(b): t = math.radians(12); r = bmesh.ops.create_cube(b, size=1.); bmesh.ops.transform(b, verts=r['verts'], matrix=Matrix.Rotation(t, 4, 'X') @ Matrix.Translation((0, .03, .013)) @ Matrix.Diagonal((.60, .46, .026, 1)))
def sled_frame(b):
    for x in (-1, 1): box(b, (x * SIDE, DOWN, .10), (.075, .075, .30)); box(b, (x * SIDE, -.12, .085), (.045, .46, .045))
    box(b, (0, .06, .085), (SIDE * 2, .05, .045)); box(b, (0, -.13, .085), (SIDE * 2, .05, .045)); box(b, (0, -.03, .062), (.10, .20, .05))
def sled_metal(b):
    for x in (-1, 1): rod(b, (x * .33, -.13, .085), (x * .545, -.13, .085), .0140); rod(b, (x * .512, -.13, .085), (x * .524, -.13, .085), .026)
def sled_plates(b):
    for x in (-1, 1):
        for q in (.372, .432): rod(b, (x * q, -.13, .085), (x * (q + .048), -.13, .085), .200, 96); rod(b, (x * (q - .004), -.13, .085), (x * (q + .052), -.13, .085), .050, 48)
mesh('PPad', press_pad, 'EVS_Pad', .016); mesh('PGrip', press_grips, 'EVS_Pad', .002); mesh('PFrame', press_frame, 'EVS_Frame', .005); mesh('PMetal', press_metal, 'EVS_Metal')
mesh('SBoard', sled_board, 'EVS_Pad', .006); mesh('SFrame', sled_frame, 'EVS_Frame', .005); mesh('SMetal', sled_metal, 'EVS_Metal'); mesh('SPlates', sled_plates, 'EVS_Pad', .008)


# lying leg curl: the numbers of legcurl.py
CH = V((0, .02, .80)); _f = math.radians(100); HEAD, BELLY = V((0, -math.sin(_f), math.cos(_f))), V((0, math.cos(_f), -math.sin(_f))); CP = V((0, .437, .696)); CG, CA = V((.240, -.809, .452)), V((0, -.25, 1)).normalized()
def lay(b, p, q, x, w, h):
    """A pad whose upper face runs from p to q (y, z), around x."""
    p, q = V((x, *p)), V((x, *q)); m = q - p; n = V((0, m.z, -m.y)).normalized(); n = n if n.z < 0 else -n; beam(b, p + n * h / 2, q + n * h / 2, w, h)
def curl_pad(b):
    a, z = CH + BELLY * .110 + HEAD * .005, CH + BELLY * .133 + HEAD * .45; lay(b, a[1:], z[1:], 0, .30, .070); w = (CP - CH).normalized(); n = V((0, w.z, -w.y)); k = CH + w * .365 + n * .070; lay(b, (CH + BELLY * .108 + w * .0)[1:], k[1:], 0, .42, .070)
    for x in (-1, 1): lay(b, (-.455, .366), (-.685, .410), x * .283, .115, .045)
def curl_grips(b):
    for x in (-1, 1): c = V((x * CG.x, CG.y, CG.z)); rod(b, c - CA * .062, c + CA * .066, .0150)
def curl_frame(b):
    beam(b, (0, -.70, .030), (0, .46, .030), .08, .06); box(b, (0, -.70, .030), (.52, .06, .06)); box(b, (0, .46, .030), (.46, .06, .06))
    beam(b, (0, -.30, .03), (0, -.30, .585), .07, .07); beam(b, (0, .22, .03), (0, .22, .61), .07, .07); beam(b, (0, -.44, .555), (0, .02, .625), .07, .035); beam(b, (0, .0, .630), (0, .34, .600), .07, .035)
    beam(b, (0, -.30, .30), (0, -.62, .30), .06, .05)
    for x in (-1, 1): box(b, (x * .155, -.575, .300), (.31, .05, .05)); box(b, (x * .283, -.575, .325), (.05, .06, .05))
    box(b, (-.125, .30, .612), (.24, .06, .030)); box(b, (-.238, .345, .655), (.014, .20, .110)); rod(b, (-.231, CP.y, CP.z), (-.245, CP.y, CP.z), .058, 40)
def curl_metal(b):
    for x in (-1, 1):
        c = V((x * CG.x, CG.y, CG.z)); low = c - CA * .070; end = V((x * .24, -.575, .300)); rod(b, low, c + CA * .070, .0125); turn_ = V((low.x, low.y, .300)); rod(b, low, turn_, .0125); rod(b, turn_, end, .0125)
        for q in (low, turn_): bmesh.ops.create_uvsphere(b, u_segments=24, v_segments=14, radius=.0125, matrix=Matrix.Translation(q))
    rod(b, (-.228, CP.y, CP.z), (-.290, CP.y, CP.z), .018)
FAR, OUT, PEG = .335, -.092, .215                      # the same lever with its roller behind the shins
mesh('CPad', curl_pad, 'EVS_Pad', .016); mesh('CGrip', curl_grips, 'EVS_Pad', .002); mesh('CFrame', curl_frame, 'EVS_Frame', .005); mesh('CMetal', curl_metal, 'EVS_Metal')
def curl_arm(b): box(b, (-.262, 0, FAR / 2 - .02), (.026, .050, FAR + .09)); box(b, (-.262, OUT / 2, FAR), (.026, -OUT + .05, .044)); rod(b, (-.249, 0, 0), (-.275, 0, 0), .046, 40)
mesh('KPad', lever_pad, 'EVS_Pad', .010); mesh('KFrame', curl_arm, 'EVS_Frame', .005); mesh('KMetal', lever_metal, 'EVS_Metal'); mesh('KPlate', lever_plate, 'EVS_Pad', .008)
print('MACHINES'); bpy.ops.wm.save_as_mainfile(filepath=out)
