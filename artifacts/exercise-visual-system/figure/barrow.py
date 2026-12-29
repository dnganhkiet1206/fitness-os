"""Bent over barbell row, overhand grip, on the hand-made figure: trunk held at one angle, soft knees; the elbows drive up and back
past the ribs and the bar comes from hanging arms to the lower ribs. frame(i): i 0..100 = pulling; same path back."""
from bardeadlift import *
from db import KEYS

PITCH, BEND, HOLD = 50, 26, .285                 # trunk from upright; knee bend; hand from the middle: a little wider than the shoulders
TOUCH, FLARE = 1.165, .62                        # height, standing, of the place on the trunk the bar comes to; how far the elbows leave the body
timeline = rep(1.2, .4, 1.9)
_y = SKIN[(np.abs(SKIN[:, 0]) < .13) & (np.abs(SKIN[:, 2] - TOUCH) < .03)][:, 1].min() - BAR - .004


def pose(u):
    y0 = min(hang(PITCH, BEND, .10, mid=.0, grip_=HOLD)[2][1], 0.); lie = lambda b: stand(PITCH, BEND, look=18, back=b, load=.10); s0 = pt(lie(-3)['clavicle'], J['shoulder'])
    def far(z): c = A([HOLD, y0, z]); hd, palm = hands(c, s0); return (la + lb) * .995 - np.linalg.norm(c - hd * ALONG - palm * OFF - s0)
    c0 = A([HOLD, y0, solve(far, -.2, s0[2])]); M = lie(-3 + 11 * u); s = pt(M['clavicle'], J['shoulder']); c1 = pt(M['spine_02'], A([0, _y, TOUCH])) * [0, 1, 1] + [HOLD, 0, 0]
    c = c0 + (c1 - c0) * [0, u ** 1.15, u]; pole = A([FLARE, .9, .55]); el = s
    for _ in range(12):                                                  # the hand stays in line with the forearm
        hd, palm = hands(c, el); up, fore, hd = reach(M, c, -X, palm, pole); el = s + up * la
    r = arm(M, up, fore, palm, A([.1, -1., 0]), hd); return (M, A([0, r[0][1], r[0][2]]), r)


def held(i): return pose(smooth(min(max(i, 0), 100) / 100))[2]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
