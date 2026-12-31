"""Dumbbell biceps curl on the hand-made figure: standing, both arms together, palms up from start to finish.
The upper arm hangs beside the ribs and only drifts a few degrees; the forearm goes from almost straight, dumbbell just
clear of the thigh, to just past upright. frame(i): i 0..100 = lifting; the way down is the same path back."""
import numpy as np
from db import *


OUT, HANG, DRIFT, TOP, AWAY = 9, 7, 9, 133, 7   # upper arm out from the ribs, forward at the bottom and by the top; elbow at the top; hands a little wider than the elbows
timeline = rep(1.5, .5, 2.2)


def pose(t, u):
    """t: elbow bend in degrees, u: 0..1 through the lift."""
    M = stand(back=2.); w, g, e = np.radians(OUT), np.radians(HANG + (DRIFT - HANG) * u), np.radians(t); up = U(A([np.sin(w), -np.sin(g), -np.cos(w)])); ahead = A([np.sin(np.radians(AWAY)), -np.cos(np.radians(AWAY)), 0]); ahead = U(ahead - up * (ahead @ up))
    fore = up * np.cos(e) + ahead * np.sin(e); palm = ahead * np.cos(e) - up * np.sin(e); return (M, *arm(M, up, fore, palm, ahead))


LOW = solve(lambda t: gap(*pose(t, 0.)[1:3], THIGH) - .002, 14, 60)       # the dumbbell just clears the thigh


def marks(i): return pose(LOW + (TOP - LOW) * smooth(min(max(i, 0), 100) / 100), smooth(min(max(i, 0), 100) / 100))[1:]
def frame(i): u = smooth(min(max(i, 0), 100) / 100); r = pose(LOW + (TOP - LOW) * u, u); return r[0], r[1], np.eye(3)
