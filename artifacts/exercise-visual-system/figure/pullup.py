"""Pull-up, overhand grip a little wider than the shoulders, on the hand-made figure: from straight arms the shoulder blades go
down first, the elbows drive down beside the ribs and the chin passes the bar. The bar stands still, the body moves straight up,
leaning back only as far as the face needs. frame(i): i 0..100 = pulling; same path back."""
import numpy as np
from db import *

BAR, HOLD, NEAR = 2.28, .345, .034               # height of the bar; hand from the middle; bar centre to the skin of face, neck and chest
LEAN, RISE = (2, 13), (25, 3)                    # trunk back from upright; shoulder blades up: hanging, at the top
KNEE, HIP, TOES = 62, 6, 32                      # legs: knees bent back so that the feet stay clear of the floor
CHIN = 1.575                                     # height of the chin, standing
timeline = rep(1.4, .4, 2.1, .6)
KEYS = (list(range(100, -1, -10)),)               # the skin is worked out from the top down to the hang: the shoulders are closer to standing there, so no fold stays behind on the chest
_f = SKIN[(np.abs(SKIN[:, 0]) < .14) & (SKIN[:, 2] > 1.12) & (SKIN[:, 1] < .06)]


def body(u):
    a = LEAN[0] + (LEAN[1] - LEAN[0]) * smooth(u); return trunk(about(X, -a), look=-.75 * a, raise_=RISE[0] + (RISE[1] - RISE[0]) * smooth(min(u / .55, 1)), back=-2 + 9 * u)


def legs(M):
    h = pt(M['pelvis'], J['hip']); R = lambda t: about(X, t); v0, v1 = J['knee'] - J['hip'], J['ankle'] - J['knee']; own = turn(v1, A([0, -1., 0]), v0, A([0, -1., 0]))
    T = R(-HIP); knee = h + T @ v0; C = R(-HIP + KNEE); ank = knee + C @ v1; M['thigh'], M['calf'] = at(T, J['hip'], h), at(C, J['knee'], knee); F = C @ R(TOES); M['foot'] = at(F, J['ankle'], ank); M['ball'] = at(F @ R(6), rest['ball'][0], pt(M['foot'], rest['ball'][0])); return M


def place(u):
    """Trunk hung under the bar: how high it is and how far behind the bar."""
    lift = lambda M, z: move(M, A([0, 0, z])) or M
    M = body(0); s = pt(M['clavicle'], J['shoulder']); z0 = BAR - ((la + lb + ALONG) ** 2 * .9945 - (HOLD - s[0]) ** 2 - .02 ** 2) ** .5 - s[2]; low = pt(M['head'], A([0, -.09, CHIN]))[2] + z0
    M = body(1); high = BAR + .045; z1 = high - pt(M['head'], A([0, -.09, CHIN]))[2]; M = body(u); z = low + (high - low) * u - pt(M['head'], A([0, -.09, CHIN]))[2]; lift(M, z)
    F = np.concatenate([carried(M, b, _f[g(_f[:, 2])]) for b, g in (('spine_03', lambda q: q < 1.5), ('head', lambda q: q > 1.53))]); F = F[np.abs(F[:, 2] - BAR) < .06]; s = pt(M['clavicle'], J['shoulder']); hung = .02 + .07 * smooth(u) - s[1]
    need = -F[:, 1].min() + NEAR if len(F) else -9; return M, hung, need


_u = np.linspace(0, 1, 41); _p = [place(u)[1:] for u in _u]; _y = np.array([max(a, b) for a, b in _p])
for _ in range(1): _k = np.exp(-.5 * ((_u[:, None] - _u) / .10) ** 2); _w = np.array([np.max(_y - 9 * np.abs(_u - q) ** 2 * .5) for q in _u]); _s = (_k * _w).sum(1) / _k.sum(1); _s += max((np.array([b for _, b in _p]) - _s).max(), 0) * smooth(np.clip(_u / .5, 0, 1))      # never through the face, and without a jolt


def pose(u):
    M = place(u)[0]; move(M, A([0, np.interp(u, _u, _s), 0])); legs(M); s = pt(M['clavicle'], J['shoulder']); c = A([HOLD, 0, BAR]); el = s; pole = A([1., -.30 + .35 * u, -.55 - .3 * u])
    for _ in range(14):
        v = U(c - el); palm = U(A([0, -1., 0]) + v * v[1]); up, fore, hd = reach(M, c, -X, palm, pole); el = s + up * la
    r = arm(M, up, fore, palm, A([.2, -1., 0]), hd); return (M, A([0, r[0][1], r[0][2]]), r)


def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
