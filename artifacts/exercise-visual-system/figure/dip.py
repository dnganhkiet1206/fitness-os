"""Dip between two parallel bars on the hand-made figure, triceps version: from straight arms the elbows travel back beside the
ribs until the upper arms are about level, and the trunk leans forward only as far as balance asks: the weight of the body
stays over the hands. frame(i): i 0..100 = going down; same path back."""
import numpy as np
from db import *

BAR, HOLD = 1.02, .262                           # height of the bars; bar from the middle
LEAN, STRAIGHT, LEVEL = (5, 25), 6, 0            # trunk forward from upright, top and bottom; bend left in the elbow at the top; upper arm above the horizontal at the bottom, degrees
THIGH, KNEE, TOES = (4, 18), (58, 76), 30        # legs: thigh back from hanging straight down, knee bent, toes pointed
PALM = 42                                        # the palm lies on top of the bar and outside it: this far from facing the body
timeline = rep(1.8, .3, 1.4, .5, ('top', 'down', 'bottom', 'up'))
TOL = .0016                                       # the arm folds far behind the body: kept closer than usual when packed
_mix = lambda p, u: p[0] + (p[1] - p[0]) * u


def body(u):
    a = _mix(LEAN, u); M = trunk(about(X, a), look=.62 * a, raise_=-3 + 5 * u, back=1 + 8 * u); h = pt(M['pelvis'], J['hip']); v0, v1 = J['knee'] - J['hip'], J['ankle'] - J['knee']
    T = about(X, _mix(THIGH, u)); knee = h + T @ v0; C = about(X, _mix(THIGH, u) + _mix(KNEE, u)); ank = knee + C @ v1; M['thigh'], M['calf'] = at(T, J['hip'], h), at(C, J['knee'], knee)
    F = C @ about(X, TOES); M['foot'] = at(F, J['ankle'], ank); M['ball'] = at(F @ about(X, 6), rest['ball'][0], pt(M['foot'], rest['ball'][0])); return M


def weight(M, el, w):
    """Where the weight of the body lies, front to back."""
    p = lambda b, q: pt(M[b], A(q, float)); m = ((.43, p('spine_02', [0, .0, 1.16])), (.08, p('head', [0, -.01, 1.66])), (.10, p('pelvis', [0, .01, .95])), (.05, (pt(M['clavicle'], J['shoulder']) + el) / 2), (.04, (el + w) / 2), (.20, pt(M['thigh'], J['hip'] * .56 + J['knee'] * .44)), (.085, pt(M['calf'], J['knee'] * .56 + J['ankle'] * .44)), (.025, pt(M['foot'], J['ankle'])))
    return sum(a * q[1] for a, q in m) / sum(a for a, _ in m)


GRIP = A([HOLD, 0, BAR]); _t = np.radians(PALM); PN = A([-np.cos(_t), 0, -np.sin(_t)]); FWD = A([0, -1., 0])
def elbow(M): up, fore, hd = reach(M, GRIP, FWD, PN, A([.30, 1., .15])); return up, fore, hd


def place(u, z):
    """The body with its shoulder joint z above the bars, balanced over the hands."""
    M = body(u); s = pt(M['clavicle'], J['shoulder']); move(M, A([0, -s[1], BAR + z - s[2]]))
    def off(y): N = {b: m.copy() for b, m in M.items()}; move(N, A([0, y, 0])); up, fore, _ = elbow(N); e = pt(N['clavicle'], J['shoulder']) + up * la; return weight(N, e, e + fore * lb)
    y = solve(off, -.40, .20); move(M, A([0, y, 0])); return M


def _bend(z): up, fore, _ = elbow(place(0, z)); return STRAIGHT - np.degrees(np.arccos(np.clip(up @ fore, -1, 1)))
TOP = solve(_bend, .35, .66)
LOW = solve(lambda z: np.degrees(np.arcsin(-elbow(place(1, z))[0][2])) + LEVEL, .15, .50)      # upper arm points from the shoulder back and a little up


def pose(u):
    M = place(u, _mix((TOP, LOW), u)); up, fore, hd = elbow(M); return (M, arm(M, up, fore, PN, FWD, hd))


def held(i): return pose(smooth(min(max(i, 0), 100) / 100))
def frame(i): M, r = held(i); return M, A([0, r[0][1], r[0][2]]), np.eye(3)
