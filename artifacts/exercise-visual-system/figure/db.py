"""Dumbbell work on the hand-made figure: what the six dumbbell exercises share. A hand closed round the handle, a body
that hinges at the hips and stays balanced over the middle of the feet, and a measure of how near the dumbbell comes to
the skin. Nothing is copied from a video: every pose is solved from this figure's own lengths."""
import numpy as np, sculpt as K
from squat import rest, parent, turn, about, two, at, pt, mirror, both, between
import bpy
A = np.array; U = K.unit; J = K.J; d, d2, f, o = K.d, K.d2, K.f, K.o; X, UP = A([1., 0, 0]), A([0, 0, 1.])
KEYS = ([0, 9, 18, 27, 36, 45, 54, 63, 72, 81, 90, 100],); RETURNS = True; TOL = 3e-3
la, lb, lt, lc = (np.linalg.norm(J[b] - J[a]) for a, b in (('shoulder', 'elbow'), ('elbow', 'wrist'), ('hip', 'knee'), ('knee', 'ankle')))
ALONG, OFF, TILT, HEAD, HALF, NECK = .073, .0283, 10, .068, .150, .058   # middle of the handle from the wrist: along the hand and out of the palm; the handle lies across the palm at a slight slant, thumb end further out; the dumbbell: radius, half length, where a head begins
FIST = dict(index=(65, 75, 30), middle=(82, 84, 28), ring=(78, 77, 24), pinky=(62, 53, 30))                      # solved so that the skin of every finger bone rests on a 32 mm handle
THUMB = A([.1254, .4707, -.8461]), A([.7919, -.0087, .6106]), (45.2, 24.6)                                          # solved on the flesh itself: closes over the handle and the index finger, its tip between index and middle finger
FOOT = J['ankle'][1] - .055                                              # middle of the foot
_m = bpy.data.objects['Figure'].data; SKIN = np.empty(len(_m.vertices) * 3); _m.vertices.foreach_get('co', SKIN); SKIN = SKIN.reshape(-1, 3)
smooth = lambda u: u * u * (3 - 2 * u)
mix = lambda a, b, u: U(U(A(a, float)) * (1 - u) + U(A(b, float)) * u)


def solve(g, lo, hi):
    """Where g changes from negative to positive."""
    for _ in range(40): m = (lo + hi) / 2; lo, hi = (m, hi) if g(m) < 0 else (lo, m)
    return (lo + hi) / 2


def trunk(R, look=0., raise_=0., back=0.):
    """Pelvis at the origin, turned by R; the spine keeps its natural curve. look: head up, degrees. raise_, back: shoulder blade up and back, degrees."""
    M = {'pelvis': at(R, rest['pelvis'][0], np.zeros(3))}
    for b in ('spine_01', 'spine_02', 'spine_03', 'neck_01', 'head'): M[b] = at(R @ about(X, -look * {'neck_01': .5, 'head': 1}.get(b, 0)), rest[b][0], pt(M[parent[b]], rest[b][0]))
    M['clavicle'] = at(R @ about(A([0, -1., 0]), raise_) @ about(UP, back), rest['clavicle'][0], pt(M['spine_03'], rest['clavicle'][0])); return M


def move(M, v):
    for b in M: M[b][:3, 3] += v


def leg(M, ank, toe=None, knee_to=None):
    """Thigh, calf and foot from the hip joint of M to the ankle `ank`; the foot stays flat, turned as at rest."""
    hj = pt(M['pelvis'], J['hip']); t0 = rest['foot'][1] - rest['foot'][0]; t0 = U(A([t0[0], t0[1], 0])); toe = t0 if toe is None else U(A(toe, float)); pole = toe if knee_to is None else U(A(knee_to, float)); knee = two(hj, ank, lt, lc, pole)
    for b, a0, b0, p0, p1 in (('thigh', J['hip'], J['knee'], hj, knee), ('calf', J['knee'], J['ankle'], knee, ank)): M[b] = at(turn(b0 - a0, t0, p1 - p0, pole), a0, p0)
    Rf = turn(t0, UP, toe, UP); M['foot'] = at(Rf, J['ankle'], ank); M['ball'] = at(Rf, rest['ball'][0], pt(M['foot'], rest['ball'][0])); return M


def stand(pitch=0., bend=0., look=0., raise_=0., back=0., load=None):
    """Standing with the trunk tipped forward `pitch` degrees at the hips and the knees bent `bend` degrees. The hips go back
    just far enough to keep body and dumbbells balanced. load: how far the dumbbells hang in front of the ankle, or None."""
    M = trunk(about(X, pitch), look, raise_, back)
    if pitch == 0 and bend == 0: move(M, rest['pelvis'][0]); return M | {b: np.eye(4) for b in ('thigh', 'calf', 'foot', 'ball')}
    v = J['knee'] - J['hip'], J['ankle'] - J['knee']; own = np.degrees(np.arccos(U(v[0]) @ U(v[1]))); g = np.radians(own + bend); L = (lt ** 2 + lc ** 2 + 2 * lt * lc * np.cos(g)) ** .5
    hj = pt(M['pelvis'], J['hip']); wide = J['ankle'][0] - J['hip'][0]; L = (L ** 2 - wide ** 2) ** .5; top = pt(M['spine_03'], A([0, .01, 1.30])) - hj; sh = pt(M['clavicle'], J['shoulder']) - hj
    def off(t):                                                          # balance: how far the weight lies behind the middle of the foot
        hy = J['ankle'][1] + L * np.sin(t); arms = hy + sh[1]; bar = arms if load is None else J['ankle'][1] - load; m = [(.50, hy + top[1]), (.10, arms), (.20, (hy * .55 + J['ankle'][1] * .45)), (.12, J['ankle'][1]), (.08, hy), (.30 if load is not None else 0, bar)]
        return sum(a * b for a, b in m) / sum(a for a, _ in m) - FOOT
    t = solve(off, -.35, .6); ank = J['ankle']; move(M, A([ank[0] - wide, ank[1] + L * np.sin(t), ank[2] + L * np.cos(t)]) - hj); return leg(M, ank)


def arm(M, up, fore, palm, hint, hd=None):
    """Upper arm along `up`, forearm along `fore`, the palm facing `palm`. hint: where the front of the elbow faces when the arm is nearly straight.
    The forearm turns half as far as the hand, as the radius does round the ulna. hd: direction of the hand; without it the wrist gives half the slant
    of the handle and the dumbbell keeps the other half. Returns the middle of the handle and its axis towards the thumb."""
    up, fore = U(A(up, float)), U(A(fore, float)); s = pt(M['clavicle'], J['shoulder']); el = s + up * la; bi = fore - up * (fore @ up); bi = U(bi + .12 * U(hint - up * (hint @ up))); M['upperarm'] = at(turn(d, f, up, bi), J['shoulder'], s)
    w = el + fore * lb; palm = A(palm, float); q = U(palm - fore * (palm @ fore)); t = np.radians(TILT / 2); hd = fore * np.cos(t) + np.cross(q, fore) * np.sin(t) if hd is None else U(A(hd, float)); palm = U(palm - hd * (palm @ hd)); mid = U(np.cross(up, bi))      # towards the body
    M['lowerarm'] = at(turn(d2, -o, fore, U(mid + palm)), J['elbow'], el); Rh = turn(d2, -o, hd, palm); M['hand'] = at(Rh, J['wrist'], w); ax = np.cross(d2, -o)
    for n, deg in FIST.items():
        acc = np.eye(3)
        for q, g in enumerate(deg): b = f'{n}_0{q+1}'; acc = acc @ about(ax, g); M[b] = at(Rh @ acc, rest[b][0], pt(M[parent[b]], rest[b][0]))
    acc = about(THUMB[0], np.degrees(np.linalg.norm(THUMB[0])))
    for q in (1, 2, 3): b = f'thumb_0{q}'; acc = acc @ (about(THUMB[1], THUMB[2][q - 2]) if q > 1 else np.eye(3)); M[b] = at(Rh @ acc, rest[b][0], pt(M[parent[b]], rest[b][0]))
    t = np.radians(TILT); a = np.cross(palm, hd) * np.cos(t) + hd * np.sin(t); return w + hd * ALONG + palm * OFF, a, palm


def reach(M, c, a, palm, pole):
    """Directions of upper arm and forearm that bring the handle to c, with the handle along a and the palm facing `palm`."""
    t = np.radians(TILT); hd = U(U(np.cross(a, palm)) * np.cos(t) + a * np.sin(t)); w = c - hd * ALONG - palm * OFF; s = pt(M['clavicle'], J['shoulder']); el = two(s, w, la, lb, U(A(pole, float))); return U(el - s), U(w - el), hd


def gap(c, a, P):
    """Smallest distance from the dumbbell's heads to the points P (negative = inside)."""
    v = P - c; t = v @ a; r = np.linalg.norm(v - t[:, None] * a, axis=1); m = (NECK + HALF) / 2; h = (HALF - NECK) / 2; x, y = np.abs(np.abs(t) - m) - h, r - HEAD
    return (np.minimum(np.maximum(x, y), 0) + np.linalg.norm(np.maximum(np.stack([x, y], 1), 0), axis=1)).min()


def carried(M, b, P): return P @ M[b][:3, :3].T + M[b][:3, 3]


_m = bpy.data.objects['Shorts'].data; CLOTH = np.empty(len(_m.vertices) * 3); _m.vertices.foreach_get('co', CLOTH); CLOTH = CLOTH.reshape(-1, 3); _a = np.concatenate([SKIN, CLOTH])
THIGH = _a[(_a[:, 2] > .55) & (_a[:, 2] < .93) & (_a[:, 0] > -.02) & (_a[:, 0] < .26)]     # the leg the dumbbell passes
SHIN = SKIN[(SKIN[:, 2] > .10) & (SKIN[:, 2] <= .55) & (SKIN[:, 0] > 0)]


def rep(one, hold, two_, rest_=.5, names=('ready', 'up', 'squeeze', 'down')):
    """The loop of one rep that goes and returns along the same path."""
    def timeline(fps):
        t = np.arange(round((rest_ + one + hold + two_) * fps)) / fps - rest_; return [[n, s] for n, s in zip(names, (rest_, one, hold, two_))], 100 * np.clip(t / one, 0, 1) - 100 * np.clip((t - one - hold) / two_, 0, 1)
    return timeline
