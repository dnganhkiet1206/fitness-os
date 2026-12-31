"""Barbell shrug on the hand-made figure: leaning forward a few degrees at the hips, held still, with the bar at arm's length in front of the thighs, only the shoulders
travel, straight up towards the ears and down again. The elbows keep the same soft angle, so the bar rises exactly as far as the
shoulders do. frame(i): i 0..100 = lifting; same path back."""
from bardeadlift import *
from bardeadlift import _LEG
from db import KEYS

HOLD = .240                                      # hand from the middle: just outside the hips
LOW, HIGH, SOFT = -4, 24, 6                      # collar bone from its rest line, degrees: hanging and at the top; bend of the elbow
LEAN, KNEE = 7, 6                                # trunk a little forward from the hips, held: the bar hangs close to the thighs and over the feet
BACK = 2                                         # shoulder blades slightly back, the whole way: no rolling
timeline = rep(1.0, 1.0, 1.8)


def pose(u):
    M = stand(LEAN, KNEE, look=LEAN, back=BACK, raise_=LOW + (HIGH - LOW) * u); s = pt(M['clavicle'], J['shoulder']); L = _LEG(M); R = (la ** 2 + lb ** 2 + 2 * la * lb * np.cos(np.radians(SOFT))) ** .5; y = MID
    def far(z): c = A([HOLD, y, z]); hd, palm = hands(c, s); return R - np.linalg.norm(c - hd * ALONG - palm * OFF - s)
    for _ in range(5): z = solve(far, -.6, s[2]); y = front_of(L, A([HOLD, y, z]), .2)
    c = A([HOLD, y, z]); hd, palm = hands(c, s); up, fore, hd = reach(M, c, -X, palm, A([.55, .8, 0])); r = arm(M, up, fore, palm, A([.2, -1., 0]), hd); return M, A([0, r[0][1], r[0][2]]), r


def held(i): return pose(smooth(min(max(i, 0), 100) / 100))[2]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
