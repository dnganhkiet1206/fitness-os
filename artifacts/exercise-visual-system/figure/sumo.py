"""Sumo barbell deadlift on the hand-made figure: feet wide and turned out, hands inside the knees, shins nearly upright and the trunk
more upright than in the conventional lift. The bar stays against the legs; knees and hips open together.
frame(i): i 0..100 = lifting; same path back down. Each pose is solved from the height of the bar."""
import numpy as np
from db import *
from bardeadlift import PLATE, BAR, NEAR, hands
from dbsquat import legs

STANCE, TOES, GRIP = .355, 40, .175                       # ankle from the middle; toes out, degrees; hand from the middle
LEAN = 51                                                 # trunk forward on the floor, degrees; the knee bend follows from the length of the arms
SIT = .06                                                 # hips a little further back while the bar passes the knees, so that the knees leave its way
SOFT = .996                                               # arms straight, not locked
KEYS = (list(range(100, -1, -10)),)                       # the skin is worked out from standing down to the floor
timeline = rep(1.6, .4, 2.0, .6, ('bottom', 'up', 'top', 'down'))
toe = A([np.sin(np.radians(TOES)), -np.cos(np.radians(TOES)), 0]); ANKLE = A([STANCE, J['ankle'][1], J['ankle'][2]]); MID = ANKLE[1] - .095; FEET = ANKLE[1] - .055 * np.cos(np.radians(TOES))
_v = J['knee'] - J['hip'], J['ankle'] - J['knee']; OWN = np.degrees(np.arccos(U(_v[0]) @ U(_v[1])))


def body(p, k, load):
    """Trunk p degrees forward, knees bent k degrees beyond straight, hips where body and bar balance over the feet. load: bar in front of the ankles."""
    M = trunk(about(X, p), look=.24 * p, back=2.); hj = pt(M['pelvis'], J['hip']); g = np.radians(OWN + k); L = (lt ** 2 + lc ** 2 + 2 * lt * lc * np.cos(g)) ** .5; wide = STANCE - J['hip'][0]; L = (L ** 2 - wide ** 2) ** .5
    top = pt(M['spine_03'], A([0, .01, 1.30])) - hj; sh = pt(M['clavicle'], J['shoulder']) - hj
    def off(t): hy = ANKLE[1] + L * np.sin(t); m = [(.50, hy + top[1]), (.10, hy + sh[1]), (.20, hy * .5 + ANKLE[1] * .5 - .05), (.12, ANKLE[1]), (.08, hy), (.45, ANKLE[1] - load)]; return sum(a * b for a, b in m) / sum(a for a, _ in m) - FEET
    t = solve(off, -.35, .6); move(M, A([J['hip'][0], ANKLE[1] + L * np.sin(t), ANKLE[2] + L * np.cos(t)]) - hj); return legs(M, ANKLE, toe)


def clear(M, c):
    """How far forward the bar must be at this height to clear legs, trunk and shorts."""
    P = np.concatenate([carried(M, 'thigh', THIGH), carried(M, 'calf', SHIN), carried(M, 'pelvis', _FRONT)]); r = BAR + NEAR; z = np.abs(P[:, 2] - c[2]); q = z < r
    return min(MID, (P[q, 1] - np.sqrt(r * r - z[q] ** 2)).min()) if q.any() else MID


_FRONT = np.concatenate([SKIN, CLOTH]); _FRONT = _FRONT[(_FRONT[:, 2] > .78) & (_FRONT[:, 2] < 1.05) & (np.abs(_FRONT[:, 0]) < .2)]


def hang(p, k, load):
    """The body, and the bar as low as straight arms let it hang, just in front of the legs."""
    M = body(p, k, load); s = pt(M['clavicle'], J['shoulder'])
    def put(y):
        def far(z): c = A([GRIP, y, z]); hd, palm = hands(c, s); return (la + lb) * SOFT - np.linalg.norm(c - hd * ALONG - palm * OFF - s)
        return A([GRIP, y, solve(far, -.6, s[2])])
    c = put(MID)
    for _ in range(3): c = put(clear(M, c))
    return M, s, c


_l = .10
for _ in range(6): _c = hang(0, 0, _l)[2]; _l = ANKLE[1] - _c[1]
TOP, LOAD = _c[2], _l


def lean(h): return LEAN * (1 - ((h - PLATE) / (TOP - PLATE)) ** 3.2)      # the knees open first and the trunk holds its angle; the hips come through once the bar has passed the knees


def pose(u):
    h = PLATE + (TOP - PLATE) * u; p = lean(h); load = LOAD
    if u >= 1: M, s, c = hang(0, 0, load)
    else:
        sit = SIT * np.sin(np.pi * u)
        for _ in range(4): k = solve(lambda q: h - hang(p, q, load + sit)[2][2], 0, 115); M, s, c = hang(p, k, load + sit); load = ANKLE[1] - c[1]
    hd, palm = hands(c, s); up, fore, hd = reach(M, c, -X, palm, A([.55, .8, 0])); r = arm(M, up, fore, palm, A([.2, -1., 0]), hd); return (M, A([0, r[0][1], r[0][2]]), r)


def held(i): return pose(smooth(min(max(i, 0), 100) / 100))[2]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
