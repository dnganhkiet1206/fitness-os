"""Stiff-legged dumbbell deadlift on the hand-made figure: the hips go back, the knees stay softly bent, the spine keeps its
natural curve and the dumbbells travel close in front of the legs. frame(i): i 0..100 = lowering; same path back up."""
import numpy as np
from db import *


DOWN, KNEE = 76, (5, 17)                         # trunk from upright at the bottom; knee bend at the top and at the bottom
WIDE, NEAR = .185, .004                          # middle of the handle from the middle of the body; dumbbell to leg
timeline = rep(2.2, .3, 1.6, .5, ('top', 'down', 'bottom', 'up'))


def pose(u):
    p = DOWN * u; k = KNEE[0] + (KNEE[1] - KNEE[0]) * u; load = .16
    for _ in range(3):
        M = stand(p, k, look=16 * u, back=2., load=load); s = pt(M['clavicle'], J['shoulder']); legs = np.concatenate([carried(M, 'thigh', THIGH), carried(M, 'calf', SHIN)])
        def hold(c): v = U(c - s); palm = U(A([0, 1., 0]) - v * v[1]); t = np.radians(TILT); return U(U(np.cross(-X, palm)) * np.cos(t) - X * np.sin(t)), palm
        def put(y):
            """The handle at depth y, as low as the arms reach."""
            def far(z): c = A([WIDE, y, z]); hd, palm = hold(c); return (la + lb) * .996 - np.linalg.norm(c - hd * ALONG - palm * OFF - s)
            return A([WIDE, y, solve(far, -.2, s[2])])
        y = solve(lambda q: NEAR - gap(put(q), X, legs), -.60, -.02); c = put(y); load = J['ankle'][1] - y
    v = c - s; palm = U(A([0, 1., 0]) - U(v) * U(v)[1]); up, fore, hd = reach(M, c, -X, palm, A([.55, .8, 0])); return (M, *arm(M, up, fore, palm, A([.2, -1., 0]), hd))


def marks(i): return pose(smooth(min(max(i, 0), 100) / 100))[1:]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
