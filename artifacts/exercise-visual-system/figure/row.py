"""Bent over two-dumbbell row on the hand-made figure: trunk held at one angle, soft knees, palms facing each other. The elbow
drives back past the ribs, the forearm stays hanging, the dumbbell ends beside the waist. frame(i): i 0..100 = pulling; same path back."""
import numpy as np
from db import *


PITCH, KNEE, SIT = 55, 26, .18                   # trunk from upright; knee bend; how far the dumbbells hang in front of the ankle, which the hips sit back to balance; all held through the rep
OUT, TOP = (7, 9), -82                           # upper arm away from the body; from hanging, how far the elbow travels back and up
WAVE = lambda u: smooth(min(u / .6, 1.))
timeline = rep(1.2, .5, 1.9)


def pose(u, wide=0.):
    M = stand(PITCH, KNEE, look=18, back=-3 + 11 * u, load=SIT); g = np.radians(4 + (-TOP - 4) * u); w = np.radians(OUT[0] + (OUT[1] - OUT[0]) * u + wide * WAVE(u)); up = U(A([np.sin(w), np.sin(g) * np.cos(w), -np.cos(g) * np.cos(w)]))
    fore = U(A([-.05 * u, -.07 - .10 * u, -1.])); return (M, *arm(M, up, fore, A([-1., 0, 0]), A([0, -1., 0])))



def clear(u, wide): M, c, a, _ = pose(u, wide); return gap(c, a, carried(M, 'thigh', THIGH)) - .004
WIDE = max(solve(lambda w, u=u: clear(u, w), 0, 30) for u in (.35, .5, .65, .8, 1.))       # as much wider as it takes to pass the thigh


def marks(i): return pose(smooth(min(max(i, 0), 100) / 100), WIDE)[1:]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100), WIDE); return r[0], r[1], np.eye(3)
