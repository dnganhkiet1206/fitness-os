"""Standard push-up on the hand-made figure: hands a little wider than the shoulders, body one straight line.
Nothing is copied from a video: the pose is solved from this figure's own lengths. The body turns as one piece about
the balls of the feet, the hands stay where they are on the floor, and the bottom is set by the gap under the chest.
frame(i): i 0..100 = lowering (0 arms straight, 100 chest just above the floor). The way up is the same path back."""
import numpy as np, sculpt as K
from squat import rest, parent, turn, about, two, at, pt, mirror, both, between
import bpy
A = np.array; U = K.unit; J = K.J; d, d2, f, o = K.d, K.d2, K.f, K.o
KEYS = ([0, 9, 18, 27, 36, 45, 54, 63, 72, 81, 90, 100],); RETURNS = True      # RETURNS: the rep runs the keys forwards and back
CHEST = .040                                   # gap between chest and floor at the bottom
HAND, LEAD, TOE_OUT = .330, .060, 8            # wrist from the middle; shoulder ahead of the wrist with straight arms; fingers turned out
FEET = .085                                    # balls of the feet from the middle
FLEX, LOOK = -14, 6                             # heel a little behind the ball of the foot, so the toes bend about 60 degrees; head a little up
OPEN = dict(index=(8, 2, 0), middle=(8, 3, 0), ring=(8, 3, 0), pinky=(7, 2, 0), thumb=(0, 0, 0))      # fingers flat on the floor
PRONE = A([[1., 0, 0], [0, 0, -1], [0, 1, 0]])   # standing -> face down, head towards -y
la, lb = np.linalg.norm(J['elbow'] - J['shoulder']), np.linalg.norm(J['wrist'] - J['elbow'])
_m = bpy.data.objects['Figure'].data; _p = np.empty(len(_m.vertices) * 3); _m.vertices.foreach_get('co', _p); _p = _p.reshape(-1, 3)
_t = _p[(np.abs(_p[:, 0]) < .16) & (_p[:, 2] > 1.05) & (_p[:, 2] < 1.42)]                       # the front of the trunk
_h = _p[(_p - J['wrist']) @ d2 > .02]; _h = _h[np.linalg.norm(_h - J['wrist'], axis=1) < .11]     # the palm
PALM = ((_h - J['wrist']) @ -o).max() - .004                                                     # wrist above the floor, palm pressed a little
_b = _p[(_p[:, 0] > 0) & (_p[:, 2] < .05) & (_p[:, 1] < rest['ball'][0][1])]; BALL = rest['ball'][0][2] - _b[:, 2].min()


def tilt(a): c, s = np.cos(np.radians(-a)), np.sin(np.radians(-a)); return A([[1., 0, 0], [0, c, -s], [0, s, c]]) @ PRONE


def body(a, u):
    """Trunk, legs and feet with the body a degrees above level; the balls of the feet are fixed at y = 0."""
    M = {}; R = tilt(a); M['pelvis'] = at(R, rest['pelvis'][0], A([0, 0, 0.]))
    for b in ('spine_01', 'spine_02', 'spine_03', 'neck_01', 'head'): M[b] = at(R @ about(A([1., 0, 0]), -LOOK * {'neck_01': .5, 'head': 1}.get(b, 0)), rest[b][0], pt(M[parent[b]], rest[b][0]))
    c0 = rest['clavicle'][1] - rest['clavicle'][0]; M['clavicle'] = at(R @ turn(c0, f, c0 + (1 - u) * A([0, -.022, 0]) + u * A([-.012, .036, -.004]), f), rest['clavicle'][0], pt(M['spine_03'], rest['clavicle'][0]))      # shoulder blades spread at the top, together at the bottom
    hj = pt(M['pelvis'], J['hip']); leg = J['ankle'] - J['hip']; t = np.degrees(np.arcsin(np.clip((FEET - hj[0]) / np.linalg.norm(leg), -1, 1))) - np.degrees(np.arctan2(leg[0], -leg[2])); Rl = R @ about(A([0, 1., 0]), -t)
    M['thigh'] = at(Rl, J['hip'], hj); M['calf'] = at(Rl, J['knee'], pt(M['thigh'], J['knee'])); ank = pt(M['calf'], J['ankle']); Rf = R @ about(A([1., 0, 0]), -FLEX); M['foot'] = at(Rf, J['ankle'], ank)
    ball = pt(M['foot'], rest['ball'][0]); M['ball'] = at(np.eye(3), rest['ball'][0], ball); mv = A([0, -ball[1], BALL - ball[2]])
    for b in M: M[b][:3, 3] += mv
    return M


def solve(g, lo=-5, hi=45):
    for _ in range(40): m = (lo + hi) / 2; lo, hi = (m, hi) if g(m) < 0 else (lo, m)
    return (lo + hi) / 2


low = solve(lambda a: (_t @ (B := body(a, 1.)['spine_03'])[:3, :3].T + B[:3, 3])[:, 2].min() - CHEST)
high = solve(lambda a: pt(body(a, 0.)['clavicle'], J['shoulder'])[2] - PALM - ((.9985 * (la + lb)) ** 2 - LEAD ** 2 - (HAND - pt(body(a, 0.)['clavicle'], J['shoulder'])[0]) ** 2) ** .5)
WRIST = A([HAND, pt(body(high, 0.)['clavicle'], J['shoulder'])[1] + LEAD, PALM])


def timeline(fps, top=.4, down=1.8, hold=.3, up=1.3):
    t = np.arange(round((top + down + hold + up) * fps)) / fps - top; return [['top', top], ['down', down], ['bottom', hold], ['up', up]], 100 * np.clip(t / down, 0, 1) - 100 * np.clip((t - down - hold) / up, 0, 1)


def frame(i):
    u = min(max(i, 0), 100) / 100; u = u * u * (3 - 2 * u); M = body(high + (low - high) * u, u); s = pt(M['clavicle'], J['shoulder']); w = WRIST
    pole = U(A([1., 1., .4])); el = two(s, w, la, lb, pole); ud, fd = U(el - s), U(w - el); M['upperarm'] = at(turn(d, f, ud, -pole), J['shoulder'], s)
    to = np.radians(TOE_OUT); hd = A([np.sin(to), -np.cos(to), 0]); palm = A([0, 0, -1.]); Rh = turn(d2, -o, hd, palm); M['hand'] = at(Rh, J['wrist'], w); M['lowerarm'] = at(turn(d2, -o, fd, -hd), J['elbow'], el)
    for n, open_ in OPEN.items():
        acc = np.eye(3)
        for q, g in enumerate(open_): b = f'{n}_0{q+1}'; acc = acc @ about(np.cross(d2, -o), -g); M[b] = at(Rh @ acc, rest[b][0], pt(M[parent[b]], rest[b][0]))
    return M, A([0, w[1], w[2]]), M['spine_03'][:3, :3]
