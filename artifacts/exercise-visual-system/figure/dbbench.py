"""Flat dumbbell bench press on the hand-made figure: the same lying body as the barbell bench press, elbows a little more out than halfway
between the ribs and straight out, so the dumbbells stop level with the chest and not the belly, forearms upright above the elbows; the dumbbells come down beside the chest and rise in a shallow arc
until they are above the shoulders. frame(i): i 0..100 = lowering (0 arms straight, 100 upper arms below the shoulders); same path back."""
import numpy as np, bench
from db import *

LOW, HIGH = -21, 81                               # upper arm above level at the bottom and at the top, degrees
SIDE = (54, 64)                                  # upper arm out from the trunk seen from above, bottom and top, degrees
OUT, IN = 2, 6                                   # forearm: a little outward at the bottom, inward only near the top
TURN = (14, 8)                                   # palms towards the feet, thumbs a little lower than the little fingers' side: turned in, degrees
timeline = rep(2.0, .3, 1.6, names=('top', 'down', 'bottom', 'up'))


def body():
    t = np.radians(bench.OUT); return leg(bench.trunk(), bench.FOOT, A([np.sin(t), -np.cos(t), 0]), A([.12, -.6, 1.]))


def pose(u):
    M = body(); mid = lambda a, b: a + (b - a) * u; t = np.radians(mid(*TURN)); palm = A([-np.sin(t), -np.cos(t), 0]); a = U(np.cross(palm, UP)); a = a if a[0] < 0 else -a
    e, p = np.radians(mid(LOW, HIGH)), np.radians(mid(*SIDE)); up = A([np.cos(e) * np.sin(p), -np.cos(e) * np.cos(p), np.sin(e)])
    w = np.radians(OUT - (OUT + IN) * smooth(max((u - .1) / .9, 0)) ** 1.6); fore = A([np.sin(w), 0, np.cos(w)]); k = np.radians(TILT); hd = U(UP * np.cos(k) + a * np.sin(k)); return (M, *arm(M, up, fore, palm, A([-.6, .4, 1.]), hd))


def at_(i): return pose(1 - smooth(min(max(i, 0), 100) / 100))
def marks(i): return at_(i)[1:]
def frame(i): r = at_(i); return r[0], r[1], np.eye(3)
