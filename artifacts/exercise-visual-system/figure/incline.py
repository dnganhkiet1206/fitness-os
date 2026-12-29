"""Incline dumbbell press on the hand-made figure: back on a pad set to 45 degrees, seat flat, feet on the floor. The dumbbells come
down beside the upper chest, elbows a little below the shoulders and about halfway out from the ribs, forearms upright, and go straight
up until they are above the shoulders. frame(i): i 0..100 = lowering (0 arms straight); same path back."""
import numpy as np
from db import *

LEAN, SEAT, SIT = 45, .430, .157                 # pad from upright; top of the seat; hip joint above it
ANKLE = A([.235, -.45, J['ankle'][2]]); TOE = 16
LOW, HIGH = -24, 84                              # upper arm above level at the bottom and at the top, degrees
SIDE = (62, 62)                                  # upper arm out from straight ahead seen from above, bottom and top, degrees
OUT, IN = 2, 5                                   # forearm: a little outward at the bottom, inward only near the top
TURN = (16, 8)                                   # palms towards the feet, turned in, degrees
timeline = rep(2.0, .3, 1.6, names=('top', 'down', 'bottom', 'up'))


def body():
    M = trunk(about(X, -LEAN), look=5, raise_=2, back=5.); h = pt(M['pelvis'], J['hip']); move(M, A([0, -h[1], SEAT + SIT - h[2]])); t = np.radians(TOE); return leg(M, ANKLE, A([np.sin(t), -np.cos(t), 0]), A([.20, -.6, 1.]))


def pose(u):
    M = body(); mid = lambda a, b: a + (b - a) * u; t = np.radians(mid(*TURN)); palm = A([-np.sin(t), -np.cos(t), 0]); a = U(np.cross(palm, UP)); a = a if a[0] < 0 else -a
    e, p = np.radians(mid(LOW, HIGH)), np.radians(mid(*SIDE)); up = A([np.cos(e) * np.sin(p), -np.cos(e) * np.cos(p), np.sin(e)])
    w = np.radians(OUT - (OUT + IN) * smooth(max((u - .1) / .9, 0)) ** 1.6); fore = A([np.sin(w), 0, np.cos(w)]); k = np.radians(TILT); hd = U(UP * np.cos(k) + a * np.sin(k)); return (M, *arm(M, up, fore, palm, A([-.6, .4, 1.]), hd))


def at_(i): return pose(1 - smooth(min(max(i, 0), 100) / 100))
def marks(i): return at_(i)[1:]
def frame(i): r = at_(i); return r[0], r[1], np.eye(3)
