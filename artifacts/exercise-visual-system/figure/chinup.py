"""Chin-up: the pull-up of this figure with the palms facing the body, hands shoulder-width. The elbows travel in front of the ribs and
end close beside them, the chin passes the bar. The bar stands still, the body moves. frame(i): i 0..100 = pulling; same path back."""
import numpy as np
from db import *
import pullup as Q
from pullup import BAR, CHIN, body, legs, _f, KEYS

HOLD, NEAR = .215, .030                          # hand from the middle: shoulder width; bar centre to the skin of face, neck and chest
timeline = rep(1.4, .4, 2.1, .6)
_at = lambda M: pt(M['head'], A([0, -.09, CHIN]))[2]


def place(u):
    """Trunk hung under the bar: how high it is and how far behind the bar."""
    M = body(0); s = pt(M['clavicle'], J['shoulder']); low = _at(M) + BAR - ((la + lb + ALONG) ** 2 * .9935 - (HOLD - s[0]) ** 2 - .02 ** 2) ** .5 - s[2]; high = BAR + .045
    M = body(u); move(M, A([0, 0, low + (high - low) * u - _at(M)]))
    F = np.concatenate([carried(M, b, _f[g(_f[:, 2])]) for b, g in (('spine_03', lambda q: q < 1.5), ('head', lambda q: q > 1.53))]); F = F[np.abs(F[:, 2] - BAR) < .06]
    return M, .02 + .09 * smooth(u) - pt(M['clavicle'], J['shoulder'])[1], -F[:, 1].min() + NEAR if len(F) else -9


_u = np.linspace(0, 1, 41); _p = [place(u)[1:] for u in _u]; _y = np.array([max(a, b) for a, b in _p])
_k = np.exp(-.5 * ((_u[:, None] - _u) / .10) ** 2); _w = np.array([np.max(_y - 4.5 * (_u - q) ** 2) for q in _u]); _s = (_k * _w).sum(1) / _k.sum(1); _s += max((np.array([b for _, b in _p]) - _s).max(), 0) * smooth(np.clip(_u / .5, 0, 1))      # never through the face, and without a jolt


def pose(u):
    M = place(u)[0]; move(M, A([0, np.interp(u, _u, _s), 0])); legs(M); s = pt(M['clavicle'], J['shoulder']); c = A([HOLD, 0, BAR]); el = s; pole = mix([.55, -.95, -.45], [.12, -1., -.75], smooth(min(u / .6, 1)))
    for _ in range(14): v = U(c - el); palm = U(A([0, 1., 0]) - v * v[1]); up, fore, hd = reach(M, c, X, palm, pole); el = s + up * la
    r = arm(M, up, fore, palm, A([-.95, .8, 0]), hd); return M, A([0, r[0][1], r[0][2]]), r


def at_(i): return pose(smooth(min(max(i, 0), 100) / 100))
def frame(i): r = at_(i); return r[0], r[1], np.eye(3)
