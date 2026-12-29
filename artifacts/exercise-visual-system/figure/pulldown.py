"""Lat pulldown on the hand-made figure: seated with the thighs under the pads, overhand grip a hand's width outside the shoulders. From nearly
straight arms the shoulder blades go down first, then the elbows drive down beside the ribs until the bar is just in front of the upper chest.
The trunk leans back only a little and hardly moves. The bar hangs on a cable. frame(i): i 0..100 = pulling; same path back."""
import numpy as np
from db import *

SEAT, SIT, HIPS = .455, .088, .06                # top of the seat; hip joint above it; hip joint behind the origin
ANKLE, TOE = A([.150, -.395, J['ankle'][2]]), 10 # feet flat, shins about upright
LEAN, RISE, BACK = (9, 17), (22, 2), (-2, 8)     # trunk back from upright; shoulder blades up, and drawn back: at the top, at the chest
HOLD, BAR, NEAR = .345, .0145, .022              # hand from the middle; radius of the bar; bar to skin
TOP = (-.165, .9965)                             # bar at the top: in front of the shoulders; how much of the arm's length is used
CHEST = 1.410                                    # the bar ends at this height of the standing figure: upper chest, below the collarbones
CABLE = dict(tower='cable_tower', load='cable_load', bar='lat_bar', pulley=(0, 0, 2.11), drop=(0, -.95, 2.11), hook=(0, 0, .050), top=.615)      # where the cable leaves the wheel, where it goes down to the stack, its eye above the bar, top of the lifted plates at rest
timeline = rep(1.3, .4, 2.1, .5, ('ready', 'pull', 'squeeze', 'close'))
_f = SKIN[(np.abs(SKIN[:, 0]) < .14) & (SKIN[:, 2] > 1.12) & (SKIN[:, 1] < .06)]


def body(u):
    a = LEAN[0] + (LEAN[1] - LEAN[0]) * smooth(u); M = trunk(about(X, -a), look=-.55 * a, raise_=RISE[0] + (RISE[1] - RISE[0]) * smooth(min(u / .55, 1)), back=BACK[0] + (BACK[1] - BACK[0]) * u)
    h = pt(M['pelvis'], J['hip']); move(M, A([0, HIPS - h[1], SEAT + SIT - h[2]])); t = np.radians(TOE); return leg(M, ANKLE, A([np.sin(t), -np.cos(t), 0]), A([.12, -.6, 1.]))


def skin_at(M, z):
    """The foremost skin of chest, neck and face at the height of the bar."""
    F = np.concatenate([carried(M, b, _f[g(_f[:, 2])]) for b, g in (('spine_03', lambda q: q < 1.5), ('head', lambda q: q > 1.53))]); F = F[np.abs(F[:, 2] - z) < .035]; return F[:, 1].min() if len(F) else 9.


def ends():
    s = pt(body(0.)['clavicle'], J['shoulder']); y = s[1] + TOP[0]; a = A([0, y, s[2] + ((TOP[1] * (la + lb + ALONG)) ** 2 - (HOLD - s[0]) ** 2 - TOP[0] ** 2) ** .5])
    M = body(1.); z = pt(M['spine_03'], A([0, -.12, CHEST]))[2]; return a, A([0, skin_at(M, z) - BAR - NEAR, z])


HIGH, LOW = ends()
def path(u):
    p = HIGH + (LOW - HIGH) * u; return p


def pose(u):
    M = body(u); s = pt(M['clavicle'], J['shoulder']); c = path(u) + A([HOLD, 0, 0]); c[1] = min(c[1], skin_at(M, c[2]) - BAR - NEAR); el = s; pole = A([1., -.30 + .35 * u, -.55 - .3 * u])
    for _ in range(14):
        v = U(c - el); palm = U(A([0, -1., 0]) + v * v[1]); up, fore, hd = reach(M, c, -X, palm, pole); el = s + up * la
    r = arm(M, up, fore, palm, A([.2, -1., 0]), hd); return M, A([0, r[0][1], r[0][2]]), r


def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
