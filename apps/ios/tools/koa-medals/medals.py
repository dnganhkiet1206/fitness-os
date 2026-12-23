"""The 29 medals. The silhouette itself is the achievement; no two share a shape or a Koa expression.

29 huy chương (Kiệt 22–23/12: đúc nguyên khối, pha gothic, phục hưng và hiện đại, tỷ lệ tự do, hình dáng nói lên thành tích,
mỗi Koa một nét mặt, có cái chỉ là ẩn dụ hay một góc nhỏ; vài cái mang hoa văn Việt Nam).
Hoa văn Việt Nam: streak_14 trống đồng Ngọc Lũ (đúng mười bốn tia) và chim Lạc · water_7 hoa sen · streak_60 Hạ Long ·
water_30 sóng nước thời Lý · sleep_30 Khuê Văn Các · steps_20k ruộng bậc thang.
"""
from die import *

TIER = {}
MAKE = {}


def medal(key, tier):
    def wrap(f):
        TIER[key], MAKE[key] = tier, f
        return f
    return wrap


# (mắt, mày, miệng). `relief.py` dừng nếu có hai nét giống nhau.
FACE = {
    "streak_3": (("open", 0, -4), "up", "smile"),  # háo hức buổi đầu
    "streak_7": ((("open", 0, 0), ("happy", 0, 0)), "none", "smile"),  # nháy mắt: đủ một tuần
    "streak_14": (("happy", 0, 0), "none", "laugh"),  # mặt trời cười
    "streak_30": (("open", 0, -5), "soft", "serene"),  # kiên nhẫn nhìn cát rơi
    "streak_60": ((("sleepy", 0, 2), ("open", 0, 0)), "soft", "none"),  # sáng sớm: một mắt tỉnh, một mắt còn ngái
    "streak_180": (("focus", 4, 1), "firm", "smirk"),  # nhìn sang nửa năm còn lại
    "streak_365": (("closed", 0, 0), "up", "serene"),  # thanh thản trên ngôi
    "first_workout": (("open", 0, 0), "up", "laugh"),  # hào hứng buổi đầu
    "workouts_10": (("focus", 0, 2), "firm", "serene"),  # tập trung
    "workouts_50": (("squint", 0, 0), "firm", "teeth"),  # gồng rep cuối mà vẫn cười
    "workouts_100": (("focus", 0, 2), ("firm", "up"), "smirk"),  # nhướng một mày, tự tin
    "first_pr": (("happy", 0, 0), "firm", "teeth"),  # đẩy được rồi!
    "pr_5": (("star", 0, 0), "none", "teeth"),  # mắt sao
    "steps_10k": (("happy", 0, 0), "up", "smile"),  # vui chân
    "steps_15k": (("open", 5, 0), "soft", "whistle"),  # vừa đi vừa huýt sáo, nhìn hướng đông
    "steps_20k": (("star", 0, 0), "up", "smile"),  # mê đỉnh núi
    "first_meal": (("open", 0, 4), "soft", "tongue"),  # nhìn đĩa, thèm
    "meals_50": (("happy", 0, 0), "none", "chew"),  # nhai lá, khoan khoái
    "meals_250": ((("closed", 0, 0), ("open", 0, 0)), "up", "lick"),  # nếm thử, liếm mép
    "water_7": (("closed", 0, 0), "soft", "smile"),  # tĩnh như sen
    "water_30": (("open", 5, 2), ("none", "up"), "none"),  # chỉ ló mắt, liếc tinh nghịch
    "water_100": (("happy", 0, 0), "soft", "tongue"),  # khà một cái đã khát
    "sleep_7": (("closed", 0, 0), "none", "oh"),  # ngủ say, thở phì phò
    "weigh_10": (("open", 4, -5), "none", "smirk"),  # liếc kim cân
    "weigh_50": (("open", -4, 5), "none", "serene"),  # nhìn xuống đường ghi
    "weigh_200": ((("squint", 0, 0), ("focus", 3, 0)), ("none", "firm"), "smirk"),  # nheo một mắt ngắm bia
}


def look(key):
    eyes, brows, mouth = FACE[key]
    return dict(eyes=eyes, brows=brows, mouth=mouth)


# ------------------------------------------------ hình dùng chung

FORK = ("M-34 -190 L-34 -96 Q -34 -52 -9 -42 L-14 176 Q 0 194 14 176 L9 -42 Q 34 -52 34 -96 L34 -190 Q 27 -200 21 -190 L21 -104 L8 -104 L8 -190 Q 0 -200 -8 -190 "
        "L-8 -104 L-21 -104 L-21 -190 Q -27 -200 -34 -190 Z")
KNIFE = "M-10 -198 C 32 -168 42 -70 28 6 L 11 10 L14 176 Q 0 194 -14 176 Z"
DROP = "M0 -92 C 14 -52 52 -24 52 18 C 52 50 30 70 0 70 C -30 70 -52 50 -52 18 C -52 -24 -14 -52 0 -92 Z"
DUMBBELL = rect(-262, -30, 524, 60, 22) + flip(rect(212, -122, 78, 244, 22) + rect(300, -94, 62, 188, 18) + rect(372, -38, 40, 76, 12), 0)
# Chim Lạc bay, nhìn nghiêng, đầu về trái: mỏ dài, mào vuốt sau, cổ mảnh, cánh trên xoè cao, cánh dưới, đuôi quạt.
LAC = ("M-168 -8 L-112 -25 C -102 -33 -90 -32 -83 -24 C -66 -20 -50 -13 -36 -11 L 44 -5 L 72 -9 L 72 11 L 40 12 C 14 19 -18 17 -40 7 C -60 1 -78 -3 -92 -7 C -100 -5 -108 -7 -112 -12 Z "
       "M-98 -31 C -84 -56 -54 -64 -26 -56 C -48 -52 -68 -42 -80 -25 Z "
       "M-40 -8 C -30 -40 -4 -74 50 -94 L 42 -76 L 70 -78 L 56 -60 L 78 -58 L 58 -42 L 72 -36 L 48 -26 C 42 -16 36 -8 30 -2 Z "
       "M-26 8 C -14 34 8 58 44 70 L 40 55 L 60 54 L 48 40 L 62 35 L 44 24 L 30 6 Z "
       "M64 -7 L132 -34 L122 -17 L150 -14 L134 0 L152 12 L126 16 L134 33 L64 11 Z")
LAC_CUT = line("M-22 -14 C -8 -40 12 -58 40 -74 M-6 -12 C 8 -32 24 -46 48 -56 M10 -9 C 20 -22 32 -32 50 -39 M-8 14 C 4 32 18 44 36 54 M8 13 C 18 26 30 34 44 39 M78 -4 L122 -18 M78 2 L134 0 M78 7 L122 19", 4) + circle(-96, -20, 3.6)


def rays(n, r0, r1, w, cx=C, cy=C, start=0.0):
    return "".join(at(p(f"M{-w * .22} {-r0} L{-w / 2} {-r1} L{w / 2} {-r1} L{w * .22} {-r0} Z"), cx, cy, start + i * 360 / n) for i in range(n))


def foils(n, r, leafs, size, cx=C, cy=C, start=0.0):
    return "".join(foil(leafs, size, *polar(start + i * 360 / n, r, cx, cy), rot=start + i * 360 / n) for i in range(n))


def sign(d, label, x, y, w, h, size):
    """Dải băng phục hưng mang số."""
    tails, body = banner(x, y, w, h)
    d.up(tails, .07, 8, over=True).up(body, .13, 12, over=True, halo=4)
    return d.number(label, x, y + size * .43 - h * .10, size)


# ------------------------------------------------ ngày ghi liên tục

@medal("streak_3", "bronze")
def _():
    """Ngọn đuốc ba lưỡi lửa trong giỏ sắt: ba ngày giữ lửa. Koa là đốm lửa."""
    fire = ("M512 770 C 330 770 238 660 262 520 C 276 440 330 400 318 292 C 370 318 404 362 410 412 C 456 332 492 250 464 128 C 454 74 494 40 550 16 C 544 104 614 164 646 240 "
            "C 670 298 670 350 656 402 C 694 374 712 338 714 290 C 780 378 800 480 786 580 C 766 700 694 770 512 770 Z")
    basket = p("M250 640 L774 640 L700 806 L324 806 Z") + rect(296, 790, 432, 44, 10)
    pole = p("M440 826 L584 826 L556 1004 L468 1004 Z")
    d = Die(join(p(fire), basket, pole), "plain", rimw=17)
    small = "M0 60 C -36 60 -48 28 -38 0 C -30 -20 -10 -34 -8 -66 C 22 -44 44 -8 40 22 C 36 48 22 60 0 60 Z"
    for x, y, k in ((552, 250, 1.35), (336, 428, .74), (720, 416, .74)):
        d.up(at(p(small), x, y, 0, k), .20, 22, soft=True, tone=1, halo=5)
    d.koa(C, 520, 1.82, **look("streak_3"), halo=9)
    bars = "".join(p(f"M{C + t * 250 - 15} 648 L{C + t * 250 + 15} 648 L{C + t * 184 + 13} 800 L{C + t * 184 - 13} 800 Z") for t in (-.94, -.56, -.19, .19, .56, .94))
    d.up(bars, .20, 11, over=True, halo=4).up(rect(236, 636, 552, 40, 9) + rect(296, 790, 432, 44, 9), .30, 10, over=True, halo=3)
    d.up("".join(circle(x, 656, 9) for x in range(264, 790, 62)) + "".join(circle(x, 812, 9) for x in range(326, 730, 62)), .13, 8, on=True, over=True, tone=1)
    d.number("3", C, 958, 92)
    return d.engrave("hammer")


@medal("streak_7", "silver")
def _():
    """Hoa mai bảy cánh, mỗi cánh một ngày; Koa ở nhuỵ, số ở cánh dưới."""
    P = "M0 -96 C -70 -150 -176 -236 -164 -356 C -156 -440 -84 -486 -26 -474 Q 0 -452 26 -474 C 84 -486 156 -440 164 -356 C 176 -236 70 -150 0 -96 Z"
    each = lambda q, skip=(): "".join(at(q, C, C, 360 / 14 + i * 360 / 7) for i in range(7) if i not in skip)
    d = Die(join(*[grow(at(p(P), C, C, 360 / 14 + i * 360 / 7, .985), 4) for i in range(7)], circle(C, C, 236)), "plain", rimw=14)
    for i in (0, 6, 1, 5, 2, 4, 3):  # cánh dưới cùng nằm trên
        a = 360 / 14 + i * 360 / 7
        d.up(at(p(P), C, C, a, .955), .16, 80, soft=True, over=True, halo=4)
        d.cut(at("".join(line(f"M{x * .35} -240 Q {x} -330 {x * 1.25} {-436 + abs(x) * .5}", 3.6) for x in (-84, -56, -28, 0, 28, 56, 84)), C, C, a), .022, 2, .35, clip=at(p(P), C, C, a, .93) if i != 3 else rect(0, 0, 1, 1))
    d.up(circle(C, C, 228), .26, 14, over=True, halo=4)
    d.sink(circle(C, C, 208), .20)
    d.relief = np.where(raster(circle(C, C, 206)) > .5, 0, d.relief).astype(np.float32)
    d.up(around(35, 246, circle(0, 0, 9)) + around(35, 246, rect(-2, 0, 4, 26)), .30, 7, over=True, tone=1)
    d.koa(C, C + 4, 1.70, **look("streak_7"), tilt=-5, halo=6)
    d.number("7", C, 906, 124)
    return d.engrave("sun")


@medal("streak_14", "gold")
def _():
    """Mặt trống đồng Ngọc Lũ: ngôi sao đúng mười bốn tia, đàn chim Lạc bay ngược chiều kim đồng hồ."""
    d = Die(circle(C, C, 490), "plain", rimw=20)
    tie = lambda r, w: ring(C, C, r, w)
    d.up(tie(456, 8) + tie(420, 8) + tie(246, 7) + tie(212, 7) + tie(258, 3) + tie(408, 3), .12, 5)
    d.up(around(64, 437, p("M-20 13 L0 -13 L20 13 Z")), .13, 9, tone=1)  # răng lược
    d.up(around(40, 229, ring(0, 0, 10, 5) + circle(0, 0, 3)), .11, 4)  # vòng tròn chấm giữa
    d.up(around(6, 338, at(p(LAC), k=.98), start=6), .21, 13, tone=1)
    d.cut(around(6, 338, at(LAC_CUT, k=.98), start=6), .05, 2, .8)
    d.up(p(poly([polar(i * 180 / 14, 202 if i % 2 == 0 else 104) for i in range(28)])), .20, 26, tone=1)
    d.up("".join(at(line("M-17 0 L0 -24 L17 0 M-11 16 L0 0 L11 16", 5), *polar((i + .5) * 360 / 14, 178), (i + .5) * 360 / 14, .8) for i in range(14)), .09, 4)
    d.koa(C, C + 2, .88, **look("streak_14"), halo=4)
    return d


@medal("streak_30", "platinum")
def _():
    """Đồng hồ cát giữa hai cột xoắn phục hưng; Koa ngồi trong bầu dưới, cát chảy xuống."""
    glass = "M336 120 L688 120 C 700 340 566 430 556 512 C 566 594 700 684 688 904 L336 904 C 324 684 458 594 468 512 C 458 430 324 340 336 120 Z"
    cols = flip(rect(242, 110, 46, 804, 6) + circle(265, 512, 34))
    ends = rect(200, 30, 624, 92, 18) + rect(200, 902, 624, 92, 18) + rect(236, 104, 552, 40, 8) + rect(236, 880, 552, 40, 8)
    d = Die(p(glass) + cols + ends, "plain", rimw=15)
    d.up(flip(rect(244, 146, 42, 732, 20)), .13, 18, over=True, tone=1)
    d.cut(flip("".join(line(f"M238 {y} q 26 6 54 -22", 8) for y in range(168, 880, 30))), .05, 5, .7)
    d.up(flip(circle(265, 512, 32)), .22, 26, over=True)
    d.up(at(flutes(13, 42, 46), C, 104) + at(rect(-288, 0, 576, 8, 3), C, 106), .09, 5, tone=1)
    d.up(p("M384 330 Q 512 356 640 330 C 628 420 548 446 520 500 L504 500 C 476 446 396 420 384 330 Z"), .15, 30, soft=True, tone=1)
    d.up(rect(508, 494, 8, 150, 4), .12, 5, tone=1)
    d.up("".join(circle(C + x, 320 + y, 4) for x, y in ((-90, 0), (-60, -12), (-20, -6), (24, -14), (60, -4), (96, -10))), .08, 4, tone=1)
    d.koa(C, 764, 1.32, **look("streak_30"), halo=8)
    d.number("30", C, 980, 66)
    d.up(flip(circle(236, 948, 13) + circle(330, 948, 13)), .10, 9, tone=1)
    return d.engrave("mail", C, C, .016)


@medal("streak_60", "platinum")
def _():
    """Bình minh Hạ Long dưới vòm quạt: Koa là mặt trời, đảo đá và cánh buồm hai bên."""
    out = p("M26 706 A486 486 0 0 1 998 706 L998 862 Q 998 890 970 890 L54 890 Q 26 890 26 862 Z")
    hole = "".join(at(p("M-24 -372 L-34 -446 Q 0 -456 34 -446 L24 -372 Q 0 -379 -24 -372 Z"), C, 706, a) for a in range(-78, 79, 13))
    d = Die(out, "plain", holes=hole, rimw=20, lip=9)
    d.up(f'<path d="M168 706 A344 344 0 0 1 856 706" fill="none" stroke="#fff" stroke-width="10"/>', .10, 5)
    sky = rect(0, 0, N, 706)
    d.up("".join(at(p("M-5 -250 L-10 -334 L10 -334 L5 -250 Z"), C, 706, a) for a in range(-84, 85, 7)), .06, 5, tone=1)
    d.koa(C, 634, 2.0, **look("streak_60"), clip=sky)
    rock = "M176 712 C 176 640 190 612 206 580 C 216 552 238 548 250 574 C 262 590 262 616 276 624 C 288 600 304 604 312 632 C 322 662 330 690 332 712 Z"
    d.up(p(rock) + at(p(rock), 1010, 178, 0, .75, -.75), .19, 30, halo=5)
    d.cut(line("M212 600 L222 690 M246 590 L240 680 M300 640 L300 700", 4), .03, 3, .5)
    sail = "M0 0 C -6 -50 6 -110 34 -150 C 60 -110 66 -50 58 0 Z"
    d.up(at(p(sail), 742, 700, 0, .92) + at(p(sail), 700, 700, 0, .62), .20, 14, halo=5, tone=1)
    d.cut(at(line("M2 -34 L60 -34 M6 -72 L58 -72 M16 -110 L50 -110", 5), 742, 700, 0, .92), .04, 3, .7)
    d.up(p("M684 700 L812 700 Q 800 730 776 732 L714 732 Q 692 728 684 700 Z"), .22, 11, halo=4)
    for i, y in enumerate((744, 772, 800)):
        d.up("".join(line(f"M{x} {y} q 20 -14 40 0 t 40 0", 7) for x in range(70 + 40 * (i % 2), 920, 104) if not 388 < x + 40 < 636), .08, 4)
    d.number("60", C, 858, 106, halo=10)
    return d.engrave("hammer")


@medal("streak_100", "platinum")
def _():
    """Chính con số 100: hai số không đội tai Koa, đứng trên bệ vòm nhọn."""
    ears = "".join(at(at(p(EAR), -47, -58), x - 128, 324, 0, 1.5) + at(at(p(EAR), -47, -58), x + 128, 324, 0, 1.5, -1.5) for x in (452, 800))
    zero = "".join(f'<ellipse cx="{x}" cy="520" rx="172" ry="246"/>' for x in (452, 800))
    gap = "".join(f'<ellipse cx="{x}" cy="520" rx="62" ry="128"/>' for x in (452, 800))
    one = p("M40 368 L196 252 L236 252 L236 770 L112 770 L112 414 L40 452 Z", stroke="#fff", stroke_width=16, stroke_linejoin="round")
    d = Die(join(ears, zero, one, rect(30, 760, 966, 112, 24)), "plain", holes=gap, rimw=12, lip=12)
    for x in (452, 800):
        for k in (-1, 1):
            d.up(at(at(p(EAR_IN), -52, -58), x + k * 132, 330, 0, 1.5, 1.5 * -k), -.05, 20, over=True)
        d.up(f'<ellipse cx="{x}" cy="520" rx="116" ry="188" fill="none" stroke="#fff" stroke-width="92"/>', .20, 42, over=True)
        d.up("".join(at(circle(0, 0, 9), x + math.sin(q) * 117, 520 - math.cos(q) * 188) for q in (i * math.pi / 8 for i in range(16))), .09, 7, on=True, tone=1)
    d.up(at(p("M62 370 L190 272 L216 272 L216 750 L132 750 L132 384 L62 422 Z"), 0, 0), .20, 40)
    d.up("".join(at(circle(0, 0, 9), 174, y) for y in range(330, 740, 58)), .09, 7, on=True, tone=1)
    d.up(at(flutes(25, 37, 54), C, 846), .10, 5, tone=1).up(rect(52, 850, 922, 8, 4), .10, 4)
    return d.engrave("flow")


@medal("streak_180", "platinum")
def _():
    """Nửa đường thành hiệp sĩ: bên trái là mặt Koa, bên phải đã đội mũ trụ thép."""
    left, right = rect(0, 0, C, N), rect(C - 1, 0, N, N)
    helm = p("M512 70 L640 92 Q 806 140 822 330 L812 620 Q 760 770 512 838 Z")
    d = Die(np.maximum.reduce([grow(raster(koa_shape(C, 420, 3.05)) * raster(left), 13) * raster(left), raster(helm), raster("".join(banner(C, 886, 460, 138)))]), "plain", rimw=13)
    d.koa(C, 420, 3.05, **look("streak_180"), clip=left, halo=6)
    d.up(helm, .30, 150, soft=True, over=True, halo=4)
    d.sink(p("M560 330 L800 316 L800 404 L560 392 Z"), 0)
    d.up(p("M520 280 L818 262 L820 318 L520 336 Z M520 398 L816 412 L812 466 L520 448 Z"), .12, 13, on=True, over=True)
    d.cut(p("M556 342 L800 326 L798 404 L556 392 Z"), .16, 9, .98)  # khe mắt
    d.up(p("M498 60 L550 72 L550 824 L498 842 Z"), .16, 14, on=True, over=True, tone=1)
    d.cut("".join(rect(600 + i * 46, 520 + j * 58, 15, 36, 7) for i in range(4) for j in range(3) if not (i == 3 and j == 2)), .10, 5, .95)
    d.up("".join(circle(x, y, 11) for x, y in ((580, 303), (650, 299), (720, 294), (788, 290), (580, 425), (650, 429), (720, 434), (786, 438))), .12, 9, on=True, over=True, tone=1)
    d.up("".join(circle(524, y, 9) for y in range(130, 810, 74)), .10, 7, on=True, over=True)
    sign(d, "180", C, 886, 440, 122, 92)
    return d.engrave("hammer")


@medal("streak_365", "platinum")
def _():
    """Vòng mười hai tháng đục thủng, Koa đội vương miện nằm giữa, dải băng 365."""
    months = "".join(circle(*polar(i * 30, 408), 84) for i in range(12))
    outer = join(months, ring(C, C, 392, 120), grow(koa_shape(C, 520, 2.62, 0, "crown"), 12), *banner(C, 850, 420, 132))
    d = Die(outer, "rope", rimw=17)
    d.up(ring(C, C, 352, 11), .10, 5)
    for i in range(12):  # mười hai viên hồng ngọc: mười hai tháng
        if i != 6:
            d.up(ring(*polar(i * 30, 412), 56, 8), .10, 5).jewel(*polar(i * 30, 412), 30)
    d.up("".join(circle(*polar(15 + i * 30, 396), 10) for i in range(12)), .14, 9, tone=1)
    d.koa(C, 520, 2.62, **look("streak_365"), gear="crown", halo=6)
    d.jewel(C, 262, 17)
    sign(d, "365", C, 850, 400, 118, 88)
    return d.engrave("hammer")


# ------------------------------------------------ buổi tập

@medal("first_workout", "bronze")
def _():
    """Quả tạ ấm, mặt Koa trên thân tạ."""
    body = ("M330 330 C 292 210 312 54 420 34 Q 512 20 604 34 C 712 54 732 210 694 330 C 812 392 884 500 884 640 C 884 796 806 908 704 976 "
            "Q 682 990 652 990 L 372 990 Q 342 990 320 976 C 218 908 140 796 140 640 C 140 500 212 392 330 330 Z")
    hole = p("M414 306 C 392 226 400 136 446 124 Q 512 112 578 124 C 624 136 632 226 610 306 Q 512 276 414 306 Z")
    d = Die(p(body), "rivet", holes=hole, rimw=34, lip=18)
    d.up(ring(C, 652, 268, 12), .11, 6)
    d.up(around(40, 243, line(lancet(30, 28), 5), C, 652), .08, 4, tone=1)
    d.koa(C, 650, 2.0, **look("first_workout"), halo=8)
    return d.engrave("hammer")


@medal("workouts_10", "silver")
def _():
    """Khiên gỗ bọc sắt của chiến binh trên hai tạ đơn bắt chéo; Koa ở núm khiên."""
    bells = at(DUMBBELL, C, 470, 42, 1.36) + at(DUMBBELL, C, 470, -42, 1.36)
    d = Die(join(grow(bells, 8), circle(C, 470, 250), *banner(C, 886, 280, 126)), "plain", rimw=13)
    for rot in (42, -42):
        d.up(at(DUMBBELL, C, 470, rot, 1.33), .18, 20, over=True)
        d.up("".join(at(circle(x, 0, 17), C, 470, rot, 1.33) for x in (-392, 392)), .10, 12, on=True, tone=1, over=True)
    d.up(circle(C, 470, 243), .16, 14, halo=6, over=True)
    d.relief = np.where(raster(circle(C, 470, 206)) > .5, 0, d.relief).astype(np.float32)
    d.sink(circle(C, 470, 206), .05)
    d.up("".join(circle(*polar(i * 30, 225, C, 470), 12) for i in range(12)), .12, 10, on=True, tone=1)
    d.up(circle(C, 470, 156), .16, 16, halo=5, on=True)
    d.cut(ring(C, 470, 142, 5), .03, 3, .6)
    d.koa(C, 470, 1.12, **look("workouts_10"), halo=3)
    d.h = np.where((raster(circle(C, 470, 136)) > .5) & (d.relief < .5), .30, d.h).astype(np.float32)
    sign(d, "10", C, 886, 266, 112, 86)
    return d.engrave("plank", C, 470, .020)


@medal("workouts_50", "gold")
def _():
    """Bánh tạ có ba khe tay cầm; Koa gồng ở lỗ trục."""
    slot = "M-92 -286 Q 0 -318 92 -286 Q 112 -278 118 -300 L132 -366 Q 136 -388 112 -396 Q 0 -428 -112 -396 Q -136 -388 -132 -366 L-118 -300 Q -112 -278 -92 -286 Z"
    holes = "".join(at(p(slot), C, C, i * 120) for i in range(3))
    d = Die(circle(C, C, 490), "plain", holes=holes, rimw=38, lip=14)
    d.up(ring(C, C, 430, 26), .16, 11, tone=1)
    d.up(ring(C, C, 240, 20), .15, 9).up(around(60, 218, circle(0, 0, 5)), .09, 5, tone=1)
    d.koa(C, C + 4, 1.72, **look("workouts_50"), gear="band", halo=6)
    d.up(at(p("M0 -16 C 3 -8 9 -4 9 3 C 9 9 5 12 0 12 C -5 12 -9 9 -9 3 C -9 -4 -3 -8 0 -16 Z"), 646, 430, 0, 1.5), .30, 10, tone=1)
    d.number("50", C, 898, 112)
    return d.engrave("hammer")


@medal("workouts_100", "platinum")
def _():
    """Gia huy: Koa đội mũ hiệp sĩ trên khiên ba đỉnh, đòn tạ đủ bánh xuyên ngang."""
    shield = p("M512 40 L 596 124 Q 700 128 790 66 Q 786 124 830 160 L830 520 C 830 750 690 900 512 990 C 334 900 194 750 194 520 L194 160 Q 238 124 234 66 Q 324 128 428 124 Z")
    plates = flip(rect(836, 268, 48, 300, 16) + rect(890, 304, 42, 228, 14) + rect(938, 344, 34, 148, 11)) + rect(20, 398, 984, 40, 18)
    d = Die(join(shield, grow(plates, 6)), "rivet", rimw=34)
    d.up(plates, .20, 13, over=True, halo=3, tone=1)
    d.koa(C, 420, 2.5, **look("workouts_100"), gear="helm", halo=9)
    a, b = laurel(232, 28, 112, 9, 74, C, 742)
    d.up(a, .12, 9, tone=1).cut(b, .03, 2, .4)
    d.number("100", C, 836, 128, halo=9)
    d.jewel(C, 118, 19)
    return d.engrave("mail")


# ------------------------------------------------ kỷ lục

@medal("first_pr", "silver")
def _():
    """Koa đẩy thẳng đòn tạ qua đầu: tường thành dưới chân; dáng huy chương là chính động tác."""
    bar = rect(20, 136, 984, 34, 15) + flip(rect(836, 24, 58, 258, 18) + rect(900, 56, 46, 194, 14) + rect(952, 96, 30, 114, 10))
    arms = flip(p("M286 860 C 196 700 184 470 214 130 L304 130 C 292 420 310 600 398 780 Z"))
    base = p("M176 1000 L176 838 L258 838 L258 886 L330 886 L330 838 L412 838 L412 886 L612 886 L612 838 L694 838 L694 886 L766 886 L766 838 L848 838 L848 1000 Z")
    d = Die(join(grow(bar, 5), grow(arms, 6), grow(koa_shape(C, 610, 2.3), 10), base), "plain", rimw=13)
    d.up(arms, .17, 40, soft=True, over=True)
    d.up(flip(p("M236 330 Q 262 316 288 330 L290 366 Q 262 352 236 366 Z")), .10, 8, on=True, over=True, tone=1)
    d.up(bar, .22, 12, over=True, halo=3, tone=1)
    d.up(flip(rect(204, 114, 108, 82, 34)), .32, 26, over=True)
    d.cut(flip("".join(line(f"M{x} 128 L{x} 178", 6) for x in (232, 258, 284))), .05, 4)
    d.cut("".join(line(f"M196 {y} L828 {y}", 4) for y in (904, 942, 980)) + "".join(line(f"M{x + (j % 2) * 40} {904 + j * 38} l0 38", 4) for j in range(2) for x in range(220, 820, 80)), .03, 3, .6)
    d.koa(C, 610, 2.3, **look("first_pr"), halo=8)
    d.number("PR", C, 984, 88, halo=12)
    return d.engrave("hammer")


@medal("pr_5", "gold")
def _():
    """Chiếc cúp là chính Koa: hai quai là tai, thân cúp là mặt, năm sao trên miệng."""
    bowl = "M258 236 L766 236 C 786 470 720 640 566 690 L566 776 C 640 790 690 830 706 884 L742 884 L742 1000 L282 1000 L282 884 L318 884 C 334 830 384 790 458 776 L458 690 C 304 640 238 470 258 236 Z"
    ears = at(at(p(EAR), -47, -58), 190, 356, 0, 3.0) + at(at(p(EAR), -47, -58), 834, 356, 0, 3.0, -3.0)
    stars = "".join(star(*polar(a, 560, C, 660), 62 if a == 0 else 50, rot=a) for a in (-25, -12.5, 0, 12.5, 25)) + '<path d="M250 196 Q 512 90 774 196 L774 250 L250 250 Z"/>'
    d = Die(join(ears, p(bowl), grow(stars, 5)), "plain", rimw=13)
    for k, x in ((3.0, 190), (-3.0, 834)):
        d.up(at(at(p(EAR), -47, -58), x, 356, 0, 2.86, 2.86 * (1 if k > 0 else -1)), .16, 60, soft=True, over=True)
        d.sink(at(at(p(EAR_IN), -52, -58), x + (10 if k > 0 else -10), 356, 0, 2.7, 2.7 * (1 if k > 0 else -1)), .10)
    d.up(p(bowl.replace("L742 884 L742 1000 L282 1000 L282 884 L318 884", "L318 884")), .34, 120, soft=True, halo=5, over=True)
    d.up(rect(282, 884, 460, 104, 14), .26, 14, over=True).up(rect(234, 216, 556, 50, 20), .38, 16, over=True, tone=1)
    d.up("".join(star(*polar(a, 560, C, 660), 56 if a == 0 else 45, rot=a) for a in (-25, -12.5, 0, 12.5, 25)), .22, 18, over=True, halo=3, tone=1)
    d.up(rect(446, 700, 132, 26, 11), .16, 10, on=True, tone=1)
    d.koa(C, 448, 2.7, **look("pr_5"), bare=True)
    d.number("5", C, 974, 78)
    for x in (300, 406, 512, 618, 724):
        d.jewel(x, 241, 15)
    d.up("".join(circle(x, 936, 9) for x in (310, 370, 654, 714)), .12, 8, on=True, over=True, tone=1)
    return d.engrave("hammer")


# ------------------------------------------------ bước chân

@medal("steps_10k", "bronze")
def _():
    """Giày giáp hiệp sĩ có cánh, đế giày chạy; Koa in ở gót."""
    shoe = ("M226 596 C 214 506 236 440 292 412 C 338 452 410 440 446 388 C 520 452 612 548 726 590 C 838 622 950 626 984 712 C 996 748 994 784 986 806 L 214 806 C 196 742 230 672 226 596 Z")
    sole = p("M196 796 L1000 796 Q 1004 872 936 884 L 262 884 Q 196 880 196 796 Z")
    feathers = [(300, 570, -66, 270), (306, 530, -54, 350), (320, 494, -41, 410), (342, 464, -27, 420), (368, 444, -12, 380), (394, 430, 4, 300)]
    wing = "".join(at(p(f"M-34 0 C -58 {-L * .4} -46 {-L * .8} 4 {-L} C 44 {-L * .74} 52 {-L * .36} 34 0 Z"), x, y, r) for x, y, r, L in feathers)
    d = Die(join(grow(wing, 9), p(shoe), sole), "plain", rimw=14)
    for x, y, r, L in feathers:
        d.up(at(p(f"M-30 0 C -52 {-L * .4} -40 {-L * .78} 4 {-L * .97} C 38 {-L * .72} 46 {-L * .36} 30 0 Z"), x, y, r), .13, 24, over=True, halo=3)
        d.cut(at(line(f"M0 0 Q -4 {-L * .5} 3 {-L * .9}", 5) + "".join(line(f"M-1 {-L * q} l{sx * 24} -26", 3) for q in (.3, .42, .54, .66, .78) for sx in (-1, 1)), x, y, r), .03, 3, .5)
    d.up(p(shoe), .20, 70, halo=5, over=True)
    d.up(sole, .22, 16, over=True, tone=1)
    d.cut("".join(rect(x, 822, 12, 44, 5) for x in range(232, 980, 34) if not 480 < x < 712), .05, 3, .7)
    plates = ("M470 440 Q 470 560 398 700", "M540 486 Q 548 590 492 716", "M612 534 Q 626 620 586 726", "M690 574 Q 710 640 682 732", "M778 602 Q 802 660 786 736", "M866 620 Q 896 670 888 744")
    d.up("".join(line(q, 15) for q in plates), .07, 9, on=True).cut("".join(at(line(q, 6), 13, 2) for q in plates), .05, 4, .8)  # giáp chân xếp lớp
    d.up("".join(circle(x, y, 9) for x, y in ((402, 690), (496, 706), (590, 716), (686, 722), (790, 726))), .12, 8, on=True, tone=1)
    d.koa(352, 640, 1.16, **look("steps_10k"), halo=5)
    d.number("10K", 598, 870, 62)
    return d


@medal("steps_15k", "silver")
def _():
    """La bàn thiên văn đục thủng: vòng độ, tám cánh sao, Koa giữ trục."""
    big, small = p("M0 -494 L62 -120 L-62 -120 Z"), p("M0 -388 L40 -120 L-40 -120 Z")
    spin = lambda q, a0: "".join(at(q, C, C, a0 + i * 90) for i in range(4))
    d = Die(join(ring(C, C, 368, 84), spin(big, 0), spin(small, 45), circle(C, C, 214), *banner(C, 800, 270, 116)), "plain", rimw=12)
    d.up(ring(C, C, 368, 60), .06, 5).cut(around(72, 368, rect(-2, -22, 4, 44)) + around(24, 368, rect(-4, -26, 8, 52)), .05, 3, .8)
    d.up(spin(small, 45), .16, 20, over=True, halo=3, tone=1)
    d.up(spin(big, 0), .22, 30, over=True, halo=3)
    d.cut(spin(p("M0 -480 L56 -124 L0 -124 Z"), 0), .05, 12, .28)
    d.up(circle(C, C, 204), .20, 12, over=True, halo=3)
    d.sink(circle(C, C, 182), .15)
    d.relief = np.where(raster(circle(C, C, 180)) > .5, 0, d.relief).astype(np.float32)
    d.up(around(40, 192, circle(0, 0, 6)), .30, 6, tone=1)
    d.koa(C, C + 6, 1.46, **look("steps_15k"), halo=4)
    d.jewel(*polar(0, 330), 15)
    sign(d, "15K", C, 800, 256, 104, 76)
    return d.engrave("hammer")


@medal("steps_20k", "gold")
def _():
    """Đỉnh núi trước mặt trời hoa hồng, dưới chân là ruộng bậc thang; Koa đứng ở góc nhìn lên."""
    peaks = "M36 850 L 226 470 Q 240 446 258 470 L 336 580 L 488 176 Q 512 126 536 176 L 690 520 L 750 434 Q 768 412 786 436 L 988 850 Z"
    flag = rect(507, 34, 10, 120, 4) + p("M512 36 L 612 66 L 512 98 Z")
    sun = circle(C, 366, 280)
    hole = "".join(at(p("M-14 -196 L-20 -250 L20 -250 L14 -196 Z"), C, 366, i * 13) for i in range(-9, 10))
    d = Die(join(sun, p(peaks), grow(flag, 7), p("M36 840 L988 840 L960 1000 L64 1000 Z"), grow(koa_shape(828, 790, 1.42, -8), 8)), "plain",
            holes=raster(hole) * (1 - grow(p(peaks), 12)), rimw=13, lip=9)
    d.up(ring(C, 366, 172, 12), .10, 5, tone=1).up(ring(C, 366, 262, 8), .09, 4, tone=1)
    d.up(p("M52 830 L 232 484 Q 242 466 254 484 L 338 606 L 496 184 Q 512 150 528 184 L 688 552 L 758 452 Q 768 440 778 454 L 960 830 Z"), .24, 110, halo=5, over=True)
    d.cut(p("M512 170 L 688 552 L 768 446 L 960 830 L 566 830 L 520 600 L 552 420 Z"), .05, 36, .10)
    d.up(p("M512 160 L 588 326 L 552 306 L 520 356 L 490 300 L 448 330 Z"), .34, 20, over=True, tone=1)
    d.up(flag, .16, 7, over=True, tone=1)
    for i in range(8):  # ruộng bậc thang ôm sườn núi
        y, w = 560 + i * 37, 70 + i * 52
        curve = f"M{C - w} {y + 30} C {C - w * .55} {y - 12} {C - w * .2} {y + 34} {C} {y + 10} S {C + w * .6} {y - 10} {C + w} {y + 30}"
        d.cut(line(curve, 11), .045, 6, .75, clip=p(peaks)).up(at(line(curve, 7), 0, -9), .05, 4, on=True, clip=p(peaks), tone=1)
    d.up(p("M62 858 L962 858 L940 984 L84 984 Z"), .15, 14, over=True, halo=4)
    d.koa(828, 790, 1.42, **look("steps_20k"), tilt=-8, halo=6)
    d.number("20K", 430, 966, 86)
    return d.engrave("sun", C, 366)


# ------------------------------------------------ bữa ăn

@medal("first_meal", "bronze")
def _():
    """Đĩa ăn trên dao nĩa bắt chéo, dáng thò ra bốn phía; Koa nhìn đĩa mà thèm."""
    tools = at(p(FORK), C, C, -42, 2.5) + at(p(KNIFE), C, C, 42, 2.5)
    d = Die(join(grow(tools, 9), circle(C, C, 372)), "plain", rimw=18)
    d.up(tools, .22, 17, over=True, tone=1)
    d.up(circle(C, C, 366), .16, 20, halo=5, over=True)
    d.sink(circle(C, C, 270), .12)
    d.relief = np.where(raster(circle(C, C, 264)) > .5, 0, d.relief).astype(np.float32)
    d.up(around(16, 314, circle(0, 0, 13)), .13, 11, on=True, tone=1)
    d.up(ring(C, C, 352, 7) + ring(C, C, 276, 9), .09, 4, on=True)
    d.koa(C, C + 6, 2.05, **look("first_meal"), halo=6)
    return d.engrave("hammer")


@medal("meals_50", "silver")
def _():
    """Nhành khuynh diệp là dáng huy chương; Koa ôm cành, nhai lá."""
    stem = line("M430 1000 C 470 800 440 560 520 96", 24)
    spec = ((520, 236, 6, 1.15), (500, 408, -58, 1.35), (506, 380, 52, 1.35), (474, 580, -70, 1.45), (486, 552, 60, 1.35), (452, 772, -74, 1.4))
    L = "M0 0 C -58 -40 -56 -130 6 -204 C 50 -126 52 -44 0 0 Z"
    leaves = "".join(at(p(L), x, y, r, k) for x, y, r, k in spec)
    vein = "".join(at(line("M0 -10 C -6 -70 -4 -130 5 -184", 5) + "".join(line(f"M{-2} {-36 - i * 24} l{sx * 28} -24", 3) for i in range(6) for sx in (-1, 1)), x, y, r, k) for x, y, r, k in spec)
    d = Die(join(grow(leaves + stem, 11), grow(koa_shape(646, 758, 2.1, 9), 11), *banner(360, 936, 240, 112)), "plain", rimw=12)
    d.up(stem, .15, 11, over=True)
    d.up(leaves, .20, 34, over=True, halo=4).cut(vein, .04, 3, .6)
    d.up("".join(circle(x, y, 15) for x, y in ((556, 300), (578, 326), (548, 336), (408, 690), (386, 668))), .24, 14, over=True, tone=1)
    d.koa(646, 758, 2.1, **look("meals_50"), tilt=9, halo=7)
    d.up(at(leaf(120, 32), 684, 872, 66), .40, 16, over=True, tone=1).cut(at(line("M0 -12 L0 -100", 4), 684, 872, 66), .03, 2, .6)
    sign(d, "50", 360, 936, 228, 100, 74)
    return d


@medal("meals_250", "gold")
def _():
    """Koa đầu bếp, hai bông lúa ôm hai bên."""
    def rice(side):
        g = ""
        for i in range(12):
            a = 150 - i * 11
            x, y = polar(a * side, 430, C, 520)
            for lean in (34, -30, 0):
                g += at(p("M0 6 Q-17 -26 0 -62 Q17 -26 0 6 Z"), x, y, a * side - 90 * side + lean, 1.12)
        return g + line("M" + " L".join(f"{polar(q * side, 430, C, 520)[0]:.0f} {polar(q * side, 430, C, 520)[1]:.0f}" for q in range(168, 26, -6)), 10)
    ears = rice(1) + rice(-1)
    d = Die(join(grow(ears, 12), grow(koa_shape(C, 560, 2.75, 0, "chef"), 12), *banner(C, 884, 440, 140), ring(C, 520, 330, 60)), "plain", rimw=12)
    d.up(ears, .17, 12, over=True, halo=3, tone=1)
    d.up(ring(C, 520, 330, 14), .10, 7, over=True)
    d.koa(C, 560, 2.75, **look("meals_250"), gear="chef", halo=7)
    sign(d, "250", C, 884, 420, 126, 94)
    return d.engrave("wave", C, 520)


# ------------------------------------------------ nước

@medal("water_7", "bronze")
def _():
    """Hoa sen bảy cánh, giữa mỗi cánh một giọt nước; Koa thiền giữa sen."""
    P = "M0 0 C -96 -90 -112 -250 0 -400 C 112 -250 96 -90 0 0 Z"
    spec = ((-84, .98), (84, .98), (-56, 1.12), (56, 1.12), (-28, 1.22), (28, 1.22), (0, 1.28))
    y0 = 700
    petals = [at(p(P), C, y0, a, k) for a, k in spec]
    water = p("M60 742 C 200 690 820 690 964 742 C 930 880 740 980 512 980 C 284 980 94 880 60 742 Z")
    d = Die(join(*[grow(q, 7) for q in petals], water), "plain", rimw=13)
    for (a, k), q in zip(spec, petals):
        d.up(q, .15, 60, over=True, halo=4)
        d.cut(at("".join(line(f"M{x * .5} -60 C {x} -150 {x} -250 {x * .25} -345", 3.4) for x in (-52, -26, 0, 26, 52)), C, y0, a, k), .022, 2, .35)
        r = 322 if a else 338
        d.up(at(p(DROP), *polar(a, r * k, C, y0), 0, .40), .15, 14, on=True, over=True, tone=1)
    d.up(water, .13, 16, over=True, halo=5)
    for i in range(4):  # vảy sóng nước
        y = 782 + i * 48
        d.up("".join(line(f"M{x - 34} {y} A34 34 0 0 1 {x + 34} {y}", 7) + line(f"M{x - 17} {y} A17 17 0 0 1 {x + 17} {y}", 5) for x in range(C - 408 + (i % 2) * 34, C + 440, 68)), .06, 4, on=True, clip=p("M80 760 C 220 712 804 712 944 760 C 910 868 730 962 512 962 C 294 962 114 868 80 760 Z"))
    d.koa(C, 654, 1.92, **look("water_7"), halo=8)
    d.number("7", C, 930, 96, halo=12)
    return d


@medal("water_30", "silver")
def _():
    """Con sóng cuộn, thân sóng là vảy nước thời Lý; Koa ló mắt trong lòng sóng."""
    wave = ("M24 960 C 40 640 170 300 470 150 C 650 66 880 100 972 270 C 1008 344 992 410 958 452 C 950 420 934 404 910 398 C 912 440 896 470 866 492 C 866 452 850 428 822 416 "
            "C 814 452 794 474 764 486 C 776 430 752 384 706 372 C 640 360 590 410 590 490 C 590 620 720 716 1000 720 L 1000 960 Q 1000 990 970 990 L 54 990 Q 24 990 24 960 Z")
    d = Die(join(p(wave), grow(koa_shape(800, 640, 1.62), 8) * raster(rect(0, 0, N, 740))), "bead", rimw=17)
    body = p(wave)
    scales = ""
    for j in range(16):
        for i in range(16):
            x, y = i * 84 + (j % 2) * 42 - 40, 300 + j * 46
            scales += "".join(line(f"M{x - r} {y} A{r} {r} 0 0 1 {x + r} {y}", w) for r, w in ((40, 7), (26, 5), (12, 5)))
    low = p("M60 960 C 80 680 190 420 420 290 C 500 300 520 380 520 490 C 530 660 700 760 980 764 L980 980 L60 980 Z")
    d.up(scales, .075, 4, clip=low)
    d.up("".join(line(q, w) for q, w in (("M420 290 C 560 190 800 170 900 300", 11), ("M390 262 C 560 140 840 130 930 280", 7), ("M520 480 C 510 380 570 316 660 312 C 740 310 790 340 810 372", 11), ("M552 486 C 548 400 600 346 676 344", 7))), .10, 6, tone=1)
    d.koa(800, 640, 1.62, **look("water_30"), clip=rect(0, 0, N, 728), halo=6)
    d.up(line("M560 700 C 660 760 800 770 990 742", 16), .20, 9, over=True, tone=1)
    d.up("".join(circle(x, y, r) for x, y, r in ((700, 222, 13), (760, 246, 9), (640, 238, 8), (826, 262, 11))), .13, 10, tone=1)
    d.number("30", 300, 934, 128, halo=14)
    return d.engrave("flow")


@medal("water_100", "gold")
def _():
    """Bình nước lữ khách trung cổ: thân tròn, quai xích hai bên; sóng dâng gần đầy, Koa đúc giữa bình."""
    neck = p("M430 210 L442 96 L582 96 L594 210 Z") + rect(414, 74, 196, 52, 16) + p("M452 80 L464 24 L560 24 L572 80 Z")
    lugs = flip(ring(196, 372, 52, 30))
    foot = p("M352 930 L672 930 L716 1004 L308 1004 Z")
    d = Die(join(circle(C, 580, 408), neck, lugs, foot), "rivet", rimw=36)
    d.up(rect(418, 78, 188, 44, 13), .30, 13, over=True, tone=1).up(p("M458 78 L468 30 L556 30 L566 78 Z"), .24, 16, over=True)
    fill = p("M80 470 C 170 430 260 430 350 470 S 530 510 620 470 S 800 430 950 470 L950 1000 L80 1000 Z")
    disc = circle(C, 580, 368)
    d.up("".join(line(f"M{x - q} {y} A{q} {q} 0 0 1 {x + q} {y}", w) for j, y in enumerate(range(530, 1000, 42)) for x in range(100 + (j % 2) * 42, 960, 84) for q, w in ((39, 7), (22, 5))), .075, 4, clip=fill)
    d.up(line("M80 470 C 170 430 260 430 350 470 S 530 510 620 470 S 800 430 950 470", 14), .13, 8, tone=1, clip=disc)
    d.koa(C, 560, 2.05, **look("water_100"), halo=9)
    d.number("100", C, 888, 116, halo=13)
    return d.engrave("hammer")


# ------------------------------------------------ giấc ngủ

@medal("sleep_7", "bronze")
def _():
    """Trăng khuyết là chiếc võng: Koa ngủ trong lòng trăng, bảy sao dọc thân."""
    moon = "M640 40 C 310 0 40 230 40 530 C 40 810 260 1000 530 1000 C 750 1000 916 870 984 680 C 890 776 776 800 676 770 C 480 716 378 550 410 370 C 432 236 520 116 640 40 Z"
    d = Die(join(p(moon), grow(koa_shape(622, 596, 2.05, -12), 11)), "plain", rimw=20)
    spots = [(470, 126, 22), (330, 214, 26), (222, 338, 32), (170, 494, 38), (204, 662, 34), (318, 806, 30), (478, 894, 26)]
    for i, (x, y, r_) in enumerate(spots):  # bảy đêm: trăng non dần tròn
        d.up(ring(x, y, r_ + 7, 4), .08, 3, tone=1)
        d.up(circle(x, y, r_), .16, r_, clip=f'<circle cx="{x - 2 * r_ + r_ * 2 * (i + 1) / 7:.0f}" cy="{y}" r="{r_ + 2}"/>', tone=1)
    d.up(at(cloud(1.05), 640, 944, -14), .11, 6, tone=1)
    d.koa(622, 596, 2.05, **look("sleep_7"), tilt=-12, halo=8)
    return d.engrave("hammer")


@medal("sleep_30", "silver")
def _():
    """Khuê Văn Các đêm trăng: gác hai tầng mái, cửa tròn toả tia; bóng Koa ngồi giữa cửa ngắm sao."""
    roof = lambda y, w, h: p(f"M{C - w} {y} Q {C - w * .82} {y - h * .30} {C - w * .52} {y - h} L{C + w * .52} {y - h} Q {C + w * .82} {y - h * .30} {C + w} {y} Q {C + w * 1.05} {y - 26} {C + w * 1.07} {y - 48} Q {C + w * 1.13} {y + 6} {C + w * .98} {y + 24} L{C - w * .98} {y + 24} Q {C - w * 1.13} {y + 6} {C - w * 1.07} {y - 48} Q {C - w * 1.05} {y - 26} {C - w} {y} Z")
    top, low = roof(196, 292, 96), roof(312, 372, 96)
    finial = p("M512 20 C 540 50 534 84 512 104 C 490 84 484 50 512 20 Z")
    hall = rect(196, 316, 632, 430, 6)
    legs = rect(196, 730, 112, 200) + rect(716, 730, 112, 200) + rect(196, 730, 632, 60)
    d = Die(join(top, low, finial, hall, legs, rect(120, 912, 784, 88, 12)), "plain", rimw=12)
    for q in (low, top):
        d.up(q, .22, 26, over=True, halo=3)
    for y, w, h in ((196, 292, 96), (312, 372, 96)):
        d.cut("".join(line(f"M{C + i * w * .062:.0f} {y - h + 10} Q {C + i * w * .080:.0f} {y - h * .4:.0f} {C + i * w * .112:.0f} {y + 8}", 6) for i in range(-8, 9)), .04, 4, .6)
        d.up(rect(C - w * .56, y - h - 8, w * 1.12, 18, 8), .30, 8, over=True, tone=1)
    d.up(finial, .26, 20, over=True, tone=1)
    cy = 532
    d.up(ring(C, cy, 184, 22), .20, 10, tone=1)
    d.up("".join(at(rect(-5, -330, 10, 140, 3), C, cy, a) for a in range(0, 360, 15)), .09, 5, clip=rect(214, 356, 596, 372))
    d.up("".join(star(x, y, r, 4, .3) for x, y, r in ((420, 450, 22), (612, 420, 30), (560, 500, 14), (470, 400, 14), (640, 510, 18))), .16, 9, tone=1)
    d.koa(C, 634, 1.42, face=False, clip=circle(C, cy, 172), halo=5)
    d.up(flip(rect(214, 756, 78, 156, 6)), .15, 14).cut(flip("".join(line(f"M{x} 770 L{x} 898", 5) for x in (238, 253, 268))), .03, 3, .6)
    d.up(rect(136, 926, 752, 62, 8), .16, 11, over=True)
    d.number("30", C, 980, 48)
    d.up("".join(at(foil(4, 17), C + k * x, 957) for x in (110, 170, 230, 290) for k in (-1, 1)), .09, 7, on=True, tone=1)
    return d.engrave("lattice", C, cy, .012)


@medal("sleep_100", "gold")
def _():
    """Chòm sao Koa giăng giữa vòng thiên văn đục thủng: chỉ có sao, đường nối và nét mắt nhắm."""
    P = [(512, 300), (424, 304), (376, 222), (286, 190), (200, 240), (188, 340), (244, 420), (326, 440), (318, 560), (384, 676), (512, 728)]
    Q = [(1024 - x, y) for x, y in P]
    path = "M" + " L".join(f"{x} {y}" for x, y in P) + " M" + " L".join(f"{x} {y}" for x, y in Q)
    eyes = flip(line("M326 440 L372 486 Q 416 536 460 494 L512 470", 20))
    nose = at(p("M0 -56 C 32 -56 44 -28 42 0 C 40 32 24 50 0 54 C -24 50 -40 32 -42 0 C -44 -28 -32 -56 0 -56 Z"), C, 556, 0, 1.2)
    spine = line("M512 300 L512 728", 14)
    big = {(512, 300), (286, 190), (738, 190), (512, 728), (326, 440), (698, 440)}
    stars = "".join(star(x, y, 44 if (x, y) in big else 30, 4, .34) for x, y in {*P, *Q})
    d = Die(join(ring(C, C, 442, 92), grow(line(path, 22) + eyes + spine + nose, 5), grow(stars, 5), *banner(C, 872, 330, 130)), "rope", rimw=14)
    d.up(ring(C, C, 442, 40), .05, 6)
    d.up(around(24, 442, foil(4, 14)) + around(24, 442, circle(0, 0, 6), start=7.5), .11, 7, on=True, tone=1)
    d.up(line(path, 20) + spine, .13, 6, over=True)
    d.up(eyes, .15, 9, over=True)
    d.up(nose, .24, 34, soft=True, over=True, halo=2)
    d.up(stars, .24, 16, over=True, tone=1, halo=2)
    sign(d, "100", C, 872, 316, 118, 86)
    return d


# ------------------------------------------------ cân nặng

@medal("weigh_10", "bronze")
def _():
    """Cân treo kiểu cổ: mặt đồng hồ tròn, Koa ngồi trong đĩa cân liếc kim."""
    pan = "M196 800 L828 800 C 812 920 690 990 512 990 C 334 990 212 920 196 800 Z"
    chains = flip(line("M430 616 L226 812", 20)) + rect(498, 40, 28, 90)
    d = Die(join(ring(C, 74, 44, 26), chains, circle(C, 360, 268), grow(koa_shape(C, 742, 1.55), 9), p(pan)), "plain", rimw=15)
    d.up(ring(C, 360, 236, 10), .10, 5, tone=1)
    d.up("".join(at(rect(-3 if i % 5 else -6, -214, 6 if i % 5 else 12, 26 if i % 5 else 48, 3), C, 360, -120 + i * 6) for i in range(41)), .10, 4)
    d.up("".join(foil(3, 17, *polar(a, 142, C, 360), rot=a) for a in range(-120, 121, 30) if a != 30), .10, 7, tone=1)
    d.up(at(p("M-14 34 L-5 -150 L0 -196 L5 -150 L14 34 Z"), C, 360, 30), .20, 9, tone=1, halo=4).up(circle(C, 360, 30), .24, 20)
    d.jewel(C, 360, 15)
    d.number("10", C, 580, 78)
    d.koa(C, 742, 1.55, **look("weigh_10"), clip=rect(0, 0, N, 812), halo=7)
    d.up(p(pan), .22, 60, over=True, halo=4).up(rect(180, 790, 664, 30, 13), .32, 12, over=True, tone=1)
    d.up(flip(at(cloud(.95), 390, 916)), .07, 5, on=True, tone=1)
    return d.engrave("hammer")


@medal("weigh_50", "silver")
def _():
    """Thành luỹ: mỗi lần ghi một ngọn tháp; đường cân nặng nối các tháp, Koa canh trên một tháp."""
    tops = [270, 392, 330, 448, 430, 420]
    xs = [112 + i * 160 for i in range(6)]
    base = 800

    def tower(x, y):
        teeth = "".join(rect(x - 74 + k * 54, y - 40, 40, 50, 3) for k in range(3))
        return teeth + rect(x - 74, y, 148, 44, 4) + rect(x - 62, y + 30, 124, base - y, 2)

    d = Die(join(*[tower(x, y) for x, y in zip(xs, tops)], rect(26, base - 14, 972, 168, 12), grow(koa_shape(xs[4], 292, 1.62), 9)), "plain", rimw=11,
            holes="".join(at(p(lancet(44, 104)), x, base - 40) for x in xs), lip=9)
    for x, y in zip(xs, tops):
        d.up(tower(x, y), .12, 10, over=True, halo=2)
        rows = range(y + 76, base - 160, 34)
        d.cut("".join(line(f"M{x - 60} {q} L{x + 60} {q}", 4) + line(f"M{x + (18 if i % 2 else -18)} {q} l0 34", 4) for i, q in enumerate(rows)) + line(f"M{x - 72} {y + 44} L{x + 72} {y + 44}", 5), .035, 3, .7)
    d.koa(xs[4], 292, 1.62, **look("weigh_50"), clip=rect(0, 0, N, 402), halo=6)
    pts = [(x, y + 22) for x, y in zip(xs, tops)]
    d.up(line("M" + " L".join(f"{x} {y}" for x, y in pts), 13), .24, 7, over=True, halo=3, tone=1)
    d.up("".join(circle(x, y, 20) for x, y in pts), .32, 17, over=True, tone=1)
    d.up(rect(42, base + 4, 940, 134, 8), .18, 13, over=True)
    d.cut("".join(line(f"M50 {base + 4 + k * 45} L974 {base + 4 + k * 45}", 4) for k in (1, 2)) + "".join(line(f"M{x + (k % 2) * 46} {base + 6 + k * 45} l0 43", 4) for k in range(3) for x in range(70, 960, 92)), .03, 3, .6, clip=rect(0, 0, 370, N) + rect(654, 0, 400, N))
    d.number("50", C, base + 116, 92)
    return d.engrave("hammer")


@medal("weigh_200", "gold")
def _():
    """Bia ngắm đục thủng, mũi tên xuyên hồng tâm và vượt ra ngoài; Koa ở góc nheo mắt."""
    x, y = 540, 470
    ux, uy = math.sin(math.radians(48)), -math.cos(math.radians(48))
    tip, tail = (x - ux * 40, y - uy * 40), (x + ux * 540, y + uy * 540)
    shaft = line(f"M{tip[0]:.0f} {tip[1]:.0f} L{tail[0] - ux * 40:.0f} {tail[1] - uy * 40:.0f}", 24)
    feather = at(p("M-46 0 L0 44 L46 0 L46 -118 L0 -74 L-46 -118 Z"), tail[0] - ux * 110, tail[1] - uy * 110, 48)
    spokes = "".join(at(rect(-11, -400, 22, 300), x, y, a) for a in range(0, 360, 45))
    cusp = "".join(at(foil(3, 44), *polar(a + 22.5, 318, x, y), a + 22.5) for a in range(0, 360, 45))
    d = Die(join(ring(x, y, 408, 92), ring(x, y, 238, 72), circle(x, y, 120), spokes, grow(shaft + feather, 7), grow(koa_shape(236, 768, 1.86, 8), 10), *banner(690, 900, 300, 122)), "plain", rimw=12)
    d.up(ring(x, y, 408, 60), .13, 16, over=True).up(ring(x, y, 238, 44), .13, 12, over=True)
    d.up(around(36, 408, foil(4, 15), x, y), .09, 7, on=True, tone=1).up(around(28, 238, circle(0, 0, 8), x, y), .08, 7, on=True, tone=1)
    d.up(circle(x, y, 106), .20, 50, over=True).up(ring(x, y, 78, 9), .08, 5, on=True, tone=1)
    d.jewel(x - 6, y + 6, 34)
    d.up(shaft, .34, 10, over=True, halo=3, tone=1).up(feather, .34, 14, over=True, halo=3, tone=1)
    d.koa(236, 768, 1.86, **look("weigh_200"), tilt=8, halo=7)
    sign(d, "200", 690, 900, 288, 110, 80)
    return d


# ------------------------------------------------ ghim hạng (đầu trang Hôm nay, 56 điểm: ít nét, nét to)

SHIELDS = (
    "M150 90 L874 90 L874 520 C 874 760 700 910 512 990 C 324 910 150 760 150 520 Z",
    "M150 130 Q 330 130 512 50 Q 694 130 874 130 L874 520 C 874 760 700 910 512 990 C 324 910 150 760 150 520 Z",
    "M140 80 Q 330 150 512 70 Q 694 150 884 80 Q 860 330 874 520 C 874 760 700 910 512 990 C 324 910 150 760 150 520 Q 164 330 140 80 Z",
    "M512 40 L 600 124 L 800 90 L 904 210 Q 850 330 874 520 C 874 760 700 910 512 990 C 324 910 150 760 150 520 Q 174 330 120 210 L 224 90 L 424 124 Z",
    "M512 40 L 600 124 Q 720 130 850 50 Q 850 150 930 220 Q 856 360 880 540 C 874 760 700 910 512 990 C 324 910 150 760 144 540 Q 168 360 94 220 Q 174 150 174 50 Q 304 130 424 124 Z",
    "M206 250 L170 60 L330 170 L512 24 L694 170 L854 60 L818 250 L900 300 Q 860 420 880 560 C 874 770 700 916 512 1000 C 324 916 150 770 144 560 Q 164 420 124 300 Z",
)


def rank_pin(n):
    crown = n == 5
    d = Die(p(SHIELDS[n]), "rivet" if n >= 2 else "plain", rimw=(30, 34, 46, 46, 48, 40)[n])
    y = 500 if not crown else 540
    plates = [(44, 150), (52, 230), (52, 290)][: (1, 1, 2, 2, 3, 3)[n]][::-1]
    x, g = 188, rect(C - 330, y - 24, 660, 48, 20)
    for w, h in plates:
        g += flip(rect(C + x, y - h / 2, w, h, 15))
        x += w + 12
    d.up(g, .28, 18, over=True, halo=6, tone=1 if n >= 2 else 0)
    if n >= 3:
        a, b = laurel(236, 24, 74, 6, 92, C, 676)
        d.up(a, .15, 11).cut(b, .03, 3, .4)
    for i in range(1 + n % 3 if n < 5 else 3):
        d.up(line(f"M{C - 96} {686 + i * 62} L{C} {738 + i * 62} L{C + 96} {686 + i * 62}", 30), .18, 12, over=True, halo=3)
    if crown:
        d.up(p("M214 330 L190 116 L334 226 L512 78 L690 226 L834 116 L810 330 Q 512 380 214 330 Z"), .20, 26, over=True, tone=1)
        for gx, gy, gr in ((C, 258, 50), (346, 278, 28), (678, 278, 28)):
            d.jewel(gx, gy, gr)
    else:
        d.jewel(C, 270 if n else 256, 62)
    return d.engrave("mail" if n >= 4 else "hammer")


for _n, _k in enumerate(("rookie", "active", "prime", "peak", "apex", "legend")):
    medal(f"rank_{_k}", ("bronze", "bronze", "silver", "silver", "gold", "platinum")[_n])(lambda n=_n: rank_pin(n))
