"""Reverse barbell curl on the hand-made figure: palms down, hands about shoulder-width, the upper arms stay by the ribs and the
wrists stay in line with the forearms while the bar rises to chest height. frame(i): i 0..100 = lifting; same path back."""
import numpy as np
from db import *

HOLD, BAR = .235, .014                           # hand from the middle; radius of the bar
OUT, HANG, DRIFT, TOP = 7, 7, 9, 124             # upper arm out from the ribs; elbow forward at the bottom and by the top; elbow bend at the top, a little less than with the palms up
timeline = rep(1.5, .5, 2.4)


def pose(t, u):
    """t: elbow bend, u: 0..1 through the lift. Like the barbell curl, with the back of the hand leading instead of the palm."""
    M = stand(back=2.); s = pt(M['clavicle'], J['shoulder']); w, g, e = np.radians(OUT), np.radians(HANG + (DRIFT - HANG) * u), np.radians(t); up = U(A([np.sin(w), -np.sin(g), -np.cos(w)]))
    def hand(a):
        ahead = A([np.sin(a), -np.cos(a), 0]); ahead = U(ahead - up * (ahead @ up)); fore = up * np.cos(e) + ahead * np.sin(e); side = U(X - fore * (X @ fore)); palm = np.cross(side, fore); palm = -palm if palm @ (ahead * np.cos(e) - up * np.sin(e)) > 0 else palm
        c = np.radians(TILT); ax = -U(X - palm * (X @ palm)); hd = U(U(np.cross(ax, palm)) * np.cos(c) + ax * np.sin(c)); hd = hd if hd @ fore > 0 else -hd; return up, fore, palm, ahead, hd
    a = solve(lambda q: (s + up * la + hand(q)[1] * lb)[0] - HOLD, -.9, .9); up, fore, palm, ahead, hd = hand(a); return M, arm(M, up, fore, palm, ahead, hd)


def clear(t): M, r = pose(t, 0.); return min(np.linalg.norm((THIGH - r[0])[:, 1:], axis=1)) - BAR - .004
LOW = solve(clear, 6, 60)                        # the bar just clears the thighs


def held(i): u = smooth(min(max(i, 0), 100) / 100); return pose(LOW + (TOP - LOW) * u, u)[1]
def frame(i): u = smooth(min(max(i, 0), 100) / 100); M, r = pose(LOW + (TOP - LOW) * u, u); return M, A([0, r[0][1], r[0][2]]), np.eye(3)
