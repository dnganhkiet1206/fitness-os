"""Smith machine squat on the hand-made figure: the bar on the upper back as in the back squat, but guided by its rails, so it goes straight up and
down. The feet stand a little in front of the bar and the trunk stays nearly upright; down until hip and knee joint are level.
frame(i): i 0..100 = going down; same path back up. Arms and hands are those of the checked back squat, carried along by the upper back."""
from db import *
from goodmorning import _ARM, _BAR

AHEAD = .25                                      # middle of the feet in front of the bar
LEAN, SOFT = (3, 17), 9                          # trunk from upright, standing and at the bottom; knee bend when standing, degrees
STANCE, TOE = .205, 20                           # ankle from the middle; feet turned out, degrees
LEVEL = -.005                                    # hip joint above the knee joint at the bottom
ONE, TOOL = True, 'smith_bar'
KEYS = ([0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100],)
timeline = rep(2.1, .3, 1.5, .5, ('top', 'down', 'bottom', 'up'))
ANKLE = A([STANCE, J['ankle'][1], J['ankle'][2]]); YB = J['ankle'][1] - .055 + AHEAD; _t = np.radians(TOE); OUT = A([np.sin(_t), -np.cos(_t), 0])


def body(u, z):
    a = LEAN[0] + (LEAN[1] - LEAN[0]) * smooth(u); M = trunk(about(X, a), look=.7 * a); b = pt(M['spine_03'], _BAR); move(M, A([0, YB - b[1], z - b[2]])); leg(M, ANKLE, OUT, OUT + A([0, 0, .15]))
    for b, m in _ARM.items(): M[b] = M['spine_03'] @ m
    return M


def solve(u, f, lo, hi):
    """The bar height between lo and hi at which f(M) changes sign from - to +."""
    for _ in range(40): m = (lo + hi) / 2; lo, hi = (m, hi) if f(body(u, m)) < 0 else (lo, m)
    return (lo + hi) / 2


_L = (lt ** 2 + lc ** 2 + 2 * lt * lc * np.cos(np.radians(SOFT))) ** .5
HIGH = solve(0., lambda M: np.linalg.norm(pt(M['pelvis'], J['hip']) - ANKLE) - _L, 1.0, 1.6); LOW = solve(1., lambda M: pt(M['pelvis'], J['hip'])[2] - pt(M['thigh'], J['knee'])[2] - LEVEL, .8, 1.3)


def pose(u): M = body(u, HIGH + (LOW - HIGH) * u); return M, A([0, YB, HIGH + (LOW - HIGH) * u])
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
def marks(i): return frame(i)[1], X, UP          # the bar with its slides never turns
