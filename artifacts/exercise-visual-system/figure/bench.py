"""Barbell bench press on the hand-made figure, medium grip, on a flat bench. Nothing is copied from a video:
the pose is solved from this figure's own lengths and checked against the numbers in bench-press/reference_notes.json.
frame(i): i 0..100 = lowering (0 arms straight, 100 bar on the chest), 100..200 = pressing. The bar comes down in a
nearly straight slant to the lower chest and goes back towards the shoulders first on the way up. SLANT: how early the bar moves towards the feet, lowering and pressing (below 1 = early)."""
import numpy as np, sculpt as K
from squat import rest, parent, turn, about, two, at, pt, mirror, both, between
A = np.array; U = K.unit; J = K.J; d, d2, f, o = K.d, K.d2, K.f, K.o
KEYS = ([0, 9, 18, 27, 36, 45, 54, 63, 72, 81, 90, 100], [200, 190, 180, 170, 160, 150, 140, 130, 120, 110])
PAD, BACK = .440, .564                         # top of the pad; height of the hip joint above the floor so that hips and shoulders rest on it
PITCH = dict(pelvis=9, spine_01=8, spine_02=3, spine_03=-27, neck_01=2, head=2)      # a moderate arch: hips, upper back and head stay down
GRIP, TOUCH, CHEST, WRIST = .400, .142, .748, 20      # half grip, bar towards the feet from the shoulder, bar height on the chest, wrist bent back
FOOT = A([.290, -.800, J['ankle'][2]]); OUT = 24                     # foot flat beside the bench, toes a little out
THUMB = A([.1492, .4156, -.9984]), A([.8943, -.0432, .4453]), (47.1, 27.8)       # solved on the flesh itself: closes over the 28 mm bar and the index finger
LAY = A([[1., 0, 0], [0, 0, 1], [0, -1, 0]])                         # standing -> lying face up, head towards +y


def tilt(a): c, s = np.cos(np.radians(a)), np.sin(np.radians(a)); return A([[1., 0, 0], [0, c, -s], [0, s, c]]) @ LAY


def trunk():
    M = {}; Hp = rest['pelvis'][0]; R = tilt(PITCH['pelvis']); M['pelvis'] = at(R, Hp, A([0, 0, 0.]))
    for b in ('spine_01', 'spine_02', 'spine_03', 'neck_01', 'head'): M[b] = at(tilt(PITCH[b]), rest[b][0], pt(M[parent[b]], rest[b][0]))
    Rs = M['spine_03'][:3, :3]; c0 = rest['clavicle'][1] - rest['clavicle'][0]; M['clavicle'] = at(Rs @ turn(c0, f, c0 + A([-.012, .040, -.006]), f), rest['clavicle'][0], pt(M['spine_03'], rest['clavicle'][0]))      # shoulder blades back and down, held through the rep
    mv = A([0, -pt(M['clavicle'], J['shoulder'])[1], BACK - pt(M['pelvis'], J['hip'])[2]])
    for b in M: M[b][:3, 3] += mv
    return M


def elbow(s, w, a, b):
    """Elbow under the bar: on the circle the two bones allow, the point level with the wrist seen from the side."""
    v = U(w - s); n1 = U(np.cross(v, A([0, 1., 0]))); n2 = np.cross(v, n1); t = np.radians(np.arange(0, 360, .25)); c = two(s, w, a, b, n1); m = s + v * ((c - s) @ v); r = np.linalg.norm(c - m); P = m + r * (np.cos(t)[:, None] * n1 + np.sin(t)[:, None] * n2)
    ok = P[:, 0] > m[0]; g = np.abs(P[:, 1] - w[1]) + (~ok) * 9; k = g.argmin(); lo, hi = P[k - 1], P[(k + 1) % len(P)]; e = P[k]
    if (lo[1] - w[1]) * (hi[1] - w[1]) < 0: e = lo + (hi - lo) * (w[1] - lo[1]) / (hi[1] - lo[1])
    return two(s, w, a, b, e - m)


def timeline(fps, top=.5, down=2.0, hold=.3, up=1.6):
    """Phases with their seconds, and the pose number at every frame of the loop. The easing is in frame()."""
    t = np.arange(round((top + down + hold + up) * fps)) / fps - top; return [['top', top], ['down', down], ['bottom', hold], ['up', up]], 100 * np.clip(t / down, 0, 1) + 100 * np.clip((t - down - hold) / up, 0, 1)


def frame(i, GRIP=GRIP, TOUCH=TOUCH, CHEST=CHEST, pole=None, lean=0., START=0., SLANT=(1, 1.7)):
    M = trunk(); s = pt(M['clavicle'], J['shoulder']); hj = pt(M['pelvis'], J['hip']); la, lb = np.linalg.norm(J['elbow'] - J['shoulder']), np.linalg.norm(J['wrist'] - J['elbow'])
    i = min(max(i, 0), 200); u = i / 100 if i <= 100 else 2 - i / 100; u = u * u * (3 - 2 * u); e = np.radians(WRIST); hd = U(A([-.05 - lean * u, np.sin(e), np.cos(e)])); palm = U(np.cross(A([1., 0, 0]), hd)); palm = palm if palm[1] < 0 else -palm; off = hd * .075 + palm * .0265
    top = s[2] + ((.9985 * (la + lb)) ** 2 - (GRIP - off[0] - s[0]) ** 2 - START ** 2) ** .5 + off[2]                       # straight, not locked
    bar = A([0, -START - (TOUCH - START) * u ** SLANT[i > 100], top + (CHEST - top) * u]); w = bar + A([GRIP, 0, 0]) - off; el = elbow(s, w, la, lb) if pole is None else two(s, w, la, lb, pole)
    Rh = turn(d2, -o, hd, palm); M['hand'] = at(Rh, J['wrist'], w); fd = U(w - el); M['lowerarm'] = at(turn(d2, -o, fd, palm + A([-.4, 0, 0])), J['elbow'], el); M['upperarm'] = at(turn(d, f, U(el - s), fd), J['shoulder'], s)
    toe = A([np.sin(np.radians(OUT)), -np.cos(np.radians(OUT)), 0]); lt, lc = np.linalg.norm(J['knee'] - J['hip']), np.linalg.norm(J['ankle'] - J['knee']); knee = two(hj, FOOT, lt, lc, A([.12, -.6, 1.]))
    for b, a0, b0, p0, p1 in (('thigh', J['hip'], J['knee'], hj, knee), ('calf', J['knee'], J['ankle'], knee, FOOT)):
        v = U(p1 - p0); q = U(knee - .5 * (hj + FOOT)); M[b] = at(turn(b0 - a0, f, v, q), a0, p0)
    t0 = rest['foot'][1] - rest['foot'][0]; Rf = turn(A([t0[0], t0[1], 0]), A([0, 0, 1.]), toe, A([0, 0, 1.])); M['foot'] = at(Rf, J['ankle'], FOOT); M['ball'] = at(Rf, rest['ball'][0], pt(M['foot'], rest['ball'][0]))
    ax = np.cross(d2, -o)
    for nme, deg in (('index', (78, 74, 28)), ('middle', (90, 86, 31)), ('ring', (84, 84, 24)), ('pinky', (56, 62, 30))):
        acc = np.eye(3)
        for q, g in enumerate(deg): b = f'{nme}_0{q+1}'; acc = acc @ about(ax, g); M[b] = at(Rh @ acc, rest[b][0], pt(M[parent[b]], rest[b][0]))
    acc = about(THUMB[0], np.degrees(np.linalg.norm(THUMB[0])))                # thumb closed round the bar, its tip beside the index finger
    for q in (1, 2, 3): b = f'thumb_0{q}'; acc = acc @ (about(THUMB[1], THUMB[2][q - 2]) if q > 1 else np.eye(3)); M[b] = at(Rh @ acc, rest[b][0], pt(M[parent[b]], rest[b][0]))
    return M, bar, M['spine_03'][:3, :3]
