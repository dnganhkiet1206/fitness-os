"""Dumbbell shrug on the hand-made figure: standing still, leaning a very little forward, the dumbbells hang beside the thighs with the palms facing them, only the
shoulders travel, straight up towards the ears and down again. The elbows keep the same soft angle. frame(i): i 0..100 = lifting; same path back."""
import numpy as np
from db import *

LEAN, KNEE = 6, 6                                 # trunk a very little forward from the hips, held still
LOW, HIGH, SOFT = -4, 24, 7                      # collar bone from its rest line, degrees: hanging and at the top; bend of the elbow
BACK, AHEAD = 2, 3                               # shoulder blades slightly back, the whole way: no rolling; arms a touch in front of the side seam, degrees
timeline = rep(1.0, 1.0, 1.8)


def pose(u, out):
    M = stand(LEAN, KNEE, look=LEAN, back=BACK, raise_=LOW + (HIGH - LOW) * u); w, g, e = np.radians(out), np.radians(AHEAD), np.radians(SOFT); up = U(A([np.sin(w), -np.sin(g), -np.cos(w)])); ahead = A([-.02, -1., 0]); ahead = U(ahead - up * (ahead @ up))
    fore = up * np.cos(e) + ahead * np.sin(e); return (M, *arm(M, up, fore, np.cross(up, ahead), ahead))


OUT = max(solve(lambda w: gap(*pose(u, w)[1:3], THIGH) - .004, 2, 30) for u in (0., .5, 1.))      # the dumbbells clear the thighs all the way


def marks(i): return pose(smooth(min(max(i, 0), 100) / 100), OUT)[1:]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100), OUT); return r[0], r[1], np.eye(3)
