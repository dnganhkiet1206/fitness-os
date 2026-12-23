"""The engraver's bench: a height map with the tools to raise, cut and set Koa into it.

Bàn khắc khuôn: một bản đồ độ cao 1024 × 1024 cùng các dao: đắp nổi, khắc chìm, đặt mặt Koa kiểu huy hiệu, đặt số.
Mọi hình là SVG tự vẽ (không dùng phông, không dùng hình của ai khác).
"""
import io
import math
import subprocess

import numpy as np
from PIL import Image
from scipy import ndimage as nd
from scipy.sparse import coo_matrix, diags
from scipy.sparse.linalg import spsolve
from skimage import measure

N = 1024
C = 512
YY, XX = np.mgrid[0:N, 0:N]


def raster(body):
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="{N}" height="{N}" viewBox="0 0 {N} {N}"><g fill="#fff">{body}</g></svg>'
    png = subprocess.run(["resvg", "-", "-c"], input=svg.encode(), capture_output=True, check=True).stdout
    return np.asarray(Image.open(io.BytesIO(png)).convert("RGBA"), dtype=np.float32)[..., 3] / 255


def depth(mask):
    return nd.distance_transform_edt(mask > 0.5)


def puff(mask, radius):
    d = np.clip(depth(mask) / radius, 0, 1)
    return nd.gaussian_filter((1 - (1 - d) ** 2) ** 0.5, 1.0)


def swell(mask, power=0.6):
    """Khối phồng mượt: nghiệm Poisson trong mặt nạ (màng căng), từng mảng tự chuẩn hoá về 0…1."""
    q = 4
    small = nd.zoom(nd.gaussian_filter(mask, 1.5), 1 / q, order=1) > 0.5
    n = int(small.sum())
    if n < 12:
        return puff(mask, 6)
    ids = -np.ones(small.shape, int)
    ids[small] = np.arange(n)
    rows, cols = [], []
    for ax, sh in ((0, 1), (0, -1), (1, 1), (1, -1)):
        nb = np.roll(ids, sh, ax)
        ok = small & (nb >= 0)
        rows.append(ids[ok])
        cols.append(nb[ok])
    rows, cols = np.concatenate(rows), np.concatenate(cols)
    a = diags(np.full(n, 4.0)) - coo_matrix((np.ones(len(rows)), (rows, cols)), (n, n))
    u = np.zeros(small.shape)
    u[small] = spsolve(a.tocsc(), np.ones(n))
    lab, count = nd.label(small)
    peak = np.concatenate([[1.0], np.maximum(nd.maximum(u, lab, range(1, count + 1)), 1e-6)])
    v = nd.zoom((u / peak[lab]).clip(0, 1) ** power, q, order=1)[:N, :N]
    edge = np.clip(depth(mask) / 8, 0, 1)
    return nd.gaussian_filter(v * (1 - (1 - edge) ** 2) ** 0.5, 1.6)


# ---------------------------------------------------------------- SVG

def p(d, **a):
    return f'<path d="{d}" ' + " ".join(f'{k.replace("_", "-")}="{v}"' for k, v in a.items()) + "/>"


def line(d, w, cap="round"):
    return p(d, fill="none", stroke="#fff", stroke_width=w, stroke_linecap=cap, stroke_linejoin="round" if cap == "round" else "miter")


def poly(pts):
    return "M" + " L".join(f"{x:.2f} {y:.2f}" for x, y in pts) + " Z"


def circle(x, y, r):
    return f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{r}"/>'


def ring(x, y, r, w):
    return f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{r}" fill="none" stroke="#fff" stroke-width="{w}"/>'


def rect(x, y, w, h, r=0):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}"/>'


def at(body, x=0, y=0, rot=0, k=1, kx=None):
    return f'<g transform="translate({x:.2f} {y:.2f}) rotate({rot:.2f}) scale({kx if kx is not None else k} {k})">{body}</g>'


def flip(s, axis=C):
    return s + f'<g transform="translate({2 * axis} 0) scale(-1 1)">{s}</g>'


def polar(a, r, cx=C, cy=C):
    """`a` độ, 0 = đỉnh, theo chiều kim đồng hồ."""
    return cx + math.sin(math.radians(a)) * r, cy - math.cos(math.radians(a)) * r


def around(n, r, body, cx=C, cy=C, start=0.0, skip=()):
    return "".join(at(body, *polar(start + i * 360 / n, r, cx, cy), start + i * 360 / n) for i in range(n) if i not in skip)


# ---------------------------------------------------------------- vốn hoa văn gothic

def lancet(w, h):
    """Vòm nhọn: chân ở (0, 0), cao h, rộng w."""
    s = h - w * 0.86
    return f"M{-w / 2} 0 L{-w / 2} {-s} A{w} {w} 0 0 1 0 {-h} A{w} {w} 0 0 1 {w / 2} {-s} L{w / 2} 0 Z"


def petal(r0, r1, w):
    """Một ô của cửa sổ hoa hồng, hướng lên: chân hẹp, cạnh thẳng, đầu vòm nhọn."""
    m, a = r1 - w * 0.78, w * 0.98
    return f"M{-w * .5 * r0 / m:.1f} {-r0} L{-w / 2} {-m:.1f} A{a:.1f} {a:.1f} 0 0 1 0 {-r1} A{a:.1f} {a:.1f} 0 0 1 {w / 2} {-m:.1f} L{w * .5 * r0 / m:.1f} {-r0} Q 0 {-r0 - 10} {-w * .5 * r0 / m:.1f} {-r0} Z"


def rose(n, r0, r1, w, stroke, cx=C, cy=C, start=0.0):
    g = line(petal(r0, r1, w), stroke)
    return "".join(at(g, cx, cy, start + i * 360 / n) for i in range(n))


def foil(n, r, cx=0.0, cy=0.0, rot=0.0, spread=0.52):
    """Hoa n thuỳ (tam diệp, tứ diệp…): hợp các hình tròn."""
    rr = r * (1 - spread)
    return circle(cx, cy, r * 0.5) + "".join(circle(*polar(rot + i * 360 / n, r * spread, cx, cy), rr) for i in range(n))


def fleur(k=1.0):
    """Nụ hoa nhọn, đế ở (0, 0), hướng lên."""
    return at(p("M0 0 C -7 -10 -10 -18 -5 -28 C -3 -34 -1 -38 0 -44 C 1 -38 3 -34 5 -28 C 10 -18 7 -10 0 0 Z") +
              p("M-3 -6 C -14 -8 -20 -16 -17 -27 C -12 -24 -7 -20 -3 -6 Z M3 -6 C 14 -8 20 -16 17 -27 C 12 -24 7 -20 3 -6 Z"), k=k)


def star(x, y, r, n=5, inner=0.42, rot=0):
    return p(poly([polar(rot + i * 180 / n, r if i % 2 == 0 else r * inner, x, y) for i in range(2 * n)]))


def leaf(L, w):
    return p(f"M0 0 Q{-w} {-L * .42} 0 {-L} Q{w} {-L * .42} 0 0 Z")


def laurel(r, a0, a1, n, L, cx=C, cy=C):
    """Hai cành nguyệt quế chạy từ dưới lên, theo cung r. Trả (lá, gân)."""
    body, vein = [], []
    for i in range(n):
        a = a0 + (a1 - a0) * i / (n - 1)
        k = 0.78 + 0.32 * math.sin(math.pi * (i + 0.7) / (n + 0.4))
        for side in (1, -1):
            for off, lean in ((10, 32), (-10, -32)):
                x, y = polar(180 - side * a, r + off, cx, cy)
                rot = 180 - side * a - side * 90 + 180 - side * lean + (0 if side > 0 else 0)
                rot = (180 - side * a) + side * (-90) + side * lean
                body.append(at(leaf(L, L * .2), x, y, rot, k))
                vein.append(at(line(f"M0 {-L * .1} L0 {-L * .82}", 2.2), x, y, rot, k))
    return "".join(body), "".join(vein)


def scroll(size=100, turns=1.35, leaves=7):
    """Dây lá cuộn phục hưng: thân ở (0, 0) chạy lên rồi cuộn về phải, lá mọc phía ngoài, một hạt ở tâm."""
    pts, out = [], []
    n = 60
    for i in range(n + 1):
        t = i / n
        a = math.pi + t * turns * 2 * math.pi
        rad = size * 0.5 * (1 - t) ** 0.85 + size * 0.07
        pts.append((size * 0.57 + math.cos(a) * rad, -size * 0.45 + math.sin(a) * rad))
    out.append(line("M0 0 Q 0 " + f"{-size * .2:.1f} {pts[0][0]:.1f} {pts[0][1]:.1f} L" + " L".join(f"{x:.1f} {y:.1f}" for x, y in pts[1:]), size * .06))
    for i in range(leaves):
        k = int((i + .4) / leaves * n * .74)
        (x, y), (x2, y2) = pts[k], pts[k + 1]
        rot = math.degrees(math.atan2(y2 - y, x2 - x)) + 90 - 42
        out.append(at(leaf(size * (.30 - .022 * i), size * .085), x, y, rot))
    out.append(circle(*pts[-1], size * .085))
    out.append(at(leaf(size * .30, size * .08), 0, -size * .06, 52) + at(leaf(size * .24, size * .07), 0, -size * .02, -48))
    return "".join(out)


def flutes(n, w, h):
    """Dãy rãnh đứng đầu tròn, chân ở y = 0, giữa ở x = 0."""
    return "".join(rect((i - (n - 1) / 2) * w - w * .28, -h, w * .56, h, w * .28) for i in range(n))


def cloud(k=1.0):
    """Mây Việt: ba cuộn tròn và đuôi vuốt dài về phải. Khung chừng 200 × 80, chân ở y = 0."""
    curl = lambda x, y, r, w=8: line(f"M{x + r} {y} A{r} {r} 0 1 0 {x} {y + r} A{r * .62:.1f} {r * .62:.1f} 0 1 0 {x - r * .5:.1f} {y - r * .1:.1f}", w)
    return at(curl(-52, -26, 26) + curl(0, -44, 34) + curl(50, -24, 24) + line("M-84 0 L70 0 Q 120 0 156 -20", 8) + line("M-40 16 L60 16 Q 96 16 122 4", 7), k=k)


def banner(x, y, w, h):
    """Dải băng phục hưng: thân cong nhẹ, hai đuôi gấp ra sau. Trả (đuôi, thân)."""
    t = h * .28
    tails = flip(p(f"M{x + w / 2 - h * .35} {y - h / 2 + t} L{x + w / 2 + h * .75} {y - h / 2 + t} L{x + w / 2 + h * .42} {y + t} L{x + w / 2 + h * .75} {y + h / 2 + t} L{x + w / 2 - h * .35} {y + h / 2 + t} Z"), x)
    body = p(f"M{x - w / 2} {y - h / 2} Q {x} {y - h / 2 - t} {x + w / 2} {y - h / 2} L{x + w / 2} {y + h / 2} Q {x} {y + h / 2 - t} {x - w / 2} {y + h / 2} Z")
    return tails, body


def koa_shape(x, y, s, tilt=0, gear=None):
    """Bóng đầu Koa, để ghép vào dáng ngoài."""
    return f'<g transform="translate({x} {y}) rotate({tilt}) scale({s}) translate(-120 -104)">{mirror(p(EAR))}{p(HEAD)}{p(TUFT)}' + "".join(p(g[0]) for g in GEAR.get(gear, [])) + "</g>"


def grow(svg, px):
    """Mặt nạ của `svg` nới ra `px`: chừa một gờ quanh hình."""
    m = (raster(svg) if isinstance(svg, str) else svg) > .5
    return np.clip(px + .5 - nd.distance_transform_edt(~m), 0, 1).astype(np.float32)


def join(*parts):
    return np.maximum.reduce([raster(q) if isinstance(q, str) else q for q in parts])


# ---------------------------------------------------------------- chữ số khắc: nét thẳng, đầu vát, vẽ riêng

GLYPH = {
    "0": (44, "M22 0 L40 14 L40 86 L22 100 L4 86 L4 14 Z"), "1": (22, "M0 20 L18 4 L18 104"), "2": (46, "M4 26 L4 14 L20 0 L42 14 L42 34 L4 100 L48 100"),
    "3": (44, "M2 0 L42 0 L22 40 L40 54 L40 86 L22 100 L2 86"), "4": (50, "M36 104 L36 0 L2 74 L52 74"), "5": (44, "M42 0 L6 0 L6 44 L24 38 L42 52 L42 84 L22 100 L2 86"),
    "6": (44, "M36 -2 L4 52 L4 86 L22 100 L40 86 L40 58 L22 44 L6 56"), "7": (44, "M0 0 L42 0 L14 104"),
    "8": (44, "M22 46 L6 34 L6 13 L22 0 L38 13 L38 34 L22 46 L40 60 L40 87 L22 100 L4 87 L4 60 Z"),
    "K": (46, "M4 -4 L4 104 M46 -2 L6 58 M20 40 L48 102"), "P": (44, "M4 104 L4 0 L26 0 L42 14 L42 42 L26 56 L4 56"), "R": (46, "M4 104 L4 0 L26 0 L42 14 L42 40 L26 54 L4 54 M24 54 L46 102"),
}


def text(label, x, y, size, w=17):
    gap = 27
    total = sum(GLYPH[c][0] for c in label) + gap * (len(label) - 1)
    k, cur, out = size / 108, -total / 2, []
    for c in label:
        # ngòi vát 40° kéo dọc nét: thân dày, nét nối mảnh như chữ chép tay trung cổ
        nib = p(GLYPH[c][1], fill="none", stroke="#fff", stroke_width=8, stroke_linejoin="miter", stroke_miterlimit=3)
        out.append("".join(at(nib, cur + q * .77, -q * .64) for q in np.linspace(-w * .62, w * .62, 9)))
        cur += GLYPH[c][0] + gap
    return at("".join(out), x, y - size, 0, k)


# ---------------------------------------------------------------- Koa huy hiệu (hộp 240 × 180, tâm 120, 100)

def _ear():
    """Tai koala: tròn, to, viền là chín chùm lông ngắn cuộn cùng một chiều như viền lá gothic."""
    cx, cy, r, n = 47, 58, 37, 9
    a0, a1 = -172, 62
    step = (a1 - a0) / n
    x, y = polar(a0, r, cx, cy)
    d = f"M{x:.1f} {y:.1f} "
    for i in range(n):
        a = a0 + i * step
        c1, tip, c2, nxt = polar(a + step * .28, r + 9, cx, cy), polar(a + step * .86, r + 8, cx, cy), polar(a + step * .92, r + 2, cx, cy), polar(a + step, r, cx, cy)
        d += f"Q{c1[0]:.1f} {c1[1]:.1f} {tip[0]:.1f} {tip[1]:.1f} Q{c2[0]:.1f} {c2[1]:.1f} {nxt[0]:.1f} {nxt[1]:.1f} "
    return d + "L100 70 L70 104 Z"


EAR = _ear()
EAR_IN = "M52 34 C 68 34 78 46 77 60 C 76 74 65 83 52 82 C 38 81 28 72 29 57 C 30 43 39 34 52 34 Z"
HEAD = ("M120 36 C 158 34 188 54 197 88 C 201 104 202 118 200 130 C 203 134 205 138 209 141 C 204 143 199 144 196 146 C 194 152 194 156 196 161 "
        "C 188 160 181 161 176 165 C 162 178 142 184 120 184 C 98 184 78 178 64 165 C 59 161 52 160 44 161 C 46 156 46 152 44 146 C 41 144 36 143 31 141 "
        "C 35 138 37 134 40 130 C 38 118 39 104 43 88 C 52 54 82 34 120 36 Z")
TUFT = "M104 42 C 99 35 98 28 100 21 C 105 25 109 28 112 32 C 112 24 115 17 122 11 C 124 18 126 25 126 32 C 130 28 134 25 140 24 C 139 31 137 37 133 42 Z"
NOSE = "M120 82 C 136 82 146 95 146 114 C 146 132 135 144 120 145 C 105 144 94 132 94 114 C 94 95 104 82 120 82 Z"
NOSTRIL = "M103 126 C 104 119 113 119 114 126 C 113 132 105 133 103 126 Z"
BROW = "M98 86 C 90 78 76 76 64 83 C 74 82 88 86 95 94 Z"
ALMOND = "M61 107 A15.5 15.5 0 1 1 92 107 A15.5 15.5 0 1 1 61 107 Z"


def mirror(s):
    return s + f'<g transform="translate(240 0) scale(-1 1)">{s}</g>'


# Nét mặt: mỗi mắt là (tên, nhìn ngang, nhìn dọc). Toạ độ là mắt trái; mắt phải lật gương.
EX, EY = 76.5, 107
LINES = {
    "happy": "M59 114 Q 76 90 94 113", "closed": "M59 105 Q 76 122 93 106", "squint": "M62 95 L91 108 L62 120",
}
BROWS = {
    "up": "M60 80 Q 75 69 91 78", "firm": "M58 82 L95 92", "soft": "M59 86 Q 72 76 92 76", "none": "",
}
# (nét khắc, lòng miệng, phần nổi trong miệng)
MOUTH = {
    "none": ("", "", ""),
    "still": ("M120 146 L120 154 M103 159 L137 159", "", ""),
    "smile": ("M120 146 L120 153 M95 152 Q107 166 120 154 Q133 166 145 152", "", ""),
    "smirk": ("M120 146 L120 153 M100 161 Q126 166 147 150", "", ""),
    "serene": ("M120 146 L120 152 M106 156 Q120 164 134 156", "", ""),
    "laugh": ("M120 146 L120 150 M90 149 Q120 159 150 149", "M95 152 Q120 161 145 152 Q142 181 120 181 Q98 181 95 152 Z", '<ellipse cx="120" cy="177" rx="14" ry="7"/>'),
    "teeth": ("M120 146 L120 150", "M95 151 Q120 158 145 151 Q144 170 120 171 Q96 170 95 151 Z", p("M99 155 Q120 161 141 155 L139 164 Q120 168 101 164 Z")),
    "grit": ("M120 146 L120 150", "M97 152 L143 152 Q147 161 143 170 L97 170 Q93 161 97 152 Z", "".join(rect(x, 155, 8, 12, 2) for x in (99, 109.5, 120, 130.5))),
    "oh": ("M120 146 L120 151", "M120 154 C 125 154 127 157 127 161 C 127 166 124 168 120 168 C 116 168 113 166 113 161 C 113 157 115 154 120 154 Z", ""),
    "whistle": ("M120 146 L120 151 M146 150 l10 -6 M149 158 l12 -1", "M134 151 C 140 151 143 154 143 158 C 143 163 139 165 134 165 C 129 165 126 163 126 158 C 126 154 129 151 134 151 Z", ""),
    "tongue": ("M120 146 L120 153 M95 152 Q107 166 120 154 Q133 166 145 152", "M108 159 Q120 153 132 159 L131 172 Q128 182 120 182 Q112 182 109 172 Z", p("M111 162 Q120 157 129 162 L128 172 Q126 179 120 179 Q114 179 112 172 Z")),
    "lick": ("M120 146 L120 153 M96 153 Q120 167 146 150", "M134 153 Q147 144 156 151 Q161 160 151 165 Q141 168 134 160 Z", p("M137 155 Q147 148 153 153 Q156 159 149 162 Q141 164 137 159 Z")),
    "chew": ("M120 146 L120 152 M98 157 Q112 150 122 157 Q132 163 142 154", "", ""),
}


def hatch():
    """Lông khắc theo hàng, toả từ sống mũi, đều như nét khắc trên tiền."""
    out = []
    for row, (f, n, L) in enumerate(((0.60, 26, 9), (0.74, 34, 10), (0.88, 42, 10))):
        for i in range(n):
            a = (i + 0.5 * (row % 2)) * 360 / n
            x, y = 120 + math.sin(math.radians(a)) * 78 * f, 108 - math.cos(math.radians(a)) * 74 * f
            if 50 < x < 190 and 78 < y < 176:
                continue
            dx, dy = math.sin(math.radians(a)) * L, -math.cos(math.radians(a)) * L
            out.append(line(f"M{x:.1f} {y:.1f} q{dx * .5 - dy * .18:.1f} {dy * .5 + dx * .18:.1f} {dx:.1f} {dy:.1f}", 2.1))
    return "".join(out)


HATCH = hatch()
EAR_CUT = "".join(line(f"M{polar(a, 31, 47, 58)[0]:.1f} {polar(a, 31, 47, 58)[1]:.1f} L{polar(a + 6, 41, 47, 58)[0]:.1f} {polar(a + 6, 41, 47, 58)[1]:.1f}", 2.2) for a in range(-165, 60, 13))
EAR_FAN = "".join(line(f"M{polar(a, 7, 58, 66)[0]:.1f} {polar(a, 7, 58, 66)[1]:.1f} L{polar(a, 22, 55, 61)[0]:.1f} {polar(a, 22, 55, 61)[1]:.1f}", 2.2) for a in range(-150, 60, 30))

GEAR = {  # (mặt nạ, độ cao, nét khắc)
    "helm": [("M36 92 C 34 34 74 0 112 -8 L120 -30 L128 -8 C 166 0 206 34 204 92 Q 164 64 128 66 L126 84 L120 92 L114 84 L112 66 Q 76 64 36 92 Z", .15,
              "M112 -6 L112 62 M128 -6 L128 62 M40 78 Q 78 50 110 52 M200 78 Q 162 50 130 52")],
    "band": [("M43 92 C 60 62 92 54 120 54 C 148 54 180 62 197 92 L 200 74 C 178 46 148 38 120 38 C 92 38 62 46 40 74 Z", 0.09, "M44 82 C 64 54 94 46 120 46 C 146 46 176 54 196 82")],
    "crown": [("M72 52 L 62 6 L 88 26 L 98 -6 L 120 18 L 142 -6 L 152 26 L 178 6 L 168 52 Q 120 36 72 52 Z", 0.15, "M75 44 Q120 28 165 44 M88 26 L92 38 M120 18 L120 32 M152 26 L148 38")],
    "chef": [("M78 38 Q 42 28 54 0 Q 68 -22 94 -14 Q 120 -40 146 -14 Q 172 -22 186 0 Q 198 28 162 38 Z", 0.14, "M98 30 L 94 4 M120 28 L120 -2 M142 30 L146 4"),
             ("M74 58 Q 120 42 166 58 L 164 32 Q 120 18 76 32 Z", 0.10, "M76 50 Q120 34 164 50")],
}


class Die:
    """Một khuôn đúc. Dáng ngoài là bất kỳ hình nào (ghép từ SVG hay mặt nạ), được đục thủng.

    `rim`: plain · bead · rope · dart. `tone`: 1 = kim loại phụ. `gem`: đá quý. `dark`: rãnh đọng lớp sẫm.
    """

    def __init__(self, outline, rim="plain", holes=None, rimw=30.0, lip=11.0):
        outer = raster(outline) if isinstance(outline, str) else outline
        cut = None if holes is None else (raster(holes) if isinstance(holes, str) else holes)
        self.edge = (outer if cut is None else outer * (1 - cut)).astype(np.float32)
        d0 = depth(outer)
        self.d = depth(self.edge)
        self.rimw = rimw

        def dome(d, w):
            t = np.clip(d / w, 0, 1)
            return t, np.sqrt(np.clip(1 - np.abs(2 * t - 1) ** 2.4, 0, 1))

        t, dm = dome(d0, rimw)
        h = np.where(d0 < rimw, np.where(t < .5, .36, .27) + np.where(t < .5, .32, .41) * dm, .25)
        inner = np.zeros((N, N), np.float32)
        if cut is not None:  # gờ mảnh quanh lỗ thủng
            dh = nd.distance_transform_edt(cut < .5)
            t2, dm2 = dome(dh, lip)
            lipm = (dh < lip) & (d0 >= rimw)
            h = np.where(lipm, np.where(t2 < .5, .30, .27) + np.where(t2 < .5, .22, .25) * dm2, h)
            inner = (dh < lip + 1).astype(np.float32)
        s, total = self._along(outer)
        band = (d0 < rimw)
        if rim == "rope":
            n = max(8, round(total / 30))
            h = h + .06 * np.cos((s / total * n + d0 / 26) * 2 * math.pi) * np.clip(dm * 1.6 - .5, 0, 1) * band
        self.field = (np.clip((d0 - rimw - 1) / 2, 0, 1) * (1 - inner)).astype(np.float32)
        self.h = np.where(self.edge > .5, h, 0).astype(np.float32)
        self.relief = np.where((d0 < rimw + 2) | (inner > 0), 1, 0).astype(np.float32)
        self.dark = np.zeros((N, N), np.float32)
        self.tone = (band * (1.0 if rim == "rope" else 0.0)).astype(np.float32)
        self.gem = np.zeros((N, N), np.float32)
        self.ground = .25
        if rim == "rivet":  # đai sắt đóng đinh
            n = max(6, round(total / 92))
            ph = np.abs(((s / total * n) % 1) - .5) * total / n * np.clip(1 - rimw / 1400, .5, 1)
            flat = np.clip(np.minimum(d0, rimw - d0) / 7, 0, 1)
            self.h = np.where(band & (self.edge > .5), .30 + .20 * np.sqrt(1 - (1 - flat) ** 2), self.h).astype(np.float32)
            b = np.sqrt(np.clip(1 - ((d0 - rimw / 2) ** 2 + ph ** 2) / (rimw * .27) ** 2, 0, 1)) * band
            self.h += .10 * b
            self.dark = np.maximum(self.dark, .7 * (np.abs(np.hypot(d0 - rimw / 2, ph) - rimw * .32) < 2.2) * band).astype(np.float32)
            self.tone = (b > .1).astype(np.float32)
        if rim in ("bead", "dart"):
            r, step = rimw + (15 if rim == "bead" else 20), (24 if rim == "bead" else 40)
            n = max(8, round(total / step))
            ph = np.abs(((s / total * n) % 1) - .5) * total / n * np.clip(1 - r / 700, .5, 1)
            near = np.abs(d0 - r)
            if rim == "bead":
                b = np.sqrt(np.clip(1 - (near ** 2 + ph ** 2) / 70, 0, 1))
            else:  # trứng và mũi tên, gờ phục hưng
                b = np.sqrt(np.clip(1 - (near / 14) ** 2 - (ph / 11) ** 2, 0, 1))
            b = b * self.field
            self.h += (.07 if rim == "bead" else .10) * b
            self.relief = np.maximum(self.relief, (b > .1) * .95)
            self.tone = np.maximum(self.tone, (b > .1) * 1.0).astype(np.float32)

    @staticmethod
    def _along(outer):
        """Độ dài cung của điểm mép gần nhất: cho vành xoắn và hạt cách đều trên mọi dáng."""
        c = max(measure.find_contours(np.pad(outer, 1), .5), key=len) - 1
        seg = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(c, axis=0).T))])
        lab = np.full((N, N), -1.0)
        ij = np.clip(np.round(c).astype(int), 0, N - 1)
        lab[ij[:, 0], ij[:, 1]] = seg
        idx = nd.distance_transform_edt(lab < 0, return_distances=False, return_indices=True)
        return lab[idx[0], idx[1]], seg[-1]

    def engrave(self, kind, x=C, y=C, deep=.016, n=96):
        """Vân khắc máy (guilloché) trên phần nền còn trống. Gọi sau cùng."""
        r, a = np.hypot(XX - x, YY - y), np.arctan2(YY - y, XX - x)
        if kind == "sun":  # tia mảnh như mặt số đồng hồ
            v = np.cos(a * n) * np.clip(r / 130, 0, 1)
        elif kind == "wave":  # rãnh tiện đồng tâm như mặt bánh tạ
            v = np.cos(r * 2 * math.pi / 13)
        elif kind == "lattice":  # nhám trám nhỏ như tay cầm đòn tạ
            u, w = (XX - x + (YY - y)) * math.pi / 15, (XX - x - (YY - y)) * math.pi / 15
            v = np.minimum(np.cos(2 * u), np.cos(2 * w)) + .35
        elif kind == "flow":  # sọc chéo đánh xước
            v = np.cos((XX * .5 + YY * .866) * 2 * math.pi / 13)
        elif kind == "hammer":  # nền rèn búa, chỉ còn vết lõm (thêm ở `maps`)
            v = np.zeros((N, N))
        elif kind == "mail":  # áo giáp xích: vòng đan so le
            j = np.floor((YY - y) / 15)
            u = (XX - x + (j % 2) * 11) % 22 - 11
            w = (YY - y) % 15 - 7.5
            v = 1.6 * np.exp(-((np.hypot(u, w * 1.15) - 8) / 2.3) ** 2) - .6
        elif kind == "plank":  # ván gỗ ghép
            u = (XX - x + 38) % 76
            grain = np.cos((XX + 5 * np.sin(YY / 47 + np.floor((XX - x + 38) / 76) * 2.1)) * 2 * math.pi / 9)
            v = .45 * grain - 3.2 * np.exp(-((u - 38) / 38 - np.sign(u - 38)) ** 2 * 260)
        else:
            raise KeyError(kind)
        free = np.clip(1 - nd.gaussian_filter(np.maximum(self.relief, self.gem), 2.5) * 2.2, 0, 1) * self.field
        self.h = (self.h + deep * v * free).astype(np.float32)
        self.dark = np.maximum(self.dark, .30 * np.clip(-v, 0, 1) * free)
        return self

    def facet(self, tri, z):
        """Mặt cắt của đá: tam giác nghiêng, cao độ ba đỉnh là `z`."""
        (x0, y0), (x1, y1), (x2, y2) = tri
        den = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
        a = ((y1 - y2) * (XX - x2) + (x2 - x1) * (YY - y2)) / den
        b = ((y2 - y0) * (XX - x2) + (x0 - x2) * (YY - y2)) / den
        m = (np.minimum(np.minimum(a, b), 1 - a - b) >= -.002) & (self.field > .5)
        self.h = np.where(m, self.ground + a * z[0] + b * z[1] + (1 - a - b) * z[2], self.h).astype(np.float32)
        self.relief = np.where(m, 1, self.relief).astype(np.float32)
        self.gem = np.where(m, 1, self.gem).astype(np.float32)
        return self

    def jewel(self, x, y, r, kx=1.0):
        """Đá quý mặt cabochon trong ổ bốn chấu."""
        self.up(f'<ellipse cx="{x}" cy="{y}" rx="{(r + 9) * kx}" ry="{r + 9}"/>', .16, 8, on=True, tone=1)
        for a in (45, 135, 225, 315):
            q = polar(a, r + 5, x, y)
            self.up(circle(x + (q[0] - x) * kx, q[1], max(3.5, r * .2)), .10, 5, on=True, tone=1)
        m = raster(f'<ellipse cx="{x}" cy="{y}" rx="{r * kx}" ry="{r}"/>') * self.field
        q = np.clip(1 - (((XX - x) / (r * kx)) ** 2 + ((YY - y) / r) ** 2), 0, 1)
        top = self.h[int(y), int(x)]
        self.h = np.where(m > .5, top - .03 + .0042 * r * np.sqrt(q), self.h).astype(np.float32)
        self.gem = np.maximum(self.gem, m)
        self.tone, self.dark = self.tone * (1 - m), self.dark * (1 - m)
        return self

    def up(self, svg, height=0.10, radius=9, soft=False, on=False, halo=0, clip=None, tone=0, over=False):
        """Đắp nổi. `on`: chồng lên hình đang có; `halo`: dọn nền quanh hình."""
        area = (self.edge > .5).astype(np.float32) if over else self.field
        m = raster(svg) * area
        if clip is not None:
            m = m * raster(clip)
        if halo:
            g = np.clip(nd.gaussian_filter(nd.binary_dilation(m > .5, iterations=halo).astype(np.float32), 1.5), 0, 1) * area
            self.h = self.h * (1 - g) + np.minimum(self.h, self.ground - .015) * g
            self.relief, self.dark, self.tone, self.gem = self.relief * (1 - g), self.dark * (1 - g), self.tone * (1 - g), self.gem * (1 - g)
        f = swell(m, .55) if soft else puff(m, radius)
        base = np.maximum(nd.gaussian_filter(self.h, 12), self.ground) if on else self.ground
        self.h = np.where(m > .5, np.maximum(0 if halo else self.h, base + .02 + height * f), self.h)
        self.relief = np.maximum(self.relief, m)
        self.dark = self.dark * (1 - m)
        self.tone = self.tone * (1 - m) + tone * m
        return self

    def cut(self, svg, deep=0.04, radius=4, ink=0.7, clip=None):
        m = raster(svg) * self.field
        if clip is not None:
            m = m * raster(clip)
        self.h = self.h - deep * puff(m, radius)
        self.dark = np.maximum(self.dark, m * ink)
        return self

    def sink(self, svg, deep=0.05):
        """Hạ nền trong một vùng (ô cửa)."""
        m = nd.gaussian_filter(raster(svg), 2) * self.field
        self.h = self.h - deep * m
        return self

    def number(self, label, x, y, size, halo=0, tone=1):
        """Số nổi trên mặt đang có (nền, dải băng, thân bình…), vát mép."""
        area = (self.edge > .5).astype(np.float32)
        m = raster(text(label, x, y, size)) * area
        g = np.clip(nd.gaussian_filter(nd.binary_dilation(m > .5, iterations=halo or 5).astype(np.float32), 1.5), 0, 1) * area
        if halo:  # khoét ô phẳng cho số
            self.h = self.h * (1 - g) + np.minimum(self.h, self.ground) * g
            self.relief, self.tone = self.relief * (1 - g), self.tone * (1 - g)
        floor = nd.gaussian_filter(self.h, 7)
        self.dark = np.maximum(self.dark * (1 - g), (0 if halo else .6) * np.clip(g - m, 0, 1))
        self.h = np.where(m > .5, floor + .02 + .13 * puff(m, 9 * size / 120), self.h).astype(np.float32)
        self.relief = np.maximum(self.relief, m)
        self.tone = self.tone * (1 - m) + tone * m
        self.gem = self.gem * (1 - m)
        return self

    def koa(self, x, y, s, eyes=("open", 0, 0), mouth="still", brows="none", tilt=0, gear=None, clip=None, face=True, halo=9, over=True, bare=False, tone=0):
        """Đầu Koa kiểu huy hiệu: tai tròn viền lông cuộn, mũi lớn sẫm, mắt hạt, lông khắc theo hàng."""
        pose = f'translate({x} {y}) rotate({tilt}) scale({s}) translate(-120 -104)'
        area = (self.edge > .5).astype(np.float32) if over else self.field
        if clip is not None:
            area = area * raster(clip)

        def k(body):
            return raster(f'<g transform="{pose}">{body}</g>') * area

        amp = 0.42 + 0.58 * min(1, s / 2.6)
        ears, head = k(mirror(p(EAR))), k(p(HEAD) + p(TUFT))
        whole = np.maximum(ears, head)
        if bare:  # chỉ khắc nét mặt lên hình đang có (thân cúp…)
            ears, head = ears * 0, np.ones((N, N), np.float32)
            whole = whole * 0
        g = np.clip(nd.gaussian_filter(nd.binary_dilation(whole > .5, iterations=halo).astype(np.float32), 1.5), 0, 1) * area
        self.h = self.h * (1 - g) + np.minimum(self.h, self.ground - .015) * g
        self.relief, self.dark, self.tone, self.gem = (q * (1 - g) for q in (self.relief, self.dark, self.tone, self.gem))
        z = self.ground
        h = np.where(ears > .5, z + .03 + .20 * amp * swell(ears, .5), self.h)
        h = h - (0 if bare else .15) * amp * swell(k(mirror(p(EAR_IN))), .5)
        if not bare:
            h = np.where(head > .5, z + .06 + .31 * amp * swell(head, .55), h)
        dark, worn = np.zeros((N, N), np.float32), np.zeros((N, N), np.float32)

        def spot(px, py, rx, ry, v):
            c, sn = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
            dx, dy = (px - 120) * s, (py - 104) * s
            qx, qy = x + c * dx - sn * dy, y + sn * dx + c * dy
            return v * np.exp(-(((XX - qx) / (rx * s)) ** 2 + ((YY - qy) / (ry * s)) ** 2))

        hm = np.clip(nd.gaussian_filter(head, max(2, 3 * s)) * 2 - 1, 0, 1)
        for q in () if not face else ((120, 146, 36, 22, .07), (64, 140, 24, 20, .05), (176, 140, 24, 20, .05), (80, 104, 24, 16, -.06), (160, 104, 24, 16, -.06)):
            h = h + spot(*q) * amp * hm
        if face:
            left, right = (eyes if isinstance(eyes[0], tuple) else (eyes, eyes))
            fat = 1.0 if s > 1.3 else 1.22  # mặt nhỏ thì nét đậm hơn cho khỏi mất

            def pair(f):
                """Vẽ mắt trái, rồi mắt phải lật gương; hướng nhìn thì không lật."""
                a, b = f(*left), f(right[0], -right[1], right[2])
                return a + f'<g transform="translate(240 0) scale(-1 1)">{b}</g>'

            def white(n, *_):
                if n in LINES:
                    return ""
                top = {"focus": 95, "sleepy": 106}.get(n)
                return circle(EX, EY, 18) if top is None else p(f"M{EX - 17.5} {top} L{EX + 17.5} {top} A18 18 0 0 1 {EX - 17.5} {top} Z")

            def iris(n, dx, dy):
                if n in LINES:
                    return ""
                if n == "star":
                    return star(EX, EY, 17, 5, .48)
                return circle(EX + dx * .8, EY + dy * .8 + (1.5 if n in ("focus", "sleepy") else 0), 15.2)

            def spark(n, dx, dy):
                return "" if n in LINES or n == "star" else circle(EX + dx * .8 - 4.5, EY + dy * .8 - 4, 4.6) + circle(EX + dx * .8 + 5, EY + dy * .8 + 5, 2)

            def lid(n, *_):
                if n in LINES:
                    return line(LINES[n], 5.8 * fat)
                y0 = {"focus": 95, "sleepy": 106}.get(n)
                if n == "star":
                    return ""
                # mí trên ôm tròng: mắt mở mà dịu, không trợn
                return line(f"M{EX - 20} {y0 + 1} Q {EX} {y0 - 5} {EX + 20} {y0 + 1}" if y0 else f"M{EX - 20} {EY - 4} Q {EX - 13} {EY - 21} {EX + 1} {EY - 20} Q {EX + 15} {EY - 19} {EX + 20} {EY - 3}", (5 if y0 else 5.4) * fat)

            ball = k(pair(white))
            if ball.any():
                rim_ = (nd.binary_dilation(ball > .5, iterations=max(2, int(2.2 * s))) & ~(ball > .5)).astype(np.float32)
                ir = k(pair(iris)) * ball
                sp = k(pair(spark)) * ir
                h = h + .05 * amp * puff(ball, 7 * s) - .06 * amp * puff(ir, 5 * s) + .07 * amp * puff(sp, 2 * s)
                dark = np.maximum(dark, np.maximum(ir - sp, .12 * rim_))
            ld = k(pair(lid))
            h = h - .06 * amp * puff(ld, 2.4 * s)
            dark = np.maximum(dark, ld)
            for side, b in enumerate(brows if isinstance(brows, tuple) else (brows, brows)):
                if BROWS[b]:
                    g_ = line(BROWS[b], 6.5 * fat)
                    bm = k(g_ if side == 0 else f'<g transform="translate(240 0) scale(-1 1)">{g_}</g>')
                    h = h + .055 * amp * puff(bm, 3.2 * s)
                    dark = np.maximum(dark, .5 * np.clip(nd.gaussian_filter(bm, 2) - bm, 0, 1))
            nose = k(p(NOSE))
            h = h + .14 * amp * swell(nose, .55)
            dark = np.maximum(dark, .50 * nose)  # mũi sẫm: nét nhận ra koala ở mọi cỡ
            holes = k(mirror(p(NOSTRIL)))
            h = h - .05 * amp * puff(holes, 3 * s)
            dark = np.maximum(dark, holes * .9)
            cutm, hollow, inner = MOUTH[mouth]
            if cutm:
                mo = k(line(cutm, 4.4 * fat))
                h = h - .055 * amp * puff(mo, 2.2 * s)
                dark = np.maximum(dark, mo * .95)
            if hollow:
                ho = k(p(hollow))
                h = h - .09 * amp * puff(ho, 5 * s)
                dark = np.maximum(dark, ho)
                if inner:
                    t_ = k(inner) * ho
                    h = h + .09 * amp * puff(t_, 4 * s)
                    dark = dark * (1 - .92 * t_)
            fine = s > 1.35 and not bare
            if fine:
                fur = k(HATCH) * (head > .5)
                h = h - .020 * fur
                dark = np.maximum(dark, .28 * fur)
        if s > 1.0:
            e = k(mirror(EAR_CUT + EAR_FAN)) * (ears > .5) * (head < .5)
            h = h - .020 * e
            dark = np.maximum(dark, .3 * e)
        for d_, height, cut in GEAR.get(gear, []):
            gm = k(p(d_))
            under = nd.gaussian_filter(np.where(whole > .5, h, z + .12), 7 * s)
            h = np.where(gm > .5, np.maximum(under, z + .16) + height * amp * swell(gm, .5), h)
            dark = dark * (1 - gm)
            whole = np.maximum(whole, gm)
            worn = np.maximum(worn, gm)
            c = k(line(cut, 2.6)) * gm
            h = h - .03 * amp * c
            dark = np.maximum(dark, .5 * c)
        self.h = h.astype(np.float32)
        self.relief = np.maximum(self.relief, whole)
        self.dark = np.maximum(self.dark * (1 - whole), dark)
        self.tone = np.maximum(self.tone * (1 - whole) + tone * whole * (1 - worn), worn)
        return self

    def maps(self):
        rng = np.random.default_rng(int(self.edge.sum()))
        bumpy = lambda q: (lambda g: g / np.abs(g).max())(nd.gaussian_filter(rng.standard_normal((N, N)), q))
        metal = 1 - self.gem
        # vết búa trên nền, mặt nổi mòn nhẹ; vài vết xước mảnh
        worn = (.020 * bumpy(15) + .008 * bumpy(5)) * (1 - .72 * self.relief) + .004 * bumpy(9) * self.relief
        cuts = "".join(line(f"M{x:.0f} {y:.0f} l{math.cos(a) * L:.0f} {math.sin(a) * L:.0f}", w) for x, y, a, L, w in
                       zip(rng.uniform(0, N, 34), rng.uniform(0, N, 34), rng.normal(-.7, .5, 34), rng.uniform(30, 130, 34), rng.uniform(.8, 1.7, 34)))
        h = nd.gaussian_filter(self.h + (worn - .006 * raster(cuts)) * metal, .7) * (self.edge > .5)
        return {n: a.astype(np.float32) for n, a in dict(h=h, relief=self.relief.clip(0, 1), dark=self.dark.clip(0, 1), tone=self.tone.clip(0, 1),
                                                         gem=self.gem.clip(0, 1), edge=self.edge, field=self.field).items()}
