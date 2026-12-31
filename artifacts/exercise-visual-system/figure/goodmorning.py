"""Barbell good morning on the hand-made figure: the bar lies on the upper back as in the back squat, the hips go back over nearly
still, softly bent knees, and the back keeps its shape until the trunk is about 20 degrees above level. frame(i): i 0..100 = lowering;
same path back up. Arms, hands and bar are those of the checked back squat, carried along by the upper back."""
import squat
from db import *

TOP, DOWN, SOFT = 13, 74, (3, 24)                       # trunk from upright, standing (the bar over the middle of the foot) and at the bottom; knee bend at the top and at the bottom
timeline = rep(2.4, .3, 1.8, .5, ('top', 'down', 'bottom', 'up'))
KEYS = ([0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100],)
_M, _bar, _ = squat.frame(squat.KEYS[0][0]); _in = np.linalg.inv(_M['spine_03']); _BAR = pt(_in, _bar)
_ARM = {b: _in @ m for b, m in _M.items() if b.split('_')[0] in ('clavicle', 'upperarm', 'lowerarm', 'hand', 'index', 'middle', 'ring', 'pinky', 'thumb')}


def pose(u):
    p = TOP + (DOWN - TOP) * u; k = SOFT[0] + (SOFT[1] - SOFT[0]) * smooth(min(u / .8, 1)); load = 0.
    for _ in range(6): M = stand(p, k, look=.22 * p, load=load); bar = pt(M['spine_03'], _BAR); load = J['ankle'][1] - bar[1]
    for b, m in _ARM.items(): M[b] = M['spine_03'] @ m
    return M, A([0, bar[1], bar[2]]), M['spine_03'][:3, :3]


def frame(i): return pose(smooth(min(max(i, 0), 100) / 100))
