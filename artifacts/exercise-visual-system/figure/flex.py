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
             knee=['thigh', 'calf'], shin=['calf'], calves=['thigh', 'calf', 'foot'], shin_front=['calf', 'foot'], foot=['foot', 'ball'], arm=['upperarm'], biceps=['clavicle', 'upperarm', 'lowerarm'],
             triceps=['clavicle', 'upperarm', 'lowerarm'], brachialis=['upperarm', 'lowerarm'], elbow=['upperarm', 'lowerarm'], forearm_core=['lowerarm'], forearms=['upperarm', 'lowerarm', 'hand'],
             hand=['hand'] + [f'{n}_0{i}' for n in ('thumb', 'index', 'middle', 'ring', 'pinky') for i in (1, 2, 3)])
SIZE = dict(pelvis=.115, spine_01=.115, spine_02=.115, spine_03=.115, neck_01=.06, head=.085, clavicle=.06, upperarm=.05, lowerarm=.045, thigh=.08, calf=.05, foot=.03, ball=.02, hand=.03)


def share(pts, bones, rest, sharp=.16):
    """How much each bone carries each point (rows sum to 1)."""
    D = []
    for n in bones:
        a, b = rest[n]; ab = b - a; t = np.clip((pts - a) @ ab / (ab @ ab), 0, 1); D.append(np.linalg.norm(pts - a - t[:, None] * ab, axis=1) / SIZE.get(n, .009))
    D = np.array(D).T; w = np.exp(-(D - D.min(1, keepdims=True)) / sharp); return w / w.sum(1, keepdims=True)


def carry(pts, w, Ms):
    q = np.concatenate([pts, np.ones((len(pts), 1))], 1); return np.einsum('ij,jkl,il->ik', w, Ms, q)[:, :3]


class Flex:
    def __init__(self, bones):
        """bones: name -> (head, tail) at rest, left side names without _l."""
        K.build(); self.rest = bones; self.parts = [p for p in K.PARTS]; self.plan = []
        for p in self.parts:
            if p[0] == 'loft': self.plan.append(None); continue
            pts = p[2] if p[0] == 'band' else p[2][None]
            if p[0] == 'band':                          # denser centre line so it can bend round a joint
                rows = K.spline(np.column_stack([p[2], p[3], p[4]]), 6); pts, w, t = rows[:, :3], np.maximum(rows[:, 3], .003), np.maximum(rows[:, 4], .003)
            else: w = t = None
            use = CARRY[p[1]]; self.plan.append((pts, w, t, use, share(pts, use, bones)))

    def pose(self, M):
        """M: bone name -> 4x4 matrix from rest to pose. Returns parts in pose."""
        out = []
        for p, pl in zip(self.parts, self.plan):
            if pl is None: out.append(p); continue
            pts, w, t, use, sh = pl; Ms = np.array([M[n] for n in use]); q = carry(pts, sh, Ms)
            R = np.einsum('ij,jkl->ikl', sh, Ms[:, :3, :3])
            if p[0] == 'ball':
                u, _, v = np.linalg.svd(R[0]); out.append(('ball', p[1], q[0], p[3], u @ v, None, p[6], None)); continue
            nn = R @ p[5]; L0 = np.linalg.norm(np.diff(pts, axis=0), axis=1).sum(); L1 = np.linalg.norm(np.diff(q, axis=0), axis=1).sum()
            g = np.clip((L0 / max(L1, 1e-4)) ** .5, .86, 1.22) if p[1] not in ('hand', 'foot', 'bone', 'neck') else 1
            out.append(('poly', p[1], q, w * g, t * g, nn, p[6], p[7]))
        return out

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


def settle(fx, P0, PL, M, E, steps=4):
    """Rest vertices P0, their skinned position PL, edges E -> vertices lying on the re-posed muscles."""
    out = PL.copy(); I = {n: np.eye(4) for n in M['l']}; n = len(P0); deg = np.maximum(np.bincount(E.ravel(), minlength=n), 1).astype(float)
    for s, sg in (('l', 1), ('r', -1)):
        m = P0[:, 0] * sg >= -1e-9; f = np.array([sg, 1, 1]); r0 = P0[m] * f
        flip = np.diag([sg, 1, 1, 1]); Ms = {k: flip @ v @ flip for k, v in M[s].items()}
        sw = share(r0 * [.25, 1, 1], SPINE + ['neck_01'], fx.rest, .2); base = np.repeat(np.eye(4)[None, :3], len(r0), 0)
        phi0 = fx.field(r0, fx.pose(I), base); parts = fx.pose(Ms)
        inv = np.linalg.inv(np.einsum('ij,jkl->ikl', sw, np.array([Ms[k] for k in SPINE + ['neck_01']])))[:, :3]
        ix = np.nonzero(m)[0]; loc = np.full(n, -1); loc[ix] = np.arange(len(ix)); e = loc[E]; e = e[(e >= 0).all(1)]; dg = np.maximum(np.bincount(e.ravel(), minlength=len(ix)), 1).astype(float)
        p = out[m] * f; lb = p.copy()
        relax = lambda x: np.stack([(np.bincount(e[:, 0], x[e[:, 1], c], len(ix)) + np.bincount(e[:, 1], x[e[:, 0], c], len(ix))) / dg for c in range(3)], 1)
        ed = np.linalg.norm(r0[e[:, 0]] - r0[e[:, 1]], axis=1)
        for it in range(steps):
            v = fx.field(p, parts, inv) - phi0; g = np.stack([fx.field(p + np.eye(3)[c] * .0015, parts, inv) for c in range(3)], 1); g = (g - (v + phi0)[:, None]) / .0015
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
