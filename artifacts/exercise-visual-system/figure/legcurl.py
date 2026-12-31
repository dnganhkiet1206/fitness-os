"""Lying leg curl on the hand-made figure: face down on a pad that is highest under the hips, knees just past its end and level with the
machine's pivot, the roller above the heels. Only the shins move, from almost straight to well past upright, heels towards the glutes.
frame(i): i 0..100 = curling; same path back."""
import numpy as np
from db import *

HIP = A([0, .02, .80]); FALL, DROP = 10, 14       # the hip joints; trunk down to the head, thighs down to the knees: degrees under level
WIDE = .128                                       # knees from the middle
BEND, FLEX = (6, 118), -6                         # bend of the knee, start and top; the foot a little loose
ONE, TOOL = True, 'curl_lever'                    # one lever in place of a pair of dumbbells
timeline = rep(1.3, .4, 2.2, .5, ('ready', 'up', 'squeeze', 'down'))
LIE = about(X, 90 + FALL); HEAD, BELLY = LIE @ UP, LIE @ A([0, -1., 0])       # towards the head; out of the belly, down
_x = J['hip'][0]; _l = (lt ** 2 - (WIDE - _x) ** 2) ** .5; _d = np.radians(DROP); PIVOT = A([WIDE, HIP[1] + _l * np.cos(_d), HIP[2] - _l * np.sin(_d)])


def shin(u): a = np.radians(BEND[0] + (BEND[1] - BEND[0]) * u - DROP); return A([0, np.cos(a), np.sin(a)])


def body(u):
    M = trunk(LIE, look=26, raise_=4, back=-6.); h = pt(M['pelvis'], J['hip']); move(M, A([0, HIP[1] - h[1], HIP[2] - h[2]])); h = pt(M['pelvis'], J['hip']); v, w = shin(u), U(PIVOT - h); fr = A([0, -1., 0])
    M['thigh'], M['calf'] = at(turn(J['knee'] - J['hip'], fr, w, -UP), J['hip'], h), at(turn(J['ankle'] - J['knee'], fr, v, np.cross(v, X)), J['knee'], PIVOT)
    R = M['calf'][:3, :3] @ about(X, FLEX); M['foot'] = at(R, J['ankle'], pt(M['calf'], J['ankle'])); M['ball'] = at(R, rest['ball'][0], pt(M['foot'], rest['ball'][0])); return M


_s = pt(body(0)['clavicle'], J['shoulder']); GRIP = _s + A([.050, -.315, -.250]); HANDLE = U(A([0, -.25, 1.]))
def pose(u):
    M = body(u); palm = U(A([-1., 0, 0])); up, fore, hd = reach(M, GRIP, HANDLE, palm, A([.35, .35, -1.])); return M, arm(M, up, fore, palm, UP, hd)


def marks(i): return A([0, *PIVOT[1:]]), X, shin(smooth(min(max(i, 0), 100) / 100))
def frame(i): return pose(smooth(min(max(i, 0), 100) / 100))[0], marks(i)[0], np.eye(3)
