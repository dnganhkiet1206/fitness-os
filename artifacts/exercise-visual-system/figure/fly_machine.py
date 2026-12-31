"""Chest fly machine for the figure screen, hand-made: the seat with its frame, and the arm of one side.
Blender -b -P fly_machine.py -- <out.blend> ; then export_stand.py <out folder> <key> <objects>:
  fly_seat FPad,FFrame,FMetal,FStack,FLoad | fly_arm APad,AFrame,AMetal
The arm is modelled at the middle of its handle: x up the handle, z away from the pivot; it is flat, so the same one serves both sides."""
import bpy, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from machine_parts import *
start()
# the numbers of pecfly.py
PX, PY, HZ, REACH = .183, .051, .966, .598
RAISE = .665                                            # the arm's level above the handle
_t = math.radians(6)
def seat_pad(b): box(b, (0, -.045, .417), (.40, .40, .066)); turned_box(b, (0, .211, .80), (.34, .066, .62), 5)
def seat_frame(b):
    box(b, (0, -.03, .372), (.26, .30, .024)); box(b, (0, -.02, .20), (.07, .07, .34)); box(b, (0, .18, .030), (.08, .80, .06)); box(b, (0, -.20, .030), (.46, .07, .06)); box(b, (0, .60, .030), (.62, .08, .06))
    box(b, (0, .375, .93), (.08, .08, 1.80)); box(b, (0, .30, .66), (.06, .15, .06)); box(b, (0, .33, .98), (.06, .10, .06)); box(b, (0, .21, HZ + RAISE + .110), (.08, .41, .07)); box(b, (0, PY, HZ + RAISE + .110), (PX * 2 + .09, .09, .07))
    for x in (-1, 1): rod(b, (x * PX, PY, HZ + RAISE + .074), (x * PX, PY, HZ + RAISE + .150), .044, 40); box(b, (x * .17, .60, .90), (.045, .045, 1.74))
    box(b, (0, .60, 1.77), (.40, .10, .05)); box(b, (0, .49, 1.77), (.08, .26, .05))
def seat_metal(b):
    for x in (-1, 1): rod(b, (x * .085, .60, .06), (x * .085, .60, 1.75), .010); rod(b, (x * PX, PY, HZ + RAISE + .030), (x * PX, PY, HZ + RAISE + .076), .022)
    rod(b, (0, .60, .66), (0, .60, 1.75), .004)
def plates(a, z):
    def make(b):
        for k in range(a, z): box(b, (0, .60, .085 + k * .040), (.27, .10, .037))
    return make
def arm_pad(b): rod(b, (-.066, 0, 0), (.070, 0, 0), .0160)
def arm_frame(b):
    pts = [(.150, 0, 0), (.30, 0, .030), (.50, 0, .015), (RAISE - .03, 0, -.075), (RAISE, 0, -.17), (RAISE, 0, -REACH)]
    for p, q in zip(pts, pts[1:]): rod(b, p, q, .021)
    for p in pts[1:-1]: bmesh.ops.create_uvsphere(b, u_segments=32, v_segments=18, radius=.021, matrix=Matrix.Translation(p))
    rod(b, (RAISE - .034, 0, -REACH), (RAISE + .034, 0, -REACH), .040, 40)
def arm_metal(b): rod(b, (-.074, 0, 0), (.155, 0, 0), .0125); rod(b, (-.080, 0, 0), (-.070, 0, 0), .0185); rod(b, (.074, 0, 0), (.084, 0, 0), .0185)
mesh('FPad', seat_pad, 'EVS_Pad', .016); mesh('FFrame', seat_frame, 'EVS_Frame', .005); mesh('FMetal', seat_metal, 'EVS_Metal'); mesh('FStack', plates(0, 8), 'EVS_Pad', .004); mesh('FLoad', plates(8, 14), 'EVS_Pad', .004)      # FLoad: the plates the app lifts with the handles
mesh('APad', arm_pad, 'EVS_Pad', .002); mesh('AFrame', arm_frame, 'EVS_Frame'); mesh('AMetal', arm_metal, 'EVS_Metal', .001)
save()
