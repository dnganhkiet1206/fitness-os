"""Seated dumbbell shoulder press on the hand-made figure: back on a pad set to 70 degrees, elbows in front of the body, forearms
upright, above the elbows all the way up; the dumbbells rise in a shallow arc and stop above the shoulders. frame(i): i 0..100 = pressing; same path back."""
import numpy as np
from db import *


LEAN, SEAT, SIT = 20, .450, .088                 # pad from upright; top of the seat; hip joint above it
ANKLE = A([.215, -.50, J['ankle'][2]]); TOE = 12
LOW, HIGH = 56, 166                              # upper arm from hanging, in the shoulder's own plane, degrees
FRONT = (35, 22)                                 # that plane lies in front of the shoulders, degrees
OUT, IN = 3, 9                                   # forearm: a little outward at the bottom, inward only over the last part; otherwise upright above the elbow
TURN = (28, 12)                                  # palms turned in from straight ahead, degrees
timeline = rep(1.4, .4, 2.0)


def body(u):
    M = trunk(about(X, -LEAN), look=-8, raise_=3 + 21 * u, back=2.); h = pt(M['pelvis'], J['hip']); move(M, A([0, -h[1] + HIPS, SEAT + SIT - h[2]])); t = np.radians(TOE); return leg(M, ANKLE, A([np.sin(t), -np.cos(t), 0]), A([.22, -.6, 1.]))


_n = A([0, -.94, .342]); _q = A([0, .173, .833]) + _n * .035; _b = SKIN[(np.abs(SKIN[:, 0]) < .12) & (SKIN[:, 2] > 1.15) & (SKIN[:, 2] < 1.42) & (SKIN[:, 1] > .05)]
HIPS = 0.; HIPS = -((carried(body(0.), 'spine_03', _b) - _q) @ _n).min() / _n[1] * -1; HIPS = -HIPS      # back just touching the pad
HIPS += .006


def pose(u):
    M = body(u); mid = lambda a, b, v=u: a + (b - a) * v; t = np.radians(mid(*TURN)); palm = A([-np.sin(t), -np.cos(t), 0]); a = U(np.cross(palm, UP)); a = a if a[0] < 0 else -a
    e, p = np.radians(mid(LOW, HIGH)), np.radians(mid(*FRONT)); up = A([np.sin(e) * np.cos(p), -np.sin(e) * np.sin(p), -np.cos(e)])
    w = np.radians(mid(OUT, -IN, smooth(min(max((u - .1) / .9, 0), 1)) ** 1.6)); fore = A([np.sin(w), 0, np.cos(w)]); k = np.radians(TILT); hd = U(UP * np.cos(k) + a * np.sin(k)); return (M, *arm(M, up, fore, palm, A([0, -1., .4]), hd))


def marks(i): return pose(smooth(min(max(i, 0), 100) / 100))[1:]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
