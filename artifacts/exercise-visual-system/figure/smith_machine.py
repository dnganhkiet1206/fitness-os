"""Smith machine for the figure screen, hand-made: the frame with its rails, and the bar with its slides and plates.
Blender -b -P smith_machine.py -- <out.blend> ; then export_stand.py <out folder> <key> <objects>:
  smith_frame MFrame,MMetal,MPad | smith_bar SBar,SSleeve,SPlates
The bar is modelled at its own middle, x along it, z up."""
import bpy, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from machine_parts import *
start()
YB, RX, RAIL, POST, TOP = .219, .600, .060, .190, 2.10       # the bar's place in smithsquat.py; rail from the middle, and behind the bar; the post behind the bar; height of the frame
def frame(b):
    for x in (-1, 1):
        box(b, (x * RX, YB + POST, TOP / 2 + .03), (.055, .080, TOP - .06)); box(b, (x * RX, YB - .02, .030), (.075, 1.30, .060))
        for z in (.12, TOP - .07): box(b, (x * RX, YB + (RAIL + POST) / 2 - .02, z), (.050, POST - RAIL + .075, .050))
    box(b, (0, YB + POST, TOP), (RX * 2 + .055, .080, .060)); box(b, (0, YB + .58, .030), (RX * 2, .070, .060)); box(b, (0, YB + POST, 1.72), (RX * 2, .045, .045))
def metal(b):
    for x in (-1, 1):
        rod(b, (x * RX, YB + RAIL, .10), (x * RX, YB + RAIL, TOP - .05), .0135)
        for k in range(9): rod(b, (x * RX, YB + POST - .075, .62 + .14 * k), (x * RX, YB + POST - .030, .62 + .14 * k), .0085)
def stops(b):
    for x in (-1, 1): rod(b, (x * RX, YB + RAIL, .66), (x * RX, YB + RAIL, .74), .030, 40)
def bar(b):
    rod(b, (-.99, 0, 0), (.99, 0, 0), .0145, 40)
    for x in (-1, 1): rod(b, (x * .665, 0, 0), (x * .985, 0, 0), .0245, 40); rod(b, (x * .665, 0, 0), (x * .680, 0, 0), .036, 40); rod(b, (x * .700, 0, 0), (x * .757, 0, 0), .044, 48)
def slides(b):
    for x in (-1, 1): rod(b, (x * RX, RAIL, -.065), (x * RX, RAIL, .065), .0290, 40); box(b, (x * RX, RAIL / 2 - .008, 0), (.046, RAIL + .010, .058)); box(b, (x * (RX - .031), .012, .004), (.010, .062, .040))
def plates(b):
    for x in (-1, 1): rod(b, (x * .705, 0, 0), (x * .752, 0, 0), .212, 96)
mesh('MFrame', frame, 'EVS_Frame', .005); mesh('MMetal', metal, 'EVS_Metal'); mesh('MPad', stops, 'EVS_Pad', .004)
mesh('SBar', bar, 'EVS_Metal', .001); mesh('SSleeve', slides, 'EVS_Frame', .003); mesh('SPlates', plates, 'EVS_Pad', .010)
save()
