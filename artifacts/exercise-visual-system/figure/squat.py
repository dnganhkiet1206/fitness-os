"""Back squat on the hand-made figure. The joint angles come from the back squat already checked against
video (back-squat/); hips, knees, elbows and wrists are solved again for this figure's own lengths.
The skin is worked out region by region by cook.py, which reads frame() and KEYS from here."""
import bpy, sys, os, json, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.dont_write_bytecode = True
import numpy as np, sculpt as K, flex
D = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'squat_motion.json')))
KEYS = ([16, 24, 30, 35, 39, 43, 47, 51, 55, 59, 63], [104, 99, 95, 91, 87, 83, 79, 75, 71, 67])      # two walks, both starting from standing
A = np.array; U = K.unit; J = K.J; d, d2, f, o = K.d, K.d2, K.f, K.o
rig = bpy.data.objects['Rig']; rest = {(b.name[:-2] if b.name.endswith('_l') else b.name): (A(b.head_local), A(b.tail_local)) for b in rig.data.bones if not b.name.endswith('_r')}
parent = {(b.name[:-2] if b.name.endswith('_l') else b.name): (b.parent.name.removesuffix('_l') if b.parent else None) for b in rig.data.bones if not b.name.endswith('_r')}
fx = flex.Flex(rest); BAR0 = A([0, .128, 1.462]); DEEPER = .085; TOP, BOTTOM = (g(A(D[i]['thigh_l'][0])[2] for i in range(0, 113)) for g in (max, min)); STANCE = .215; ANKLE = J['ankle'][2]; FLOOR_Y = J['ankle'][1]

FIST = dict(index=(65, 75, 30), middle=(82, 84, 28), ring=(78, 77, 24), pinky=(62, 53, 30))                      # solved so that the skin of every finger bone rests on a 32 mm handle
THUMB = A([.1254, .4707, -.8461]), A([.7919, -.0087, .6106]), (45.2, 24.6)                                          # solved on the flesh itself: closes over the handle and the index finger, its tip between index and middle finger


def turn(a0, b0, a1, b1):
    """Rotation taking direction a0 (and b0 as near as possible) to a1 (b1)."""
    def fm(a, b): a = U(a); b = U(b - a * (a @ b)); return np.stack([a, b, np.cross(a, b)], 1)
    return fm(a1, b1) @ fm(a0, b0).T


def about(ax, deg):
    ax = U(ax); t = np.radians(deg); c, s = np.cos(t), np.sin(t); x, y, z = ax; k = A([[0, -z, y], [z, 0, -x], [-y, x, 0]]); return np.eye(3) * c + s * k + (1 - c) * np.outer(ax, ax)


def two(a, c, l1, l2, pole):
    """Middle joint of a two-bone chain from a to c, bent towards pole."""
    v = c - a; L = min(np.linalg.norm(v), (l1 + l2) * .9995); v = U(v); x = (l1 ** 2 - l2 ** 2 + L ** 2) / (2 * L); h = max(l1 ** 2 - x ** 2, 0) ** .5; return a + v * x + U(pole - v * (pole @ v)) * h


def at(R, head0, head1): M = np.eye(4); M[:3, :3] = R; M[:3, 3] = head1 - R @ head0; return M
pt = lambda M, p: M[:3, :3] @ p + M[:3, 3]


def frame(i):
    X = D[i]; R = {k: A(v) for k, v in X['R'].items()}; M = {}
    toe = U(A(X['foot_l'][1]) - A(X['foot_l'][0])); toe = U(A([toe[0], toe[1], 0])); ank = A([STANCE, FLOOR_Y, ANKLE])
    # hip height from the checked motion, scaled to this figure's legs; the bar decides forward / back
    old = np.linalg.norm(A(X['thigh_l'][1]) - A(X['thigh_l'][0])) + np.linalg.norm(A(X['calf_l'][1]) - A(X['calf_l'][0])); new = np.linalg.norm(J['knee'] - J['hip']) + np.linalg.norm(J['ankle'] - J['knee'])
    hip = ank + (A(X['thigh_l'][0]) - A(X['calf_l'][1])) * new / old
    hip[2] -= DEEPER * np.clip((TOP - A(X['thigh_l'][0])[2]) / (TOP - BOTTOM), 0, 1) ** 2      # to parallel: hip joint level with the knee joint
    Hp = rest['pelvis'][0]; Rp = R['pelvis']; base = hip[1:] - (Rp @ (J['hip'] - Hp))[1:]; pel = A([0, base[0], base[1]]); M['pelvis'] = at(Rp, Hp, pel)
    for b in ('spine_01', 'spine_02', 'spine_03', 'neck_01', 'head'): M[b] = at(R[b], rest[b][0], pt(M[parent[b]], rest[b][0]))
    bar = pt(M['spine_03'], BAR0); mid = FLOOR_Y - .055; sh = A([0, mid - bar[1], 0]) * .85      # the bar stays over the middle of the foot
    for b in M: M[b][:3, 3] += sh
    bar = bar + sh; hj = pt(M['pelvis'], J['hip'])
    n = np.cross(toe, A([0, 0, 1.])); knee = two(hj, ank, np.linalg.norm(J['knee'] - J['hip']), np.linalg.norm(J['ankle'] - J['knee']), toe + A([0, 0, .15]))
    fwd = lambda v: U(np.cross(n, v)) * np.sign(np.cross(n, v) @ (toe + A([0, 0, 1]))) if False else U(np.cross(v, -n))
    for b, a0, b0, p0, p1 in (('thigh', J['hip'], J['knee'], hj, knee), ('calf', J['knee'], J['ankle'], knee, ank)):
        v = U(p1 - p0); q = np.cross(n, v); q = q if q @ (toe - A([0, 0, 0]) + (A([0, 0, 1.2]) if b == 'thigh' else 0)) > 0 else -q; M[b] = at(turn(b0 - a0, A([0, -1., 0]), v, q), a0, p0)
    t0 = rest['foot'][1] - rest['foot'][0]; Rf = turn(A([t0[0], t0[1], 0]), A([0, 0, 1.]), toe, A([0, 0, 1.])); M['foot'] = at(Rf, J['ankle'], ank); M['ball'] = at(Rf, rest['ball'][0], pt(M['foot'], rest['ball'][0]))
    # arms: shoulder blades back, hands outside the shoulders, wrists under the bar
    Rs = M['spine_03'][:3, :3]; c0 = rest['clavicle'][1] - rest['clavicle'][0]; M['clavicle'] = at(Rs @ turn(c0, f, c0 + A([-.01, .035, .012]), f), rest['clavicle'][0], pt(M['spine_03'], rest['clavicle'][0])); s = pt(M['clavicle'], J['shoulder'])
    up, fw = Rs @ U(A([0, -.05, 1.])), A([0, -1., 0]); hd = U(A([-.17, -.10, 1.]) + .55 * (Rs @ A([0, 0, 1.]) - A([0, 0, 1.]))); palm = U(np.cross(A([1., 0, 0]), hd)); palm = palm if palm @ (Rs @ fw) > 0 else -palm
    grip = bar + A([.375, 0, 0]); w = grip - hd * .073 - palm * .0283; el = two(s, w, np.linalg.norm(J['elbow'] - J['shoulder']), np.linalg.norm(J['wrist'] - J['elbow']), Rs @ A([.35, .45, -1.]))
    Rh = turn(d2, -o, hd, palm); M['hand'] = at(Rh, J['wrist'], w); fd = U(w - el); M['lowerarm'] = at(turn(d2, -o, fd, palm + .5 * (Rs @ A([-1., 0, 0]))), J['elbow'], el); ud = U(el - s); M['upperarm'] = at(turn(d, f, ud, fd), J['shoulder'], s)
    ax = np.cross(d2, -o)
    for nme, deg in FIST.items():
        acc = np.eye(3)
        for q, g in enumerate(deg): b = f'{nme}_0{q+1}'; acc = acc @ about(ax, g); M[b] = at(Rh @ acc, rest[b][0], pt(M[parent[b]], rest[b][0]))
    acc = about(THUMB[0], np.degrees(np.linalg.norm(THUMB[0])))      # the thumb closes round the bar onto the index finger, as in every other lift
    for q in (1, 2, 3): b = f'thumb_0{q}'; acc = acc @ (about(THUMB[1], THUMB[2][q - 2]) if q > 1 else np.eye(3)); M[b] = at(Rh @ acc, rest[b][0], pt(M[parent[b]], rest[b][0]))
    return M, bar, Rs


def timeline(fps, top=.5, down=2.0, hold=.3, up=1.6):
    """Phases with their seconds, and the pose number at every frame of the loop."""
    return [['top', top], ['down', down], ['bottom', hold], ['up', up]], 14.4 + 24 * np.maximum(np.arange(round((top + down + hold + up) * fps)) / fps - top, 0)


def mirror(M): F = np.diag([-1, 1, 1, 1]); return {k: F @ v @ F for k, v in M.items()}
def both(M): return {'l': M, 'r': mirror(M)}
def between(M, t):
    """Rest -> pose, rotations turned joint by joint, used only to walk into the first frame."""
    from mathutils import Matrix, Quaternion as Q
    O = {}
    for b in rest:
        p = parent[b]; L = M[b] if p is None else np.linalg.inv(M[p]) @ M[b]; R = A(Q().slerp(Matrix(L[:3, :3].tolist()).to_quaternion(), t).to_matrix()); h = rest[b][0]; mv = pt(L, h) - h
        N = at(R, h, h + mv * t); O[b] = N if p is None else O[p] @ N
    return O
