"""Machine shoulder press on the hand-made figure: sitting against the back pad, handles just above the shoulders. The two handles are one lever that
turns behind the back at the height of the ears, so they rise in a flat arc beside the head. frame(i): i 0..100 = pressing; same path back."""
import numpy as np
from db import *
from pecfly import body as sit

WIDE = .355                                       # middle of the hands from the middle
LOW, HIGH = 1.215, 1.665                          # height of the handles at the start and with the arms almost straight
PIVOT, ARM = A([0, .52, 1.445]), .580              # the lever's axle, and the handles from it
BACK = (16, 12)                                   # the hand laid back from the way of the push, degrees
ONE, TOOL = True, 'shoulder_lever'                # one lever in place of a pair of dumbbells
timeline = rep(1.2, .3, 2.2, .5, ('ready', 'up', 'squeeze', 'down'))
SWING = [np.arcsin((z - PIVOT[2]) / ARM) for z in (LOW, HIGH)]


def lever(u): t = SWING[0] + (SWING[1] - SWING[0]) * u; return A([0, -np.cos(t), np.sin(t)])
def pose(u):
    M = sit(.35)
    if u > .3: w = smooth((u - .3) / .7); c0 = M['clavicle']; j = pt(M['spine_03'], rest['clavicle'][0]); M['clavicle'] = at(about(A([0, -1., 0]), 11 * w) @ c0[:3, :3], rest['clavicle'][0], j)      # the shoulder blades turn up as the arms rise
    c = PIVOT + lever(u) * ARM + X * WIDE; t = np.radians(BACK[0] + (BACK[1] - BACK[0]) * u); push, over = UP, A([0, 1., 0]); palm = U(push * np.sin(t) - over * np.cos(t))
    up, fore, hd = reach(M, c, -X, palm, A([1., -.45, -.9])); return M, arm(M, up, fore, palm, A([-.3, -.9, .3]), hd)


def marks(i): u = smooth(min(max(i, 0), 100) / 100); return PIVOT + lever(u) * ARM, X, lever(u)
def frame(i): return pose(smooth(min(max(i, 0), 100) / 100))[0], marks(i)[0], np.eye(3)
