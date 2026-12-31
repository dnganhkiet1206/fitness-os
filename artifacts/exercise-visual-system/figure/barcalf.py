"""Standing barbell calf raise on the hand-made figure: the bar on the upper back as in the back squat, feet and block as in the dumbbell
calf raise. The trunk keeps one slight lean, so that bar and body stay above the part of the foot that carries them.
frame(i): i 0..100 = rising; same path back."""
from db import *
from calfraise import OVER, foot, LOW, HIGH, SIGN, SOFT, B0, ROOT, KEYS
from goodmorning import _ARM, _BAR

LEAN, FRONT = 7, .010                            # trunk from upright, the whole way, degrees; the bar on the back pulls the weight behind: the whole body stands that much further forward
timeline = rep(1.3, .8, 1.9)


def pose(u):
    M = trunk(about(X, LEAN), look=.8 * LEAN); F = foot(SIGN * (LOW + (HIGH - LOW) * u)); ank = pt(F, J['ankle']); over = ank[1] + (ROOT[1] - ank[1]) * (OVER[0] + (OVER[1] - OVER[0]) * u) - FRONT; hj = pt(M['pelvis'], J['hip'])
    g = np.radians(SOFT); L = (lt ** 2 + lc ** 2 + 2 * lt * lc * np.cos(g)) ** .5; bar, top = pt(M['spine_03'], _BAR)[1] - hj[1], pt(M['spine_03'], A([0, .01, 1.30]))[1] - hj[1]
    hy = over - (.30 * bar + .40 * top) / 1.; hy = (hy - .12 * ank[1]) / .88; wide = ank[0] - hj[0]; dy = hy - ank[1]      # bar, trunk and legs balance over that point
    move(M, A([0, hy, ank[2] + (L ** 2 - wide ** 2 - dy ** 2) ** .5]) - hj * A([0, 1, 1])); leg(M, ank); M['foot'] = F; M['ball'] = at(np.eye(3), B0, ROOT); bar = pt(M['spine_03'], _BAR)
    for b, m in _ARM.items(): M[b] = M['spine_03'] @ m
    return M, A([0, bar[1], bar[2]]), M['spine_03'][:3, :3]


def frame(i): return pose(smooth(min(max(i, 0), 100) / 100))
