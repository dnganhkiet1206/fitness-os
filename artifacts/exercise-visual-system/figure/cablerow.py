"""Seated cable row with the close V handle on the hand-made figure: sitting on the long pad, feet on the slanted plates, knees soft. From straight
arms the shoulder blades come back first, then the elbows travel close past the ribs until the handle is just in front of the navel. The trunk
stays near upright: a touch forward at the start, a touch back at the end. frame(i): i 0..100 = pulling; same path back."""
import numpy as np
from db import *

SEAT, SIT, HIPS = .420, .088, .06                # top of the pad; hip joint above it; hip joint behind the origin
STEP, PLATE, TOE = A([.125, .290]), 62, 8        # ankle: from the middle, above the floor; slant of the foot plate and toes out, degrees
KNEE = 26                                        # bend of the knee, degrees
LEAN, RISE, BACK = (-7, 5), (1, -2), (-11, 11)   # trunk back from upright; shoulder blades up, and drawn back: arms long, handle at the belly
HOLD, NEAR = .082, .072                          # grip from the middle; grip to the skin of the belly
SLANT, YAW = 20, .75                             # the grips lean away at the top, degrees; how much the fist turns round the grip after the forearm
REACH = 1.003                                    # how much of the arm's length is used at the start
START, END = .800, 1.125                         # height of the grip at the start; at the end, as a height on the standing figure: just above the navel
CABLE = dict(tower='row_tower', load='cable_load', bar='v_handle', pulley=(0, -.830, .655), drop=(0, -.95, 1.60), hook=(0, -.088, 0), top=.615, at=(0, -.32, 0))
timeline = rep(1.2, .5, 2.0, .5, ('ready', 'pull', 'squeeze', 'close'))
_f = SKIN[(np.abs(SKIN[:, 0]) < .13) & (SKIN[:, 2] > 1.0) & (SKIN[:, 2] < 1.3) & (SKIN[:, 1] < 0)]
_v = J['knee'] - J['hip'], J['ankle'] - J['knee']; _g = np.radians(KNEE); LEG = (lt ** 2 + lc ** 2 + 2 * lt * lc * np.cos(_g)) ** .5
_h = A([J['hip'][0], HIPS, SEAT + SIT]); ANKLE = A([STEP[0], HIPS - (LEG ** 2 - (STEP[0] - _h[0]) ** 2 - (_h[2] - STEP[1]) ** 2) ** .5, STEP[1]])


def foot(M):
    """The sole flat on the slanted plate."""
    p, t = np.radians(PLATE), np.radians(TOE); t0 = rest['foot'][1] - rest['foot'][0]; t0 = U(A([t0[0], t0[1], 0])); out = A([np.sin(t), -np.cos(t), 0]); toe, up = out * np.cos(p) + UP * np.sin(p), UP * np.cos(p) - out * np.sin(p)
    R = turn(t0, UP, toe, up); M['foot'] = at(R, J['ankle'], ANKLE); M['ball'] = at(R, rest['ball'][0], pt(M['foot'], rest['ball'][0])); return M


def body(u):
    a = LEAN[0] + (LEAN[1] - LEAN[0]) * u; M = trunk(about(X, -a), look=-.8 * a, raise_=RISE[0] + (RISE[1] - RISE[0]) * u, back=BACK[0] + (BACK[1] - BACK[0]) * smooth(min(u * 1.15, 1)))
    h = pt(M['pelvis'], J['hip']); move(M, A([0, HIPS - h[1], SEAT + SIT - h[2]])); return foot(leg(M, ANKLE, A([.10, -1., 0]), A([.10, -.2, 1.])))


def belly(M, z):
    F = np.concatenate([carried(M, b, _f) for b in ('spine_01', 'pelvis')]); F = F[np.abs(F[:, 2] - z) < .04]; return F[:, 1].min()


def ends():
    s = pt(body(0.)['clavicle'], J['shoulder']); r = REACH * (la + lb + ALONG); a = A([0, s[1] - (r ** 2 - (HOLD - s[0]) ** 2 - (s[2] - START) ** 2) ** .5, START]); M = body(1.); z = pt(M['spine_01'], A([0, -.1, END]))[2]
    return a, A([0, belly(M, z) - NEAR, z])


FAR, CLOSE = ends()


def pose(u):
    M = body(u); c = FAR + (CLOSE - FAR) * u + A([HOLD, 0, 0]); t = np.radians(SLANT); a = A([0, -np.sin(t), np.cos(t)]); palm = -X
    for _ in range(12):
        up, fore, hd = reach(M, c, a, palm, A([.32 + .14 * u, .35, -.8])); v = A([fore[0] * YAW, fore[1], 0]); palm = np.cross(a, U(v)); palm = U(palm * -np.sign(palm[0])); palm = U(palm - a * (palm @ a))
    r = arm(M, up, fore, palm, A([.25, -.2, 1.]), hd); return M, A([0, r[0][1], r[0][2]]), r


def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
