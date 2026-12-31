"""Triceps pushdown with the V bar on the hand-made figure: the pushdown of this figure with a handle whose two arms slope down and outwards, thumbs
at the upper ends, hands close together. The upper arms stay beside the ribs; only the forearms swing. frame(i): i 0..100 = pushing down; same path back."""
import numpy as np
from db import *
from pushdown import PITCH, BEND, CABLE as _C

HOLD, SLOPE = .138, 22                           # hand from the middle; slope of the bar's arms, degrees
UPPER, OUT = (13, 10), (11, 7)                   # upper arm: forward of hanging straight down, at the top and at the bottom; elbow a little out from the shoulder
FORE = (104, 12)                                 # forearm from hanging straight down, forward, degrees
CABLE = dict(_C, bar='v_bar')
timeline = rep(1.1, .4, 1.8, .5, ('ready', 'push', 'squeeze', 'close'))
_s = np.radians(SLOPE); AXIS = A([-np.cos(_s), 0, np.sin(_s)])
_m2 = lambda p, u: p[0] + (p[1] - p[0]) * u


def pose(u):
    M = stand(PITCH, BEND, look=6., raise_=-1., back=1.); s = pt(M['clavicle'], J['shoulder']); a, x = np.radians(_m2(UPPER, u)), np.radians(_m2(OUT, smooth(u))); el = s + la * U(A([np.sin(x), -np.sin(a), -np.cos(a)])); p = np.radians(_m2(FORE, u))
    v = A([0, -np.sin(p), -np.cos(p)]); L = lb + ALONG; dx = HOLD - el[0]; c = el + A([dx, 0, 0]) + v * (L ** 2 - dx ** 2) ** .5; palm = A([0, np.cos(p), -np.sin(p)]); palm = U(palm - AXIS * (palm @ AXIS)); c = c + palm * OFF * .6; c[0] = HOLD; pole = el - (s + c) / 2 + A([.05, .02, 0])
    up, fore, hd = reach(M, c, AXIS, palm, pole); r = arm(M, up, fore, palm, A([.15, -1., 0]), hd); return M, A([0, r[0][1], r[0][2] + r[0][0] * np.tan(_s)]), r


def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
