"""Barbell hip thrust on the hand-made figure: the upper back leans on the long edge of a bench and turns over it, the feet stay flat,
the bar lies in the crease of the hips. At the top trunk and thighs are one level line and the shins stand upright.
frame(i): i 0..100 = lifting the hips; same path back."""
import numpy as np
from db import *

PAD, ROUND, BAR, NEAR = .400, .024, .014, -.005           # top of the bench; its rounded edge; radius of the bar; bar to body: it presses in a little
REST = 1.255                                               # height, on the standing body, of the spot of the back that leans on the edge: lower half of the shoulder blades
LOW, HIGH = 44, 1                                          # trunk above the horizontal, degrees: hips down, hips up
GRIP, WIDE, TOES = .335, .185, 14                          # hand from the middle; ankle from the middle; toes out, degrees
KEYS = (list(range(100, -1, -10)),)                        # the skin is worked out from open hips to closed ones
timeline = rep(1.2, 1.0, 1.8, .5, ('bottom', 'up', 'top', 'down'))
_q = SKIN[(np.abs(SKIN[:, 2] - REST) < .012) & (np.abs(SKIN[:, 0]) < .10)]; SPOT = A([0, _q[:, 1].max(), REST])
_f = np.concatenate([SKIN, CLOTH]); BELLY = _f[(_f[:, 2] > .86) & (_f[:, 2] < 1.12) & (np.abs(_f[:, 0]) < .20) & (_f[:, 1] < .03)]; LAP = _f[(_f[:, 2] > .60) & (_f[:, 2] < .90) & (_f[:, 0] > 0) & (_f[:, 0] < .24) & (_f[:, 1] < .03)]
toe = A([np.sin(np.radians(TOES)), -np.cos(np.radians(TOES)), 0])


def torso(a):
    """Trunk a degrees above the horizontal, leaning on the edge of the bench, which is at y = 0. The chin stays a little tucked."""
    M = trunk(about(X, a - 90), look=0, raise_=0, back=3.); up = (HIGH + LOW - a - HIGH) / (LOW - HIGH)
    for b, k in (('neck_01', 10 + 6 * up), ('head', 18 + 12 * up)): M[b] = at(about(X, a - 90 + k), rest[b][0], pt(M[parent[b]], rest[b][0]))
    n = about(X, a - 90) @ A([0, 1., 0]); move(M, A([0, ROUND, PAD - ROUND]) - n * ROUND - pt(M['spine_02'], SPOT)); return M


def legs(M, ank):
    leg(M, ank, toe, toe + .8 * UP); n = np.cross(toe, UP); hj, knee = pt(M['thigh'], J['hip']), pt(M['thigh'], J['knee'])
    for b, a0, b0, p0, p1, near in (('thigh', J['hip'], J['knee'], hj, knee, UP + .2 * toe), ('calf', J['knee'], J['ankle'], knee, ank, toe)):
        v = U(p1 - p0); q = np.cross(n, v); M[b] = at(turn(b0 - a0, A([0, -1., 0]), v, q if q @ near > 0 else -q), a0, p0)
    return M


def ankle():
    """The feet stand where the shins are upright with the hips up."""
    M = torso(HIGH); hj = pt(M['pelvis'], J['hip']); z = J['ankle'][2]
    def lean(y): a = A([WIDE, y, z]); legs(M, a); return y - pt(M['thigh'], J['knee'])[1]
    return A([WIDE, solve(lean, hj[1] - .70, hj[1] - .20), z])


ANKLE = ankle()


def bar(M):
    """The bar in the crease: as near to belly and thighs as both let it, held by the crease between them."""
    P = np.concatenate([carried(M, 'pelvis', BELLY), carried(M, 'thigh', LAP)])[:, 1:]; b = M['pelvis'][:3, :3]; h = pt(M['pelvis'], J['hip'])[1:]; front, up = (b @ A([0, -1., 0]))[1:], (b @ UP)[1:]
    t = pt(M['thigh'], J['knee'])[1:] - h; way = U(U(up + t / np.linalg.norm(t) + front * .3) + front * .5); near = lambda s: np.linalg.norm(P - h - way * s, axis=1).min() - BAR - NEAR
    s = .30
    while near(s - .002) > 0 and s > .02: s -= .002
    return A([0, *(h + way * s)])


def pose(a):
    M = legs(torso(a), ANKLE); b = bar(M); c = b + X * GRIP; s = pt(M['clavicle'], J['shoulder']); v = U(c - s); palm = U(-UP + v * v[2]); up, fore, hd = reach(M, c, -X, palm, A([.7, -.1, -.9])); r = arm(M, up, fore, palm, U(UP + A([0, -.3, 0])), hd); return M, b, r


def at_(i): return LOW + (HIGH - LOW) * smooth(min(max(i, 0), 100) / 100)
def held(i): return pose(at_(i))[2]
def frame(i): r = pose(at_(i)); return r[0], r[1], np.eye(3)
