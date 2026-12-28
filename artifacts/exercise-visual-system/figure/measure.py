"""Girths and lengths of the figure against a trained man of the same height."""
import os, sys; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.dont_write_bytecode = True
import numpy as np, math, sculpt as s
org, h, F = s.field(.005); F = s.smooth(F)
ax = [org[i] + np.arange(F.shape[i]) * h for i in range(3)]
def girth(c, n, R):
    n = s.unit(n); u = s.unit(np.cross(n, (0, 1, 0) if abs(n[1]) < .9 else (1, 0, 0))); v = np.cross(n, u); pts = []
    for a in np.linspace(0, 2 * math.pi, 120, endpoint=False):
        dr = u * math.cos(a) + v * math.sin(a); r = np.arange(.002, R, .001); q = (c + r[:, None] * dr - org) / h
        i = np.clip(q.astype(int), 0, np.array(F.shape) - 2); w = q - i; val = 0
        for dx in (0, 1):
            for dy in (0, 1):
                for dz in (0, 1):
                    val = val + F[i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz] * np.abs(1 - dx - w[:, 0]) * np.abs(1 - dy - w[:, 1]) * np.abs(1 - dz - w[:, 2])
        k = np.argmax(val > 0); e = r[k] if val[k] > 0 else R; pts.append((e * math.cos(a), e * math.sin(a)))
    h_ = []
    for S in (sorted(pts), sorted(pts)[::-1]):
        k = []
        for p in S:
            while len(k) > 1 and (k[-1][0] - k[-2][0]) * (p[1] - k[-2][1]) - (k[-1][1] - k[-2][1]) * (p[0] - k[-2][0]) <= 0: k.pop()
            k.append(p)
        h_ += k[:-1]
    return round(100 * sum(math.dist(h_[i], h_[i - 1]) for i in range(len(h_))), 1)
J = s.J; along = lambda a, b, t: J[a] + (J[b] - J[a]) * t; ez = (0, 0, 1)
rows = [('neck', girth(np.array([0, .018, 1.545]), (0, -.15, 1), .1), '39-41'), ('chest', girth(np.array([0, 0, 1.335]), ez, .175), '104-110'), ('waist', girth(np.array([0, 0, 1.10]), ez, .3), '80-84'),
        ('hips', girth(np.array([0, .01, .94]), ez, .3), '97-101'), ('thigh', max(girth(along('hip', 'knee', t), J['knee'] - J['hip'], .13) for t in (.3, .4, .5)), '58-62'), ('knee', girth(J['knee'], ez, .12), '37-39'),
        ('calf', max(girth(along('knee', 'ankle', t), ez, .1) for t in (.2, .3, .35)), '38-41'), ('ankle', min(girth(along('knee', 'ankle', t), ez, .1) for t in (.85, .9, .95)), '22-24'),
        ('arm', max(girth(along('shoulder', 'elbow', t), s.d, .1) for t in (.5, .6, .7)), '36-39'), ('forearm', max(girth(along('elbow', 'wrist', t), s.d2, .1) for t in (.15, .25, .35)), '29-32'), ('wrist', girth(along('elbow', 'wrist', .97), s.d2, .08), '17-18')]
for r in rows: print('%-8s %6.1f cm   target %s' % r)
x = np.nonzero((F[:, :, int((1.41 - org[2]) / h)] < 0).any(1))[0]; print('shoulder width', round((x[-1] - x[0]) * h, 3), 'target .48-.52')
