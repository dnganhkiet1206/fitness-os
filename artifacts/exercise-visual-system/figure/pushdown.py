"""Triceps pushdown with a straight bar on the hand-made figure: standing a step from the cable tower, trunk tipped forward a little, elbows beside
the ribs. The upper arms stay where they are; only the forearms swing, from just above level until the arms are straight in front of the thighs.
frame(i): i 0..100 = pushing down; same path back."""
import numpy as np
from db import *

PITCH, BEND = 11, 14                             # trunk forward at the hips; knees soft, degrees
HOLD, BAR = .228, .0145                          # hand from the middle: shoulder width; radius of the bar
UPPER, OUT = (13, 10), (11, 9)                       # upper arm: forward of hanging straight down, at the top and at the bottom; elbow a little out from the shoulder
FORE = (104, 7)                                  # forearm from hanging straight down, forward, degrees
CABLE = dict(tower='cable_tower', load='cable_load', bar='cable_bar', pulley=(0, 0, 2.11), drop=(0, -.95, 2.11), hook=(0, 0, .050), top=.615, at=(0, -.50, 0))
timeline = rep(1.1, .4, 1.8, .5, ('ready', 'push', 'squeeze', 'close'))
_m2 = lambda p, u: p[0] + (p[1] - p[0]) * u


def pose(u):
    M = stand(PITCH, BEND, look=6., raise_=-1., back=1.); s = pt(M['clavicle'], J['shoulder']); a, x = np.radians(_m2(UPPER, u)), np.radians(_m2(OUT, smooth(u))); el = s + la * U(A([np.sin(x), -np.sin(a), -np.cos(a)])); p = np.radians(_m2(FORE, u))
    v = A([0, -np.sin(p), -np.cos(p)]); L = lb + ALONG; dx = HOLD - el[0]; c = el + A([dx, 0, 0]) + v * (L ** 2 - dx ** 2) ** .5; palm = A([0, np.cos(p), -np.sin(p)]); c = c + palm * OFF * .6; pole = el - (s + c) / 2 + A([.05, .02, 0])
    up, fore, hd = reach(M, c, -X, palm, pole); r = arm(M, up, fore, palm, A([.15, -1., 0]), hd); return M, A([0, r[0][1], r[0][2]]), r


def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
