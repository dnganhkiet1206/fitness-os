"""Incline dumbbell curl on the hand-made figure: back on a pad 60 degrees from level, seat flat, feet on the floor, arms hanging straight
down behind the trunk, both together. A flatter pad pulls the arms so far back that the chest folds and the shoulders strain. The upper arms stay where they hang and only the elbows bend; palms up from start to finish.
frame(i): i 0..100 = lifting; the way down is the same path back."""
import numpy as np
from db import *
from incline import SEAT, SIT, ANKLE, TOE

LEAN = 30                                        # pad from upright, degrees
OUT, AHEAD, AWAY = 13, (3, 5), 19                # upper arm out from hanging; forward of hanging at the start and by the top; hands wider than the elbows, so that the dumbbells pass the pad and the hips
LOW, TOP = 9, 124                                # elbow at the start, almost straight, and at the top
timeline = rep(1.5, .5, 2.4)


def body():
    M = trunk(about(X, -LEAN), look=2, raise_=1, back=5.); h = pt(M['pelvis'], J['hip']); move(M, A([0, -h[1], SEAT + SIT - h[2]])); t = np.radians(TOE); return leg(M, ANKLE, A([np.sin(t), -np.cos(t), 0]), A([.20, -.6, 1.]))


def pose(u):
    M = body(); w, g, e = np.radians(OUT), np.radians(AHEAD[0] + (AHEAD[1] - AHEAD[0]) * u), np.radians(LOW + (TOP - LOW) * u); up = U(A([np.sin(w), -np.sin(g), -np.cos(w)])); ahead = A([np.sin(np.radians(AWAY)), -np.cos(np.radians(AWAY)), 0]); ahead = U(ahead - up * (ahead @ up))
    fore = up * np.cos(e) + ahead * np.sin(e); palm = ahead * np.cos(e) - up * np.sin(e); return (M, *arm(M, up, fore, palm, ahead))


def at_(i): return pose(smooth(min(max(i, 0), 100) / 100))
def marks(i): return at_(i)[1:]
def frame(i): r = at_(i); return r[0], r[1], np.eye(3)
