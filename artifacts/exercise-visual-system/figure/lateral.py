"""Side lateral raise on the hand-made figure: standing, a slight lean, elbows softly bent and held, arms lifted a little
in front of the body (the plane of the shoulder blade) to shoulder height. frame(i): i 0..100 = lifting; same path back."""
import numpy as np
from db import *


AHEAD, ELBOW, TOP, LEAN, SOFT = 13, 17, 92, 4, 6      # arms in front of straight out; elbow bend; upper arm from hanging; trunk and knees
timeline = rep(1.3, .4, 2.0)


def pose(a):
    """a: upper arm away from hanging, degrees. The shoulder blade turns up with it, about one part in three past 30 degrees."""
    M = stand(LEAN, SOFT, look=LEAN * .7, raise_=max(a - 30, 0) * .24, back=2.); h, t, e = np.radians(AHEAD), np.radians(a), np.radians(ELBOW); side = A([np.cos(h), -np.sin(h), 0]); front = A([-np.sin(h), -np.cos(h), 0])
    up = side * np.sin(t) - UP * np.cos(t); fore = up * np.cos(e) + front * np.sin(e); palm = -(side * np.cos(t) + UP * np.sin(t)); return (M, *arm(M, up, fore, palm, front))


def clear(a): M, c, x, _ = pose(a); return gap(c, x, carried(M, 'thigh', THIGH)) - .002
LOW = solve(clear, 2, 45)


def at_(i): return LOW + (TOP - LOW) * smooth(min(max(i, 0), 100) / 100)
def marks(i): return pose(at_(i))[1:]
def frame(i): r = pose(at_(i)); return r[0], r[1], np.eye(3)
