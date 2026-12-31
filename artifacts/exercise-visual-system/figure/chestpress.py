"""Machine chest press on the hand-made figure: sitting against the back pad, handles level with the middle of the chest. The two handles are one
lever that turns low at the floor in front of the seat, so they travel forward in a very flat arc. frame(i): i 0..100 = pressing; same path back."""
import numpy as np
from db import *
from pecfly import SEAT, SIT, HIPS, LEAN, FEET, TOES, body as sit

WIDE, HIGH = .355, .945                           # middle of the hands from the middle; height of the handles at the start
NEAR, FAR = -.135, -.535                          # handles at the start, close to the chest so that it is stretched, and with the arms almost straight
AXLE, BACK = .130, (46, 26)                          # height of the lever's axle; the hand laid back from the way of the push, degrees
ONE, TOOL = True, 'chest_lever'                   # one lever in place of a pair of dumbbells
timeline = rep(1.2, .3, 2.2, .5, ('ready', 'push', 'squeeze', 'close'))
PIVOT = A([0, (NEAR + FAR) / 2, AXLE]); ARM = ((NEAR - PIVOT[1]) ** 2 + (HIGH - AXLE) ** 2) ** .5; SWING = np.degrees(np.arcsin((NEAR - PIVOT[1]) / ARM))


def lever(u): t = np.radians(SWING * (1 - 2 * u)); return A([0, np.sin(t), np.cos(t)])
def pose(u):
    M = sit(.35 + .55 * u); c = PIVOT + lever(u) * ARM + X * WIDE; t = np.radians(BACK[0] + (BACK[1] - BACK[0]) * u); s = pt(M['clavicle'], J['shoulder']); push = U(A([0, c[1] - .28, (c[2] - s[2]) * .4 + .02])); over = np.cross(X, push); over = over if over[2] > 0 else -over
    hand_ = push * np.cos(t) + over * np.sin(t); palm = U(push * np.sin(t) - over * np.cos(t)); up, fore, hd = reach(M, c, -X, palm, A([1., .25, -.85])); return M, arm(M, up, fore, palm, A([-.4, -.6, .7]), hd)


def marks(i): u = smooth(min(max(i, 0), 100) / 100); return PIVOT + lever(u) * ARM, X, lever(u)
def frame(i): return pose(smooth(min(max(i, 0), 100) / 100))[0], marks(i)[0], np.eye(3)
