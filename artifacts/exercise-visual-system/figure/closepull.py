"""Close-grip lat pulldown to the front: the lat pulldown of this figure with an overhand grip no wider than the shoulders. The elbows come down in
front of the body and end beside the ribs; the bar stops just in front of the upper chest. frame(i): i 0..100 = pulling; same path back."""
import numpy as np
from db import *
from pulldown import BAR, NEAR, CABLE, LEAN, body, skin_at

HOLD = .195                                      # hand from the middle: just inside the shoulders
TOP, CHEST = (-.200, .9965), 1.395               # bar at the top: in front of the shoulders, how much of the arm's length is used; height on the chest of the standing figure
timeline = rep(1.3, .4, 2.1, .5, ('ready', 'pull', 'squeeze', 'close'))


def ends():
    s = pt(body(0.)['clavicle'], J['shoulder']); a = A([0, s[1] + TOP[0], s[2] + ((TOP[1] * (la + lb + ALONG)) ** 2 - (HOLD - s[0]) ** 2 - TOP[0] ** 2) ** .5])
    M = body(1.); z = pt(M['spine_03'], A([0, -.12, CHEST]))[2]; return a, A([0, skin_at(M, z) - BAR - NEAR, z])


HIGH, LOW = ends()


def pose(u):
    M = body(u); s = pt(M['clavicle'], J['shoulder']); c = HIGH + (LOW - HIGH) * u + A([HOLD, -.04 * np.sin(np.pi * u), 0]); c[1] = min(c[1], skin_at(M, c[2]) - BAR - NEAR); el = s; pole = mix([.60, -.90, -.50], [.22, -.80, -.80], smooth(min(u / .7, 1)))
    for _ in range(14): v = U(c - el); palm = U(A([0, -1., 0]) + v * v[1]); up, fore, hd = reach(M, c, -X, palm, pole); el = s + up * la
    r = arm(M, up, fore, palm, A([.2, -1., 0]), hd); return M, A([0, r[0][1], r[0][2]]), r


def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
