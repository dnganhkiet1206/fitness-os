"""Seated Arnold press on the hand-made figure: the seat and back of the shoulder press; the dumbbells start in front of the chin with
the palms facing the figure and the elbows ahead of the body, the elbows open to the sides while the palms turn away, and the end is
that of the shoulder press. The forearms stay upright all the way. frame(i): i 0..100 = pressing; same path back."""
import numpy as np
from db import *
from press import body

LOW, HIGH = 54, 166                              # upper arm from hanging, degrees
FRONT = (84, 22)                                 # how far in front of the shoulders the arm points: straight ahead at first, then nearly out to the side
TURN = (172, 12)                                 # palms: facing the figure at first, almost straight ahead at the top, degrees
OPEN, SPUN = .74, .94                            # parts of the way at which the elbows are open and the palms have turned
IN = 9                                           # forearm inward over the last part, as in the shoulder press
KEYS = ([0, 6, 12, 18, 24, 30, 36, 42, 48, 54, 60, 66, 72, 78, 84, 92, 100],)      # closer than usual: the hand turns through 160 degrees
timeline = rep(1.7, .4, 2.2)
part = lambda u, end: smooth(min(u / end, 1))


def pose(u):
    M = body(u); mid = lambda a, b, v: a + (b - a) * v; t = np.radians(mid(*TURN, part(u, SPUN))); palm = A([-np.sin(t), -np.cos(t), 0]); a = np.cross(palm, UP)
    e, p = np.radians(mid(LOW, HIGH, u)), np.radians(mid(*FRONT, part(u, OPEN))); up = A([np.sin(e) * np.cos(p), -np.sin(e) * np.sin(p), -np.cos(e)])
    w = np.radians(mid(1, -IN, smooth(min(max((u - .1) / .9, 0), 1)) ** 1.6)); fore = A([np.sin(w), 0, np.cos(w)]); k = np.radians(TILT); hd = U(UP * np.cos(k) + a * np.sin(k)); return (M, *arm(M, up, fore, palm, A([0, -1., .4]), hd))


def marks(i): return pose(smooth(min(max(i, 0), 100) / 100))[1:]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
