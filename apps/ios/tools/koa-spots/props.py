"""Props that stand next to Koa on each empty page (KoaSpotScene). One flat vector picture per place, 180 x 130, feet on
y = 126, light from the top left, same purple/gold family as Koa's room. Output: SVG image sets in the asset catalog.

Đồ vật đứng cạnh Koa ở từng trang (Kiệt 23/12: Koa phải có việc hợp trang, không ló mặt sau thẻ).
Chạy: python3 tools/koa-spots/props.py ASCND/Resources/Assets.xcassets/KoaSpots
"""
import json, math, os, sys

W, H, G = 180, 130, 126


def rect(x, y, w, h, f, r=0, **k): return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{f}"{ex(k)}/>'
def ell(x, y, rx, ry, f, **k): return f'<ellipse cx="{x}" cy="{y}" rx="{rx}" ry="{ry}" fill="{f}"{ex(k)}/>'
def circ(x, y, r, f, **k): return ell(x, y, r, r, f, **k)
def path(d, f='none', **k): return f'<path d="{d}" fill="{f}"{ex(k)}/>'
def line(d, c, w, **k): return path(d, 'none', stroke=c, stroke_width=w, stroke_linecap='round', stroke_linejoin='round', **k)
def ex(k): return ''.join(f' {a.replace("_", "-")}="{v}"' for a, v in k.items())
def g(t, *kids): return f'<g transform="{t}">' + ''.join(kids) + '</g>'
def shadow(x, w): return ell(x, G, w, 4.2, '#000000', fill_opacity='.22')
def star(x, y, r, f):
    q = r * .24
    return path(f'M{x} {y-r} Q{x+q} {y-q} {x+r} {y} Q{x+q} {y+q} {x} {y+r} Q{x-q} {y+q} {x-r} {y} Q{x-q} {y-q} {x} {y-r}Z', f)
def shade(x, y, w, h, r=0, o='.16'): return rect(x, y, w, h, '#000000', r, fill_opacity=o)
def lite(x, y, w, h, r=0, o='.35'): return rect(x, y, w, h, '#ffffff', r, fill_opacity=o)

INK, PLUM, PLUM2, LAV, GOLD, GOLD2, CREAM = '#231b3f', '#4a3a86', '#5f4ca8', '#a99bff', '#ffc24b', '#e39a22', '#fff3dc'
RED, GREEN, GREEN2, TEAL, SKY, PINK, WOOD, WOOD2 = '#ff6b6b', '#4fc37a', '#2f9a5b', '#35c4c0', '#6fb7ff', '#ff9db0', '#b9764a', '#935833'


def sleep():
    moon = path('M118 14 A30 30 0 1 0 146 56 A24 24 0 1 1 118 14Z', GOLD)
    return [line('M112 0 V12', LAV, 1.6, stroke_opacity='.6'), line('M36 0 V20', LAV, 1.6, stroke_opacity='.6'), line('M66 0 V38', LAV, 1.6, stroke_opacity='.6'),
            moon, circ(108, 40, 3.4, GOLD2, fill_opacity='.55'), circ(116, 58, 2.4, GOLD2, fill_opacity='.55'),
            star(36, 30, 9, CREAM), star(66, 46, 6.5, LAV),
            shadow(96, 74),
            # chồng gối và chăn cuộn
            rect(30, 98, 130, 28, PLUM2, 14), shade(30, 112, 130, 14, 7), path('M44 98 q8 -5 16 0', 'none', stroke=LAV, stroke_width=2),
            rect(44, 74, 100, 28, '#e9e4ff', 14), shade(44, 90, 100, 12, 6, '.10'), lite(56, 79, 40, 4, 2, '.8'),
            line('M50 88 q-6 0 -8 -4 M138 88 q6 0 8 -4', '#cfc6ff', 3)]


def measurements():
    marks = ''.join(rect(116, 14 + i * 9, 16 if i % 5 == 0 else 9, 2.4, INK, 1.2) for i in range(12))
    return [shadow(92, 66),
            rect(108, 4, 34, 122, GOLD, 6), shade(132, 4, 10, 122, 5, '.13'), lite(110, 8, 3, 112, 1.5), marks,
            rect(96, 36, 52, 8, PLUM2, 4), lite(100, 37.6, 26, 2, 1),
            # cuộn thước dây
            line('M58 122 C74 124 84 116 98 121 L104 121', CREAM, 9), line('M66 119 v5 M76 117.6 v5 M86 116.4 v5', RED, 1.6),
            circ(46, 104, 22, TEAL), circ(46, 104, 22, '#000', fill_opacity='.08'), circ(43, 101, 18.5, TEAL), circ(46, 104, 11, CREAM), circ(46, 104, 4.5, PLUM),
            path('M31 93 A20 20 0 0 1 45 84', 'none', stroke='#fff', stroke_width=3, stroke_linecap='round', stroke_opacity='.6')]


def photos():
    return [shadow(104, 44), line('M104 74 L78 125 M104 74 L130 125 M104 74 V122', PLUM, 6), line('M90 103 H118', PLUM, 3.4),
            rect(94, 66, 20, 10, INK, 3),
            rect(66, 24, 76, 46, PLUM2, 10), rect(66, 24, 76, 13, LAV, 6.5), rect(66, 32, 76, 6, LAV), rect(86, 15, 28, 13, LAV, 5), shade(66, 58, 76, 12, 6),
            circ(103, 49, 18, INK), circ(103, 49, 13, SKY), circ(103, 49, 7, INK), circ(97, 43, 3.8, '#fff', fill_opacity='.85'),
            rect(126, 28, 10, 6, GOLD, 2), circ(74, 31, 2.8, RED),
            star(46, 26, 12, GOLD), star(30, 50, 6, CREAM), star(56, 58, 4.5, CREAM)]


def biometrics():
    return [shadow(98, 52),
            rect(92, 92, 12, 28, PLUM), rect(70, 117, 56, 9, PLUM2, 4.5),
            rect(34, 20, 128, 78, INK, 13), rect(40, 26, 116, 66, '#173a48', 8), lite(44, 29, 60, 3, 1.5, '.14'),
            line('M44 64 H68 L74 54 L81 80 L90 38 L98 70 L104 64 H126', '#5ff2c6', 4),
            path('M140 48 c-5 -9 -17 -3 -12 6 c2.6 4.6 8 8 12 11 c4 -3 9.4 -6.4 12 -11 c5 -9 -7 -15 -12 -6Z', RED), circ(133.5, 48.5, 2.2, '#fff', fill_opacity='.8'),
            circ(148, 84, 2.6, '#5ff2c6')]


def nutrition():
    hs = [26, 38, 32, 50, 44, 60, 72]
    cs = [GREEN, GOLD, RED, GREEN, GOLD, RED, GREEN]
    out = [shadow(94, 80), rect(16, 118, 156, 8, PLUM2, 4)]
    for i, (h, c) in enumerate(zip(hs, cs)):
        x = 24 + i * 20.6
        out += [rect(x, 118 - h, 15, h, c, 5), rect(x, 112, 15, 6, c), lite(x + 2.6, 118 - h + 4, 2.8, h - 10, 1.4, '.4'), shade(x + 10.5, 118 - h + 3, 4.5, h - 3, 2, '.10')]
    a = 24 + 6 * 20.6 + 7.5
    return out + [path(f'M{a} 27 c-7 -6 -18 -1 -16 10 c1.4 7 8 12 16 8 c8 4 14.6 -1 16 -8 c2 -11 -9 -16 -16 -10Z', RED), line(f'M{a} 28 q0 -7 3 -10', WOOD2, 2.6),
                  path(f'M{a+3} 20 q7 -8 13 -3 q-5 7 -13 3Z', GREEN), circ(a - 8, 34, 2.8, '#fff', fill_opacity='.65')]


def supplements():
    def jar(x, w, h, c, cap):
        y = 92 - h
        return [rect(x + 4, y - 10, w - 8, 12, cap, 3.5), lite(x + 8, y - 8, 4, 8, 2, '.35'), rect(x, y, w, h, c, 8), shade(x + w - 9, y, 9, h, 5, '.13'), lite(x + 4, y + 5, 3.4, h - 12, 1.7, '.4'),
                rect(x, y + h * .36, w, h * .36, CREAM)]
    return [shadow(94, 74),
            rect(28, 99, 9, 27, WOOD2, 3), rect(150, 99, 9, 27, WOOD2, 3), rect(16, 91, 156, 11, WOOD, 5), lite(20, 92.6, 146, 2.4, 1.2, '.25'),
            *jar(28, 36, 46, PLUM2, LAV), *jar(74, 44, 62, TEAL, INK), *jar(128, 30, 38, RED, CREAM),
            path('M46 61 l-6 9 h5 l-2 8 l8 -11 h-5 l2 -6Z', GOLD2), path('M96 60 q-9 8 0 15 q9 -7 0 -15Z', GREEN2), circ(143, 74, 4.6, RED),
            g('rotate(-28 62 116)', rect(50, 111, 24, 10, GOLD, 5), rect(62, 111, 12, 10, CREAM, 5), rect(61, 111, 6, 10, CREAM))]


def mealPlans():
    cells = ''
    cols = [GREEN, GOLD, RED, SKY, GOLD, GREEN, PINK]
    for i in range(7):
        x, y = 47 + (i % 4) * 24, 42 + (i // 4) * 26
        cells += rect(x, y, 19, 20, '#fff', 5) + circ(x + 9.5, y + 10, 5.6, cols[i]) + circ(x + 7.6, y + 8, 1.7, '#fff', fill_opacity='.7')
    return [shadow(98, 56), line('M56 90 L42 125 M136 90 L150 125', WOOD2, 7),
            rect(32, 10, 130, 90, WOOD, 11), rect(38, 16, 118, 78, CREAM, 7), rect(38, 16, 118, 18, GOLD, 7), rect(38, 26, 118, 8, GOLD), lite(44, 20, 34, 3, 1.5, '.6'),
            cells, rect(119, 68, 28, 20, '#fff', 5, fill_opacity='.0'),
            line('M124 72 v14 M120.5 71 v5 q0 3 3.5 3 q3.5 0 3.5 -3 v-5', PLUM2, 2.4), path('M137 70 q6 1 6 9 h-4 v8', 'none', stroke=PLUM2, stroke_width=2.6, stroke_linecap='round', stroke_linejoin='round')]


def grocery():
    weave = ''.join(line(f'M{40+i*15.4} 78 L{47+i*13.4} 120', WOOD2, 2.4, stroke_opacity='.55') for i in range(8))
    return [shadow(96, 62),
            line('M52 74 C52 18 138 18 138 74', WOOD2, 6.5),
            # bánh mì, cà rốt, rau, sữa
            g('rotate(14 128 46)', rect(118, 14, 20, 66, '#eba35a', 10), line('M122 28 l12 5 M122 40 l12 5 M122 52 l12 5', CREAM, 2.8)),
            rect(82, 32, 28, 48, '#fff', 3), path('M82 34 L96 20 L110 34Z', SKY), rect(82, 34, 28, 11, SKY), shade(102, 34, 8, 44, 0, '.08'), path('M96 52 q-7 7 0 12 q7 -5 0 -12Z', SKY),
            circ(62, 58, 15, GREEN2), circ(52, 66, 12, GREEN), circ(70, 68, 13, GREEN), circ(60, 50, 8, GREEN),
            path('M28 74 H164 L152 119 Q150 126 143 126 H49 Q42 126 40 119Z', WOOD), weave, line('M35 92 H157 M39 107 H153', WOOD2, 2.4, stroke_opacity='.55'),
            rect(24, 68, 144, 12, '#d18e5d', 6), lite(30, 70, 90, 2.6, 1.3, '.35')]


def dumbbell(cx, y, s=1.0, c=PLUM2):
    return g(f'translate({cx} {y}) scale({s})', rect(-26, -3.4, 52, 6.8, '#c9c6d8', 3.4), *[rect(sx * 1 - 5, -h, 10, 2 * h, col, 4) + lite(sx - 3.2, -h + 3, 2.2, 2 * h - 8, 1.1, '.35')
             for sx, h, col in ((-20, 14, c), (20, 14, c), (-30, 10, LAV), (30, 10, LAV))])


def templates():
    rows = ''
    for i, (c, w) in enumerate([(GREEN, 50), (GREEN, 40), ('#d9d2ee', 46)]):
        y = 44 + i * 20
        rows += rect(72, y, 14, 14, c, 4.5) + rect(93, y + 4.4, w, 5.4, PLUM2 if i < 2 else '#c4bae6', 2.7)
        if i < 2: rows += line(f'M75.4 {y+7} l2.8 3 l5 -6', '#fff', 2.4)
    return [shadow(98, 66), line('M76 100 L64 125 M132 100 L144 125', WOOD2, 6.5),
            rect(56, 14, 96, 94, WOOD, 11), rect(63, 24, 82, 78, CREAM, 6), rect(84, 7, 40, 17, INK, 6), circ(104, 14, 3.4, GOLD), rows,
            dumbbell(44, 112, 1.0)]


def history():
    days = ''
    for i in range(12):
        x, y = 53 + (i % 4) * 25, 42 + (i // 4) * 19
        days += rect(x, y, 18, 14, GOLD if i == 0 else '#e4ddf6', 4)
    return [shadow(98, 64),
            rect(94, 98, 8, 24, WOOD2), rect(42, 14, 112, 90, RED, 12), rect(42, 32, 112, 72, CREAM, 10), rect(42, 32, 112, 10, CREAM), shade(42, 92, 112, 12, 6, '.07'),
            rect(66, 6, 7, 17, INK, 3.5), rect(123, 6, 7, 17, INK, 3.5), days, line('M57.5 49 l3.4 3.6 l6 -7', '#fff', 2.8),
            path('M128 126 C112 126 112 100 124 95 H142 C154 100 154 126 138 126Z', PLUM), line('M122 97 C118 78 148 78 144 97', PLUM, 6.5), ell(133, 111, 9, 8, LAV), path('M120 104 q2 -5 6 -6', 'none', stroke='#fff', stroke_width=2.4, stroke_opacity='.45', stroke_linecap='round')]


def week():
    return [shadow(98, 74), rect(26, 52, 8, 74, PLUM, 4), rect(160, 52, 8, 74, PLUM, 4), rect(20, 78, 154, 8, PLUM2, 4), rect(20, 112, 154, 8, PLUM2, 4),
            dumbbell(62, 65, .92, TEAL), dumbbell(130, 65, .92, RED),
            path('M50 112 C40 112 40 95 48 91 H62 C70 95 70 112 60 112Z', GOLD), line('M46 92 C44 80 66 80 64 92', GOLD2, 5), circ(55, 102, 5, CREAM),
            path('M88 112 C78 112 78 98 85 95 H97 C104 98 104 112 94 112Z', LAV), line('M83.5 95 C82 85 100 85 98.500 95', PLUM, 4.4),
            rect(114, 97, 42, 15, GREEN, 7.5), circ(148.500, 104.500, 7.5, GREEN2), circ(148.500, 104.500, 3, CREAM)]


def weekDone():
    flags = ''
    for i, c in enumerate([GOLD, RED, TEAL, LAV, GREEN, GOLD, RED]):
        x = 10 + i * 23.6
        y = 8 + 14 * math.sin(math.pi * (i + .5) / 7)
        flags += path(f'M{x} {y:.1f} h18 l-9 17Z', c)
    return [line('M0 4 Q90 38 180 4', CREAM, 2, stroke_opacity='.7'), flags,
            shadow(98, 42),
            path('M66 60 C44 58 48 88 74 88', 'none', stroke=GOLD2, stroke_width=6), path('M130 60 C152 58 148 88 122 88', 'none', stroke=GOLD2, stroke_width=6),
            path('M64 50 H132 C132 84 118 98 98 98 C78 98 64 84 64 50Z', GOLD), path('M118 50 H132 C132 84 118 98 104 97 C116 88 119 70 118 50Z', '#000', fill_opacity='.12'), lite(71, 55, 5, 24, 2.500, '.55'),
            rect(92, 96, 12, 14, GOLD2), rect(74, 108, 48, 18, PLUM2, 5), rect(86, 113, 24, 7, CREAM, 3), star(98, 69, 12, '#fff'),
            circ(40, 122, 2.600, RED), circ(150, 121, 2.600, TEAL), circ(26, 118, 2.200, GOLD), circ(164, 117, 2.200, LAV)]


def journey():
    return [path('M0 126 C24 92 50 98 72 80 C94 60 112 42 138 42 C162 42 172 88 180 126Z', '#2f8f63'), path('M0 126 C30 106 66 112 98 98 C120 88 132 82 148 83 C166 84 175 106 180 126Z', '#43b57a'),
            path('M34 126 C60 118 58 110 92 107 C124 104 120 92 148 86', 'none', stroke=CREAM, stroke_width=7, stroke_linecap='round', stroke_dasharray='1 13'),
            line('M150 84 V22', WOOD2, 5), path('M152 22 H180 L172 33 L180 44 H152Z', RED), circ(150, 20, 4, GOLD),
            line('M44 124 V78', WOOD2, 6), path('M22 66 H62 L72 74.500 L62 83 H22Z', WOOD), path('M66 88 H30 L22 95 L30 102 H66Z', '#d18e5d'), lite(27, 69, 28, 2.600, 1.300, '.35')]


PLACES = [sleep, measurements, photos, biometrics, nutrition, supplements, mealPlans, grocery, templates, history, week, weekDone, journey]
if __name__ == '__main__':
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    json.dump({'info': {'author': 'xcode', 'version': 1}}, open(f'{out}/Contents.json', 'w'))
    for f in PLACES:
        d = f'{out}/spot_{f.__name__}.imageset'
        os.makedirs(d, exist_ok=True)
        open(f'{d}/{f.__name__}.svg', 'w').write(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">' + ''.join(f()) + '</svg>\n')
        json.dump({'images': [{'filename': f'{f.__name__}.svg', 'idiom': 'universal'}], 'info': {'author': 'xcode', 'version': 1}, 'properties': {'preserves-vector-representation': True}}, open(f'{d}/Contents.json', 'w'), indent=2)
