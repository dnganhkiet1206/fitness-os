"""Standing barbell press on the hand-made figure: from the front of the shoulders the bar goes straight up close to the face,
the trunk leaning back a little at the hips to let it pass, and ends locked out above the shoulders and the middle of the foot.
frame(i): i 0..100 = pressing; same path back."""
import numpy as np
from db import *

HOLD, BAR, NEAR = .320, .014, .018               # hand from the middle: a little outside the shoulders; radius of the bar; bar to face
BACK, LIFT = 7, 23                               # lean at the hips, degrees; how far the shoulder blades rise
FLARE = 26                                       # forearm: elbows this much outside the hands while the bar passes the head, degrees; with less they are pushed out in front of the bar
START = 1.500                                    # bar at the collarbones, in front of the shoulders
timeline = rep(1.5, .4, 2.0)
_face = SKIN[(np.abs(SKIN[:, 0]) < .10) & (SKIN[:, 2] > 1.38)]


def body(u, z):
    q = smooth(np.clip((z - 1.66) / .24, 0, 1)); a = BACK * (1 - q) - 2.5 * q; M = trunk(about(X, -a), look=-.7 * a, raise_=2 + LIFT * smooth(np.clip((u - .25) / .75, 0, 1)), back=1.); h = pt(M['pelvis'], J['hip']); move(M, J['hip'] + A([0, -.006 * a, -.0004 * abs(a)]) - h); return leg(M, J['ankle'])


def top(M): s = pt(M['clavicle'], J['shoulder']); return s[2] + ((.9975 * (la + lb)) ** 2 - (HOLD - s[0]) ** 2) ** .5 + ALONG


END = top(body(1., 9.))


def under(s, w, x):
    """Elbow on the circle the two bones allow, in front of the arm, as near as possible to `x` from the middle of the body:
    seen from the front the forearm stays upright below the hand."""
    v = U(w - s); n1 = U(np.cross(v, X)); n1 = n1 if n1 @ A([0, -1., -.6]) > 0 else -n1; n2 = np.cross(v, n1); n2 = n2 if n2[0] > 0 else -n2; g = np.linalg.norm(w - s); a = (la ** 2 - lb ** 2 + g ** 2) / (2 * g); r = max(la ** 2 - a ** 2, 0) ** .5
    t = np.arcsin(np.clip((x - (s + v * a)[0]) / max(r * n2[0], 1e-6), -1, 1)); return s + v * a + r * (n1 * np.cos(t) + n2 * np.sin(t))


def pose(u):
    z = START + (END - START) * u; M = body(u, z); s = pt(M['clavicle'], J['shoulder']); F = np.concatenate([carried(M, b, _face[g(_face[:, 2])]) for b, g in (('spine_03', lambda q: q < 1.5), ('head', lambda q: q > 1.55))])
    F = F[np.abs(F[:, 2] - z) < .05]; free = F[:, 1].min() - BAR - NEAR if len(F) else 9; mine = pt(M['spine_03'], A([0, -.135, 1.45]))[1]; y = mine + (s[1] - .030 - mine) * smooth(np.clip((z - 1.70) / (END - 1.70) * 2.2, 0, 1)); y = min(y, free)
    palm = A([0, -1., 0]); tip = np.radians(12 * (1 - u)); palm = A([0, -np.cos(tip), np.sin(tip)]); c = A([HOLD, y, z])
    out = np.radians(FLARE * np.sin(np.pi * min(u / .98, 1) ** 1.4))
    up, fore, hd = reach(M, c, -X, palm, A([.3, -.55, -1.])); w = s + up * la + fore * lb; el = under(s, w, w[0] + lb * np.sin(out)); up, fore = U(el - s), U(w - el); r = arm(M, up, fore, palm, A([0, -1., .4]), hd); return (M, A([0, r[0][1], r[0][2]]), r)


def held(i): return pose(smooth(min(max(i, 0), 100) / 100))[2]
def frame(i): r = pose(smooth(min(max(i, 0), 100) / 100)); return r[0], r[1], np.eye(3)
