"""Flat dumbbell fly on the hand-made figure: the same lying body as the bench press, the arms open to the sides in one wide arc
with a soft elbow that hardly changes, until the upper arms are level with the bench, and close again over the shoulders. The palms
face each other at the top and the ceiling at the bottom. frame(i): i 0..100 = lowering; same path back."""
import numpy as np
from db import *
from dbbench import body

LOW, SIDE = -3, (80, 76)                         # upper arm above level at the bottom; out from the trunk seen from above at the bottom and at the top, degrees
BEND = (26, 18)                                  # elbow at the bottom and at the top, degrees: soft all the way, never a press
NEAR = .114                                      # half the distance between the handles at the top: the heads do not touch
timeline = rep(2.4, .3, 1.8, names=('top', 'down', 'bottom', 'up'))


def pose(u, high):
    M = body(); mid = lambda a, b: a + (b - a) * u; e, p, b = np.radians(mid(LOW, high)), np.radians(mid(*SIDE)), np.radians(mid(*BEND)); out = A([np.sin(p), -np.cos(p), 0])
    up, inn = out * np.cos(e) + UP * np.sin(e), -out * np.sin(e) + UP * np.cos(e); fore, palm = up * np.cos(b) + inn * np.sin(b), -up * np.sin(b) + inn * np.cos(b); return (M, *arm(M, up, fore, palm, inn))


HIGH = solve(lambda h: NEAR - pose(1, h)[1][0], 40, 100)


def at_(i): return pose(1 - smooth(min(max(i, 0), 100) / 100), HIGH)
def marks(i): return at_(i)[1:]
def frame(i): r = at_(i); return r[0], r[1], np.eye(3)
