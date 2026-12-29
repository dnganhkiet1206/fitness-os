"""Band pull-apart on the hand-made figure: standing, arms nearly straight at chest height, palms down.
Nothing is copied from a video: the arms sweep round this figure's own shoulders, and the end is where the
straight band meets the chest. frame(i): i 0..100 = opening (0 hands in front, 100 band on the chest); the return is
the same path back. The third value of frame() is the band's exit on the thumb side of the left fist; grip(i) gives
the other end too, and strip() the whole band."""
import numpy as np, sculpt as K
from squat import rest, parent, turn, about, two, at, pt, mirror, both, between
import bpy
A = np.array; U = K.unit; J = K.J; d, d2, f, o = K.d, K.d2, K.f, K.o; UP = A([0, 0, 1.])
KEYS = ([0, 9, 18, 27, 36, 45, 54, 63, 72, 81, 90, 100],); RETURNS = True; TOL = 1e-3      # the band sits in the fist: the hands may be 1 mm off, no more
START, BELOW, REACH = 6, .045, .994            # degrees outside straight ahead; wrist below the shoulder; almost straight elbow
WIDE, THICK, TAIL = .026, .0045, .150          # the band before it is stretched, and the end hanging from each fist
FIST = dict(index=(66, 92, 55), middle=(68, 94, 56), ring=(70, 94, 56), pinky=(70, 88, 52))
THUMB = A([0.2215, 0.7871, -0.5606]), A([0.6057, -0.4257, 0.5103]), (44.0, 37.1)       # solved so that the thumb closes over the fingers and stays beside the fist
la, lb = np.linalg.norm(J['elbow'] - J['shoulder']), np.linalg.norm(J['wrist'] - J['elbow'])
_m = bpy.data.objects['Figure'].data; _p = np.empty(len(_m.vertices) * 3); _m.vertices.foreach_get('co', _p); _p = _p.reshape(-1, 3)


def pose(az, u):
    """All bones with the arms az degrees outside straight ahead; u 0..1 = shoulder blades apart .. together."""
    M = {b: np.eye(4) for b in rest}; c0 = rest['clavicle'][1] - rest['clavicle'][0]
    M['clavicle'] = at(turn(c0, f, c0 + (1 - u) * A([0, -.024, .010]) + u * A([-.012, .034, .006]), f), rest['clavicle'][0], rest['clavicle'][0]); s = pt(M['clavicle'], J['shoulder'])
    t = np.radians(az); h = A([np.sin(t), -np.cos(t), 0]); r = REACH * (la + lb); w = s + h * (r ** 2 - BELOW ** 2) ** .5 - UP * BELOW; inward = A([h[1], -h[0], 0])
    biceps = U(.8 * UP + .6 * inward); el = two(s, w, la, lb, -biceps); ud, fd = U(el - s), U(w - el); M['upperarm'] = at(turn(d, f, ud, biceps), J['shoulder'], s)
    palm = U(-UP + .15 * inward); M['lowerarm'] = at(turn(d2, -o, fd, palm + .35 * inward), J['elbow'], el); hd = U(w - s); Rh = turn(d2, -o, hd, palm); M['hand'] = at(Rh, J['wrist'], w); ax = np.cross(d2, -o)
    for nme, deg in FIST.items():
        acc = np.eye(3)
        for q, g in enumerate(deg): b = f'{nme}_0{q+1}'; acc = acc @ about(ax, g); M[b] = at(Rh @ acc, rest[b][0], pt(M[parent[b]], rest[b][0]))
    acc = about(THUMB[0], np.degrees(np.linalg.norm(THUMB[0])))
    for q in (1, 2, 3): b = f'thumb_0{q}'; acc = acc @ (about(THUMB[1], THUMB[2][q - 2]) if q > 1 else np.eye(3)); M[b] = at(Rh @ acc, rest[b][0], pt(M[parent[b]], rest[b][0]))
    P = U(palm - hd * (palm @ hd)); c = w + hd * .086 + P * .027; ac = U(np.cross(P, hd)); ac = ac if ac @ inward > 0 else -ac      # middle of the closed fist, and its axis towards the thumb
    return M, c + ac * .054, c - ac * .052


def end():
    """Arms as far back as the straight band allows before it presses into the chest."""
    lo, hi = 45, 100
    for _ in range(40):
        m = (lo + hi) / 2; g = pose(m, 1.)[1]; q = _p[(np.abs(_p[:, 0]) < .19) & (np.abs(_p[:, 2] - g[2]) < .012)]; lo, hi = (m, hi) if g[1] < q[:, 1].min() - THICK else (lo, m)
    return lo


END = end()


def timeline(fps, top=.4, down=1.4, hold=.5, up=1.9):
    t = np.arange(round((top + down + hold + up) * fps)) / fps - top; return [['ready', top], ['open', down], ['squeeze', hold], ['close', up]], 100 * np.clip(t / down, 0, 1) - 100 * np.clip((t - down - hold) / up, 0, 1)


def grip(i): u = min(max(i, 0), 100) / 100; u = u * u * (3 - 2 * u); return pose(START + (END - START) * u, u)
SPAN = grip(0)[1][0]


def strip(P, Q, n=9):
    """The band from the middle to the left end: points, direction across its width, width and thickness."""
    a = U(P - Q); mid = A([0, P[1], P[2]]); side = U(mid - P); out = A([-a[0], -a[1], 0]); out = U(out); T = np.linspace(0, 1, n)[:, None]; bez = lambda x, y, z: (1 - T) ** 2 * x + 2 * T * (1 - T) * y + T ** 2 * z
    r = .014; X = np.concatenate([[mid], [mid + (P + side * r - mid) * k for k in (.5, .9)], bez(P + side * r, P, P - a * r), bez(Q + a * r, Q, Q - UP * r), [Q - UP * TAIL]]); t = np.gradient(X, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True)
    s_ = -t[:, 2:]; tail = np.arange(len(X)) >= 3 + n; W = np.where(tail[:, None], np.clip(1 - s_ ** 2, 0, 1) ** .5 * UP + s_ * out, UP - t * t[:, 2:]); W /= np.linalg.norm(W, axis=1, keepdims=True)
    k = (SPAN / P[0]) ** .5; free = np.concatenate([np.ones(3), np.linspace(1, 0, n), np.zeros(n + 1)]); end_ = np.concatenate([np.zeros(3 + n), np.linspace(0, 1, n), [1]]); fist = 1 - free - end_
    return X, W, WIDE * (k * free + .55 * fist + end_), THICK * (k * free + 2.4 * fist + end_)


def frame(i): M, P, Q = grip(i); return M, P, np.eye(3)
