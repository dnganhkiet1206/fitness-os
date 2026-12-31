"""Muscles follow the bones, skin follows the muscles.

Plain skinning tears knees and pinches shoulders. Here every muscle's control points are carried by
the bones they attach to, a muscle that gets shorter gets thicker, and each skin vertex is then
moved back onto the re-posed muscles, keeping the depth it had at rest.
"""
import numpy as np, sculpt as K

SPINE = ['pelvis', 'spine_01', 'spine_02', 'spine_03']
CARRY = dict(neck=['spine_03', 'neck_01', 'head'], head=['head'], bone=['spine_03', 'clavicle'], torso=['spine_03', 'clavicle'], chest=['spine_03', 'clavicle', 'upperarm'],
             delt_front=['clavicle', 'upperarm'], delt_side=['clavicle', 'upperarm'], delt_rear=['clavicle', 'upperarm'], traps=['spine_02', 'spine_03', 'neck_01', 'clavicle'],
             rear_cuff=['spine_03', 'clavicle', 'upperarm'], lats=['spine_01', 'spine_02', 'spine_03', 'upperarm'], lower_back=SPINE, serratus=['spine_02', 'spine_03'], abs=SPINE, obliques=SPINE,
             glutes=['pelvis', 'thigh'], glute_med=['pelvis', 'thigh'], thigh=['thigh'], quads=['pelvis', 'thigh', 'calf'], adductors=['pelvis', 'thigh'], hams=['pelvis', 'thigh', 'calf'],
             knee=['thigh', 'calf'], tendon=['calf'], shin=['calf'], calves=['thigh', 'calf', 'foot'], shin_front=['calf', 'foot'], foot=['foot', 'ball'], arm=['upperarm'], biceps=['clavicle', 'upperarm', 'lowerarm'],
             triceps=['clavicle', 'upperarm', 'lowerarm'], brachialis=['upperarm', 'lowerarm'], elbow=['upperarm', 'lowerarm'], forearm_core=['lowerarm'], forearms=['upperarm', 'lowerarm', 'hand'],
             hand=['hand'] + [f'{n}_0{i}' for n in ('thumb', 'index', 'middle', 'ring', 'pinky') for i in (1, 2, 3)])
# Muscles that cross the shoulder: only the stretch between these two points of their length (0 = origin,
# 1 = insertion) turns with the arm; the belly stays on the trunk, as a real tendon lets it.
ARM_FROM = dict(chest=(.62, 1.0), lats=(.62, 1.0), rear_cuff=(.45, 1.0), delt_front=(.0, .72), delt_side=(.0, .72), delt_rear=(.0, .72))
TAUT = ('chest', 'lats', 'rear_cuff')
SIZE = dict(pelvis=.115, spine_01=.115, spine_02=.115, spine_03=.115, neck_01=.06, head=.085, clavicle=.06, upperarm=.05, lowerarm=.045, thigh=.08, calf=.05, foot=.03, ball=.02, hand=.03)


def share(pts, bones, rest, sharp=.16):
    """How much each bone carries each point (rows sum to 1)."""
    D = []
    for n in bones:
        a, b = rest[n]; ab = b - a; t = np.clip((pts - a) @ ab / (ab @ ab), 0, 1); D.append(np.linalg.norm(pts - a - t[:, None] * ab, axis=1) / SIZE.get(n, .009))
    D = np.array(D).T; w = np.exp(-(D - D.min(1, keepdims=True)) / sharp); return w / w.sum(1, keepdims=True)


def quat(R):
    """Rotation matrices (n,3,3) -> unit quaternions (w, x, y, z)."""
    K4 = np.zeros((len(R), 4, 4)); m = R
    K4[:, 0, 0] = m[:, 0, 0] + m[:, 1, 1] + m[:, 2, 2]
    K4[:, 0, 1] = K4[:, 1, 0] = m[:, 2, 1] - m[:, 1, 2]; K4[:, 0, 2] = K4[:, 2, 0] = m[:, 0, 2] - m[:, 2, 0]; K4[:, 0, 3] = K4[:, 3, 0] = m[:, 1, 0] - m[:, 0, 1]
    for a in range(3):
        for b in range(3): K4[:, a + 1, b + 1] = m[:, a, b] + m[:, b, a] if a != b else 2 * m[:, a, a] - np.trace(m, axis1=1, axis2=2)
    return np.linalg.eigh(K4)[1][:, :, -1]


def mul(a, b):
    w, v, x, u = a[..., 0], a[..., 1:], b[..., 0], b[..., 1:]
    return np.concatenate([(w * x - (v * u).sum(-1))[..., None], w[..., None] * u + x[..., None] * v + np.cross(v, u)], -1)


def carry(pts, w, Ms):
    """Move points by a blend of rigid motions that keeps their distance from a shared joint
    (dual quaternions), so nothing collapses at a bent joint. Returns points and rotations."""
    q = quat(Ms[:, :3, :3]); ref = w.sum(0).argmax(); q = q * np.where((q @ q[ref]) < 0, -1, 1)[:, None]
    e = .5 * mul(np.concatenate([np.zeros((len(q), 1)), Ms[:, :3, 3]], 1), q); a, b = w @ q, w @ e; n = np.linalg.norm(a, axis=1, keepdims=True); a, b = a / n, b / n
    cj = a * [1, -1, -1, -1]; t = 2 * mul(b, cj)[:, 1:]; x, y, z, W = a[:, 1], a[:, 2], a[:, 3], a[:, 0]
    R = np.stack([1 - 2 * (y * y + z * z), 2 * (x * y - z * W), 2 * (x * z + y * W), 2 * (x * y + z * W), 1 - 2 * (x * x + z * z), 2 * (y * z - x * W), 2 * (x * z - y * W), 2 * (y * z + x * W), 1 - 2 * (x * x + y * y)], -1).reshape(-1, 3, 3)
    return np.einsum('ijk,ik->ij', R, pts) + t, R


class Flex:
    def __init__(self, bones):
        """bones: name -> (head, tail) at rest, left side names without _l."""
        K.build(); self.rest = bones; self.parts = [p for p in K.PARTS]; self.memo = {}; self.plan = []
        for p in self.parts:
            if p[0] == 'loft': self.plan.append(None); continue
            pts = p[2] if p[0] == 'band' else p[2][None]
            if p[0] == 'band':                          # denser centre line so it can bend round a joint
                rows = K.spline(np.column_stack([p[2], p[3], p[4]]), 6); pts, w, t = rows[:, :3], np.maximum(rows[:, 3], .003), np.maximum(rows[:, 4], .003)
            else: w = t = None
            use = CARRY[p[1]]; sh = share(pts, use, bones)
            if p[1] in ARM_FROM and p[0] == 'band':
                a, b = ARM_FROM[p[1]]; u = np.linspace(0, 1, len(pts)); u = np.clip((u - a) / (b - a), 0, 1); u = u * u * (3 - 2 * u); k = use.index('upperarm'); rest = [i for i in range(len(use)) if i != k]
                sub = share(pts, [use[i] for i in rest], bones, .35); sh = np.zeros_like(sh); sh[:, rest] = sub * (1 - u)[:, None]; sh[:, k] = u
            self.plan.append((pts, w, t, use, sh))

    def pose(self, M):
        """M: bone name -> 4x4 matrix from rest to pose. Returns parts in pose."""
        out = []
        for p, pl in zip(self.parts, self.plan):
            if pl is None: out.append(p); continue
            pts, w, t, use, sh = pl; Ms = np.array([M[n] for n in use]); q, R = carry(pts, sh, Ms)
            if p[1] in TAUT and p[0] == 'band':         # the tendon runs straight from the belly to the arm
                k = use.index('upperarm'); st = max(1, int(np.argmax(sh[:, k] > 1e-6)) - 1); rest = np.delete(sh, k, 1); rest = rest / np.maximum(rest.sum(1, keepdims=True), 1e-9); rest[-1] = rest[-2] if rest[-1].sum() < .5 else rest[-1]
                tq = carry(pts, rest, np.delete(Ms, k, 0))[0]; ln = np.r_[0, np.cumsum(np.linalg.norm(np.diff(pts[st:], axis=0), axis=1))]; ln /= ln[-1]
                q[st:] = tq[st:] + (q[-1] - tq[-1]) * (ln ** 1.25)[:, None]
            if p[0] == 'ball':
                out.append(('ball', p[1], q[0], p[3], R[0], None, p[6], None)); continue
            nn = R @ p[5]; L0 = np.linalg.norm(np.diff(pts, axis=0), axis=1).sum(); L1 = np.linalg.norm(np.diff(q, axis=0), axis=1).sum()
            g = np.clip((L0 / max(L1, 1e-4)) ** .5, .86, 1.22) if p[1] not in ('hand', 'foot', 'bone', 'neck') else 1
            out.append(('poly', p[1], q, w * g, t * g, nn, p[6], p[7]))
        return out

    def skin(self, P, E):
        """Which bones carry each skin point: the ones that carry the muscles lying under it."""
        names = list(self.rest); W = np.zeros((len(P), len(names))); near = np.full(len(P), 9.); found = []; tight = np.zeros(len(P)); tot = np.zeros(len(P))
        for p, pl in zip(self.parts, self.plan):
            if pl is None:
                sw = share(P * [.25, 1, 1], SPINE + ['neck_01'], self.rest, .2); found.append((np.arange(len(P)), K.dist(p, P), sw, SPINE + ['neck_01'], 0)); continue
            pts, w, t, use, sh = pl
            if p[0] == 'ball': m = np.nonzero(np.linalg.norm(P - pts[0], axis=1) < p[3].max() + .03)[0]; found.append((m, K._ell(P[m] - pts[0], p[3]), np.repeat(sh, len(m), 0), use, 0)); continue
            r = max(w.max(), t.max()) + .03; m = np.nonzero(((P > pts.min(0) - r) & (P < pts.max(0) + r)).all(1))[0]
            if len(m): found.append((m, poly(('poly', p[1], pts, w, t, np.repeat(p[5][None], len(pts), 0), None, p[7]), P[m]), sh[np.linalg.norm(P[m][:, None] - pts[None], axis=2).argmin(1)], use, float(p[1] in TAUT)))
        for m, d_, _, _, _ in found: near[m] = np.minimum(near[m], d_)
        for m, d_, sh, use, tg in found:
            g0 = np.exp(-(d_ - near[m]) / .006); tight[m] += g0 * tg; tot[m] += g0; g = g0[:, None] * sh
            for c, n in enumerate(use): W[m, names.index(n)] += g[:, c]
        W /= W.sum(1, keepdims=True) + 1e-12; deg = np.maximum(np.bincount(E.ravel(), minlength=len(P)), 1); L = .0045      # fixed, so a region on its own gives the same result as the whole body
        fine = P[:, 2] < .06 if len(P) else None; fine = fine | (np.linalg.norm(P - K.J['wrist'], axis=1) > .1) & (P[:, 0] > .5)
        for it in range(int((.022 / L) ** 2)):
            A_ = np.stack([np.bincount(E[:, 0], W[E[:, 1], c], len(P)) + np.bincount(E[:, 1], W[E[:, 0], c], len(P)) for c in range(len(names))], 1) / deg[:, None]
            W = np.where((fine & (it > 2))[:, None], W, .4 * W + .6 * A_)
        tight /= tot + 1e-12
        for it in range(int((.022 / L) ** 2)): tight = .4 * tight + .6 * (np.bincount(E[:, 0], tight[E[:, 1]], len(P)) + np.bincount(E[:, 1], tight[E[:, 0]], len(P))) / deg
        return names, W, tight[:, None]

    def field(self, P, parts, spine_inv):
        """Blend of the posed parts at points P (left side). spine_inv: 3x4 per point, pose -> rest, for the trunk."""
        def blend(O, dd, k): e = np.maximum(k - np.abs(O - dd), 0) / k; return np.minimum(O, dd) - e * e * k * .25
        F = np.full(len(P), .06)
        for name in dict.fromkeys(p[1] for p in parts):
            k_in, k_out = K.K.get(name, (None, None)); G = np.full(len(P), .06) if k_in else F
            for p in parts:
                if p[1] != name: continue
                if p[0] == 'loft':
                    q = np.einsum('ijk,ik->ij', spine_inv[:, :, :3], P) + spine_inv[:, :, 3]; m = (q[:, 2] > .80) & (q[:, 2] < 1.63); d = K.dist(p, q[m])
                else:
                    if p[0] == 'ball': a, b = p[2] - p[3].max() - .05, p[2] + p[3].max() + .05
                    else: r = max(p[3].max(), p[4].max()) + .05; a, b = p[2].min(0) - r, p[2].max(0) + r
                    m = ((P > a) & (P < b)).all(1)
                    if not m.any(): continue
                    d = K._ell((P[m] - p[2]) @ p[4], p[3]) if p[0] == 'ball' else poly(p, P[m])
                G[m] = blend(G[m], d, k_in or p[6])
            if k_in: F = blend(F, G, k_out)
        return F


def poly(p, P):
    _, _, C, w, t, n, _, cap = p; best = np.full(len(P), 9.)
    for i in range(len(C) - 1):
        ab = C[i + 1] - C[i]; L = np.linalg.norm(ab)
        if L < 1e-5: continue
        T = ab / L; s = np.cross(T, n[i]); s /= np.linalg.norm(s) + 1e-9; u = np.cross(s, T); q = P - C[i]; al = q @ T; k = np.clip(al / L, 0, 1); over = np.maximum(np.maximum(-al, al - L), 0)
        ww, tt = w[i] + (w[i + 1] - w[i]) * k, t[i] + (t[i + 1] - t[i]) * k
        best = np.minimum(best, K._ell(np.stack([q @ s, q @ u, over], -1), np.stack([ww, tt, np.minimum(ww, tt) * cap * 1.2], -1)))
    return best


def ease(P0, P, E, at, size, times, strength=.6):
    """Let the skin span a fold instead of falling into it, inside one soft ellipsoid of the rest pose (both sides)."""
    q = P0.copy(); q[:, 0] = np.abs(q[:, 0]); w = np.clip(1.5 - np.linalg.norm((q - at) / size, axis=1), 0, 1); w = (w * w * (3 - 2 * w))[:, None] * strength; full = P.copy(); hit = (w[E, 0] > 0).any(1); use = np.unique(E[hit]); loc = np.full(len(P), -1); loc[use] = np.arange(len(use)); e = loc[E[hit]]
    if not len(use): return full
    P, w, n = P[use].copy(), w[use], len(use); dg = np.maximum(np.bincount(e.ravel(), minlength=n), 1)[:, None]
    for _ in range(times): P += w * (np.stack([np.bincount(e[:, 0], P[e[:, 1], c], n) + np.bincount(e[:, 1], P[e[:, 0], c], n) for c in range(3)], 1) / dg - P)
    full[use] = P; return full


def press(P0, P, rest, M, amount, H=.060):
    """Close the fold of a deeply bent knee: hamstrings and calf lie flat on each other up to the joint,
    with no pocket left between them. Works in the plane halfway between thigh and calf
    (the skin meets about 1 cm on the calf's side of it)."""
    P = P.copy()
    for s, sg in (('l', 1), ('r', -1)):
        f = np.array([sg, 1, 1]); at = lambda b, q: M[s][b][:3, :3] @ (q * f) + M[s][b][:3, 3]; h, k, n = at('thigh', rest['thigh'][0]), at('calf', rest['calf'][0]), at('calf', rest['calf'][1]); u, v = K.unit(h - k), K.unit(n - k); b, c = K.unit(u + v), K.unit(u - v)
        m = np.nonzero((P0[:, 0] * sg > 0) & (P0[:, 2] > .20) & (P0[:, 2] < .85))[0]; q = P[m] - k; l = q @ b; t = np.minimum(np.clip((l - .015) / .045, 0, 1), np.clip((.150 - l) / .050, 0, 1)); t = t * t * (3 - 2 * t) * np.clip((P0[m, 1] + .018) / .024, 0, 1); y = q @ c + .012 * np.clip(l / .08, 0, 1); a = np.minimum(np.abs(y) / H, 1)
        up = P0[m, 2] > rest['calf'][0][2]; to = np.sign(y) * np.where(a < 1, a ** 3 * (3 - 2 * a) * H, np.abs(y)); to = np.where(up, np.maximum(to, 4e-4), np.minimum(to, -4e-4))      # thigh and calf never pass through each other
        P[m] += ((to - y) * t * amount)[:, None] * c
    return P


def taut(P0, P, E, times=110):
    """Cloth between the legs is stretched, not poured: relax the gusset of the shorts so it spans
    the hollows instead of folding into them. P0 = rest, P = posed, E = edges."""
    w = np.clip(1.5 - np.sqrt((P0[:, 0] / .085) ** 2 + ((P0[:, 1] - .005) / .16) ** 2 + ((P0[:, 2] - .865) / .085) ** 2), 0, 1); w = (w * w * (3 - 2 * w))[:, None]
    ix = np.nonzero(w[:, 0])[0]; loc = np.full(len(P), -1); hit = (w[E, 0] > 0).any(1); use = np.unique(E[hit]); loc[use] = np.arange(len(use)); e = loc[E[hit]]; q = P[use].copy(); m = w[use] * .6; dg = np.maximum(np.bincount(e.ravel(), minlength=len(use)), 1)[:, None]
    for _ in range(times): q += m * (np.stack([np.bincount(e[:, 0], q[e[:, 1], c], len(use)) + np.bincount(e[:, 1], q[e[:, 0], c], len(use)) for c in range(3)], 1) / dg - q)
    out = P.copy(); out[use] = q; return out


def mend(P0, P, E, rounds=5):
    """Find skin that has crumpled (a point stands off its neighbours far more than it did at rest)
    in the folds of a pose, and smooth only there."""
    n = len(P); dg = np.maximum(np.bincount(E.ravel(), minlength=n), 1).astype(float); a, b = E[:, 0], E[:, 1]; avg = lambda x: (np.bincount(a, x[b], n) + np.bincount(b, x[a], n)) / dg
    rx = lambda X: np.stack([avg(X[:, c]) for c in range(3)], 1); L = (np.bincount(a, np.linalg.norm(P0[a] - P0[b], axis=1), n) + np.bincount(b, np.linalg.norm(P0[a] - P0[b], axis=1), n)) / dg; L = np.where(L > 0, L, 1.)      # a point cut off from its neighbours at the edge of a region
    r0 = np.linalg.norm(rx(P0) - P0, axis=1) / L; P = P.copy(); seen = 0
    for _ in range(rounds):
        m = np.clip((np.linalg.norm(rx(P) - P, axis=1) / L - r0 * 1.4 - .10) / .12, 0, 1); seen = max(seen, int((m > .5).sum()))
        for _ in range(4): m = np.maximum(m, np.minimum(1, avg(m) * 1.35))
        m = m[:, None] * .6
        for _ in range(6): P += m * (rx(P) - P)
    return P, seen, int((np.linalg.norm(rx(P) - P, axis=1) / L - r0 * 1.4 > .16).sum())


def settle(fx, P0, prev, M, E, steps=4):
    """Rest vertices P0, the stage before, edges E -> vertices lying on the re-posed muscles.
    prev = (vertices, bone matrices) of the stage before."""
    out = prev[0].copy(); before = prev[1]; I = {n: np.eye(4) for n in M['l']}; n = len(P0); deg = np.maximum(np.bincount(E.ravel(), minlength=n), 1).astype(float)
    for s, sg in (('l', 1), ('r', -1)):
        m = P0[:, 0] * sg >= -1e-9; f = np.array([sg, 1, 1]); r0 = P0[m] * f
        flip = np.diag([sg, 1, 1, 1]); Ms = {k: flip @ v @ flip for k, v in M[s].items()}
        sw = share(r0 * [.25, 1, 1], SPINE + ['neck_01'], fx.rest, .2); base = np.repeat(np.eye(4)[None, :3], len(r0), 0)
        key = (sg, len(P0)); phi0 = fx.memo[key] = fx.memo[key] if key in fx.memo else fx.field(r0, fx.pose(I), base); parts = fx.pose(Ms)
        key = ('skin',) + key
        inv = np.linalg.inv(np.einsum('ij,jkl->ikl', sw, np.array([Ms[k] for k in SPINE + ['neck_01']])))[:, :3]
        ix = np.nonzero(m)[0]; loc = np.full(n, -1); loc[ix] = np.arange(len(ix)); e = loc[E]; e = e[(e >= 0).all(1)]; dg = np.maximum(np.bincount(e.ravel(), minlength=len(ix)), 1).astype(float)
        if key not in fx.memo: fx.memo[key] = fx.skin(r0, e)
        nm_, W, tg = fx.memo[key]
        go = lambda Q: carry(r0, W, Q)[0] * (1 - tg) + np.einsum('ij,jkl,il->ik', W, Q, np.concatenate([r0, np.ones((len(r0), 1))], 1))[:, :3] * tg
        now = go(np.array([Ms[k] for k in nm_])); old = go(np.array([flip @ before[s][k] @ flip for k in nm_]))
        p = out[m] * f + now - old; lb = p.copy()
        relax = lambda x: np.stack([(np.bincount(e[:, 0], x[e[:, 1], c], len(ix)) + np.bincount(e[:, 1], x[e[:, 0], c], len(ix))) / dg for c in range(3)], 1)
        ed = np.linalg.norm(r0[e[:, 0]] - r0[e[:, 1]], axis=1)
        for it in range(steps):
            if it == 0:
                v = fx.field(p, parts, inv) - phi0; act = np.abs(v) > 2e-4
                for _ in range(4): act[e[:, 0]] |= act[e[:, 1]]; act[e[:, 1]] |= act[e[:, 0]]
                ai = np.nonzero(act)[0]
            else: v = np.zeros(len(ix)); v[ai] = fx.field(p[ai], parts, inv[ai]) - phi0[ai]
            g = np.zeros((len(ix), 3)); g[ai] = np.stack([(fx.field(p[ai] + np.eye(3)[c] * .0015, parts, inv[ai]) - v[ai] - phi0[ai]) / .0015 for c in range(3)], 1)
            gl = np.maximum((g * g).sum(1), .09); mv = -np.clip(v, -.012, .012)[:, None] * g / gl[:, None]
            p = p + mv
            if it < steps - 1:                          # spread the correction so the skin slides instead of folding
                delta = p - lb
                for _ in range(max(2, 10 - 3 * it)): delta = .4 * delta + .6 * relax(delta)
                k = max(0, 1 - it / (steps - 1)) * .7; p = p * (1 - k) + (lb + delta) * k
                st = np.linalg.norm(p[e[:, 0]] - p[e[:, 1]], axis=1) / ed; bad = np.zeros(len(ix)); np.maximum.at(bad, e[:, 0], np.abs(np.log(st + 1e-3))); np.maximum.at(bad, e[:, 1], np.abs(np.log(st + 1e-3)))
                b = np.clip((bad - .5) * 1.5, 0, .7)[:, None]
                for _ in range(6): p = p * (1 - b) + relax(p) * b
        out[m] = p * f
    c = np.abs(P0[:, 0]) < 1e-6; av = np.stack([(np.bincount(E[:, 0], out[E[:, 1], a], n) + np.bincount(E[:, 1], out[E[:, 0], a], n)) / deg for a in range(3)], 1); nm = np.abs(P0[:, 0]) < .012
    out[nm] = .5 * out[nm] + .5 * av[nm]
    return out
