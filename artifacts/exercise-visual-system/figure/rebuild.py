"""Bring every figure exercise up to date, redoing only the parts that changed.

python3 rebuild.py                    all exercises
python3 rebuild.py push_up            just these
python3 rebuild.py --check            say what is out of date, change nothing

Layers, each kept apart: body (figure.blend) > skin (12 regions per exercise) > app file (<id>_figure.bin).
Equipment, room, light, muscle colours and texts are not baked into any of them.
The work folder must survive a restart, so it is not in /tmp: $ASCND_FIGURE_WORK or ~/.cache/ascnd-figure."""
import sys, os, re, json, hashlib, subprocess, time
from concurrent.futures import ThreadPoolExecutor
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.dont_write_bytecode = True
from cook import BLENDER
EXERCISES = {'back_squat': 'squat', 'bench_press': 'bench', 'push_up': 'pushup', 'band_pull_apart': 'pullapart',
             'dumbbell_curl': 'curl', 'hammer_curl': 'hammer', 'side_lateral_raise': 'lateral', 'stiff_leg_dumbbell_deadlift': 'deadlift', 'bent_over_two_dumbbell_row': 'row', 'dumbbell_shoulder_press': 'press',
             'dumbbell_bench_press': 'dbbench', 'barbell_deadlift': 'bardeadlift', 'romanian_deadlift': 'rdl', 'bent_over_barbell_row': 'barrow', 'standing_military_press': 'ohp', 'pullups': 'pullup', 'barbell_curl': 'bbcurl', 'lying_triceps_press': 'skull', 'barbell_shrug': 'shrug', 'dumbbell_flyes': 'fly', 'incline_dumbbell_press': 'incline', 'close_grip_barbell_bench_press': 'closegrip',
             'dumbbell_shrug': 'dbshrug', 'incline_dumbbell_flyes': 'incfly', 'front_two_dumbbell_raise': 'frontraise', 'dumbbell_squat': 'dbsquat', 'barbell_hip_thrust': 'thrust', 'upright_barbell_row': 'uprow', 'chin_up': 'chinup', 'reverse_barbell_curl': 'revcurl', 'good_morning': 'goodmorning', 'barbell_incline_bench_press': 'inclbar', 'barbell_glute_bridge': 'bridge', 'sumo_deadlift': 'sumo', 'standing_dumbbell_press': 'dbohp', 'arnold_dumbbell_press': 'arnold', 'reverse_flyes': 'revfly', 'standing_dumbbell_calf_raise': 'calfraise', 'standing_barbell_calf_raise': 'barcalf', 'incline_dumbbell_curl': 'inccurl', 'seated_barbell_military_press': 'seatohp', 'goblet_squat': 'goblet', 'dips_triceps_version': 'dip', 'lat_pulldown': 'pulldown', 'triceps_pushdown': 'pushdown', 'seated_cable_rows': 'cablerow', 'leg_extensions': 'legext', 'leg_press': 'legpress', 'lying_leg_curls': 'legcurl', 'butterfly': 'pecfly', 'machine_bench_press': 'chestpress', 'machine_shoulder_military_press': 'shouldermach',
             'straight_arm_pulldown': 'straightarm', 'underhand_cable_pulldowns': 'underpull', 'smith_machine_squat': 'smithsquat', 'seated_leg_curl': 'seatcurl', 'close_grip_front_lat_pulldown': 'closepull', 'triceps_pushdown_v_bar_attachment': 'vpush', 'standing_biceps_cable_curl': 'cablecurl', 'smith_machine_bench_press': 'smithbench'}
WORK = os.environ.get('ASCND_FIGURE_WORK') or os.path.expanduser('~/.cache/ascnd-figure')
APP = os.path.normpath(os.path.join(HERE, '../../../apps/ios/ASCND/Resources/ExerciseDemos'))
BLEND = os.path.join(WORK, 'figure.blend'); STAMPS = os.path.join(WORK, 'stamps.json')


def sources(name, seen=None):
    """A module and every module of this folder that it imports."""
    seen = set() if seen is None else seen; path = os.path.join(HERE, name + '.py')
    if name in seen or not os.path.exists(path): return seen
    seen.add(name)
    for line in re.findall(r'^\s*(?:import|from)\s+(.+)', open(path).read(), re.M):
        for word in re.findall(r'\w+', line): sources(word, seen)
    return seen


def digest(*paths):
    h = hashlib.sha256()
    for p in paths: h.update(open(p, 'rb').read() if os.path.exists(p) else b'missing')
    return h.hexdigest()[:16]


def code(*names):
    """The modules and the data files of this folder that they read (squat_motion.json, ...)."""
    py = [os.path.join(HERE, n + '.py') for n in sorted(set().union(*(sources(n) for n in names)))]
    data = {w for p in py for w in re.findall(r"""['"]([\w.-]+\.(?:json|npz|png|svg))['"]""", open(p).read())}
    return py + [os.path.join(HERE, d) for d in sorted(data) if os.path.exists(os.path.join(HERE, d))]


def returns(name):
    """Whether the module, or one it takes everything from, says that the rep runs its keys forwards and back."""
    p = os.path.join(HERE, name + '.py')
    if not os.path.exists(p): return False
    text = open(p).read(); return bool(re.search(r'\bRETURNS\b', text)) or any(returns(m) for m in re.findall(r'^from (\w+) import \*', text, re.M))


def one_way(name):
    """A module with one row of keys and no RETURNS: export_app.py would put the first pose in place of the last one, and the hands would leave the bar."""
    text = open(os.path.join(HERE, name + '.py')).read(); return bool(re.search(r'\bKEYS = \(\[[^\]]*\],\)', text)) and not returns(name)


def run(*cmd):
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if p.returncode: sys.exit(p.stdout[-3000:])
    return p.stdout


def main(a):
    check = '--check' in a; ids = [x for x in a if not x.startswith('--')] or list(EXERCISES)
    if set(ids) - set(EXERCISES): sys.exit('unknown exercise: ' + ', '.join(set(ids) - set(EXERCISES)))
    bad = [EXERCISES[x] for x in ids if one_way(EXERCISES[x])]
    if bad: sys.exit('RETURNS is missing in: ' + ', '.join(bad))
    os.makedirs(WORK, exist_ok=True); stamps = json.load(open(STAMPS)) if os.path.exists(STAMPS) else {}; t = time.time()
    def keep(k, v): stamps[k] = v; json.dump(stamps, open(STAMPS + '~', 'w'), indent=1); os.replace(STAMPS + '~', STAMPS)
    body = digest(*code('build', 'logo')); stale = stamps.get('body') != body or not os.path.exists(BLEND)
    print('body:', 'out of date' if stale else 'up to date', flush=True)
    if stale:
        if check: sys.exit('the skin depends on the body: run without --check to update')
        run(BLENDER, '-b', '--python-exit-code', '1', '-P', os.path.join(HERE, 'build.py'), '--', BLEND, '.005'); keep('body', body)
    folder = lambda m: os.path.join(WORK, m)
    def plan(ex):
        m = EXERCISES[ex]; os.makedirs(folder(m), exist_ok=True)
        o = run(BLENDER, '-b', BLEND, '--python-exit-code', '1', '-P', os.path.join(HERE, 'cook.py'), '--', m, folder(m), 'plan', '-')
        return [l[5:] for l in o.splitlines() if l.startswith('COOK')][-1].split()
    with ThreadPoolExecutor(4) as pool: todo = dict(zip(ids, pool.map(plan, ids)))
    old = False
    for ex in ids:
        m = EXERCISES[ex]; npz = os.path.join(folder(m), m + '.npz'); out = os.path.join(APP, ex + '_figure.bin')
        want = lambda: digest(npz, BLEND, *code('export_app', m))
        print(f'{ex}: skin', ' '.join(todo[ex]) or 'up to date', flush=True)
        if check:
            app = not todo[ex] and stamps.get(ex) == [want(), digest(out)]; old |= not app; print(f'{ex}: app file', 'up to date' if app else 'out of date'); continue
        if todo[ex] or not os.path.exists(npz): print(run(sys.executable, os.path.join(HERE, 'cook.py'), BLEND, m, folder(m), '--jobs', '4'), end='')
        if stamps.get(ex) != [want(), digest(out)]:
            o = run(BLENDER, '-b', BLEND, '--python-exit-code', '1', '-P', os.path.join(HERE, 'export_app.py'), '--', APP, ex, m, npz)
            print(ex + ':', [l for l in o.splitlines() if l.startswith('EXPORT')][-1]); keep(ex, [want(), digest(out)])
        else: print(f'{ex}: app file up to date')
    print('%.0f s' % (time.time() - t)); return int(old)


if __name__ == '__main__': sys.exit(main(sys.argv[1:]))
