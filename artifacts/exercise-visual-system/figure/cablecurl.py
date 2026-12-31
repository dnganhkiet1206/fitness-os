"""Standing cable curl with a straight bar on the hand-made figure: the checked barbell curl, half a step in front of a low pulley. The cable keeps
pulling the bar down and forwards, so the trunk stays still and the elbows stay by the ribs. frame(i): i 0..100 = lifting; same path back."""
from db import *
from bbcurl import frame

CABLE = dict(tower='low_tower', load='cable_load', bar='curl_bar', pulley=(0, -.785, .134), drop=(0, -.95, 1.60), hook=(0, 0, -.050), top=.615, at=(0, .195, 0))
timeline = rep(1.5, .5, 2.2)
