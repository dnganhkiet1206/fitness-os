"""Romanian deadlift with a barbell on the hand-made figure: from standing the hips go back, the knees stay softly bent, the back
keeps its shape and the bar slides down the legs to the middle of the shins, then the hips come through again.
frame(i): i 0..100 = lowering; same path back up."""
from bardeadlift import *
from db import KEYS

DOWN, SOFT = 72, (4, 22)                         # trunk from upright at the bottom; knee bend at the top and at the bottom
timeline = rep(2.4, .3, 1.7, .5, ('top', 'down', 'bottom', 'up'))


def pose(u):
    p = DOWN * u; k = SOFT[0] + (SOFT[1] - SOFT[0]) * smooth(min(u / .7, 1)); load = .12
    for _ in range(3): M, s, c = hang(p, k, load, mid=.2); load = J['ankle'][1] - c[1]
    hd, palm = hands(c, s); up, fore, hd = reach(M, c, -X, palm, A([.55, .8, 0])); r = arm(M, up, fore, palm, A([.2, -1., 0]), hd); return (M, A([0, r[0][1], r[0][2]]), r)


def held(i): return pose(smooth(min(max(i, 0), 100) / 100))[2]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
