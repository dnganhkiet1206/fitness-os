"""Bent-over reverse fly on the hand-made figure: trunk held at one angle, soft knees, arms hanging with the palms facing each other,
then opened to the sides to shoulder height with the elbow bend held; the shoulder blades follow. frame(i): i 0..100 = opening; same path back."""
import numpy as np
from db import *

PITCH, KNEE, SIT = 62, 28, .30                   # trunk from upright; knee bend; how far the dumbbells hang in front of the ankle, which the hips sit back to balance; all held through the rep
AHEAD, ELBOW, TOP = 3, 18, 85                    # arms a little towards the head; elbow bend, held; upper arm from hanging, degrees
CREASE = 55                                      # the fold of the elbow: from towards the other arm to towards the head
NEAR = .106                                      # dumbbell from the middle at the start: the two almost touch
timeline = rep(1.2, .4, 2.0)


def pose(a):
    u = min(max(a / TOP, 0), 1); M = stand(PITCH, KNEE, look=20, raise_=3 * u, back=-5 + 17 * u, load=SIT); h, t, e, c = (np.radians(x) for x in (AHEAD, a, ELBOW, CREASE)); side = A([np.cos(h), -np.sin(h), 0]); front = A([-np.sin(h), -np.cos(h), 0])
    up = side * np.sin(t) - UP * np.cos(t); inner = -(side * np.cos(t) + UP * np.sin(t)); fold = inner * np.cos(c) + front * np.sin(c); return (M, *arm(M, up, up * np.cos(e) + fold * np.sin(e), inner, fold))


LOW = solve(lambda a: pose(a)[1][0] - NEAR, -25, 30)


def at_(i): return LOW + (TOP - LOW) * smooth(min(max(i, 0), 100) / 100)
def marks(i): return pose(at_(i))[1:]
def frame(i): r = pose(at_(i)); return r[0], r[1], np.eye(3)
