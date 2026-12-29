"""Dumbbell squat on the hand-made figure: a dumbbell in each hand at the sides. Hips, knees and feet move as in the back squat
already checked against video; with nothing on the back the trunk stays more upright, so that the shoulders, and the arms that
hang from them, are over the middle of the foot. frame(i): i 0..100 = going down; same path back."""
import numpy as np, squat
from db import *


FIRST, LAST, SOFT = 16, 63, 6                            # poses of the back squat: standing, deepest; elbow bend
STANCE, TOES = .165, 16                                  # ankles shoulder-wide, so that the dumbbells pass outside the knees; toes out, degrees
TALL, REST = J['hip'][2], J['shoulder'][1]
timeline = rep(2.0, .3, 1.6, names=('top', 'down', 'bottom', 'up')); ARMS = ('clavicle', 'upperarm', 'lowerarm', 'hand', 'index', 'middle', 'ring', 'pinky', 'thumb'); LEGS = ('thigh', 'calf', 'foot', 'ball')


def legs(M, ank, toe):
    """As leg() of db.py, but the front of the thigh is found from the plane of the leg: it turns over smoothly when the thigh passes the horizontal."""
    leg(M, ank, toe); n = np.cross(toe, UP); hj, knee = pt(M['thigh'], J['hip']), pt(M['thigh'], J['knee'])
    for b, a0, b0, p0, p1, near in (('thigh', J['hip'], J['knee'], hj, knee, toe + 1.2 * UP), ('calf', J['knee'], J['ankle'], knee, ank, toe)):
        v = U(p1 - p0); q = np.cross(n, v); M[b] = at(turn(b0 - a0, A([0, -1., 0]), v, q if q @ near > 0 else -q), a0, p0)
    return M


def body(i, stance=STANCE, toes=TOES, ahead=0.):
    """Trunk and legs between two poses of the back squat, then the trunk turned at the hip joints.
    ahead: how far in front of its usual place the shoulder ends up at the bottom, metres (less than 0 = trunk more upright)."""
    j = FIRST + (LAST - FIRST) * min(max(i, 0), 100) / 100; k = min(int(j), LAST - 1); a, b = squat.frame(k)[0], squat.frame(k + 1)[0]; M = {}
    for n in a:
        if n.startswith(ARMS): continue
        m = a[n] + (b[n] - a[n]) * (j - k); u, _, v = np.linalg.svd(m[:3, :3]); m[:3, :3] = u @ v; M[n] = m
    toe = np.radians(toes); deep = np.clip((TALL - pt(M['pelvis'], J['hip'])[2]) / .25, 0, 1); hj = pt(M['pelvis'], J['hip']); hj = A([0, hj[1], hj[2]]); chest = M['spine_03']
    def turned(g): R = about(X, g); T = np.eye(4); T[:3, :3] = R; T[:3, 3] = hj - R @ hj; return T
    sh = lambda g: pt(turned(g) @ chest, J['shoulder'])[1]
    g = solve(lambda g: REST + (FOOT - .01 - ahead - REST) * smooth(deep) - sh(g), -40, 25); T = turned(g)
    for n in M:
        if n not in LEGS: M[n] = T @ M[n]
    f = M['spine_03'][:3, :3] @ A([0, -1., 0]); tip = np.degrees(np.arctan2(-f[2], -f[1]))
    for b, k in (('neck_01', .6), ('head', .3)): M[b] = at(about(X, tip * k), rest[b][0], pt(M[parent[b]], rest[b][0]))      # eyes ahead
    M['clavicle'] = at(M['spine_03'][:3, :3] @ about(UP, 2.), rest['clavicle'][0], pt(M['spine_03'], rest['clavicle'][0])); return legs(M, A([stance, J['ankle'][1], J['ankle'][2]]), A([np.sin(toe), -np.cos(toe), 0])), g


def pose(i, out):
    """out: arms away from hanging straight down, degrees."""
    M, g = body(i); t, e = np.radians(out), np.radians(SOFT); up = X * np.sin(t) - UP * np.cos(t); front = A([0, -1., 0]); fore = up * np.cos(e) + front * np.sin(e); return (M, *arm(M, up, fore, -(X * np.cos(t) + UP * np.sin(t)), front))


def out(i): return 11.8 + 5.6 * smooth(np.clip((i - 15) / 45, 0, 1)) - 2.2 * smooth(np.clip((i - 65) / 30, 0, 1))      # just enough for the dumbbells to pass the thighs and knees
def marks(i): return pose(i, out(i))[1:]
def frame(i): r = pose(i, out(i)); return r[0], r[1], np.eye(3)
