"""Lying triceps press (skull crusher) with a barbell on a flat bench, on the hand-made figure: shoulder-width overhand grip;
the upper arms stand almost still while the forearms fold back until the bar is just past the hairline, close to the head.
frame(i): i 0..100 = lowering (0 arms straight); same path back."""
import numpy as np, bench
from dbbench import body
from db import *

HOLD, BAR, NEAR = .185, .014, .012               # hand from the middle; radius of the bar; bar to forehead at the bottom
HIGH, IN = 6, 3                                  # upper arm tipped towards the head with the arms straight; elbows a little outside the shoulders, degrees
BROW = 1.77                                      # the bar comes down over this height of the standing face: the hairline, so the upper arms can stay still
BENT = 4                                         # elbow bend with the arms straight but not locked
timeline = rep(2.2, .3, 1.6, names=('top', 'down', 'bottom', 'up'))
_M = body(); _FACE = SKIN[(SKIN[:, 2] > 1.55) & (np.abs(SKIN[:, 0]) < .10)]; FACE = carried(_M, 'head', _FACE)


def pose(t, tip):
    """t: elbow bend; tip: upper arm towards the head, degrees."""
    M = body(); s = pt(M['clavicle'], J['shoulder']); g, w, e = np.radians(tip), np.radians(IN), np.radians(t); up = U(A([np.sin(w), np.sin(g), np.cos(g)])); back = A([0, 1., 0]); back = U(back - up * (back @ up))
    def hand(a):
        q = U(back * np.cos(a) + np.cross(up, back) * np.sin(a)); fore = up * np.cos(e) + q * np.sin(e); ax = -X; palm = U(np.cross(X, fore)); c = np.radians(TILT); hd = U(np.cross(ax, palm)); hd = hd if hd @ fore > 0 else -hd; return fore, palm, U(hd * np.cos(c) + ax * np.sin(c))
    x = lambda a: (s + up * la + hand(a)[0] * lb + hand(a)[2] * ALONG)[0] - HOLD; lo, hi = (-1.2, 1.2) if x(-1.2) < x(1.2) else (1.2, -1.2)
    if x(lo) < 0 < x(hi): a = solve(x, lo, hi)
    else: a = lo if abs(x(lo)) < abs(x(hi)) else hi
    fore, palm, hd = hand(a); return M, arm(M, up, fore, palm, A([0, 1., .3]), hd)


def bottom():
    """Upper arm and elbow bend that put the bar at the hairline. Aiming lower, at the brow, would push the elbows towards the feet:
    this figure's forearm is longer than its head is deep."""
    q = _FACE[np.abs(_FACE[:, 2] - BROW) < .012]; y = carried(_M, 'head', q[q[:, 1].argmin()][None])[0][1]
    bend = lambda tip: solve(lambda t: y - pose(t, tip)[1][0][1] if t > 60 else -1, 60, 150)
    def clear(tip): c = pose(bend(tip), tip)[1][0]; return np.linalg.norm((FACE - c)[:, 1:], axis=1).min() * np.sign(c[2] - FACE[:, 2].max() + .05) - BAR - NEAR
    k = min(np.arange(-32, 8, .5), key=lambda a: abs(clear(a))); return bend(k), k


DEEP, LOW = bottom()


def at_(i): u = smooth(min(max(i, 0), 100) / 100); return pose(BENT + (DEEP - BENT) * u, HIGH + (LOW - HIGH) * u)
def held(i): return at_(i)[1]
def frame(i): M, r = at_(i); return M, A([0, r[0][1], r[0][2]]), np.eye(3)
