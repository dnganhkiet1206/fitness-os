"""45-degree leg press on the hand-made figure: lying back on the pad with hips and lower back held on it, the feet push a sled that
slides on rails at 45 degrees. frame(i): i 0..100 = letting the sled down until the knees are at about a right angle; same path back."""
import numpy as np
from db import *

RISE = np.radians(45); RAIL = A([0, -np.cos(RISE), np.sin(RISE)]); OVER = A([0, np.sin(RISE), np.cos(RISE)])      # the sled's way up; across the rails, towards the head
BACK = 60                                        # the trunk lies back this far from upright
HIP = A([0, .22, .44])                           # the hip joints
FEET, OUT, TIP = .150, 10, 12                    # ankles from the middle; toes out; the plate leans away from the feet at the toes: degrees
HIGH = .070                                      # ankles above the line through the hips along the rails
KNEE = (16, 92)                                  # bend of the knee, up and down
ONE, TOOL = True, 'press_sled'                   # one sled in place of a pair of dumbbells
timeline = rep(2.2, .4, 1.5, .5, ('top', 'down', 'bottom', 'up'))
_t = np.radians(TIP); TOE0, SOLE = OVER * np.cos(_t) + RAIL * np.sin(_t), OVER * np.sin(_t) - RAIL * np.cos(_t)      # up the plate; out of the plate to the body
TOE = U(TOE0 * np.cos(np.radians(OUT)) + X * np.sin(np.radians(OUT)))
LIE = about(X, -BACK); ALONG_, FRONT = LIE @ UP, LIE @ A([0, -1., 0])      # along the trunk to the head; out of the belly
GRIP = HIP + X * .285 - ALONG_ * .095 + FRONT * .030; HANDLE = U(FRONT + ALONG_ * .30)


def upper():
    M = trunk(LIE, look=-24, raise_=-1, back=2.); h = pt(M['pelvis'], J['hip']); move(M, A([0, HIP[1] - h[1], HIP[2] - h[2]])); return M


def ankle(r): return A([FEET, *(HIP + RAIL * r + OVER * HIGH)[1:]])
_h = A([J['hip'][0], *HIP[1:]])
def _bend(r): D = np.linalg.norm(ankle(r) - _h); return 180 - np.degrees(np.arccos(np.clip((lt ** 2 + lc ** 2 - D ** 2) / (2 * lt * lc), -1, 1)))
FAR, NEAR = (solve(lambda r: b - _bend(r), .30, .95) for b in KNEE)


def body(r):
    M = upper(); h, a = pt(M['pelvis'], J['hip']), ankle(r); k = two(h, a, lt, lc, TOE); n = U(np.cross(k - h, a - k)); fr = A([0, -1., 0])
    for b, a0, b0, p0, p1 in (('thigh', J['hip'], J['knee'], h, k), ('calf', J['knee'], J['ankle'], k, a)):
        v = U(p1 - p0); q = np.cross(n, v); M[b] = at(turn(b0 - a0, fr, v, q if q @ TOE > 0 else -q), a0, p0)
    t0 = rest['foot'][1] - rest['foot'][0]; t0 = U(A([t0[0], t0[1], 0])); R = turn(t0, UP, TOE, SOLE); M['foot'] = at(R, J['ankle'], a); M['ball'] = at(R, rest['ball'][0], pt(M['foot'], rest['ball'][0])); return M


def pose(r):
    M = body(r); palm = -X; up, fore, hd = reach(M, GRIP, HANDLE, palm, A([.45, .5, -.6])); return M, arm(M, up, fore, palm, U(HANDLE), hd)


def far(i): return FAR + (NEAR - FAR) * smooth(min(max(i, 0), 100) / 100)
def marks(i): return A([0, *(ankle(far(i)) - SOLE * J['ankle'][2])[1:]]), X, RAIL
def frame(i): return pose(far(i))[0], marks(i)[0], np.eye(3)
