"""Technique check: measures every exercise from its solved bones at 0, 25, 50, 75 and 100 % of the way and compares with limits
taken from the written technique sources. Run: Blender -b <figure.blend> -P technique.py -- [module ...]. Exit code 1 on a miss.
Angles in degrees, distances in millimetres. Looking at pictures of the start and the end is not enough: a path can be wrong only in between."""
import sys, os, importlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.dont_write_bytecode = True
import numpy as np
A = np.array; U = lambda v: v / np.linalg.norm(v); deg = lambda a, b: float(np.degrees(np.arccos(np.clip(U(a) @ U(b), -1, 1)))); UP = A([0, 0, 1.])


def measure(X, J, pt, i):
    M, c, _ = X.frame(i)[:3]; g = lambda b, k: pt(M[b], J[k]); s, e, w = g('clavicle', 'shoulder'), g('upperarm', 'elbow'), g('lowerarm', 'wrist'); h, k, a = g('pelvis', 'hip'), g('thigh', 'knee'), g('calf', 'ankle')
    f, q = w - e, c - e; T = M['spine_03'][:3, :3] @ UP
    return dict(forearm_in=float(np.degrees(np.arctan2(-f[0], abs(f[2])))),      # seen from the front: + = the hand lies inside the elbow
                forearm_fwd=float(np.degrees(np.arctan2(-f[1], abs(f[2])))),     # seen from the side: + = the hand lies in front of the elbow
                arm_lean=float(np.degrees(np.arctan2((e - s)[1], abs((e - s)[2])))),      # seen from the side: + = the elbow lies behind the shoulder (lying: towards the head)
                ahead=float(np.degrees(np.arctan2(s[1] - w[1], abs(w[0] - s[0])))),      # seen from above: how far the hand lies in front of straight out
                elbow=180 - deg(e - s, f), arm=deg(e - s, -UP), arm_trunk=deg(e - s, -T), trunk=deg(T, UP), trunk_floor=90 - deg(T, UP),
                knee=180 - deg(k - h, a - k), hip=180 - deg(k - h, -T), load_mid=float((X.FOOT - c[1]) * 1000) if np.ndim(getattr(X, 'FOOT', A([0]))) == 0 else 0., hand_x=float(c[0] * 1000), hand_z=float(c[2] * 1000), hip_z=float(h[2] * 1000), hip_y=float(h[1] * 1000))


# module: {measure: [(lowest, highest) at 0, 25, 50, 75, 100 %]} ; None = not judged
LIMITS = {
    'press': dict(forearm_in=[(-10, 5), (-10, 5), (-8, 6), (-5, 12), (0, 16)], forearm_fwd=[(-10, 15)] * 5, elbow=[(55, 105), None, None, None, (150, 178)], arm=[(45, 80), None, None, None, (155, 176)]),
    'curl': dict(arm=[(0, 20)] * 5, elbow=[(150, 178), None, None, None, (35, 70)], trunk=[(0, 6)] * 5),
    'hammer': dict(arm=[(0, 20)] * 5, elbow=[(150, 178), None, None, None, (35, 75)], trunk=[(0, 6)] * 5),
    'lateral': dict(ahead=[None, None, None, (5, 26), (5, 26)], elbow=[(145, 178)] * 5, arm=[(0, 22), None, None, None, (75, 95)], trunk=[(0, 12)] * 5),
    'deadlift': dict(knee=[(155, 180)] * 5, elbow=[(165, 180)] * 5, trunk=[(0, 6), None, None, None, (60, 90)]),
    'row': dict(trunk=[(45, 75)] * 5, forearm_in=[(-15, 15)] * 5, forearm_fwd=[(-20, 20)] * 5, elbow=[(150, 180), None, None, None, (70, 110)]),
    'bench': dict(forearm_in=[None, (-12, 14), (-12, 12), (-12, 14), None], forearm_fwd=[(-14, 14)] * 5, elbow=[None, None, None, None, None]),
    'dbbench': dict(forearm_in=[(-5, 15), (-8, 14), (-10, 12), (-10, 10), (-10, 8)], forearm_fwd=[(-14, 14)] * 5, elbow=[(150, 178), None, None, None, (65, 105)], arm_trunk=[None, None, None, None, (45, 65)]),
    'bardeadlift': dict(elbow=[(168, 180)] * 5, trunk=[(50, 78), None, None, None, (0, 5)], knee=[(80, 135), None, None, (150, 180), (168, 180)], arm=[(0, 25)] * 5),
    'rdl': dict(elbow=[(168, 180)] * 5, trunk=[(0, 5), None, None, None, (60, 80)], knee=[(168, 180), None, None, None, (145, 168)], arm=[(0, 25)] * 5),
    'barrow': dict(elbow=[(160, 180), None, None, None, (55, 110)], trunk=[(45, 65)] * 5, knee=[(140, 165)] * 5, forearm_fwd=[(-10, 28)] * 5),
    'ohp': dict(elbow=[(30, 75), None, None, None, (165, 180)], trunk=[(-10, 10)] * 5, knee=[(168, 180)] * 5, forearm_in=[(-16, 28)] * 5, forearm_fwd=[(-24, 24)] * 5),
    'pullup': dict(elbow=[(165, 180), None, None, None, (30, 75)], trunk=[(0, 5), None, None, None, (5, 20)], forearm_in=[None, None, None, None, (-20, 25)]),
    'seatohp': dict(forearm_in=[(-20, 18)] * 5, forearm_fwd=[(-18, 20)] * 5),
    'dbohp': dict(forearm_in=[(-10, 15)] * 5, forearm_fwd=[(-10, 15)] * 5),
    'arnold': dict(forearm_in=[(-10, 15)] * 5, forearm_fwd=[(-10, 15)] * 5),
    'incline': dict(forearm_in=[(-10, 15)] * 5, forearm_fwd=[(-14, 14)] * 5),
    'inclbar': dict(forearm_in=[None, (-12, 18), (-12, 18), (-12, 18), None], forearm_fwd=[(-14, 14)] * 5),
    'smithbench': dict(forearm_in=[(-28, 14)] * 5, forearm_fwd=[(-14, 14)] * 5),
    'closegrip': dict(forearm_in=[(-12, 25)] * 5, forearm_fwd=[(-18, 18)] * 5),
    'shouldermach': dict(forearm_in=[(-12, 22)] * 5, forearm_fwd=[(-14, 14)] * 5),
    'pulldown': dict(forearm_in=[(-20, 24)] * 5, forearm_fwd=[(-14, 32)] * 5),
    'skull': dict(arm_lean=[(0, 12)] * 5, elbow=[(168, 180), None, None, None, (50, 75)]),
    'chestpress': dict(arm_lean=[(18, 36), None, None, None, None], elbow=[None, None, None, None, (150, 175)]),
    'pushup': dict(forearm_fwd=[(-18, 18)] * 5, arm_trunk=[None, None, (40, 60), (40, 60), (35, 60)]),
    'legcurl': dict(knee=[(165, 180), None, None, None, (55, 70)]),
    'squat': {}, 'pullapart': {},
}
APP = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../apps/ios/ASCND/Resources/ExerciseDemos')); JERK = 3.      # m/s2: a bar that slips 3 cm in one frame gives 29, a clean rep under 2


def packs():
    """Every exercise as the app plays it: header, skin (shapes, weights) and joints, read from its file."""
    import glob, json, struct, subprocess, tempfile
    for p in sorted(glob.glob(os.path.join(APP, '*_figure.bin'))):
        with tempfile.NamedTemporaryFile() as t: subprocess.run(['compression_tool', '-decode', '-a', 'lzfse', '-i', p, '-o', t.name], check=True); r = open(t.name, 'rb').read()
        n = struct.unpack('<I', r[4:8])[0]; yield json.loads(r[8:8 + n]), r, 8 + n


# Standing exercises whose weight must stay over the feet: exercise: (mass in the hands or on the back, kg; how far in front of the ankle the common centre may lie, mm).
# Middle of the foot 55, ball 139, toes 204. Left out: cables and the band, which pull the body. A front raise ends on the toes, as it does in the gym: the trunk stays still on purpose.
OVER_FEET = dict(dict.fromkeys(('back_squat', 'barbell_deadlift', 'sumo_deadlift', 'romanian_deadlift', 'good_morning', 'bent_over_barbell_row', 'barbell_shrug', 'standing_military_press', 'upright_barbell_row'), (60, (0, 130))),
    **dict.fromkeys(('barbell_curl', 'reverse_barbell_curl'), (60, (0, 160))), **dict.fromkeys(('dumbbell_curl', 'hammer_curl', 'dumbbell_shrug', 'dumbbell_squat', 'standing_dumbbell_press', 'side_lateral_raise', 'stiff_leg_dumbbell_deadlift', 'bent_over_two_dumbbell_row'), (24, (-10, 130))),
    goblet_squat=(12, (-10, 130)), reverse_flyes=(24, (0, 150)), standing_dumbbell_calf_raise=(24, (75, 190)), standing_barbell_calf_raise=(60, (55, 190)))
UPRIGHT = {'barbell_deadlift': 45, 'sumo_deadlift': 45, 'back_squat': 10, 'smith_machine_squat': 2, 'pullups': 3, 'chin_up': 3}      # how much the bar may wander, mm: forwards and back; a fixed bar not at all


def whole():
    """Whole-rep checks nobody can see in five stills: weight over the feet, a bar that goes straight up, hands that stay on a fixed bar. (exercise, what, value) for every miss."""
    import json, struct, subprocess, tempfile; bad = []
    with tempfile.NamedTemporaryFile() as t: subprocess.run(['compression_tool', '-decode', '-a', 'lzfse', '-i', os.path.join(APP, 'figure_mesh.bin'), '-o', t.name], check=True); r = open(t.name, 'rb').read()
    n = struct.unpack('<I', r[4:8])[0]; h = json.loads(r[8:8 + n]); T = np.frombuffer(r, np.uint16, h['body_indices'], 8 + n + h['triangles'][0]).reshape(-1, 3).astype(int)
    for h, r, at in packs():
        ex = h['exercise']; J = np.frombuffer(r, np.float32, h['joint_track'][1], at + h['joint_track'][0]).reshape(h['frames'], -1, 3).astype(float); j = {k: J[:, i] * 1000 for i, k in enumerate(h['joints'])}; bar = j['bar']; fixed = ex in ('pullups', 'chin_up')
        if ex in UPRIGHT and (v := np.ptp(bar[:, 1:] if fixed else bar[:, 2:], 0).max()) > UPRIGHT[ex]: bad.append((ex, 'bar wanders, mm', round(v)))
        if ex not in OVER_FEET: continue
        kg, (lo, hi) = OVER_FEET[ex]; K, n = h['shapes'], h['vertices']; P = np.frombuffer(r, np.int16, h['positions'][1], at + h['positions'][0]).reshape(K, n, 3) * np.array(h['position_scale'], np.float32)[:, None, None]; W = np.frombuffer(r, np.float32, h['weights'][1], at + h['weights'][0]).reshape(-1, K)
        for i in range(0, h['frames'], 6):
            v = np.tensordot(W[i], P, 1); a, b, c = (v[T[:, k]] for k in range(3)); w = np.einsum('ij,ij->i', a, np.cross(b, c)); z = ((a + b + c)[:, 2] * w).sum() / 4 / w.sum() * 1000; z = (80 * z + kg * bar[i, 2]) / (80 + kg)
            if not lo <= z <= hi: bad.append((ex, f'weight not over the feet at frame {i}, mm', round(float(z)))); break
    return bad


def jerks():
    """Exercises whose app file has a joint or bar that changes speed all at once: (value, exercise, joint, frame)."""
    out = []
    for h, r, o in packs():
        at, size = h['joint_track']; P = np.frombuffer(r, np.float32, size, o + at).reshape(h['frames'], -1, 3).astype(float)
        a = (np.roll(P, -1, 0) - 2 * P + np.roll(P, 1, 0)) * h['fps'] ** 2; d = np.linalg.norm(a - (np.roll(a, 1, 0) + np.roll(a, -1, 0)) / 2, axis=2); i, j = np.unravel_index(d.argmax(), d.shape); out.append((d.max(), h['exercise'], h['joints'][j], int(i)))
    return sorted(out, reverse=True)


if __name__ == '__main__':
    a = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []; bad = 0
    from squat import J, pt
    for m in a or LIMITS:
        X = importlib.import_module(m); keys = sorted({i for w in X.KEYS for i in w}); lo, hi = keys[0], keys[-1]; R = [measure(X, J, pt, round(lo + (hi - lo) * t / 4)) for t in range(5)]; print('TECH', m)
        for k in R[0]:
            L = LIMITS.get(m, {}).get(k, [None] * 5); miss = [l is not None and not l[0] <= r[k] <= l[1] for l, r in zip(L, R)]; bad += sum(miss); print('TECH   %-12s' % k, ' '.join('%7.0f%s' % (r[k], '!' if x else ' ') for r, x in zip(R, miss)))
    if not a:
        Q = jerks(); print('TECH jerks', len(Q), 'files, worst', ', '.join('%s %.1f (%s, frame %d)' % (q[1], q[0], *q[2:]) for q in Q[:3])); bad += sum(q[0] > JERK for q in Q)
        for q in (B := whole()): print('TECH   whole rep', *q)
        bad += len(B)
    print('TECH misses', bad); sys.stdout.flush(); os._exit(1 if bad else 0)
