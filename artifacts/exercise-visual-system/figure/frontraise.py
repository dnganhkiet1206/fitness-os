"""Front raise with two dumbbells on the hand-made figure: standing still, palms facing the thighs and then the floor, elbows
softly bent and held, both arms lifted straight ahead to shoulder height. frame(i): i 0..100 = lifting; same path back."""
import numpy as np
from db import *


ELBOW, TOP, LEAN, SOFT, APART = 14, 88, 2, 6, .012       # elbow bend; upper arm from hanging; trunk and knees; half the space left between the two dumbbells
timeline = rep(1.3, .4, 2.0)


def pose(a, out):
    """a: upper arm away from hanging, degrees, straight ahead. The shoulder blade turns up with it past 30 degrees.
    out: arms opened sideways from straight ahead, degrees."""
    M = stand(LEAN, SOFT, look=LEAN * .7, raise_=max(a - 30, 0) * .20, back=2.); t, e = np.radians(a), np.radians(ELBOW); ahead = A([0, -1., 0])
    up = U(ahead * np.sin(t) - UP * np.cos(t) + X * np.tan(np.radians(out))); over = ahead * np.cos(t) + UP * np.sin(t)
    hint = U(over * .90 - X * .43); hint = U(hint - up * (hint @ up)); fore = up * np.cos(e) + hint * np.sin(e); return (M, *arm(M, up, fore, -over, hint))


def inner(a, out):
    """How near the inner end of the dumbbell comes to the middle of the body."""
    c, x = pose(a, out)[1:3]; return c[0] - abs(x[0]) * HALF - HEAD * (1 - x[0] ** 2) ** .5


OUT = max(solve(lambda q: inner(a, q) - APART, -10, 25) for a in (15, 35, 55, TOP))      # the two dumbbells never touch
def clear(a): M, c, x, _ = pose(a, OUT); return gap(c, x, carried(M, 'thigh', THIGH)) - .004
LOW = solve(clear, 2, 50)


def at_(i): return LOW + (TOP - LOW) * smooth(min(max(i, 0), 100) / 100)
def marks(i): return pose(at_(i), OUT)[1:]
def frame(i): r = pose(at_(i), OUT); return r[0], r[1], np.eye(3)
