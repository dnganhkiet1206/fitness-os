"""Close-grip barbell bench press on the hand-made figure: the body and the hand of the bench press, hands just outside the shoulder
joints, the bar a little lower on the chest, elbows close to the trunk. frame(i): i 0..100 = lowering (0 arms straight, 100 bar on the chest), 100..200 = pressing."""
import bench
from bench import *
from bench import trunk, tilt, elbow, timeline
GRIP, TOUCH, CHEST = .270, .215, .745                                    # half grip, bar towards the feet from the shoulder, bar height on the chest
POLE = A([.50, -.58, -.40])                                              # elbows go halfway out and towards the feet, so that upper arm and trunk stay about 30 degrees apart at the bottom


def frame(i): return bench.frame(i, GRIP, TOUCH, CHEST, POLE, .16, SLANT=(.5, .6))      # the bar moves towards the feet early, so the forearms stay near upright; the hands lean a little with the forearms, so the wrists hardly bend sideways
