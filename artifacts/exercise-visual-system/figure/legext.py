"""Leg extension on the hand-made figure: sitting back against the pad with the knees at the machine's pivot and the roller just above the feet. Only
the shins move, from a right angle to almost straight; the lever turns with them. Hands hold the grips beside the seat.
frame(i): i 0..100 = extending; same path back."""
import numpy as np
from db import *

SEAT, SIT, HIPS = .560, .088, .06                # top of the seat; hip joint above it; hip joint behind the origin
KNEE, WIDE = .066, .135                          # knee joint above the seat's level, and from the middle
BEND, FLEX = (96, 5), 8                          # bend of the knee at the start and at the top; toes this far from a right angle, degrees
LEAN = 14                                        # trunk back from upright
GRIP = A([.270, .015, .585])                     # left handle beside the seat
HANDLE = U(A([0, -.85, .53]))                     # the grips slant up towards the front
ONE, TOOL = True, 'ext_lever'                    # one lever in place of a pair of dumbbells
timeline = rep(1.3, .5, 2.2, .5, ('ready', 'up', 'squeeze', 'down'))
_h = A([J['hip'][0], HIPS, SEAT + SIT]); PIVOT = A([WIDE, _h[1] - (lt ** 2 - (WIDE - _h[0]) ** 2 - (SIT - KNEE) ** 2) ** .5, SEAT + KNEE])
_v = J['knee'] - J['hip']; _slope = np.arctan2(PIVOT[2] - _h[2], _h[1] - PIVOT[1])


def shin(u):
    """Direction of the shins."""
    a = -_slope + np.radians(BEND[0] + (BEND[1] - BEND[0]) * u); return A([0, -np.cos(a), -np.sin(a)])


def body(u):
    M = trunk(about(X, -LEAN), look=-.8 * LEAN, raise_=-1, back=2.); h = pt(M['pelvis'], J['hip']); move(M, A([0, HIPS - h[1], SEAT + SIT - h[2]])); v = shin(u)
    h, ank = pt(M['pelvis'], J['hip']), PIVOT + v * lc; front = np.cross(v, X)
    M['thigh'], M['calf'] = at(turn(J['knee'] - J['hip'], A([0, -1., 0]), PIVOT - h, UP), J['hip'], h), at(turn(J['ankle'] - J['knee'], A([0, -1., 0]), v, front), J['knee'], PIVOT); R = M['calf'][:3, :3] @ about(X, FLEX); M['foot'] = at(R, J['ankle'], pt(M['calf'], J['ankle'])); M['ball'] = at(R, rest['ball'][0], pt(M['foot'], rest['ball'][0])); return M


def pose(u):
    M = body(u); palm = U(A([-1., 0, 0])); up, fore, hd = reach(M, GRIP, HANDLE, palm, A([.35, 1., 0])); return M, arm(M, up, fore, palm, A([.1, -1., 0]), hd)


def marks(i): v = shin(smooth(min(max(i, 0), 100) / 100)); return A([0, PIVOT[1], PIVOT[2]]), X, v
def frame(i): return pose(smooth(min(max(i, 0), 100) / 100))[0], marks(i)[0], np.eye(3)
KEYS = [[100, 90, 81, 72, 63, 54, 45, 36, 27, 18, 9, 0]]   # the skin is worked out from the straight leg into the bend, or the creases of the bend stay in it
