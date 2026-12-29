"""Machine chest fly on the hand-made figure: sitting against the back pad, upright handles at the height of the chest. Each handle hangs from an arm
that turns round a pivot straight above the shoulder joint, so the elbow keeps its soft bend while the arms swing from the sides to the middle.
frame(i): i 0..100 = closing; same path back."""
import numpy as np
from db import *

SEAT, SIT, HIPS = .450, .088, .02                 # top of the seat; hip joint above it; hip joint behind the origin
LEAN, FEET, TOES = 6, .190, 14                    # trunk back from upright; ankles from the middle; toes out: degrees
WIDTH = (84, 0)                                   # the arms from straight ahead, open and closed: degrees; closed is set by CLOSE
CLOSE, LOW, SOFT = .062, .075, .932               # handle from the middle when closed; handle below the shoulder joint; how straight the arm is
HANDLE, TOOL = UP, 'fly_arm'                      # the handles stand upright; one arm for each side
timeline = rep(1.4, .5, 2.2, .5, ('ready', 'together', 'squeeze', 'close'))


def body(u):
    M = trunk(about(X, -LEAN), look=-.7 * LEAN, raise_=-2., back=-10 + 9 * (1 - u)); h = pt(M['pelvis'], J['hip']); move(M, A([0, HIPS - h[1], SEAT + SIT - h[2]])); h = pt(M['pelvis'], J['hip']); a = A([FEET, 0, J['ankle'][2]]); g = np.radians(TOES)
    a[1] = h[1] - (lt ** 2 - (h[2] - a[2] - lc) ** 2 - (FEET - h[0]) ** 2) ** .5 + .02; return leg(M, a, toe=A([np.sin(g), -np.cos(g), 0]))


_s = (pt(body(0)['clavicle'], J['shoulder']) + pt(body(1)['clavicle'], J['shoulder'])) / 2
_k = _s + A([0, 0, -LOW]); REACH = SOFT * (la + lb) + ALONG; PIVOT = _k + A([-.004, -.016, 0]); END = -np.degrees(np.arcsin((PIVOT[0] - CLOSE) / REACH))
def swing(u): t = np.radians(WIDTH[0] + (END - WIDTH[0]) * u); return A([np.sin(t), -np.cos(t), 0])
def pose(u):
    M = body(u); r = swing(u); c = PIVOT + r * REACH; inn = A([r[1], -r[0], 0]); t = np.radians(9); palm = U(inn * np.cos(t) - r * np.sin(t)); up, fore, hd = reach(M, c, HANDLE, palm, -inn - UP * .55); return M, arm(M, up, fore, palm, inn + UP * .5, hd)


def marks(i): r = swing(smooth(min(max(i, 0), 100) / 100)); return PIVOT + r * REACH, UP, r
def frame(i): return pose(smooth(min(max(i, 0), 100) / 100))[0], marks(i)[0], np.eye(3)
