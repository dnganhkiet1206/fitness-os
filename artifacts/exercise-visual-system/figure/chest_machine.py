"""Chest press machine for the figure screen, hand-made: the seat with its frame, and the lever that carries both handles.
Blender -b -P chest_machine.py -- <out.blend> ; then export_stand.py <out folder> <key> <objects>:
  chest_seat FPad,FFrame,FMetal,FStack,FLoad | chest_lever LPad,LFrame,LMetal
The lever is modelled at the middle between its handles: x along them, z away from the axle."""
import bpy, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from machine_parts import *
start()
# the numbers of chestpress.py
AY, AZ, ARM, GX, SX = -.3615, .130, .8333, .355, .462
def seat_pad(b): box(b, (0, -.045, .417), (.40, .40, .066)); turned_box(b, (0, .211, .80), (.34, .066, .62), 5)
def seat_frame(b):
    box(b, (0, -.03, .372), (.26, .30, .024)); box(b, (0, -.02, .20), (.07, .07, .34)); box(b, (0, .24, .030), (.08, .72, .06)); box(b, (0, .60, .030), (.62, .08, .06)); box(b, (0, .30, .030), (SX * 2 + .06, .07, .06))
    box(b, (0, .375, .62), (.08, .08, 1.18)); box(b, (0, .30, .66), (.06, .15, .06)); box(b, (0, .33, .98), (.06, .10, .06))
    for x in (-1, 1):
        box(b, (x * SX, (AY - .05 + .32) / 2, .030), (.06, .37 + .05 - AY - .05, .06)); box(b, (x * (SX + .045), AY, .095), (.022, .10, .15)); box(b, (x * (SX - .045), AY, .095), (.022, .10, .15)); box(b, (x * .17, .60, .66), (.045, .045, 1.26))
    box(b, (0, .60, 1.30), (.40, .10, .05)); box(b, (0, .49, 1.185), (.08, .20, .05)); box(b, (0, .575, 1.24), (.08, .05, .12))
def seat_metal(b):
    for x in (-1, 1): rod(b, (x * .085, .60, .06), (x * .085, .60, 1.28), .010); rod(b, (x * (SX - .066), AY, AZ), (x * (SX + .066), AY, AZ), .017)
    rod(b, (0, .60, .66), (0, .60, 1.28), .004)
def plates(a, z):
    def make(b):
        for k in range(a, z): box(b, (0, .60, .085 + k * .040), (.27, .10, .037))
    return make
def grips(b):
    for x in (-1, 1): rod(b, (x * (GX - .070), 0, 0), (x * (GX + .068), 0, 0), .0160)
def lever(b):
    for x in (-1, 1):
        pts = [(x * SX, 0, -.018), (x * SX, 0, -.40), (x * SX, 0, -ARM)]
        for p, q in zip(pts, pts[1:]): rod(b, p, q, .0215)
        bmesh.ops.create_uvsphere(b, u_segments=32, v_segments=18, radius=.0215, matrix=Matrix.Translation(pts[0])); rod(b, (x * (SX - .030), 0, -ARM), (x * (SX + .030), 0, -ARM), .036, 40)
def lever_metal(b):
    for x in (-1, 1): rod(b, (x * (GX - .078), 0, 0), (x * SX, 0, -.004), .0125); rod(b, (x * (GX - .084), 0, 0), (x * (GX - .074), 0, 0), .0185); rod(b, (x * (GX + .072), 0, 0), (x * (GX + .082), 0, 0), .0185)
mesh('FPad', seat_pad, 'EVS_Pad', .016); mesh('FFrame', seat_frame, 'EVS_Frame', .005); mesh('FMetal', seat_metal, 'EVS_Metal'); mesh('FStack', plates(0, 8), 'EVS_Pad', .004); mesh('FLoad', plates(8, 14), 'EVS_Pad', .004)      # FLoad: the plates the app lifts with the handles
mesh('LPad', grips, 'EVS_Pad', .002); mesh('LFrame', lever, 'EVS_Frame'); mesh('LMetal', lever_metal, 'EVS_Metal', .001)
save()
