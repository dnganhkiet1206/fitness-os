"""Barbell glute bridge on the hand-made figure: lying on the floor, the bar in the crease of the hips, feet flat. The hips go up until
shoulders, hips and knees are one line and the shins stand nearly upright; shoulders and head stay on the floor.
frame(i): i 0..100 = lifting the hips; same path back."""
import numpy as np
from db import *
from thrust import bar, legs, SKIN, CLOTH

REST, SINK = 1.36, .004                                   # height, on the standing body, of the spot of the upper back that stays put; how far the skin gives on the floor
HIGH = -25                                                # trunk above the horizontal at the top, degrees: the hips are above the shoulders
AHEAD, GRIP, WIDE, TOES = .045, .345, .165, 12                         # heels in front of the upright shin, which spares the knees; hand from the middle; ankle from the middle; toes out, degrees
KEYS = (list(range(100, -1, -10)),)                       # the skin is worked out from open hips to closed ones
timeline = rep(1.2, 1.0, 1.8, .5, ('bottom', 'up', 'top', 'down'))
_all = np.concatenate([SKIN, CLOTH]); _back = _all[_all[:, 1] > -.02]
BACK = {n: _back[(_back[:, 2] > lo) & (_back[:, 2] < hi) & (np.abs(_back[:, 0]) < w)] for n, lo, hi, w in (('spine_03', 1.24, 1.44, .17), ('spine_02', 1.12, 1.26, .15), ('pelvis', .82, 1.0, .17))}
SKULL = _all[(_all[:, 2] > 1.62) & (np.abs(_all[:, 0]) < .08)]
low = lambda M, n, P: carried(M, n, P)[:, 2].min()


def torso(a):
    """Trunk a degrees above the horizontal, the upper back and the back of the head on the floor."""
    M = trunk(about(X, a - 90), look=0, raise_=0, back=3.); z = min(low(M, n, BACK[n]) for n in BACK); move(M, A([0, -pt(M['spine_03'], A([0, 0, REST]))[1], -SINK - z]))
    def head(k):
        for b, q in (('neck_01', .55 * k), ('head', k)): M[b] = at(about(X, a - 90 + q), rest[b][0], pt(M[parent[b]], rest[b][0]))
        return low(M, 'head', SKULL) + SINK
    head(solve(head, -10, 50)); return M


toe = A([np.sin(np.radians(TOES)), -np.cos(np.radians(TOES)), 0])


def ankle():
    """The feet stand where the shins are upright with the hips up."""
    M = torso(HIGH); hj = pt(M['pelvis'], J['hip']); z = J['ankle'][2]
    def lean(y): M_ = dict(M); legs(M_, A([WIDE, y, z])); return y - pt(M_['thigh'], J['knee'])[1]
    return A([WIDE, solve(lean, hj[1] - .70, hj[1] - .15) - AHEAD, z])


ANKLE = ankle()
LOW = -1.2                                                # lying: upper back and glutes both on the floor


def pose(a):
    M = legs(torso(a), ANKLE); b = bar(M); c = b + X * GRIP; s = pt(M['clavicle'], J['shoulder']); v = U(c - s); palm = U(-UP + v * v[2]); up, fore, hd = reach(M, c, -X, palm, A([.65, 0, -.75])); r = arm(M, up, fore, palm, U(UP + A([0, -.3, 0])), hd); return M, b, r


def at_(i): return LOW + (HIGH - LOW) * smooth(min(max(i, 0), 100) / 100)
def held(i): return pose(at_(i))[2]
def frame(i): r = pose(at_(i)); return r[0], r[1], np.eye(3)
