"""Conventional barbell deadlift on the hand-made figure: the bar starts on the floor over the middle of the foot, the arms hang
straight, the knees open first while the trunk keeps its angle, and once the bar has passed the knees the hips come through.
The bar stays against the legs. frame(i): i 0..100 = lifting; same path back down. Each pose is solved from the height of the bar."""
import numpy as np
from db import *

PLATE, BAR = .225, .014                          # radius of the plate, so the height of the bar on the floor; radius of the bar
GRIP, MID, NEAR = .246, J['ankle'][1] - .105, .003      # hand from the middle; the bar over the middle of the foot; bar to leg
KEYS = (list(range(100, -1, -10)),)               # the skin is worked out from standing down to the floor, so that no fold stays behind when the hips open
KNEE, SIT = 88, .22                              # knee bend on the floor, degrees; how much the hips sit back there, so that the shins do not push the bar over the toes; the trunk follows from the length of the arms
timeline = rep(1.6, .4, 2.0, .6, ('bottom', 'up', 'top', 'down'))
_LEG = lambda M: np.concatenate([carried(M, 'thigh', THIGH), carried(M, 'calf', SHIN)])


def hands(c, s):
    v = U(c - s); palm = U(A([0, 1., 0]) - v * v[1]); t = np.radians(TILT); return U(U(np.cross(-X, palm)) * np.cos(t) - X * np.sin(t)), palm


def hang(p, k, load, mid=None, grip_=None):
    """Body with the trunk at p and the knees bent by k, and the bar as low as straight arms let it hang, just in front of the legs. mid: furthest back the bar may be."""
    GRIP, MID = grip_ or globals()['GRIP'], globals()['MID'] if mid is None else mid
    M = stand(p, k, look=.24 * p, back=2., load=load); s = pt(M['clavicle'], J['shoulder']); L = _LEG(M)
    def put(y):
        def far(z): c = A([GRIP, y, z]); hd, palm = hands(c, s); return (la + lb) * .997 - np.linalg.norm(c - hd * ALONG - palm * OFF - s)
        return A([GRIP, y, solve(far, -.6, s[2])])
    c = put(MID)
    for _ in range(3): c = put(front_of(L, c, MID))
    return M, s, c


def front_of(L, c, MID=MID):
    """How far forward the bar must be at this height to clear the legs."""
    r = BAR + NEAR; z = np.abs(L[:, 2] - c[2]); q = L[z < r]; return min(MID, (q[:, 1] - np.sqrt(r * r - z[z < r] ** 2)).min()) if len(q) else MID


def knees(h, top):
    """Knee bend for a bar height: they open first, are nearly straight when the bar passes them, and lock together with the hips."""
    t = (h - PLATE) / (top - PLATE); return KNEE * (1 - .74 * smooth(min(t / .56, 1)) - .26 * smooth(np.clip((t - .45) / .55, 0, 1)))


TOP = hang(0, 0, J['ankle'][1] - MID)[2][2]


def pose(u):
    h = PLATE + (TOP - PLATE) * u; k = knees(h, TOP); load = J['ankle'][1] - MID
    if u >= 1: M, s, c = hang(0, 0, load)
    else:
        sit = SIT * (1 - u) ** 1.5
        for _ in range(3): p = solve(lambda q: h - hang(q, k, load + sit)[2][2], 0, 100); M, s, c = hang(p, k, load + sit); load = J['ankle'][1] - c[1]
    hd, palm = hands(c, s); up, fore, hd = reach(M, c, -X, palm, A([.55, .8, 0])); r = arm(M, up, fore, palm, A([.2, -1., 0]), hd); return (M, A([0, r[0][1], r[0][2]]), r)


def held(i): return pose(smooth(min(max(i, 0), 100) / 100))[2]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
