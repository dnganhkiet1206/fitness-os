"""Incline barbell bench press on the hand-made figure: back on a pad 30 degrees from level, seat flat, feet on the floor, hands wider than
the shoulders, forearms upright under the bar when it touches the upper chest, and a path that ends straight above the shoulders.
frame(i): i 0..100 = lowering (0 arms straight); same path back."""
import numpy as np
from db import *
from incline import SEAT, SIT, ANKLE, TOE

LEAN = 60                                                 # pad from upright, degrees
GRIP, BAR, TOUCH, SINK = .390, .014, .060, .002         # hand from the middle; radius of the bar; touch point below the shoulder line, along the trunk; bar into the skin of the chest
SOFT, LEANS = 5, .12                                                 # elbow bend with the arms straight
timeline = rep(2.0, .3, 1.6, names=('top', 'down', 'bottom', 'up'))


def body():
    M = trunk(about(X, -LEAN), look=5, raise_=0, back=5.); h = pt(M['pelvis'], J['hip']); move(M, A([0, -h[1], SEAT + SIT - h[2]])); t = np.radians(TOE); return leg(M, ANKLE, A([np.sin(t), -np.cos(t), 0]), A([.20, -.6, 1.]))


_M = body(); _s = pt(_M['clavicle'], J['shoulder']); _R = _M['spine_03'][:3, :3]; _down, _out = _R @ A([0, 0, -1.]), _R @ A([0, -1., 0])
_c = carried(_M, 'spine_03', SKIN[(np.abs(SKIN[:, 0]) < .15) & (SKIN[:, 2] > 1.15) & (SKIN[:, 2] < 1.48) & (SKIN[:, 1] < .02)]); _t, _h = (_c - _s) @ _down, (_c - _s) @ _out; _near = np.abs(_t - TOUCH) < .02
REST_ = _s + _down * TOUCH + _out * (_h[_near].max() + BAR - SINK); LOW = REST_[1:]                                     # y, z of the bar on the chest
_own = np.arccos(U(d) @ U(d2)); _e = np.radians(SOFT) + _own; REACH = (la ** 2 + lb ** 2 + 2 * la * lb * np.cos(_e)) ** .5


def pose(u):
    """u: 0 on the chest, 1 arms straight above the shoulders."""
    M = body(); s = pt(M['clavicle'], J['shoulder'])
    def put(z, y):                               # the hand on a bar at (y, z)
        c = A([GRIP, y, z]); v = UP
        for _ in range(14):
            palm = U(A([0, -1., 0]) + v * v[1]); pole = lambda g: X * np.cos(g) + U(A([0, -.55, -.85])) * np.sin(g)
            def off(g): up, fore, hd = reach(M, c, -X, palm, pole(g)); return -fore[1] + LEANS * np.sin(np.pi * u)          # side view: the forearm stands under the bar
            g = solve(lambda g: -off(g), -.2, 1.35); up, fore, hd = reach(M, c, -X, palm, pole(g)); v = U(.5 * v + .5 * U(A([0, fore[1], fore[2]])))
        return c, palm, up, fore, hd
    top = solve(lambda z: np.linalg.norm(A([GRIP, s[1], z]) - A([0, 0, ALONG]) + A([0, OFF, 0]) - s) - REACH, s[2] + .2, s[2] + .8)
    y = LOW[0] + (s[1] - LOW[0]) * smooth(u) ; z = LOW[1] + (top - LOW[1]) * u; c, palm, up, fore, hd = put(z, y); r = arm(M, up, fore, palm, A([-.6, .4, 1.]), hd); return M, A([0, r[0][1], r[0][2]]), r


def at_(i): return pose(1 - smooth(min(max(i, 0), 100) / 100))
def held(i): return at_(i)[2]
def frame(i): r = at_(i); return r[0], r[1], np.eye(3)
