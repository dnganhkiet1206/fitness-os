"""One still per exercise for the app's lists: python3 poster.py [ids]. 960 x 540, the dark room, primary muscles lit.
Reads the cached skin (rebuild.py) and the primary muscles from the guide, writes <id>_poster.jpg next to it."""
import json, os, subprocess, sys, tempfile
from rebuild import APP, BLENDER, BLEND, EXERCISES, HERE, WORK
# frame, camera direction (degrees, -90 = front, 0 = left side, 90 = behind), distance, height above the target, target
SHOT = dict(squat=(50, -48, 4.6, .5, (0, .05, .86)), bench=(60, -38, 5.0, .75, (0, -.12, .70)), pushup=(20, -48, 5.6, .7, (0, -.72, .36)), pullapart=(100, 60, 5.0, .3, (0, 0, 1.30)),
    curl=(70, -58, 4.4, .3, (0, -.05, 1.34)), hammer=(70, -40, 4.4, .3, (0, -.05, 1.34)), lateral=(95, -68, 4.6, .3, (0, 0, 1.30)), deadlift=(85, 22, 5.0, .5, (0, -.02, .78)), row=(95, 40, 5.0, .6, (0, -.08, .92)), press=(35, -58, 4.4, .3, (0, -.1, .98)),
    dbbench=(70, -42, 4.9, .75, (0, -.1, .62)), bardeadlift=(12, 34, 5.6, .6, (0, -.02, .64)), shouldermach=(75, -38, 7.4, .55, (0, 0, .98)), seatcurl=(85, -42, 6.4, .55, (0, -.20, .80)), smithsquat=(75, -40, 7.0, .55, (0, .08, .92)), chestpress=(55, -38, 5.8, .55, (0, -.05, .76)), pecfly=(80, -38, 6.4, .55, (0, -.05, .92)), legcurl=(85, 40, 5.6, .55, (0, .06, .74)), legpress=(85, 142, 7.0, .55, (0, .06, .74)), legext=(80, -42, 6.6, .55, (0, -.20, .82)), cablerow=(80, 48, 6.0, .55, (0, -.20, .80)), pushdown=(62, 14, 6.4, .45, (0, -.22, 1.12)), underpull=(60, 38, 7.0, .45, (0, -.10, 1.18)), straightarm=(50, 14, 6.9, .45, (0, -.36, 1.12)), pulldown=(60, 38, 7.0, .45, (0, -.10, 1.18)), dip=(70, -40, 6.6, .45, (0, -.02, 1.08)), goblet=(82, -48, 6.0, .45, (0, -.04, .68)), seatohp=(48, -46, 6.0, .4, (0, -.08, 1.06)), inccurl=(40, -58, 5.4, .5, (0, .05, .84)), barcalf=(96, 40, 8.6, .45, (0, -.04, .95)), calfraise=(96, 48, 3.2, .35, (0, -.02, .42)), revfly=(88, 52, 4.9, .7, (0, -.1, .95)), arnold=(14, -52, 4.6, .3, (0, -.1, .98)), dbohp=(35, -50, 5.4, .3, (0, -.05, 1.42)), sumo=(8, -58, 5.7, .55, (0, 0, .62)), bridge=(100, -52, 4.6, .55, (0, -.32, .32)), inclbar=(60, -42, 5.3, .5, (0, .08, .80)), goodmorning=(75, -42, 5.4, .35, (0, -.05, .92)), rdl=(80, 28, 5.6, .55, (0, -.02, .74)), barrow=(95, 38, 5.7, .7, (0, -.05, .92)), ohp=(62, -62, 6.0, .3, (0, 0, 1.56)), skull=(80, -42, 4.9, .75, (0, -.1, .66)), chinup=(82, -42, 6.3, .2, (0, 0, 1.98)), uprow=(85, -38, 5.4, .35, (0, -.05, 1.20)), thrust=(45, -52, 5.3, .7, (0, -.18, .44)), frontraise=(88, -40, 4.8, .35, (0, -.15, 1.30)), dbsquat=(78, -48, 4.6, .5, (0, .05, .80)), dbshrug=(62, -40, 3.4, .35, (0, 0, 1.25)), incfly=(55, -48, 5.4, .5, (0, .1, .86)), incline=(62, -48, 5.2, .5, (0, .1, .86)), closegrip=(60, -38, 5.0, .75, (0, -.12, .70)), fly=(60, -42, 5.1, .75, (0, -.1, .66)), shrug=(100, 118, 6.0, .35, (0, 0, 1.16)), revcurl=(75, -50, 4.9, .3, (0, -.1, 1.28)), bbcurl=(75, -50, 4.9, .3, (0, -.1, 1.28)), pullup=(82, 140, 5.6, .2, (0, 0, 1.75)))
PAIR, STAND = {'curl', 'hammer', 'lateral', 'deadlift', 'row', 'press', 'dbbench', 'fly', 'incline', 'dbshrug', 'incfly', 'frontraise', 'dbsquat', 'dbohp', 'arnold', 'revfly', 'calfraise', 'inccurl', 'goblet', 'legext', 'legpress', 'legcurl', 'pecfly', 'chestpress', 'shouldermach', 'smithsquat', 'seatcurl'}, {'press': 'shoulder_bench', 'arnold': 'shoulder_bench', 'seatohp': 'shoulder_bench', 'dip': 'dip_bars', 'pulldown': 'lat_seat', 'underpull': 'lat_seat', 'cablerow': 'row_seat', 'legext': 'ext_seat', 'legpress': 'press_seat', 'legcurl': 'curl_bench', 'pecfly': 'fly_seat', 'chestpress': 'chest_seat', 'smithsquat': 'smith_frame', 'seatcurl': 'scurl_seat', 'shouldermach': 'shoulder_seat', 'calfraise': 'calf_block', 'inccurl': 'steep_incline_bench', 'barcalf': 'calf_block', 'bench': 'flat_bench', 'dbbench': 'plain_bench', 'skull': 'plain_bench', 'fly': 'plain_bench', 'incline': 'incline_bench', 'incfly': 'incline_bench', 'closegrip': 'flat_bench', 'pullup': 'pullup_bar', 'chinup': 'pullup_bar', 'thrust': 'thrust_bench', 'inclbar': 'low_incline_bench'}


def make(ex):
    m = EXERCISES[ex]; f, az, dist, up, at = SHOT[m]; g = json.load(open(os.path.join(APP, ex + '_guide.json'))); d = tempfile.mkdtemp()
    c = dict(out=d, size=[960, 540], samples=48, cache=[os.path.join(WORK, m, m + '.npz')], bar=g.get('equipment', '').startswith('barbell'), lit=g['primary'], shots=[dict(name='p', az=az, dist=dist, up=up, at=at, frames=[f])])
    if m in PAIR: c['dumbbells'] = m
    if m == 'pullapart': c['band'] = m
    if g.get('cable'): c['cable'] = m
    if m in STAND: c['stand'] = os.path.join(APP, f'equipment_{STAND[m]}.usdz')
    json.dump(c, open(d + '/c.json', 'w')); r = subprocess.run([BLENDER, '-b', BLEND, '--python-exit-code', '1', '-P', os.path.join(HERE, 'film.py'), '--', d + '/c.json'], capture_output=True, text=True)
    png = [x for x in os.listdir(d) if x.endswith('.png')]
    if not png: sys.exit(ex + ': ' + r.stdout[-800:] + r.stderr[-400:])
    subprocess.run(['magick', os.path.join(d, png[0]), '-quality', '86', os.path.join(APP, json.load(open(os.path.join(APP, ex + '_demo.json')))['poster'] + '.jpg')], check=True); print(ex, 'poster', flush=True)


if __name__ == '__main__':
    for ex in sys.argv[1:] or EXERCISES: make(ex)
