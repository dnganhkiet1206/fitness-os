"""Goblet squat on the hand-made figure: one dumbbell held upright in front of the chest, its upper head resting in both hands.
Legs and trunk as in the dumbbell squat; the arms do not move against the chest, so they are solved once, standing.
frame(i): i 0..100 = going down; same path back."""
import numpy as np
from db import *
from dbsquat import body, rep

timeline = rep(2.0, .3, 1.6, names=('top', 'down', 'bottom', 'up'))
ONE = True                                              # a single dumbbell, not one in each hand
STANCE, TOES, AHEAD = .205, 24, -.04                     # ankles a little wider than the shoulders, toes out
C = A([0, -.215, 1.33])                                # middle of the dumbbell, on the standing body
RISE, IN = 66, 45                                       # hands: fingers this far above the horizontal, and turned towards the chest, degrees
HEEL, SKIN_ = .06, .0125                               # where along the hand the lower edge of the head rests, and how deep the wrist joint lies under the palm
FINGERS, THUMB_ = {'index': (28.5, 2.5, 2.5), 'middle': (26.5, 3.5, 28.0), 'ring': (16.0, 13.0, 3.0), 'pinky': (20.0, 5.5, 3.0)}, (10., -16.2, 35.6)      # solved on the skin: every finger bone rests on the head


def hand():
    """Left hand: direction, palm, and the wrist that puts the palm against the lower edge of the upper head."""
    t, y = np.radians(RISE), np.radians(IN); out_ = A([np.cos(y), -np.sin(y), 0]); hd = out_ * np.cos(t) + UP * np.sin(t); palm = UP * np.cos(t) - out_ * np.sin(t)
    edge = C + out_ * HEAD + UP * NECK; return hd, palm, edge - hd * HEEL - palm * SKIN_


def hold(M, fingers=None, thumb=None):
    """Arms of the standing body M."""
    hd, palm, w = hand(); s = pt(M['clavicle'], J['shoulder']); el = two(s, w, la, lb, A([.24, .04, -1.])); arm(M, el - s, w - el, palm, A([0, -1., 0]), hd); Rh = M['hand'][:3, :3]; ax = np.cross(d2, -o)
    for n, deg in (fingers or FINGERS).items():
        acc = np.eye(3)
        for q, g in enumerate(deg): b = f'{n}_0{q+1}'; acc = acc @ about(ax, g); M[b] = at(Rh @ acc, rest[b][0], pt(M[parent[b]], rest[b][0]))
    a, b_, c_ = thumb or THUMB_; acc = about(ax, a) @ about(THUMB[0], b_)
    for q in (1, 2, 3): b = f'thumb_0{q}'; acc = acc @ (about(THUMB[1], c_) if q > 1 else np.eye(3)); M[b] = at(Rh @ acc, rest[b][0], pt(M[parent[b]], rest[b][0]))
    return M


_M0 = body(0, STANCE, TOES, AHEAD)[0]; _S0 = np.linalg.inv(_M0['spine_03']); hold(_M0); ARM = {b: _S0 @ _M0[b] for b in _M0 if b.startswith(('upperarm', 'lowerarm', 'hand', 'index', 'middle', 'ring', 'pinky', 'thumb'))}


def pose(i):
    M = body(i, STANCE, TOES, AHEAD)[0]; T = M['spine_03'] @ _S0; M |= {b: M['spine_03'] @ m for b, m in ARM.items()}; return M, pt(T, C), T[:3, :3] @ UP, T[:3, :3] @ A([0, -1., 0])


def marks(i): return pose(i)[1:]
def frame(i): r = pose(i); return r[0], r[1], np.eye(3)
