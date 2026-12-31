"""Work out the skin of one exercise, region by region, and redo only what changed.

python3 cook.py <figure.blend> <exercise module> <cache folder> [--redo knee,foot] [--jobs 4]
       [--only knee]   draft: work out just these regions and keep the rest as it was, even if out of date
writes <cache folder>/<exercise>.npz (body, shorts, bar, frames) for film.py and export_app.py."""
import sys, os, subprocess, time
HERE = os.path.dirname(os.path.abspath(__file__)); BLENDER = '/Applications/Blender.app/Contents/MacOS/Blender'


def drive(a):
    blend, ex, out = a[:3]; opt = lambda k, v: a[a.index(k) + 1] if k in a else v; os.makedirs(out, exist_ok=True); t = time.time()
    def go(*x): return subprocess.Popen([BLENDER, '-b', blend, '--python-exit-code', '1', '-P', __file__, '--', ex, out, *x], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    def end(p):
        o = p.communicate()[0]
        if p.returncode: sys.exit(o[-3000:])
        return [l[5:] for l in o.splitlines() if l.startswith('COOK')]
    only = opt('--only', ''); todo = only.split(',') if only else [n for n in end(go('plan', opt('--redo', '-')))[-1].split() if n != 'join']; print('to do:', ' '.join(todo) or 'nothing', flush=True); run = []; jobs = int(opt('--jobs', 4))
    while todo or run:
        while todo and len(run) < jobs: run.append(go('region', todo.pop(0)))
        for p in run[:]:
            if p.poll() is not None: run.remove(p); print(*end(p), sep='\n', flush=True)
        time.sleep(.2)
    print(*end(go('join', 'draft' if only else '-')), sep='\n'); print('total %.0f s' % (time.time() - t))


def inside(a):
    import bpy, importlib, numpy as np, json
    sys.path.insert(0, HERE); sys.dont_write_bytecode = True; import regions as G, flex
    X = importlib.import_module(a[0]); out, what = a[1], a[2]; mesh = {}
    for ob in ('Figure', 'Shorts'):
        me = bpy.data.objects[ob].data; v = np.empty(len(me.vertices) * 3); me.vertices.foreach_get('co', v); e = np.empty(len(me.edges) * 2, int); me.edges.foreach_get('vertices', e); mesh[ob] = v.reshape(-1, 3), e.reshape(-1, 2)
    fx = flex.Flex(X.rest); F = {i: X.frame(i) for w in X.KEYS for i in w}; order = sorted(F); file = lambda n: os.path.join(out, f'{a[0]}-{n}.npz')
    def cut(n):
        P, E = mesh['Shorts' if n == 'shorts' else 'Figure']; ix, w = G.pick(n, P); loc = np.full(len(P), -1); loc[ix] = np.arange(len(ix)); e = loc[E]; return P[ix], e[(e >= 0).all(1)], ix, w
    def key(n): P, e, _, _ = cut(n); return G.stamp(n, P, fx, [(i, F[i][0]) for i in order])
    def load(n, part='skin'):
        """The cached points in this mesh's order; None if out of date. part 'raw' = before the repairs."""
        if not os.path.exists(file(n)): return None
        z = np.load(file(n)); k = key(n); ok = what == 'join' and a[3] == 'draft' or str(z['key']) == k[0] and (part == 'raw' or str(z['repair']) == k[1]); r = G.match(z['rest'], cut(n)[0]) if ok else None; return None if r is None else z[part][:, r]
    if what == 'plan':
        redo = a[3].split(','); todo = [n for n in G.NAMES if n in redo or 'all' in redo or load(n) is None]; done = os.path.join(out, a[0] + '.npz')
        def joined():                              # put together from these very regions, for this very body (same points, same order)
            if not os.path.exists(done) or any(os.path.getmtime(file(n)) > os.path.getmtime(done) for n in G.NAMES): return False
            z = np.load(done); return 'rest' in z and not z['draft'] and np.array_equal(z['rest'], np.concatenate([mesh[o][0] for o in ('Figure', 'Shorts')]))
        print('COOK', *todo, *([] if todo or joined() else ['join'])); return
    if what == 'region':
        t = time.time(); n = a[3]; P, e, ix, w = cut(n); worst = 0; I = {b: np.eye(4) for b in X.rest}; raw = load(n, 'raw'); k_ = key(n); old = raw is not None
        if old: raw = dict(zip(order, raw.astype(float)))
        else:
            raw = {}
            for walk in X.KEYS:
                last, now = X.both(I), P.copy(); M0 = F[walk[0]][0]
                for k in range(1, 7): M = X.both(X.between(M0, k / 6)); now = flex.settle(fx, P, (now, last), M, e, 3); last = M
                for i in walk: M = X.both(F[i][0]); now = flex.settle(fx, P, (now, last), M, e, 4); last = M; raw[i] = now
        res = []
        for i in order: q, was, left = G.finish(n, P, raw[i], e, X.both(F[i][0]), X.rest); worst = max(worst, left); res.append(q)
        np.savez(file(n), key=k_[0], repair=k_[1], rest=P, raw=np.array([raw[i] for i in order], np.float32), skin=np.array(res, np.float32)); print('COOK', f'{n:9s}{len(P):7d} points {time.time() - t:5.0f} s{" (repairs only)" if old else ""}, crumpled left {worst}'); return
    body, shorts = mesh['Figure'][0], load('shorts'); T, W = np.zeros((len(order), len(body), 3)), np.zeros(len(body)); gap = {}
    for n in G.NAMES[:-1]:
        ix, w = cut(n)[2:]; s = load(n); both = (W[ix] > .2) & (w > .2); gap[n] = np.linalg.norm(T[:, ix[both]] / W[ix[both]][None, :, None] - s[:, both], axis=2).max() * 1000 if both.any() else 0; T[:, ix] += s * w[None, :, None]; W[ix] += w
    if np.isnan(T).any() or np.isnan(shorts).any(): sys.exit('COOK stopped: points without a position')
    np.savez(os.path.join(out, a[0] + '.npz'), body=(T / W[None, :, None]).astype(np.float32), shorts=shorts, bar=np.array([F[i][1] for i in order]), frames=np.array(order),
             rest=np.concatenate([body, mesh['Shorts'][0]]), draft=a[3] == 'draft')
    print('COOK joined; largest difference where regions meet (mm):', json.dumps({k: round(float(v), 1) for k, v in gap.items()}))


if '--' in sys.argv: inside(sys.argv[sys.argv.index('--') + 1:])
elif __name__ == '__main__': drive(sys.argv[1:])
