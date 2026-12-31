"""Standing dumbbell calf raise on the hand-made figure: the balls of the feet on a low block, the heels go from just off the floor to as
high as they reach. The legs stay straight, the toes stay flat on the block and bend at their root, the body travels straight up and keeps
its weight over the part of the foot that carries it. frame(i): i 0..100 = rising; same path back."""
import numpy as np
from db import *

BLOCK = .045                                     # height of the block (calf_block.py)
HIGH, SOFT, ARM, AHEAD = 35, 4, 7, 3             # heel up from flat, degrees; what is left of the knee bend; the hanging arms: elbow, and in front of the side seam
OVER = .64, .94                                  # the weight between ankle (0) and ball of the foot (1): at the bottom, at the top
HEEL, LEAN = .003, 3                              # under the heel at the bottom; the trunk leans with the legs, degrees
KEYS = ([0, 8, 16, 24, 32, 40, 48, 56, 64, 72, 80, 90, 100],)
timeline = rep(1.2, .8, 1.8)
_b = SKIN[(SKIN[:, 0] > 0) & (SKIN[:, 2] < .05) & (SKIN[:, 1] < rest['ball'][0][1])]; BALL = rest['ball'][0][2] - _b[:, 2].min()
_h = SKIN[(SKIN[:, 0] > 0) & (SKIN[:, 2] < .08) & (SKIN[:, 1] > .0)]
B0 = rest['ball'][0]; ROOT = A([B0[0], B0[1], BLOCK + BALL])
_t0 = U(A([*(B0 - J['ankle'])[:2], 0])); SIDE = np.cross(UP, _t0)      # the foot tips about the line across its own length


def foot(q): R = about(SIDE, q); return at(R, B0, ROOT)
def heel(q): return carried({'foot': foot(q)}, 'foot', _h)[:, 2].min()


SIGN = 1 if heel(20) > heel(0) else -1
LOW = solve(lambda q: heel(SIGN * q) - HEEL, -40, 5)


def pose(u, out):
    q = LOW + (HIGH - LOW) * u; M = trunk(about(X, LEAN), look=LEAN, raise_=-4., back=2.); F = foot(SIGN * q); ank = pt(F, J['ankle'])
    over = ank[1] + (ROOT[1] - ank[1]) * (OVER[0] + (OVER[1] - OVER[0]) * u); hj = pt(M['pelvis'], J['hip'])      # where the weight goes: over the ball of the foot, which alone stands on the block
    g = np.radians(SOFT); L = (lt ** 2 + lc ** 2 + 2 * lt * lc * np.cos(g)) ** .5; hy = (over - .12 * ank[1]) / .88; wide = ank[0] - hj[0]; dy = hy - ank[1]
    move(M, A([0, hy, ank[2] + (L ** 2 - wide ** 2 - dy ** 2) ** .5]) - hj * A([0, 1, 1])); leg(M, ank); M['foot'] = F; M['ball'] = at(np.eye(3), B0, ROOT)
    w, a, e = np.radians(out), np.radians(AHEAD), np.radians(ARM); up = U(A([np.sin(w), -np.sin(a), -np.cos(w)])); ahead = A([-.02, -1., 0]); ahead = U(ahead - up * (ahead @ up))
    return (M, *arm(M, up, up * np.cos(e) + ahead * np.sin(e), np.cross(up, ahead), ahead))


OUT = max(solve(lambda w: (lambda r: gap(r[1], r[2], carried(r[0], 'thigh', THIGH)) - .006)(pose(u, w)), 2, 30) for u in (0., .5, 1.))      # the dumbbells clear the thighs all the way


def marks(i): return pose(smooth(min(max(i, 0), 100) / 100), OUT)[1:]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100), OUT); return r[0], r[1], np.eye(3)
