"""Standing barbell curl on the hand-made figure: shoulder-width grip, palms up, the bar rises in an arc from the front of the
thighs to the upper chest while the elbows stay by the ribs and the trunk stands still. frame(i): i 0..100 = lifting; same path back."""
import numpy as np
from db import *

HOLD, BAR = .215, .014                           # hand from the middle: just outside the hips; radius of the bar
OUT, DRIFT, TOP = 6, 10, 132                     # upper arm out from the ribs; elbow forward by the top; elbow bend at the top
timeline = rep(1.5, .5, 2.2)


def pose(t, u):
    """t: elbow bend, u: 0..1 through the lift. The upper arm swings only by DRIFT; the forearm leans so that the hand stays at HOLD on the bar."""
    M = stand(back=2.); s = pt(M['clavicle'], J['shoulder']); w, g, e = np.radians(OUT), np.radians(2 + (DRIFT - 2) * u), np.radians(t); up = U(A([np.sin(w), -np.sin(g), -np.cos(w)]))
    def hand(a):                                 # forearm at elbow bend t, turned about the upper arm by a: outward or inward
        ahead = A([np.sin(a), -np.cos(a), 0]); ahead = U(ahead - up * (ahead @ up)); fore = up * np.cos(e) + ahead * np.sin(e); side = U(X - fore * (X @ fore)); palm = np.cross(side, fore); palm = palm if palm @ (ahead * np.cos(e) - up * np.sin(e)) > 0 else -palm
        c = np.radians(TILT); ax = U(X - palm * (X @ palm)); hd = U(U(np.cross(ax, palm)) * np.cos(c) + ax * np.sin(c)); hd = hd if hd @ fore > 0 else -hd; return up, fore, palm, ahead, hd
    a = solve(lambda q: (s + up * la + hand(q)[1] * lb)[0] - HOLD, -.9, .9); up, fore, palm, ahead, hd = hand(a); return M, arm(M, up, fore, palm, ahead, hd)


def clear(t): M, r = pose(t, 0.); return min(np.linalg.norm((THIGH - r[0])[:, 1:], axis=1)) - BAR - .004
LOW = solve(clear, 6, 60)                        # the bar just clears the thighs


def held(i): u = smooth(min(max(i, 0), 100) / 100); return pose(LOW + (TOP - LOW) * u, u)[1]
def frame(i): u = smooth(min(max(i, 0), 100) / 100); M, r = pose(LOW + (TOP - LOW) * u, u); return M, A([0, r[0][1], r[0][2]]), np.eye(3)
