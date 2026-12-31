"""Straight-arm pulldown on the hand-made figure: standing an arm's length from the cable tower, trunk tipped forward at the hips and still, overhand grip
just outside the shoulders. The elbows keep one soft bend; the arms swing at the shoulders in one arc, from eye level until the bar is at the
thighs. The shoulder blades go down first. frame(i): i 0..100 = pulling down; same path back."""
import numpy as np
from db import *

PITCH, BEND = 25, 18                             # trunk forward at the hips; knees soft, degrees
HOLD, BAR, NEAR = .245, .0145, .012              # hand from the middle; radius of the bar; bar to the shorts at the bottom
SOFT = 25                                        # bend of the elbow, kept from start to end, degrees
ARC = (112, 9)                                   # shoulder to wrist from hanging straight down, forward, degrees
CABLE = dict(tower='cable_tower', load='cable_load', bar='cable_bar', pulley=(0, 0, 2.11), drop=(0, -.95, 2.11), hook=(0, 0, .050), top=.615, at=(0, -.72, 0))
timeline = rep(1.3, .4, 2.1, .5, ('ready', 'pull', 'squeeze', 'close'))
_m2 = lambda p, u: p[0] + (p[1] - p[0]) * u


def pose(u):
    v = smooth(min(u / .4, 1)); M = stand(PITCH, BEND, look=5., raise_=9. - 10. * v, back=-3. + 5. * u); s = pt(M['clavicle'], J['shoulder']); a = np.radians(_m2(ARC, u)); L = lb + ALONG
    R = (la * la + L * L + 2 * la * L * np.cos(np.radians(SOFT))) ** .5; dx = HOLD - s[0]; d = A([0, -np.sin(a), -np.cos(a)]); c = s + A([dx, 0, 0]) + d * (R ** 2 - dx ** 2) ** .5; pole = A([1., .10, -.10]); el = (s + c) / 2
    for _ in range(12):
        f = U((c - el) * A([0, 1, 1])); palm = A([0, -f[2], f[1]]); up, fore, hd = reach(M, c + palm * OFF * .0, -X, palm, pole); el = s + up * la
    r = arm(M, up, fore, palm, A([.15, -1., 0]), hd); return M, A([0, r[0][1], r[0][2]]), r


def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
