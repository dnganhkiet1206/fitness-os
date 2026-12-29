"""Smith machine bench press on the hand-made figure: body, hands and grip of the checked bench press on a plain flat bench. The rails keep the
bar on one upright line over the middle of the chest, so it does not drift towards the shoulders. frame(i): i 0..100 = lowering; same path back up."""
import bench
from bench import *
from bench import trunk, tilt, elbow
from db import rep, X, RETURNS
ONE, TOOL = True, 'smith_bar'
LINE, CHEST = .125, .743                         # the rail line from the shoulders towards the feet; bar height on the chest
KEYS = ([0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100],)
timeline = rep(2.0, .3, 1.6, .5, ('top', 'down', 'bottom', 'up'))


def frame(i): M, bar, _ = bench.frame(min(max(i, 0), 100), TOUCH=LINE, CHEST=CHEST, START=LINE); return M, bar, np.eye(3)
def marks(i): return frame(i)[1], X, A([0, 0, 1.])          # the bar with its slides never turns
