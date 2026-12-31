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
def fix_shorts(P0, P, E, M, rest):
    """The gusset spans the hollows; bent at the hips the seat is drawn tight, one smooth form instead of a row of even waves."""
    P = flex.taut(P0, P, E); hip = np.clip((tipped(M) - 20) / 30, 0, 1); return flex.ease(P0, P, E, A([.080, .080, .945]), A([.100, .060, .100]), 70, .8 * hip) if hip > 0 else P


def bent(M):
    """How far the knee is bent, in degrees."""
    R = M['l']['thigh'][:3, :3].T @ M['l']['calf'][:3, :3]; return np.degrees(np.arccos(np.clip((np.trace(R) - 1) / 2, -1, 1)))


def fold(P0, P, E, M, rest): return flex.press(P0, P, rest, M, np.clip((bent(M) - 98) / 22, 0, 1))
fix_thigh = fix_shin = fold                                                                     # the fold runs over all three


def plump(P0, P, M, rest, amount, DEEP=.012):
    """Where the crease of a deeply bent knee begins, the flesh squeezed out from the fold fills it almost to the skin around:
    what lies less than DEEP under that level comes up to a quarter of it, what lies deeper follows less and less."""
    P = P.copy(); ss = lambda t: (lambda t: t * t * (3 - 2 * t))(np.clip(t, 0, 1))
    for s, sg in (('l', 1), ('r', -1)):
        f = A([sg, 1, 1]); at = lambda n, q: M[s][n][:3, :3] @ (q * f) + M[s][n][:3, 3]; k = at('thigh', rest['calf'][0]); u, v = K.unit(at('thigh', rest['thigh'][0]) - k), K.unit(at('calf', rest['calf'][1]) - k); b, c = K.unit(u + v), K.unit(u - v); o = np.cross(b, c); o = o * np.sign(o[0] * sg)
        m = np.nonzero((P0[:, 0] * sg > 0) & (P0[:, 2] > .38) & (P0[:, 2] < .66))[0]; q = P[m] - k; l, y, w = q @ b, q @ c, q @ o
        for side, level in ((1, .0555), (-1, .0520)):
            dep = level - w * side; new = np.where(dep < DEEP, dep * .25, np.where(dep < 2 * DEEP, dep * 1.75 - 1.5 * DEEP, dep)); lift = np.where(dep > 0, dep - new, 0) * ss((l - .004) / .022) * ss((.100 - l) / .040) * ss((.030 - np.abs(y)) / .020); P[m] += (lift * side * amount)[:, None] * o
    return P


def valley(P0, P, E, M):
    """Lying face down the light falls straight on the hamstrings: the valley between them runs out softly above the knee."""
    k = np.clip((M['l']['pelvis'][2, 1] - .93) / .04, 0, 1); return flex.ease(P0, P, E, A([.126, .062, .612]), A([.030, .034, .062]), 26, .6 * k) if k > 0 else P


def fix_thigh(P0, P, E, M, rest): return valley(P0, P, E, M)


def fix_knee(P0, P, E, M, rest):
    P = flex.ease(P0, P, E, A([.124, -.036, .450]), A([.056, .036, .046]), 30, .6 * min(bent(M) / 60, 1))      # under the kneecap
    P = flex.ease(P0, fold(P0, P, E, M, rest), E, A([.124, .036, .500]), A([.084, .050, .062]), 160, .6 * np.clip((bent(M) - 45) / 35, 0, 1)); P = fold(P0, P, E, M, rest); k = np.clip((bent(M) - 95) / 20, 0, 1)
    P = flex.ease(P0, P, E, A([.160, .028, .430]), A([.034, .040, .042]), 90, .8 * np.clip((bent(M) - 12) / 30, 0, 1))      # the outer head of the calf stays round as the hamstrings' tendon runs out beside it
    P = flex.ease(P0, P, E, A([.082, .030, .440]), A([.034, .040, .044]), 90, .8 * np.clip((bent(M) - 12) / 30, 0, 1))      # and so does the inner one
    if k > 0:                                                                                    # where the deep crease begins on either side it runs out softly
        for at_ in (A([.176, .024, .510]), A([.074, .012, .470])): P = flex.ease(P0, P, E, at_, A([.026, .026, .034]), 40, .6 * k)
        P = plump(P0, P, M, rest, k)
    return valley(P0, P, E, M)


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


def sideways(M):
    """How much of the upper arm points straight out to the side, seen from the trunk: 0 along the body or forward, 1 fully out."""
    return (M['l']['spine_03'][:3, :3].T @ M['l']['upperarm'][:3, :3] @ d)[0]


def trailing(M):
    """0..1: the upper arm hangs close to the body but well behind the trunk, as on a leaned-back bench."""
    u = M['l']['spine_03'][:3, :3].T @ M['l']['upperarm'][:3, :3] @ d; return np.clip((u[1] - .385) / .035, 0, 1) * np.clip((.45 - u[0]) / .12, 0, 1)


def dipping(M):
    """0..1: elbow bent and drawn far back beside the body, as between parallel bars, palm not turned up. The bend of the elbow, in degrees, comes with it."""
    u, w = M['l']['upperarm'][:3, :3] @ d, M['l']['lowerarm'][:3, :3] @ d2; t = M['l']['spine_03'][:3, :3].T; b = np.degrees(np.arccos(np.clip(u @ w, -1, 1))); x = np.cross(u, w); over = M['l']['lowerarm'][:3, :3] @ K.o @ np.cross(x / (np.linalg.norm(x) + 1e-9), w); u, w = t @ u, t @ w
    return np.clip((over + .50) / .20, 0, 1) * np.clip((u[1] - .12) / .16, 0, 1) * np.clip((.45 - u[0]) / .12, 0, 1) * np.clip((b - 12) / 16, 0, 1) * np.clip((-w[2] - .35) / .15, 0, 1), b


def tucked(M):
    """0..1: elbow close to the ribs, passing or a little behind them, the shoulder blade drawn in, as in the second half of a close row."""
    T = M['l']['spine_03'][:3, :3].T; u, c = T @ M['l']['upperarm'][:3, :3] @ d, (T @ M['l']['clavicle'][:3, :3])[1, 0]; return np.clip((u[1] + .26) / .16, 0, 1) * np.clip((.36 - u[1]) / .04, 0, 1) * np.clip((.45 - u[0]) / .08, 0, 1) * np.clip((c - .06) / .07, 0, 1)


def turned(M, bone, v):
    """The angle, in degrees, between a direction of a bone now and at rest, seen from the trunk."""
    u = M['l']['spine_03'][:3, :3].T @ M['l'][bone][:3, :3] @ v; return np.degrees(np.arccos(np.clip(u @ v, -1, 1)))


def rolled(M):
    """How far the upper arm is rolled inwards about its own length, in degrees, on top of the shortest way there from rest."""
    R = M['l']['spine_03'][:3, :3].T @ M['l']['upperarm'][:3, :3]; v = R @ d; ax = np.cross(d, v); s, c = np.linalg.norm(ax), d @ v
    if s < 1e-6: return 0.
    n = ax / s; k = A([[0, -n[2], n[1]], [n[2], 0, -n[0]], [-n[1], n[0], 0]]); Q = (np.eye(3) + s * k + (1 - c) * k @ k).T @ R; q = Q @ K.f; return np.degrees(np.arctan2(np.cross(K.f, q) @ d, K.f @ q))


def tipped(M):
    """How far the hips are closed, in degrees: thigh against pelvis, compared with standing."""
    v = K.unit(K.J['knee'] - K.J['hip']); u = M['l']['pelvis'][:3, :3].T @ M['l']['thigh'][:3, :3] @ v; return np.degrees(np.arccos(np.clip(u @ v, -1, 1)))


def fix_waist(P0, P, E, M, rest):
    """Arms lifted: the front edge of the back muscle slides over the ribs without a pit between them."""
    arm, hip = np.clip((turned(M, 'upperarm', d) - 18) / 28, 0, 1), np.clip((tipped(M) - 25) / 35, 0, 1)
    arm = max(arm, np.clip((sideways(M) - .50) / .15, 0, 1))                                     # lying with the elbows half out: the angle to the resting arm is small, yet the back muscle's edge slides all the same
    if arm > 0: P = flex.ease(P0, P, E, A([.158, .018, 1.235]), A([.045, .055, .078]), 90, .7 * arm)
    return flex.ease(P0, P, E, A([.122, .040, 1.065]), A([.050, .060, .060]), 90, .75 * hip) if hip > 0 else P      # bent at the hips: loin and side stay one smooth form


def fix_chest(P0, P, E, M, rest):
    """Arms lifted. The hollow behind the collar bone stays a shallow dip instead of a hole, the pulled skin of the
    chest and of the shoulder lies smooth instead of standing in small ridges. Nothing changes with the arms down."""
    P = fix_waist(P0, P, E, M, rest)
    up = np.clip((turned(M, 'clavicle', A([1., 0, 0])) - 4) / 9, 0, 1); arm = np.clip((turned(M, 'upperarm', d) - 18) / 28, 0, 1); k = spread(M)
    if up > 0: P = flex.ease(P0, P, E, A([.105, .000, 1.490]), A([.058, .046, .046]), 130, .75 * up)
    P = flex.ease(P0, P, E, A([.172, -.004, 1.497]), A([.044, .042, .034]), 70, .7)                               # where collar bone, neck and shoulder meet: a dip, not a hole
    P = flex.ease(P0, P, E, A([.158, .066, 1.492]), A([.056, .044, .040]), 90, .7)                               # top of the shoulder, behind the collar bone
    back = np.clip((turned(M, 'clavicle', A([1., 0, 0])) - 4) / 3, 0, 1) * (1 - arm)                             # elbow drawn behind the body, shoulder blade in: no small waves over the blade and the outer shoulder
    if back > 0:
        for at_, r, n in ((A([.140, .080, 1.385]), A([.080, .060, .075]), 110), (A([.262, .035, 1.405]), A([.060, .080, .070]), 70), (A([.225, -.030, 1.420]), A([.055, .060, .070]), 50)): P = flex.ease(P0, P, E, at_, r, n, .75 * back)
    if arm > 0: P = flex.ease(P0, P, E, A([.135, .080, 1.395]), A([.078, .055, .070]), 100, .75 * arm)            # over the shoulder blade
    if arm > 0: P = flex.ease(P0, P, E, A([.195, .025, 1.415]), A([.080, .095, .095]), 60, .7 * arm)
    if arm > 0: P = flex.ease(P0, P, E, A([.212, .042, 1.385]), A([.070, .070, .100]), 160, .75 * arm)            # back of the shoulder
    if (tail := trailing(M)) > 0: P = flex.ease(P0, P, E, A([.140, -.060, 1.300]), A([.050, .050, .036]), 80, .7 * tail)      # arm behind the trunk: the lower edge of the chest rolls into the ribs, no sharp fold beside the armpit
    if (row := tucked(M)) > 0: P = flex.ease(P0, P, E, A([.134, -.080, 1.304]), A([.064, .056, .054]), 120, .85 * row); P = flex.ease(P0, P, E, A([.172, -.036, 1.300]), A([.044, .050, .050]), 150, .85 * row)      # elbow just behind the ribs, shoulder blade in: the lower outer edge of the chest stays one soft line, without fine tears
    if (dip := dipping(M)[0]) > 0: P = flex.ease(P0, P, E, A([.180, -.026, 1.358]), A([.046, .056, .056]), 170, .9 * dip)      # and further back still, between parallel bars: the armpit closes in one round fold
    over = np.clip((turned(M, 'upperarm', d) - 45) / 55, 0, 1)                                   # towards overhead: the chest is drawn long and flat, the fold in front of the armpit is one soft edge
    if over > 0: P = flex.ease(P0, P, E, A([.095, -.085, 1.395]), A([.085, .060, .070]), 90, .6 * over); P = flex.ease(P0, P, E, A([.180, -.040, 1.385]), A([.050, .055, .095]), 110, .6 * over)
    if over > 0:                                                                                 # a pectoral pulled up by the arm gets longer and flatter: its lower part sinks towards the ribs, its lower edge becomes a soft line
        q = P0.copy(); q[:, 0] = np.abs(q[:, 0]); w = np.clip(1 - np.linalg.norm((q - A([.088, -.118, 1.325])) / A([.105, .075, .085]), axis=1) ** 2, 0, 1) ** 2 * (P0[:, 1] < 0)
        long = np.clip((turned(M, 'upperarm', d) - 45) / 95, 0, 1); P = P + (w * long)[:, None] * (M['l']['spine_03'][:3, :3] @ A([0, .021, .010])); P = flex.ease(P0, P, E, A([.088, -.110, 1.335]), A([.095, .060, .080]), 45, .55 * long)
    if arm > 0: P = flex.ease(P0, P, E, A([.120, -.085, 1.400]), A([.080, .055, .070]), 40, .6 * arm)
    high = np.clip((turned(M, 'upperarm', d) - 105) / 25, 0, 1)                                   # arm straight up: the cap of the shoulder bunches in one soft fold instead of a cut across it
    if high > 0: P = flex.ease(P0, P, E, A([.250, -.010, 1.455]), A([.075, .080, .075]), 420, .95 * high)
    if high > 0:                                                                                 # hanging with the palms towards the face: the outer edge of the pectoral runs up into the arm as a rounded fold, not as a thin sheet
        web = high * np.clip((-rolled(M) - 55) / 30, 0, 1); P = flex.ease(P0, P, E, A([.170, -.062, 1.370]), A([.062, .062, .105]), 420, .95 * web) if web > 0 else P
    T = M['l']['spine_03'][:3, :3]; lift = np.degrees(np.arcsin(np.clip((T.T @ M['l']['clavicle'][:3, :3] @ A([1., 0, 0]))[2], -1, 1))); bunch = np.clip((lift - 5) / 18, 0, 1) * np.clip((-(T.T @ M['l']['upperarm'][:3, :3] @ d)[2] - .86) / .08, 0, 1)
    if bunch > 0:                                                                                # shoulders shrugged, arms hanging: the upper trapezius gets short and thick and fills the space between neck and shoulder
        at_, r, rise = A([.098, .045, 1.525]), A([.105, .085, .100]), A([0, .004, .046]); q = P0.copy(); q[:, 0] = np.abs(q[:, 0]); w = np.clip(1 - np.linalg.norm((q - at_) / r, axis=1) ** 2, 0, 1) ** 2
        P = P + (w * bunch)[:, None] * (T @ rise); P = flex.ease(P0, P, E, at_, r * .9, 60, .6 * bunch)
    drawn = max(arm, np.clip((turned(M, 'clavicle', A([1., 0, 0])) - 1) / 2, 0, 1))              # arm lifted or shoulder blade in: the edges between the three parts of the pectoral do not show as fine lines
    if drawn > 0: P = flex.ease(P0, P, E, A([.065, -.100, 1.388]), A([.085, .070, .062]), 24, .6 * drawn)
    u = M['l']['spine_03'][:3, :3].T @ M['l']['upperarm'][:3, :3] @ d; ahead = np.clip((-u[1] - .55) / .30, 0, 1)      # arm straight out in front: the outer edge of the pectoral rolls into the arm as one soft form, not as a lip with notches
    if ahead > 0: P = flex.ease(P0, P, E, A([.165, -.085, 1.335]), A([.058, .058, .068]), 120, .75 * ahead)
    if arm > 0: P = flex.ease(P0, P, E, A([.083, .117, 1.306]), A([.034, .034, .036]), 60, .75 * arm)          # the lower corner of the shoulder blade: a soft bump, not a point
    out = np.clip((sideways(M) - .50) / .25, 0, 1)                                               # arm out to the side: the outer edge of the chest runs into the shoulder in a shallow groove, not a cut
    half = np.clip((sideways(M) - .50) / .15, 0, 1) * np.clip((130 - turned(M, 'upperarm', d)) / 30, 0, 1); out = max(out, half)      # half way out, half way forward (pressing with tucked elbows) the armpit folds just the same
    if half > 0: P = flex.ease(P0, P, E, A([.194, -.014, 1.346]), A([.040, .046, .042]), 160, .85 * half)
    if out > 0: P = flex.ease(P0, P, E, A([.180, -.070, 1.335]), A([.040, .056, .075]), 60, .7 * out); P = flex.ease(P0, P, E, A([.190, -.010, 1.360]), A([.036, .040, .044]), 110, .8 * out)
    under = np.clip((sideways(M) - .30) / .35, 0, 1)                                             # arm opening to the side: the groove under the pectoral stays one soft line, without small gathers
    roll = np.clip((rolled(M) - 10) / 14, 0, 1) * np.clip((.68 - sideways(M)) / .10, 0, 1) * np.clip((40 - np.degrees(np.arcsin(np.clip((M['l']['upperarm'][:3, :3] @ d) @ (M['l']['lowerarm'][:3, :3] @ d2), -1, 1)))) / 20, 0, 1)      # elbow bent beside the body with the palm down: the front of the shoulder turns inwards, without fine ripples across it
    if roll > 0: P = flex.ease(P0, P, E, A([.225, -.040, 1.415]), A([.060, .065, .080]), 90, .75 * roll)
    if under > 0: P = flex.ease(P0, P, E, A([.116, -.094, 1.280]), A([.052, .044, .036]), 60, .75 * under)
    return flex.ease(P0, P, E, A([.150, -.045, 1.425]), A([.062, .062, .085]), 45, .6 * k) if k > 0 else P
fix_head = fix_chest


def raised(M):
    """0..1: forearm pointing up along the trunk while the upper arm does not hang beside it."""
    up = M['l']['spine_03'][:3, 2]; return np.clip((up @ M['l']['lowerarm'][:3, :3] @ d2 - .30) / .25, 0, 1) * np.clip((up @ M['l']['upperarm'][:3, :3] @ d + .96) / .06, 0, 1)


def pressing(M):
    """0..1: forearm upright with the palm turned ahead of the elbow's fold, as when a bar is pressed overhead."""
    u, v = M['l']['upperarm'][:3, :3] @ d, M['l']['lowerarm'][:3, :3] @ d2; ax = np.cross(u, v); over = M['l']['lowerarm'][:3, :3] @ K.o @ np.cross(ax / (np.linalg.norm(ax) + 1e-9), v)
    return raised(M) * np.clip((over - .26) / .10, 0, 1)


def belly(P0, P, E_, M):
    """Pressing a bar: the end of the biceps stays round above the crease instead of being pulled into a point.
    Done for elbow and shoulder alike, because their border runs across it."""
    b = np.degrees(np.arccos(np.clip((M['l']['upperarm'][:3, :3] @ d) @ (M['l']['lowerarm'][:3, :3] @ d2), -1, 1))); k = pressing(M)
    if (t := k * np.clip((b - 52) / 24, 0, 1)) > 0: P = flex.ease(P0, P, E_, E - d * .056 + K.f * .046, A([.046, .042, .050]), 60, .7 * t)
    if (t := k * np.clip((b - 10) / 14, 0, 1)) > 0: P = flex.ease(P0, P, E_, E - d * .078 + K.f * .056, A([.046, .042, .056]), 45, .6 * t)
    return P


def tuck(P0, P, E_, M):
    """Between parallel bars: inside of the upper arm and the fold of the elbow stay round. For elbow and shoulder alike."""
    k, b = dipping(M)
    if k <= 0: return P
    P = flex.ease(P0, P, E_, A([.262, -.020, 1.302]), A([.048, .046, .046]), 110, .8 * k)
    if (t := k * np.clip((b - 80) / 20, 0, 1)) > 0:
        for at_, r in ((A([.332, -.030, 1.244]), .044), (A([.375, -.022, 1.216]), .036), (A([.430, -.032, 1.177]), .040)): P = flex.ease(P0, P, E_, at_, A([r, r, r]), 120, .8 * t)
    return P


def fix_shoulder(P0, P, E_, M, rest): return tuck(P0, belly(P0, fix_chest(P0, P, E_, M, rest), E_, M), E_, M)


def clasp(P0, P, M, amount, H=.045, deep=0.):
    """Close the fold of an elbow bent right up: forearm and upper arm lie on each other from the crease on, with no
    pocket left open at its ends. Works on both sides of the plane halfway between the two. deep: close it further in, towards the joint, within a narrower band there."""
    if amount <= 0: return P
    P = P.copy()
    for s, sg in (('l', 1), ('r', -1)):
        f = A([sg, 1, 1]); at = lambda n, q: M[s][n][:3, :3] @ (q * f) + M[s][n][:3, 3]; k = at('upperarm', E); u, v = K.unit(at('upperarm', E - d * .2) - k), K.unit(at('lowerarm', E + d2 * .2) - k); mid, c = K.unit(u + v), K.unit(u - v)
        m = np.nonzero((P0[:, 0] * sg > 0) & (np.linalg.norm(P0 * f - E, axis=1) < .17))[0]; q = P[m] - k; l = q @ mid; t = np.minimum(np.clip((l - .022 + .016 * deep) / .025, 0, 1), np.clip((.125 - l) / .040, 0, 1)); t = t * t * (3 - 2 * t)
        y = q @ c; h = H * (1 - deep * (1 - np.clip(l / .040, .6, 1))); a = np.minimum(np.abs(y) / h, 1); up = (P0[m] * f - E) @ (d + d2) < 0; g = lambda a: a ** 3 * (3 - 2 * a); to = np.sign(y) * np.where(a < 1, (g(a) * (1 - deep) + g(g(a)) * deep) * h, np.abs(y)); to = np.where(up, np.maximum(to, 2e-4), np.minimum(to, -2e-4))      # they never pass through each other
        P[m] += ((to - y) * t * amount)[:, None] * c
    return P


def fix_elbow(P0, P, E_, M, rest):
    """A closed elbow: forearm and upper arm meet in one soft crease; its outer and inner ends run out instead of tearing open."""
    u, v = M['l']['upperarm'][:3, :3] @ d, M['l']['lowerarm'][:3, :3] @ d2; b = np.degrees(np.arccos(np.clip(u @ v, -1, 1))); k = np.clip((b - 55) / 55, 0, 1)
    if k > 0:
        for side, r in ((.026, .040), (-.028, .032)): P = flex.ease(P0, P, E_, E + K.f * .032 + K.o * side, A([r, r, r]), 90, .8 * k)
        P = flex.ease(P0, P, E_, E - d * .034 + K.o * .034 + K.f * .020, A([.042, .038, .046]), 110, .8 * k)      # the outer end, above the bone
    ax = np.cross(u, v); over = M['l']['lowerarm'][:3, :3] @ K.o @ np.cross(ax / (np.linalg.norm(ax) + 1e-9), v); up = raised(M)
    level = np.clip((.55 - abs(u[2])) / .1, 0, 1) * np.clip((M['l']['spine_03'][2, 2] - .97) / .01, 0, 1) * np.clip((b - 18) / 5, 0, 1) * np.clip((48 - b) / 8, 0, 1)      # arms level, trunk upright, elbow soft: light runs along the back of the forearm, whose skin is turned
    if level > 0:
        for q in (.045, .085): P = flex.ease(P0, P, E_, E + d2 * q - K.f * .012 + K.o * .014, A([.052, .050, .052]), 34, .85 * level)
    P = belly(P0, P, E_, M); tip = pressing(M) * np.clip((b - 52) / 24, 0, 1)
    if tip > 0: P = flex.ease(P0, P, E_, E + d2 * .036 + K.f * .036, A([.036, .034, .036]), 80, .7 * tip)
    P = tuck(P0, P, E_, M)
    wide = min(up / .6, 1) * np.clip((sideways(M) - .50) / .15, 0, 1) * np.clip((M['l']['spine_03'][2, 2] - .94) / .015, 0, 1)                                   # hands above, elbows out to the sides: pulling down to the chest, or up to a bar, trunk upright
    low = np.clip((-u[2] - .85) / .1, 0, 1); P = clasp(P0, P, M, np.clip((b - 105 + 10 * low) / 17, 0, 1) * np.clip((over - .35 + .15 * up + .12 * wide) / (.25 - .15 * up), 0, 1), .045 + .020 * low, wide)      # only with the palm turned away: palm up, the forearm fills the fold by itself
    P = clasp(P0, P, M, np.clip((b - 88) / 16, 0, 1) * np.clip((over + .55) / .15, 0, 1) * np.clip((-.05 - over) / .10, 0, 1))      # elbow high, hand hanging below it: the forearm lies half across the fold and would leave a hole at its front end
    push = (1 - min(up / .1, 1)) * np.clip((sideways(M) - .55) / .1, 0, 1) * np.clip((M['l']['spine_03'][2, 2] - .97) / .01, 0, 1)                   # sitting upright, elbows out, hands level with the chest: pressing a machine forward
    P = clasp(P0, P, M, push * np.clip((b - 92) / 18, 0, 1) * np.clip((over - .22) / .08, 0, 1), .050, .5)
    return fix_hand(P0, P, E_, M, rest)


def cocked(M):
    """How far the wrist is bent, in degrees; turning the forearm does not count."""
    u = M['l']['lowerarm'][:3, :3].T @ M['l']['hand'][:3, :3] @ d2; return np.degrees(np.arccos(np.clip(u @ d2, -1, 1)))


def fix_hand(P0, P, E_, M, rest):
    """The forearm turns inside its skin: the back of the hand and the wrist stay smooth instead of lying in small waves."""
    P = flex.ease(P0, P, E_, K.W + d2 * .038 + K.o * .020, A([.038, .034, .040]), 40, .8)
    P = flex.ease(P0, P, E_, K.W - d2 * .006, A([.036, .036, .036]), 70, .8); w = np.clip((cocked(M) - 35) / 30, 0, 1)
    return flex.ease(P0, P, E_, K.W + d2 * .012, A([.052, .050, .054]), 90, .8 * w) if w > 0 else P      # leaning on the hand: the back of the wrist is one curve, not an edge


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
    own = dict(shorts=(flex.taut, flex.ease, tipped, fix_shorts), knee=(flex.ease, flex.press, fold, bent, plump, valley, fix_knee), thigh=(flex.press, fold, bent, flex.ease, valley, fix_thigh), shin=(flex.press, fold, bent), foot=(fix_foot,), elbow=(flex.ease, clasp, belly, pressing, raised, sideways, fix_elbow, tuck, dipping, cocked, fix_hand), hand=(flex.ease, cocked, fix_hand), waist=(flex.ease, turned, tipped, fix_waist), **{n: (flex.ease, spread, trailing, dipping, tucked, sideways, turned, rolled, tipped, fix_waist, fix_chest, *((belly, pressing, raised, tuck, fix_shoulder) if n == 'shoulder' else ())) for n in ('chest', 'shoulder', 'head')}).get(name, ())
    for o in (flex.Flex, flex.settle, flex.poly, flex.carry, flex.share): h.update(inspect.getsource(o).encode())
    r = hashlib.sha256(); [r.update(inspect.getsource(o).encode()) for o in (flex.mend, *own)]
    return h.hexdigest()[:16], r.hexdigest()[:16]


def match(old, new):
    """Nearest row in `old` of every point in `new`, whatever order they come in; None if the shape
    changed. The seams of the hands and feet may differ by a few points from build to build."""
    from mathutils.kdtree import KDTree
    k = KDTree(len(old)); [k.insert(p, i) for i, p in enumerate(old)]; k.balance(); r = [k.find(p)[1:] for p in new]; far = np.array([x[1] for x in r])
    return np.array([x[0] for x in r]) if far.max() < 1e-3 and (far > 5e-5).sum() < 20 and abs(len(old) - len(new)) < 20 else None
