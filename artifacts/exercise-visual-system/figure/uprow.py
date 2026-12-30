"""Upright row with a barbell on the hand-made figure: overhand grip about shoulder-width, the elbows lead up and out while the bar
climbs close to the body to the upper chest, and it stops when the elbows come level with the shoulders. frame(i): i 0..100 = pulling; same path back.
The end of the lift is set by the elbows. They go out to the side, not forward: with the elbows in front the forearms hang and the bar stays under the chest."""
import numpy as np
from db import *

HOLD, BAR, NEAR, SOFT = .245, .014, .006, 5            # hand from the middle; radius of the bar; bar to body; elbow bend while hanging
RAISE, BACK, LEAN = (-3, 11), 3, 0                      # collar bones from their rest line, hanging and at the top; shoulder blades back
STOP, SLIP = -2, 8                                      # the upper arm stops this many degrees below level; the bar turns a little in the fist, so the wrist bends less
timeline = rep(1.4, .5, 2.0)
_f = np.concatenate([SKIN, CLOTH]); FRONT = _f[(np.abs(_f[:, 0]) < .30) & (_f[:, 2] > .60) & (_f[:, 2] < 1.50) & (_f[:, 1] < .05)]; BODY = FRONT[(np.abs(FRONT[:, 0]) < .17) | (FRONT[:, 2] < .95)]


def clear(z):
    """How far forward the bar has to be at height z to clear thighs, belly and chest."""
    q = BODY[np.abs(BODY[:, 2] - z) < .03]; return q[:, 1].min() - BAR - NEAR


_z = np.linspace(.70, 1.45, 76); _y = np.array([clear(z) for z in _z]); _k = np.exp(-.5 * ((_z[:, None] - _z) / .05) ** 2); _s = (_k * _y).sum(1) / _k.sum(1); _s -= max((_s - _y).max(), 0)
def ahead(z): return float(np.interp(z, _z, _s))


def lifted(M, c, palm, pole, u):
    """reach() of db.py, with the bar slipping round in the fist as the arms open."""
    t = np.radians(TILT + SLIP * u); hd = U(U(np.cross(-X, palm)) * np.cos(t) - X * np.sin(t)); w = c - hd * ALONG - palm * OFF; s = pt(M['clavicle'], J['shoulder']); el = two(s, w, la, lb, U(A(pole, float))); return U(el - s), U(w - el), hd


def pose(u, z=None):
    M = stand(back=BACK, raise_=RAISE[0] + (RAISE[1] - RAISE[0]) * smooth(u)); s = pt(M['clavicle'], J['shoulder']); c = A([HOLD, ahead(z), z]); pole = mix([.8, .22, .1], [1., .55, .55], min(u * 1.3, 1))
    el = s + A([.1, 0, -la])
    for _ in range(12):
        v = c - el; v = U(A([0, v[1], v[2]])); palm = U(A([0, 1., 0]) - v * v[1]); up, fore, hd = lifted(M, c, palm, pole, u); el = s + up * la
    r = arm(M, up, fore, palm, A([.3, -1., 0]), hd); return M, A([0, r[0][1], r[0][2]]), r


def bend(u, z): M = pose(u, z)[0]; return np.degrees(np.arccos(np.clip(U(M['upperarm'][:3, :3] @ d) @ U(M['lowerarm'][:3, :3] @ d2), -1, 1)))
def level(z): M = pose(1, z)[0]; return np.degrees(np.arcsin((M['upperarm'][:3, :3] @ d)[2]))


_own = np.degrees(np.arccos(U(d) @ U(d2))); LOW = solve(lambda z: bend(0, z) - _own - SOFT if z > .72 else -1, .70, 1.1); HIGH = solve(lambda z: level(z) + STOP, 1.05, 1.44)
def at_(i): u = smooth(min(max(i, 0), 100) / 100); return pose(u, LOW + (HIGH - LOW) * u)
def held(i): return at_(i)[2]
def frame(i): r = at_(i); return r[0], r[1], np.eye(3)
