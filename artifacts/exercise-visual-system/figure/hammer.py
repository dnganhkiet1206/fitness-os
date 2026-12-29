"""Hammer curl on the hand-made figure: standing, both arms together, thumbs up and palms facing each other all the way.
Same still upper arm as the biceps curl; the dumbbells hang beside the thighs and stop in front of the shoulders.
frame(i): i 0..100 = lifting; the way down is the same path back."""
import numpy as np
from db import *


DRIFT, LOW, TOP = 10, 10, 124                    # upper arm forward by the top; elbow at the start and at the top
timeline = rep(1.5, .5, 2.2)


def pose(u, out):
    M = stand(back=2.); w, g, e = np.radians(out), np.radians(1 + (DRIFT - 1) * u), np.radians(LOW + (TOP - LOW) * u); up = U(A([np.sin(w), -np.sin(g), -np.cos(w)])); ahead = A([-.02, -1., 0]); ahead = U(ahead - up * (ahead @ up))
    fore = up * np.cos(e) + ahead * np.sin(e); return (M, *arm(M, up, fore, np.cross(up, ahead), ahead))


OUT = solve(lambda w: gap(*pose(0., w)[1:3], THIGH) - .002, 2, 30)       # the dumbbell just clears the side of the thigh


def marks(i): return pose(smooth(min(max(i, 0), 100) / 100), OUT)[1:]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100), OUT); return r[0], r[1], np.eye(3)
