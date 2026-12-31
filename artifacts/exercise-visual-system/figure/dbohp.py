"""Standing dumbbell press on the hand-made figure: the arms of the seated press on a standing body, feet hip-wide, ribs down and
only a trace of lean, so the dumbbells end above the shoulders and the middle of the foot. frame(i): i 0..100 = pressing; same path back."""
import numpy as np
from db import *

LEAN, LIFT = 3, 21                               # lean back at the hips while the dumbbells are low, degrees; how far the shoulder blades rise
LOW, HIGH = 50, 167                              # upper arm from hanging, in the shoulder's own plane, degrees
FRONT = (33, 14)                                 # that plane lies in front of the shoulders, degrees
OUT, IN = 3, 9                                   # forearm: a little outward at the bottom, inward only over the last part; otherwise upright above the elbow
TURN = (28, 12)                                  # palms turned in from straight ahead, degrees
timeline = rep(1.4, .4, 2.0)


def body(u):
    a = LEAN * (1 - .7 * u); M = trunk(about(X, -a), look=-.7 * a, raise_=3 + LIFT * u, back=2.); h = pt(M['pelvis'], J['hip']); move(M, J['hip'] + A([0, -.006 * a, -.0004 * a]) - h); return leg(M, J['ankle'])


def pose(u):
    M = body(u); mid = lambda a, b, v=u: a + (b - a) * v; t = np.radians(mid(*TURN)); palm = A([-np.sin(t), -np.cos(t), 0]); a = U(np.cross(palm, UP)); a = a if a[0] < 0 else -a
    e, p = np.radians(mid(LOW, HIGH)), np.radians(mid(*FRONT)); up = A([np.sin(e) * np.cos(p), -np.sin(e) * np.sin(p), -np.cos(e)])
    w = np.radians(mid(OUT, -IN, smooth(min(max((u - .1) / .9, 0), 1)) ** 1.6)); fore = A([np.sin(w), 0, np.cos(w)]); k = np.radians(TILT); hd = U(UP * np.cos(k) + a * np.sin(k)); return (M, *arm(M, up, fore, palm, A([0, -1., .4]), hd))


def marks(i): return pose(smooth(min(max(i, 0), 100) / 100))[1:]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
