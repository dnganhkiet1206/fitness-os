"""Close-grip barbell bench press on the hand-made figure: the body and the hand of the bench press, hands just outside the shoulder
joints, the bar a little lower on the chest, elbows close to the trunk. frame(i): i 0..100 = lowering (0 arms straight, 100 bar on the chest), 100..200 = pressing."""
import bench
from bench import *
from bench import trunk, tilt, elbow, timeline
GRIP, TOUCH, CHEST = .240, .200, .745                                    # half grip, bar towards the feet from the shoulder, bar height on the chest
POLE = A([.65, -.75, -.30])                                              # elbows go halfway out and towards the feet, so that upper arm and trunk stay about 40 degrees apart at the bottom


def frame(i): return bench.frame(i, GRIP, TOUCH, CHEST, POLE, .16)      # the hands lean a little with the forearms, so the wrists hardly bend sideways
