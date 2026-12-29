"""The figure is worked out in separate regions, each with its own cache, so a change to the knee
does not cost the hands, the head and the shorts again. Neighbours overlap and are cross-faded."""
import numpy as np, hashlib, inspect
import sculpt as K, flex
A = np.array; S, E, W, d, d2 = K.S, K.E, K.W, K.d, K.d2
SEG = dict(head=((0, .01, 1.60), (0, .01, 1.79), .09), chest=((0, .01, 1.36), (.11, .01, 1.36), .13), waist=((0, .01, 1.10), (.08, .01, 1.10), .12), shoulder=(S, S + d * .12, .085), elbow=(E - d * .10, E + d2 * .10, .05),
           hand=(W - d2 * .04, W + d2 * .18, .045), hip=((0, .02, .95), (.10, .02, .86), .11), thigh=((.112, 0, .74), (.116, 0, .66), .08), knee=((.12, 0, .56), (.125, 0, .42), .065), shin=((.13, .01, .36), (.145, .02, .20), .05), foot=((.146, .024, .10), (.165, -.16, .02), .045))
NAMES = list(SEG) + ['shorts']; FADE, HALO = .022, .050


def lead(P):
    """How much further each region is than the nearest one, in metres (rows = points)."""
    Q = P.copy(); Q[:, 0] = np.abs(Q[:, 0]); D = []
    for a, b, r in SEG.values(): a, b = A(a, float), A(b, float); ab = b - a; t = np.clip((Q - a) @ ab / (ab @ ab), 0, 1); D.append(np.linalg.norm(Q - a - t[:, None] * ab, axis=1) - r)
    D = np.stack(D, 1); return D - D.min(1, keepdims=True)


def pick(name, P):
    """Vertices to work out for a region (its own and a border), and their weight when joined."""
    if name == 'shorts': return np.arange(len(P)), np.ones(len(P))
    g = lead(P)[:, NAMES.index(name)]; ix = np.nonzero(g < HALO)[0]; w = np.clip(1 - g[ix] / FADE, 0, 1); return ix, w * w * (3 - 2 * w)


# Repairs that belong to one region only. A change here redoes that region and nothing else.
def fix_shorts(P0, P, E, M, rest): return flex.taut(P0, P, E)


def bent(M):
    """How far the knee is bent, in degrees."""
    R = M['l']['thigh'][:3, :3].T @ M['l']['calf'][:3, :3]; return np.degrees(np.arccos(np.clip((np.trace(R) - 1) / 2, -1, 1)))


def fold(P0, P, E, M, rest): return flex.press(P0, P, rest, M, np.clip((bent(M) - 80) / 28, 0, 1))
fix_thigh = fix_shin = fold                                                                     # the fold runs over all three


def fix_knee(P0, P, E, M, rest):
    P = flex.ease(P0, P, E, A([.124, -.036, .450]), A([.056, .036, .046]), 30, .6 * min(bent(M) / 60, 1))      # under the kneecap
    P = flex.ease(P0, fold(P0, P, E, M, rest), E, A([.124, .036, .500]), A([.084, .050, .062]), 160, .6 * np.clip((bent(M) - 45) / 35, 0, 1)); return fold(P0, P, E, M, rest)


def fix_foot(P0, P, E, M, rest):
    """Toes bent up, as in a push-up: the skin rolls round the ball of the foot in one arc, so the sole keeps a
    round pad instead of a sharp ridge. Nothing changes while the toes are straight (squat, bench)."""
    P = P.copy(); j = rest['ball'][0]; ss = lambda t: (lambda t: t * t * (3 - 2 * t))(np.clip(t, 0, 1))
    for sd, sg in (('l', 1), ('r', -1)):
        Fo, Ba = M[sd]['foot'], M[sd]['ball']; R = Ba[:3, :3] @ Fo[:3, :3].T; th = np.arccos(np.clip((np.trace(R) - 1) / 2, -1, 1))
        if th < .05: continue
        ax = A([R[2, 1] - R[1, 2], R[0, 2] - R[2, 0], R[1, 0] - R[0, 1]]) / (2 * np.sin(th)); jj = j * A([sg, 1, 1]); m = np.nonzero((P0[:, 0] * sg > 0) & (P0[:, 1] < j[1] + .075) & (P0[:, 2] < .10))[0]
        q = (P0[m] - jj) @ Fo[:3, :3].T; g = (th * ss((j[1] + .022 - P0[m, 1]) / .044))[:, None]; c, s = np.cos(g), np.sin(g); q = q * c + np.cross(ax, q) * s + ax * (q @ ax)[:, None] * (1 - c)
        w = (ss((j[1] + .075 - P0[m, 1]) / .040) * ss((.10 - P0[m, 2]) / .025))[:, None]; P[m] = P[m] * (1 - w) + (q + Fo[:3, :3] @ jj + Fo[:3, 3]) * w
    return P


def spread(M):
    """0..1: straight arms out to the sides, where the skin of the chest is pulled towards the shoulder."""
    u, v = M['l']['upperarm'][:3, :3] @ d, M['l']['lowerarm'][:3, :3] @ d2; return np.clip((u[0] - .60) / .25, 0, 1) * np.clip((u @ v - .85) / .08, 0, 1)


def turned(M, bone, v):
    """The angle, in degrees, between a direction of a bone now and at rest, seen from the trunk."""
    u = M['l']['spine_03'][:3, :3].T @ M['l'][bone][:3, :3] @ v; return np.degrees(np.arccos(np.clip(u @ v, -1, 1)))


def fix_chest(P0, P, E, M, rest):
    """Arms lifted. The hollow behind the collar bone stays a shallow dip instead of a hole, the pulled skin of the
    chest and of the shoulder lies smooth instead of standing in small ridges. Nothing changes with the arms down."""
    up = np.clip((turned(M, 'clavicle', A([1., 0, 0])) - 4) / 9, 0, 1); arm = np.clip((turned(M, 'upperarm', d) - 18) / 28, 0, 1); k = spread(M)
    if up > 0: P = flex.ease(P0, P, E, A([.105, .000, 1.490]), A([.058, .046, .046]), 130, .75 * up)
    if arm > 0: P = flex.ease(P0, P, E, A([.195, .025, 1.415]), A([.080, .095, .095]), 60, .7 * arm)
    if arm > 0: P = flex.ease(P0, P, E, A([.212, .042, 1.385]), A([.070, .070, .100]), 160, .75 * arm)            # back of the shoulder
    over = np.clip((turned(M, 'upperarm', d) - 45) / 55, 0, 1)                                   # towards overhead: the chest is drawn long and flat, the fold in front of the armpit is one soft edge
    if over > 0: P = flex.ease(P0, P, E, A([.095, -.085, 1.395]), A([.085, .060, .070]), 90, .6 * over); P = flex.ease(P0, P, E, A([.180, -.040, 1.385]), A([.050, .055, .095]), 110, .6 * over)
    if over > 0:                                                                                 # a pectoral pulled up by the arm gets longer and flatter: its lower part sinks towards the ribs, its lower edge becomes a soft line
        q = P0.copy(); q[:, 0] = np.abs(q[:, 0]); w = np.clip(1 - np.linalg.norm((q - A([.088, -.118, 1.325])) / A([.105, .075, .085]), axis=1) ** 2, 0, 1) ** 2 * (P0[:, 1] < 0)
        long = np.clip((turned(M, 'upperarm', d) - 45) / 95, 0, 1); P = P + (w * long)[:, None] * (M['l']['spine_03'][:3, :3] @ A([0, .013, .007])); P = flex.ease(P0, P, E, A([.088, -.110, 1.335]), A([.095, .060, .080]), 45, .55 * long)
    if arm > 0: P = flex.ease(P0, P, E, A([.120, -.085, 1.400]), A([.080, .055, .070]), 40, .6 * arm)
    return flex.ease(P0, P, E, A([.150, -.045, 1.425]), A([.062, .062, .085]), 45, .6 * k) if k > 0 else P
fix_shoulder = fix_head = fix_chest


def finish(name, P0, P, E, M, rest):
    fix = globals().get('fix_' + name); return flex.mend(P0, fix(P0, P, E, M, rest) if fix else P, E)


def stamp(name, P0, fx, frames):
    """Changes only when something this region depends on changes: the muscles near it, of the bones
    that carry them, or the code. Its rest shape is compared point by point (match).
    Two stamps: the skin on the muscles (slow), and the repairs made afterwards (seconds)."""
    h = hashlib.sha256(); lo, hi = np.abs(P0[:, 0]).min(), np.abs(P0[:, 0]).max(); lo, hi = np.r_[lo, P0[:, 1:].min(0)], np.r_[hi, P0[:, 1:].max(0)]; bones = set(flex.SPINE + ['neck_01'])
    for p in fx.parts:
        a, b = K.bounds(p, .08)
        if (b < lo).any() or (a > hi).any(): continue
        bones |= set(flex.CARRY[p[1]]); [h.update(np.round(np.asarray(x, float), 6).tobytes() if isinstance(x, np.ndarray) else str(x).encode()) for x in p]
    for i, M in frames: h.update(str(i).encode()); [h.update(np.round(M[b], 6).tobytes()) for b in sorted(bones)]
    own = dict(shorts=(flex.taut, fix_shorts), knee=(flex.ease, flex.press, fold, bent, fix_knee), thigh=(flex.press, fold, bent), shin=(flex.press, fold, bent), foot=(fix_foot,), chest=(flex.ease, spread, fix_chest), shoulder=(flex.ease, spread, fix_chest)).get(name, ())
    for o in (flex.Flex, flex.settle, flex.poly, flex.carry, flex.share): h.update(inspect.getsource(o).encode())
    r = hashlib.sha256(); [r.update(inspect.getsource(o).encode()) for o in (flex.mend, *own)]
    return h.hexdigest()[:16], r.hexdigest()[:16]


def match(old, new):
    """Nearest row in `old` of every point in `new`, whatever order they come in; None if the shape
    changed. The seams of the hands and feet may differ by a few points from build to build."""
    from mathutils.kdtree import KDTree
    k = KDTree(len(old)); [k.insert(p, i) for i, p in enumerate(old)]; k.balance(); r = [k.find(p)[1:] for p in new]; far = np.array([x[1] for x in r])
    return np.array([x[0] for x in r]) if far.max() < 1e-3 and (far > 5e-5).sum() < 20 and abs(len(old) - len(new)) < 20 else None
