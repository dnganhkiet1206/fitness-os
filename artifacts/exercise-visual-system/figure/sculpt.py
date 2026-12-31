"""ASCND figure: a human body modelled from nothing but this file.

No base mesh, scan or third-party model is used. Joints are placed from standard body-segment
proportions, then every muscle is laid as a tapered, flattened band from its origin to its
insertion. The bands are blended in a distance field and turned into a mesh.

Metres. +x is the figure's left, -y is the front, z is up. Only the left half is written;
the right half is its mirror.
"""
import numpy as np

A = np.array


def unit(v):
    v = A(v, float)
    return v / np.linalg.norm(v)


# --- joints -------------------------------------------------------------------------------
J = dict(
    shoulder=A([.186, .014, 1.446]), hip=A([.092, .004, .935]),
    knee=A([.122, .000, .505]), ankle=A([.146, .024, .088]),
)
d = unit([.64, .02, -.77])            # upper arm direction in the rest pose
o = unit([.77, .0, .64])              # outer side of the arm
f = A([0., -1., 0.])                  # front of the arm
J['elbow'] = J['shoulder'] + d * .305
d2 = unit([.60, -.13, -.79])          # forearm direction
J['wrist'] = J['elbow'] + d2 * .258
S, E, W = J['shoulder'], J['elbow'], J['wrist']

# --- parts --------------------------------------------------------------------------------
PARTS = []


def band(group, pts, w, t, n, k=.012, cap=1.0):
    """A muscle: centre line `pts`, half width `w` and half thickness `t` at each point,
    `n` = the direction its thickness points to."""
    PARTS.append(('band', group, A(pts, float), A(w, float) * np.ones(len(pts)), A(t, float) * np.ones(len(pts)), unit(n), k, cap))


def ball(group, c, r, k=.012, rot=None):
    PARTS.append(('ball', group, A(c, float), A(r, float), rot, None, k, None))


def loft(group, secs, k=.02):
    PARTS.append(('loft', group, A(secs, float), None, None, None, k, None))


def build():
    PARTS.clear()
    # ribcage, waist and pelvis: z, centre y, half width, half depth
    loft('torso', [
        (.812, .010, .006, .006), (.818, .010, .030, .026), (.830, .010, .052, .044), (.848, .010, .078, .060), (.870, .010, .108, .078), (.900, .012, .148, .096), (.940, .012, .164, .106), (.990, .010, .157, .103),
        (1.05, .002, .146, .095), (1.11, -.003, .135, .091), (1.17, -.003, .138, .097), (1.24, .000, .156, .108),
        (1.31, .003, .170, .114), (1.38, .009, .172, .110), (1.43, .012, .162, .099), (1.470, .014, .142, .082), (1.50, .018, .100, .066), (1.53, .022, .060, .052), (1.56, .020, .030, .030), (1.585, .018, .008, .008)])
    # neck and head
    band('neck', [(0, .038, 1.46), (0, .022, 1.53), (0, .008, 1.61), (0, .004, 1.65)], [0.0694, 0.0627, 0.0616, 0.0616], [.062, .056, .058, .06], f, .03)
    band('neck', [(.016, -.030, 1.472), (.036, -.026, 1.53), (.058, .012, 1.60)], [0.0112, 0.0146, 0.0134], [.010, .012, .010], (.6, -.8, 0), .012)
    ball('head', (0, .012, 1.712), (.077, .098, .088), .03)
    ball('head', (0, -.026, 1.655), (.060, .064, .078), .045)
    ball('head', (0, -.060, 1.603), (.030, .024, .022), .04)          # chin
    ball('head', (0, -.050, 1.722), (.058, .034, .036), .05)          # brow
    ball('head', (0, -.080, 1.672), (.013, .015, .030), .035)          # nose, only hinted
    band('head', [(.050, .012, 1.640), (.040, -.030, 1.606), (.016, -.060, 1.592)], .012, .012, (1, 0, 0), .03)  # jaw line
    ball('head', (.079, .014, 1.668), (.0075, .017, .031), .010)     # ear, a plain shape
    # collar bone
    band('bone', [(.018, -.058, 1.462), (.075, -.064, 1.470), (.125, -.036, 1.484), (.180, -.004, 1.492)], [0.0112, 0.0090, 0.0090, 0.0112], [.010, .008, .008, .009], f, .016)
    band('torso', [(.070, -.052, 1.452), (.125, -.040, 1.452), (.172, -.018, 1.448)], [.030, .034, .034], [.030, .032, .034], f, .02)   # under the collar bone
    # chest
    pin = S + d * .075 + f * .020 - o * .004
    band('chest', [(.040, -.074, 1.450), (.105, -.090, 1.432), (.165, -.074, 1.415), pin], [0.0224, 0.0336, 0.0314, 0.0179], [.008, .012, .017, .012], (.2, -1, .25), .010)
    band('chest', [(.018, -.102, 1.385), (.085, -.112, 1.368), (.155, -.090, 1.378), pin], [0.0381, 0.0493, 0.0381, 0.0157], [.006, .013, .016, .011], (.2, -1, .1), .010)
    band('chest', [(.022, -.108, 1.318), (.085, -.117, 1.310), (.148, -.096, 1.335), pin], [0.0336, 0.0448, 0.0358, 0.0134], [.005, .011, .013, .008], (.25, -1, -.12), .010)
    # shoulder
    di = S + d * .170 + o * .020
    band('delt_front', [(.128, -.040, 1.480), S + d * .012 + o * .022 + f * .046, S + d * .082 + o * .027 + f * .036, di], [0.0224, 0.0370, 0.0336, 0.0123], [.014, .025, .023, .009], (.45, -1, .4), .008)
    band('delt_side', [(.186, .010, 1.492), S + d * .015 + o * .046, S + d * .080 + o * .046, di], [0.0336, 0.0448, 0.0392, 0.0123], [.012, .026, .026, .009], o, .008)
    band('delt_rear', [(.130, .066, 1.468), S + d * .012 + o * .020 - f * .042, S + d * .082 + o * .026 - f * .034, di], [0.0224, 0.0370, 0.0336, 0.0123], [.012, .024, .022, .009], (.45, 1, .4), .008)
    # back
    band('traps', [(.022, .052, 1.625), (.040, .054, 1.560), (.085, .046, 1.512), (.150, .034, 1.494)], [0.0202, 0.0291, 0.0336, 0.0202], [.012, .020, .020, .011], (.35, .75, .6), .018)
    band('traps', [(.014, .086, 1.480), (.075, .090, 1.462), (.140, .066, 1.474)], [0.0448, 0.0381, 0.0179], [.014, .015, .010], (.15, 1, .25), .014)
    band('traps', [(.008, .082, 1.080), (.014, .096, 1.200), (.032, .109, 1.310), (.070, .106, 1.415)], [.010, .016, .027, .0336], [.002, .006, .011, .012], (0, 1, 0), .020)
    band('rear_cuff', [(.072, .104, 1.375), (.125, .098, 1.405), S - f * .046 + d * .025], [0.0336, 0.0314, 0.0157], [.012, .015, .010], (.25, 1, .1), .009)
    band('rear_cuff', [(.105, .102, 1.310), (.150, .084, 1.350), S - f * .030 + d * .055 - o * .012], [0.0202, 0.0246, 0.0146], [.012, .017, .011], (.35, 1, 0), .009)
    band('lats', [(.030, .080, 1.085), (.085, .092, 1.165), (.140, .070, 1.255), (.172, .038, 1.335), S + d * .065 - o * .020 - f * .008], [0.0269, 0.0560, 0.0650, 0.0448, 0.0157], [.005, .010, .016, .020, .013], (.55, .8, 0), .012)
    band('lower_back', [(.030, .086, .985), (.032, .078, 1.070), (.034, .084, 1.160), (.036, .096, 1.260)], [0.0157, 0.0235, 0.0235, 0.0157], [.010, .020, .017, .008], (0, 1, 0), .012)
    # ribs' side
    for i, (z0, x0) in enumerate([(1.302, .158), (1.268, .156), (1.234, .151), (1.202, .146)]):
        band('serratus', [(x0, .010, z0), (x0 - .004, -.030, z0 - .010), (x0 - .024, -.066, z0 - .026)], [0.0146, 0.0168, 0.0101], [.005, .008, .004], (1, -.5, 0), .007)
    # abdomen
    for z, h, x, y, w in [(1.240, .034, .034, -.101, .035), (1.176, .034, .034, -.093, .035), (1.112, .035, .033, -.086, .034)]:
        ball('abs', (x, y, z), (w, .015, h), .006)
    band('abs', [(.034, -.083, 1.072), (.034, -.087, 1.000), (.024, -.088, .905)], [.036, .037, .024], [.012, .012, .009], f, .009)
    band('obliques', [(.130, .010, 1.180), (.124, -.010, 1.110), (.124, -.020, 1.045), (.100, -.055, .985)], [0.0403, 0.0515, 0.0448, 0.0202], [.010, .015, .015, .007], (1, -.6, 0), .012)
    # hip
    band('glutes', [(.034, .074, 1.045), (.072, .082, .980), (.092, .078, .915), (.122, .052, .845)], [0.0381, 0.0739, 0.0806, 0.0381], [.016, .040, .044, .022], (.25, 1, 0), .012)
    band('glute_med', [(.105, .040, 1.040), (.146, .024, .990), (.158, .010, .915)], [0.0403, 0.0560, 0.0381], [.014, .024, .018], (1, .3, 0), .016)
    band('glute_med', [(.146, -.030, 1.010), (.162, -.020, .930), (.170, -.010, .840), (.168, -.008, .740)], [.020, .036, .034, .016], [.010, .017, .016, .010], (1, -.35, 0), .02)
    # thigh
    H, K, N = J['hip'], J['knee'], J['ankle']
    band('thigh', [H + (0, 0, .02), (.106, .006, .80), (.114, .004, .65), K], [0.0739, 0.0739, 0.0582, 0.0465], [.070, .068, .052, .043], f, .02, .75)
    band('quads', [(.104, -.050, .960), (.110, -.066, .840), (.118, -.066, .720), (.122, -.052, .610), (.122, -.044, .548)], [0.0202, 0.0358, 0.0403, 0.0291, 0.0146], [.014, .027, .029, .019, .009], f, .008)
    band('quads', [(.158, .004, .895), (.176, -.012, .780), (.174, -.022, .670), (.154, -.030, .565)], [0.0246, 0.0448, 0.0448, 0.0224], [.016, .027, .029, .015], (1, -.45, 0), .008)
    band('quads', [(.082, -.040, .800), (.078, -.044, .690), (.082, -.041, .605), (.098, -.036, .545)], [0.0157, 0.0291, 0.0347, 0.0179], [.012, .022, .027, .014], (-1, -.75, 0), .008)
    band('adductors', [(.024, .000, .895), (.048, .010, .810), (.068, .014, .700), (.086, .014, .570)], [0.0336, 0.0515, 0.0403, 0.0179], [.020, .034, .026, .012], (-1, .1, 0), .012)
    band('hams', [(.098, .058, .880), (.134, .070, .770), (.150, .064, .660), (.158, .036, .520)], [0.0224, 0.0347, 0.0325, 0.0112], [.018, .030, .027, .010], (.4, 1, 0), .008)
    band('hams', [(.080, .060, .880), (.092, .074, .770), (.094, .066, .650), (.090, .034, .510)], [0.0246, 0.0358, 0.0325, 0.0112], [.018, .031, .027, .010], (-.3, 1, 0), .008)
    # outer side: the broad tendon band bridges the furrow between quadriceps and hamstrings, so a seated thigh stays one round form
    band('thigh', [(.160, .026, .900), (.170, .034, .790), (.167, .030, .670), (.154, .014, .560)], [.034, .040, .036, .022], [.014, .018, .016, .010], (1, .35, 0), .022)
    # knee
    ball('knee', (.122, -.043, .508), (.023, .015, .027), .014)
    ball('knee', (.122, .000, .512), (.045, .037, .050), .03)
    ball('knee', (.150, -.020, .546), (.018, .018, .034), .022); ball('knee', (.094, -.022, .540), (.016, .018, .032), .022)      # beside the tendon above the kneecap: no pits
    band('tendon', [(.122, -.036, .492), (.124, -.034, .455), (.127, -.028, .410), (.129, -.022, .345)], [0.0230, 0.0220, 0.0180, 0.0100], [.012, .015, .012, .007], f, .026)     # kneecap to shin bone, moves with the shin
    # lower leg
    band('shin', [K, (.123, .000, .455), (.127, .004, .390), (.137, .012, .240), N], [0.0490, 0.0490, 0.0450, 0.0347, 0.0325], [.045, .045, .040, .032, .033], f, .020)
    band('calves', [(.102, .028, .515), (.100, .042, .428), (.103, .054, .350), (.128, .046, .245)], [0.0146, 0.0325, 0.0370, 0.0134], [.011, .022, .028, .010], (-.45, 1, 0), .008)
    band('calves', [(.146, .030, .515), (.157, .041, .432), (.160, .049, .362), (.148, .044, .270)], [0.0134, 0.0291, 0.0314, 0.0123], [.011, .020, .024, .010], (.5, 1, 0), .016)
    band('calves', [(.130, .040, .380), (.136, .042, .270), (.143, .050, .170), (.147, .050, .100), (.148, .052, .055)], [0.0493, 0.0414, 0.0190, 0.0112, 0.0146], [.018, .018, .015, .013, .015], (0, 1, 0), .014)
    band('shin_front', [(.146, -.018, .460), (.153, -.020, .370), (.152, -.012, .270), (.143, -.004, .140)], [0.0146, 0.0213, 0.0190, 0.0101], [.012, .017, .014, .008], (.6, -1, 0), .018)
    ball('foot', (.119, .020, .092), (.011, .014, .018), .02)
    ball('foot', (.176, .030, .080), (.010, .013, .018), .02)
    # foot: heel to ball, arch raised on the inner side
    band('foot', [(.148, .046, .042), (.149, .005, .062), (.154, -.050, .049), (.160, -.096, .031), (.163, -.120, .0235), (.166, -.146, .0180)], [0.0315, 0.0325, 0.0370, 0.0440, 0.0415, 0.0340], [.036, .050, .036, .0240, .0175, .0110], (0, 0, 1), .025)
    ball('foot', (.148, .046, .030), (.027, .034, .034), .05)
    # the outer edge rests on the floor from the heel to the base of the little toe; the ball of the foot is two soft pads
    band('foot', [(.158, .030, .024), (.176, -.020, .0205), (.189, -.066, .0185), (.194, -.100, .0170)], [.018, .0165, .0150, .0125], [.020, .0190, .0165, .0140], (0, 0, 1), .022)
    ball('foot', (.1385, -.112, .0215), (.0175, .024, .0185), .018)
    # the web between the toes: the skin of the foot covers the first third of each small toe
    band('foot', [(.1400, -.134, .0185), (.1600, -.138, .0175), (.1800, -.129, .0165), (.1950, -.115, .0155)], [.016, .016, .015, .012], [.0150, .0130, .0125, .0110], (0, 0, 1), .014)
    # toes: they leave the foot along a curve, each a soft knuckle and a rounded pad on the floor
    for x0, x1, y0, y1, r in [(.1385, .1360, -.128, -.190, .0146), (.1575, .1580, -.128, -.1875, .0088), (.1730, .1750, -.122, -.1810, .0084), (.1865, .1905, -.114, -.1715, .0081), (.1975, .2040, -.103, -.1595, .0079)]:
        big = r > .012; at = lambda t: (x0 + (x1 - x0) * t, y0 + (y1 - y0) * t); up = r * (1.15 if big else 1.90)
        band('foot', [(*at(0), .019), (*at(.45), up), (*at(.78), r * (1.0 if big else 1.18)), (*at(1), r * .95)], [r * 1.02, r * .90, r * .94, r * .92], [r, r * .90, r * .86, r * .84], (0, 0, 1), .0062, 1.0)
    # upper arm
    band('arm', [S, S + d * .15, E], [0.0408, 0.0396, 0.0335], [0.0412, 0.0389, 0.0308], f, .016)
    band('biceps', [S + d * .055 + f * .018 - o * .010, S + d * .125 + f * .034 - o * .003, S + d * .200 + f * .037 - o * .002, S + d * .262 + f * .026 - o * .001, E + f * .016 + d2 * .012], [0.0168, 0.0312, 0.0371, 0.0252, 0.0104], [0.0114, 0.0240, 0.0297, 0.0206, 0.0088], f, .008)
    band('triceps', [S + d * .045 - f * .028 - o * .014, S + d * .125 - f * .036 - o * .014, S + d * .190 - f * .033 - o * .012, E - d * .035 - f * .022], [0.0168, 0.0300, 0.0288, 0.0138], [0.0137, 0.0275, 0.0240, 0.0099], (-.3, 1, -.3), .008)
    band('triceps', [S + d * .080 - f * .022 + o * .018, S + d * .140 - f * .027 + o * .020, S + d * .200 - f * .025 + o * .014, E - d * .045 - f * .022 + o * .003], [0.0144, 0.0277, 0.0252, 0.0115], [0.0114, 0.0240, 0.0206, 0.0088], (.5, 1, .4), .008)
    band('brachialis', [S + d * .165 + o * .020 + f * .006, S + d * .235 + o * .023 + f * .009, E + o * .010 + f * .010], [0.0120, 0.0216, 0.0115], [0.0103, 0.0149, 0.0099], o, .009)
    ball('elbow', E - f * .023 + d * .002, (.013, .012, .014), .016)
    # forearm
    band('forearm_core', [E, E + d2 * .10, W - d2 * .04, W], [0.0418, 0.0405, 0.0349, 0.0307], [0.0405, 0.0363, 0.0252, 0.0201], o, .014)
    band('forearms', [E - d * .055 + o * .018 + f * .008, E + o * .018 + f * .017, E + d2 * .065 + o * .014 + f * .022, E + d2 * .150 + f * .019 + o * .004, W - d2 * .035 + f * .016], [0.0139, 0.0252, 0.0266, 0.0154, 0.0087], [0.0126, 0.0237, 0.0237, 0.0126, 0.0073], (.6, -1, .5), .009)
    band('forearms', [E - o * .020 + f * .004, E + d2 * .055 - o * .020 + f * .010, E + d2 * .120 - o * .017 + f * .005, W - d2 * .040 - o * .010], [0.0196, 0.0363, 0.0307, 0.0150], [0.0167, 0.0252, 0.0209, 0.0085], -o, .009)
    band('forearms', [E - f * .012 + o * .014, E + d2 * .060 - f * .016 + o * .014, E + d2 * .130 - f * .012 + o * .012, W - d2 * .035 - f * .004 + o * .008], [0.0167, 0.0292, 0.0252, 0.0150], [0.0139, 0.0209, 0.0167, 0.0073], (.7, 1, .5), .009)
    # hand
    kn = [W + d2 * .090 + f * .029, W + d2 * .096 + f * .010, W + d2 * .092 - f * .010, W + d2 * .083 - f * .028]
    band('hand', [W - d2 * .004, W + d2 * .040 - f * .001, W + d2 * .076], [.025, .036, .038], [.016, .0155, .0120], o, .014)
    for p, r in zip(kn, (.0122, .0125, .0120, .0108)): ball('hand', p - d2 * .004 + o * .001, (r, r, r), .010)   # knuckles
    band('hand', [W + d2 * .012 + f * .018 - o * .006, W + d2 * .042 + f * .028 - o * .008, W + d2 * .066 + f * .040 - o * .009], [.014, .017, .011], [.013, .014, .010], (.2, -1, -.3), .012)   # thumb pad
    curl = -o
    for p, spread, L, r in [(kn[0], .09, .088, .0096), (kn[1], .03, .098, .0098), (kn[2], -.04, .091, .0094), (kn[3], -.12, .072, .0084)]:
        u = unit(d2 + f * spread)
        a, b, c = unit(u + curl * .16), unit(u + curl * .42), unit(u + curl * .68)
        q0, q1 = p - u * .012, p + a * L * .47
        q2 = q1 + b * L * .30; q3 = q2 + c * L * .21
        band('hand', [q0, q1, q2, q3], [r * 1.05, r, r * .93, r * .84], [r, r * .97, r * .90, r * .82], o, .0028)
    t0 = W + d2 * .058 + f * .040 - o * .008
    band('hand', [t0, t0 + unit(d2 + f * .55 - o * .1) * .038, t0 + unit(d2 + f * .55 - o * .1) * .038 + unit(d2 + f * .18 - o * .15) * .032], [.0118, .0112, .0098], [.011, .0102, .0085], (.4, -1, .3), .007)
    return PARTS


# How softly the bands of one muscle group melt together, and the group into the body (metres).
K = dict(chest=(.030, .012), delt_front=(.02, .012), delt_side=(.02, .012), delt_rear=(.02, .012), traps=(.035, .022),
         rear_cuff=(.02, .016), lats=(.03, .036), abs=(.010, .020), obliques=(.03, .024), serratus=(.008, .012),
         glutes=(.03, .026), glute_med=(.03, .030), lower_back=(.03, .018))

# --- distance field -------------------------------------------------------------------------
def spline(p, n):
    """Points along a Catmull-Rom curve through the rows of p."""
    p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    m = len(p) - 3
    for i in range(m):
        a, b, c, e = p[i:i + 4]
        t = np.linspace(0, 1, n, endpoint=i == m - 1)[:, None]
        out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - e) * t ** 2 + (3 * b - a - 3 * c + e) * t ** 3))
    return np.vstack(out)


def _ell(q, r):
    k0 = np.sqrt(((q / r) ** 2).sum(-1)); k1 = np.sqrt(((q / r ** 2) ** 2).sum(-1)) + 1e-9
    return k0 * (k0 - 1) / k1


def dist(part, P):
    kind, _, a, b, c, n, _, cap = part
    if kind == 'ball':
        return _ell(P - a, b)
    if kind == 'loft':
        z = P[:, 2]
        cy, w, h = (np.interp(z, a[:, 0], a[:, i]) for i in (1, 2, 3))
        x, y = np.abs(P[:, 0]) / w, np.abs(P[:, 1] - cy) / h
        e = 2.35
        r = (x ** e + y ** e) ** (1 / e)
        side = (r - 1) * np.minimum(w, h) * (.75 + .25 * np.minimum(1, 1 / np.maximum(r, 1e-3)))
        return np.maximum(side, np.maximum(a[0, 0] - z, z - a[-1, 0]))
    rows = spline(np.column_stack([a, b, c]), 14)
    C, w, t = rows[:, :3], np.maximum(rows[:, 3], .003), np.maximum(rows[:, 4], .003)
    best = np.full(len(P), 9.)
    for i in range(len(C) - 1):
        ab = C[i + 1] - C[i]; L = np.linalg.norm(ab); T = ab / L
        s = np.cross(T, n); s /= np.linalg.norm(s); u = np.cross(s, T)
        q = P - C[i]; al = q @ T; k = np.clip(al / L, 0, 1)
        over = np.maximum(np.maximum(-al, al - L), 0)
        ww, tt = w[i] + (w[i + 1] - w[i]) * k, t[i] + (t[i + 1] - t[i]) * k
        r = np.stack([ww, tt, np.minimum(ww, tt) * cap * 1.2], -1)
        best = np.minimum(best, _ell(np.stack([q @ s, q @ u, over], -1), r))
    return best


def bounds(part, m):
    kind, _, a, b, c = part[:5]
    if kind == 'ball':
        return a - b - m, a + b + m
    if kind == 'loft':
        return A([-1, (a[:, 1] - a[:, 3]).min() - m, a[0, 0] - m]), A([a[:, 2].max() + m, (a[:, 1] + a[:, 3]).max() + m, a[-1, 0] + m])
    R = np.maximum(b, c).max() * 1.15 + m
    return a.min(0) - R, a.max(0) + R


def field(h=.004, box=None):
    """Blend all parts on a grid. Returns origin, spacing and the full (mirrored) array;
    with `box` = (low, high) corners, only that box of the left side, before any skin is laid on."""
    build()
    lo, hi = box or (A([0, -.24, -.02]), A([.78, .20, 1.83]))
    n = np.ceil((hi - lo) / h).astype(int) + 1
    ax = [lo[i] + np.arange(n[i]) * h for i in range(3)]
    def blend(O, dd, k):
        e = np.maximum(k - np.abs(O - dd), 0) / k
        return np.minimum(O, dd) - e * e * k * .25
    F = np.full(n, .06, np.float32)
    for name in dict.fromkeys(p[1] for p in PARTS):
        k_in, k_out = K.get(name, (None, None))
        G = np.full(n, .06, np.float32) if k_in else F
        for p in (q for q in PARTS if q[1] == name):
            a, b = bounds(p, .05)
            i0 = np.clip(np.floor((a - lo) / h).astype(int), 0, n - 1); i1 = np.clip(np.ceil((b - lo) / h).astype(int) + 1, 1, n)
            if (i1 <= i0).any():
                continue
            g = np.stack(np.meshgrid(*[ax[i][i0[i]:i1[i]] for i in range(3)], indexing='ij'), -1).reshape(-1, 3)
            dd = dist(p, g).reshape(i1 - i0).astype(np.float32)
            sl = tuple(slice(i0[i], i1[i]) for i in range(3))
            G[sl] = blend(G[sl], dd, k_in or p[6])
        if k_in:
            F = blend(F, G, k_out)
    if box: return lo, h, np.maximum(F, (.0 - ax[2])[None, None, :].astype(np.float32))
    full = np.concatenate([F[:0:-1], F], 0)
    return A([-(n[0] - 1) * h, lo[1], lo[2]]), h, skin(np.maximum(full, (.0 - (lo[2] + np.arange(n[2]) * h))[None, None, :].astype(np.float32)), h)


def skin(F, h, reach=.010, depth=.0035):
    """Lay skin over the muscles: fill every hollow deeper than `depth` seen at the scale `reach`,
    leave the full parts of the muscles alone."""
    B = smooth(F, max(1, round(2 * (reach / h) ** 2)))
    e = np.maximum(.010 - np.abs(F - B - depth), 0) / .010
    return np.minimum(F, B + depth) - e * e * .0025


def smooth(F, times=1):
    for _ in range(times):
        for ax in range(3):
            a = np.roll(F, 1, ax); b = np.roll(F, -1, ax)
            F = (a + 2 * F + b) / 4
    return F


def groups_at(P):
    """Name of the muscle group nearest to every point (used for the lit-muscle masks)."""
    Q = P.copy(); Q[:, 0] = np.abs(Q[:, 0])
    best = np.full(len(Q), 9.); lab = np.zeros(len(Q), int); names = []
    for p in PARTS:
        if p[1] not in names: names.append(p[1])
        a, b = bounds(p, .03); m = ((Q > a) & (Q < b)).all(1)
        if m.any():
            dd = dist(p, Q[m]); ix = np.nonzero(m)[0]; better = dd < best[ix]
            best[ix[better]] = dd[better]; lab[ix[better]] = names.index(p[1])
    return names, lab
