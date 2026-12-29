"""Seated barbell press on the hand-made figure: the seat and back of the dumbbell shoulder press; the bar starts just above the top of
the chest, goes up close to the face and ends locked out above the shoulders. Seen from the front the forearms stay near upright
until the arms straighten. frame(i): i 0..100 = pressing; same path back."""
import numpy as np
from db import *
from press import body
from ohp import under, _face

HOLD, BAR, NEAR = .360, .014, .020               # hand from the middle: a hand's width outside the shoulders; radius of the bar; bar to face
START = (-.078, 1.095)                           # bar at the bottom: in front of the collarbones, just under the chin
FLARE = (10, 4)                                  # forearm: elbows this much inside the hands at the bottom, outside half-way, degrees
BACK = .43                                       # part of the way at which the bar, now past the face, begins to move back over the shoulders
timeline = rep(1.5, .4, 2.0)


def top():
    """The bar with the arms straight, right above the shoulders."""
    s = pt(body(1.)['clavicle'], J['shoulder']); return A([0, s[1] - .012, s[2] + ((.9975 * (la + lb)) ** 2 - (HOLD - s[0]) ** 2) ** .5 + ALONG])


LOW, END = A([0, *START]), top()


def pose(u):
    M = body(u); s = pt(M['clavicle'], J['shoulder']); z = LOW[2] + (END[2] - LOW[2]) * u
    H = np.concatenate([carried(M, b, _face[g(_face[:, 2])]) for b, g in (('spine_03', lambda q: q < 1.5), ('head', lambda q: q > 1.55))]); H = H[np.abs(H[:, 2] - z) < .06]
    free = H[:, 1].min() - BAR - NEAR if len(H) else 9; y = min(LOW[1] + (END[1] - LOW[1]) * smooth(np.clip((u - BACK) / (1 - BACK), 0, 1)), free)
    tip = np.radians(12 * (1 - u)); palm = A([0, -np.cos(tip), np.sin(tip)]); c = A([HOLD, y, z])
    up, fore, hd = reach(M, c, -X, palm, A([.3, -.55, -1.])); w = s + up * la + fore * lb; out = np.radians(-FLARE[0] * (1 - smooth(min(u / .4, 1))) + FLARE[1] * np.sin(np.pi * min(u, 1)))
    el = under(s, w, w[0] + lb * np.sin(out)); r = arm(M, U(el - s), U(w - el), palm, A([0, -1., .4]), hd); return M, A([0, r[0][1], r[0][2]]), r


def held(i): return pose(smooth(min(max(i, 0), 100) / 100))[2]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
