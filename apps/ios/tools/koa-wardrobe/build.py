#!/usr/bin/env python3
"""Tủ đồ Koa vẽ lại (#527, Kiệt duyệt mock 19/10) — lớp phủ native lên cảnh RN.

`KoaSceneData.swift` là cảnh RN sinh tự động (`gen-koa-scene.mjs`) và vẫn là chuẩn
cho các test golden. Công cụ này đọc cảnh ấy, BỎ nhóm vẽ cũ của từng món đã vẽ lại,
chèn bản mới vào đúng chỗ trong cây (theo đầu / mặt / thân / tay của từng tư thế),
rồi ghi `KoaWardrobeData.swift` — cảnh app thật sự vẽ. Món giữ nguyên tên
(`it_<ô>_<món>`), nên đồ đã mua / đang mặc không đổi.

Vì sao đồ RN lệch (audit 19/10): mọi món vẽ ở toạ độ đứng yên — nón sau tai bị đầu
che, kính nằm ngoài nhóm mặt nên không theo đầu, tay áo bị cánh tay che, quần là
một dải ngang, giày hai miếng dẹt, balo nằm dưới đất, đồ cầm tay lơ lửng.

Từ 21/12: tủ đồ bán ra là đồ tập cao cấp vẽ ở `premium.py` (Kiệt duyệt mock 6 bộ); các món RN đã rút chỉ còn bản vẽ
trong tệp này, không vào cảnh app (`LIVE`).

    python3 tools/koa-wardrobe/build.py      # chạy từ apps/ios
"""
import json, math, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "Packages/ASCNDKit/Sources/ASCNDCore/Koa/KoaSceneData.swift"
DST = ROOT / "Packages/ASCNDKit/Sources/ASCNDCore/Koa/KoaWardrobeData.swift"

s = SRC.read_text()
m = re.search(r'##"(.*)"##', s, re.S)
d = json.loads(m.group(1))

# Các món đã vẽ lại, theo ô. Nhóm vẽ RN của chúng bị bỏ trước khi chèn bản mới.
REDRAWN = {
    "head": ["cap", "band", "beanie", "santa", "antler", "pumpkin", "witch", "khanxep", "phones", "lion"], "face": ["shades", "goggles", "mask", "eyepatch", "beard", "tuong", "vr", "nosestrip", "heart", "dragon"], "top": ["tee", "tank", "hoodie", "xmas", "aodai", "ghost", "windbreak", "jersey", "lion", "armor"], "bottom": ["short", "legging", "jogger", "xmaspants", "tetpants", "tutu", "camo", "swim", "ghostpants", "flame"],
    "shoes": ["sneaker", "runner", "boot", "xmasboot", "hai", "sandal", "socks", "glow", "ghostshoe", "wing"], "back": ["backpack", "hydro", "angel", "bat", "giftbag", "lixi", "cape", "oxygen", "dragonwing", "jetpack"], "hand": ["bottle", "dumbbell", "towel", "rope", "candy", "lantern", "broom", "redenv", "trophy", "sparkler"],
}
gone = {f"it_{slot}_{i}" for slot, ids in REDRAWN.items() for i in ids}
def _all(n):
    yield n
    for k in n.get("kids", []): yield from _all(k)
# Nhóm RN cũ, nhớ theo danh tính: bản mới được chèn cạnh chúng trước, bỏ chúng sau.
old_groups = {id(n) for n in _all({"kids": d["nodes"]}) if n.get("if") in gone}
def prune(n):
    if "kids" in n:
        n["kids"] = [prune(k) for k in n["kids"] if id(k) not in old_groups]
    return n


def P(dd, **a): a['d'] = dd; return {"t": "path", "a": fix(a)}
def E(cx, cy, rx, ry, **a): a.update(cx=cx, cy=cy, rx=rx, ry=ry); return {"t": "ellipse", "a": fix(a)}
def C(cx, cy, r, **a): a.update(cx=cx, cy=cy, r=r); return {"t": "circle", "a": fix(a)}
def R(x, y, w, h, rx, **a): a.update(x=x, y=y, width=w, height=h, rx=rx); return {"t": "rect", "a": fix(a)}
def G(kids, **k): n = {"t": "g", "kids": kids}; n.update(k); return n
def fix(a): return {k.replace('_', '-'): v for k, v in a.items()}

FUR, FURD, OUT = "#BFC7CF", "#A9B2BC", "#8A94A1"

nodes = d['nodes']

# ── BỎ ĐỘNG TÁC CHẠY VÀ GIÃN CƠ (Kiệt 21/12: "xoá động tác chạy và giãn cơ ra khỏi toàn hệ thống"): tay, chân, vạch gió,
#    mồ hôi của hai dáng ấy không vào cảnh app. Thân nghiêng (`torsoRun`) giữ lại vì dáng quay 3/4 dùng chung.
DROPPED_POSES = {"poseRun", "poseStretch"}
def drop_poses(n):
    n['kids'] = [k for k in n['kids'] if k.get('if') not in DROPPED_POSES]
    for k in n['kids']:
        if 'kids' in k: drop_poses(k)
drop_poses(root0 := {'kids': nodes})
nodes = d['nodes'] = root0['kids']
rig = next(n for n in nodes if n.get('id') == 'POSERIG')
poserig_inner = rig['kids'][0]            # g trong POSERIG
body = poserig_inner['kids'][0]                # BODYRIG
assert body['id'] == 'BODYRIG'
def outer(flag):
    return [k for k in poserig_inner['kids'] if k.get('if') == flag]
def walk(n):
    yield n
    for k in n.get('kids', []): yield from walk(k)
headrig = next(n for n in walk(rig) if n.get('id') == 'HEADRIG')
face = next(n for n in walk(rig) if n.get('id') == 'FACE')
faceshift = face['kids'][0]
assert faceshift.get('bind') == 'faceShift'

# ── 1. NÓN LƯỠI TRAI: ôm đỉnh đầu, vẽ SAU mặt trước đầu (RN: sau tai, bị đầu che nên
#     trông như đậu trên đỉnh); lưỡi chĩa sang trái, ra ngoài khuôn mặt.
CAP = "#D64545"; CAPD = "#B23636"
cap = G([G([G([
    P("M60 60 C 40 57 18 60 8 70 C 22 78 48 75 68 64 Z", fill=CAPD),                        # lưỡi
    P("M8 70 C 22 78 48 75 68 64", stroke="#8E2A2A", stroke_width=1.6, fill="none", opacity=0.6),
    P("M40 72 C 38 40 72 16 120 16 C 168 16 202 40 200 72 C 184 58 154 50 120 50 C 86 50 56 58 40 72 Z", fill=CAP),
    P("M42 70 C 58 57 88 50 120 50 C 152 50 182 57 198 70", stroke=CAPD, stroke_width=5, fill="none", stroke_linecap="round"),
    P("M120 17 L120 50", stroke=CAPD, stroke_width=2, opacity=0.55),
    P("M86 22 C 78 32 76 42 78 53", stroke=CAPD, stroke_width=2, fill="none", opacity=0.4),
    P("M154 22 C 162 32 164 42 162 53", stroke=CAPD, stroke_width=2, fill="none", opacity=0.4),
    P("M70 34 C 84 25 100 21 112 21", stroke="#FFFFFF", stroke_width=4, fill="none", stroke_linecap="round", opacity=0.28),
    C(120, 17, 5, fill="#E8B23A"),
])], tf=[["t", 0, 11]])], **{"if": "it_head_cap"})
# Chèn ngay TRƯỚC nhóm mặt: sau mặt trước đầu VÀ sau tai gần (`turnedView`, khi quay
# 3/4 / chạy tai gần vẽ sau đầu — chèn sớm hơn thì tai che nửa nón).
hi = [i for i, k in enumerate(headrig['kids']) if k.get('id') == 'FACE'][0] - 1
headrig['kids'].insert(hi + 1, cap)

# ── Ô ĐẦU (còn lại): cùng nguyên tắc với nón — vẽ đè lên đầu (sau HEAD, trước mặt),
#    ôm từ tai này sang tai kia; mép dưới giữ trên lông mày (y ≈ 50 ở giữa, toạ độ đầu).
def hat(flag, kids):
    headrig['kids'].insert(hi + 1, G([G(kids, tf=[["t", 0, 11]])], **{"if": flag}))
RIM = "C 184 58 154 50 120 50 C 86 50 56 58 40 72 Z"   # mép dưới chung, từ (200,72) về (40,72)

# băng đô thể thao: dải vải ôm trán, sọc trắng, hai đuôi buộc bên phải
hat("it_head_band", [
    P("M194 62 C 206 60 214 68 216 80 C 208 76 200 72 192 70 Z", fill="#2E8FCB"),
    P("M192 64 C 204 68 210 78 210 90 C 202 84 196 78 190 72 Z", fill="#2E8FCB", opacity=0.85),
    P("M44 62 C 58 44 88 34 120 34 C 152 34 182 44 196 62 L 197 72 C 182 56 152 47 120 47 C 88 47 58 56 43 72 Z", fill="#3FA9E5"),
    P("M46 66 C 60 49 89 40.5 120 40.5 C 151 40.5 180 49 194 66", stroke="#FFFFFF", stroke_width=2.6, fill="none", opacity=0.85),
])
# nón len: thân đan, vành gập có gân, quả bông
hat("it_head_beanie", [
    P("M40 70 C 38 34 74 10 120 10 C 166 10 202 34 200 70 " + RIM, fill="#3F9E63"),
    P("M78 24 C 74 36 74 46 76 54 M100 14 C 98 28 98 40 99 50 M140 14 C 142 28 142 40 141 50 M162 24 C 166 36 166 46 164 54",
      stroke="#2F7A4C", stroke_width=2, fill="none", opacity=0.5),
    P("M38 72 C 56 56 86 48 120 48 C 154 48 184 56 202 72 L 201 60 C 184 44 154 37 120 37 C 86 37 56 44 39 60 Z", fill="#2F7A4C"),
    P("M56 60 L 55 52 M72 54 L 71 45 M88 50 L 88 41 M104 48 L 104 39 M120 48 L 120 38 M136 48 L 136 39 M152 50 L 152 41 "
      "M168 54 L 169 45 M184 60 L 185 52", stroke="#245E3B", stroke_width=2, opacity=0.6),
    C(120, 8, 11, fill="#F4F6F8", stroke="#A9B2BC", stroke_width=1.6),
])
# nón Noel: chóp đổ sang phải, bông trắng, vành lông trắng
hat("it_head_santa", [
    P("M40 66 C 44 30 80 8 124 8 C 160 8 186 22 202 42 C 216 58 222 78 216 94 C 208 78 196 66 182 60 "
      "C 160 52 140 50 120 50 C 86 50 58 56 40 66 Z", fill="#D64545"),
    P("M150 14 C 176 22 196 40 206 62", stroke="#B23636", stroke_width=3, fill="none", opacity=0.5),
    C(217, 98, 11, fill="#F4F6F8", stroke="#A9B2BC", stroke_width=1.6),
    P("M36 72 C 54 54 86 45 120 45 C 154 45 186 54 204 72 C 206 79 201 83 195 80 C 180 64 152 57 120 57 "
      "C 88 57 60 64 45 80 C 39 83 34 79 36 72 Z", fill="#F4F6F8", stroke="#A9B2BC", stroke_width=1.6),
])
# gạc tuần lộc: gắn trên băng đô nâu, mọc từ đỉnh đầu
hat("it_head_antler", [
    G([P("M92 40 C 84 26 80 14 82 2"), P("M84 22 L 68 12"), P("M83 12 L 92 0"),
       P("M148 40 C 156 26 160 14 158 2"), P("M156 22 L 172 12"), P("M157 12 L 148 0")],
      a={"stroke": "#8A6A3B", "stroke-width": 7, "stroke-linecap": "round", "fill": "none"}),
    P("M46 62 C 62 44 90 36 120 36 C 150 36 178 44 194 62", stroke="#6B4F2A", stroke_width=6, fill="none", stroke_linecap="round"),
])
# mũ bí ngô: múi cong, vành sẫm, cuống và lá xanh
hat("it_head_pumpkin", [
    P("M40 70 C 38 32 74 12 120 12 C 166 12 202 32 200 70 " + RIM, fill="#E8842A"),
    P("M86 18 C 74 32 70 46 72 56 M108 13 C 102 28 100 40 101 50 M132 13 C 138 28 140 40 139 50 M154 18 C 166 32 170 46 168 56",
      stroke="#C46A1C", stroke_width=3, fill="none"),
    P("M40 72 C 56 58 86 50 120 50 C 154 50 184 58 200 72", stroke="#C46A1C", stroke_width=6, fill="none", stroke_linecap="round"),
    P("M116 14 C 114 4 120 -2 128 0", stroke="#2F7A4C", stroke_width=5, fill="none", stroke_linecap="round"),
    P("M124 6 C 132 -2 146 0 148 8 C 140 12 130 12 124 6 Z", fill="#3F9E63"),
])
# mũ phù thuỷ: vành rộng ngang đầu, chóp cong, băng vàng
hat("it_head_witch", [
    P("M70 54 C 86 30 102 6 124 -6 C 130 -8 134 -4 130 2 C 128 8 136 14 142 22 C 154 36 164 46 172 54 Z", fill="#7A5BC4"),
    P("M76 50 C 100 43 140 43 166 50 L 160 38 C 138 33 102 33 82 38 Z", fill="#E8B23A"),
    P("M12 62 C 40 44 200 44 228 62 C 200 74 40 74 12 62 Z", fill="#5B41A0"),
    P("M12 62 C 40 74 200 74 228 62", stroke="#45307D", stroke_width=2, fill="none", opacity=0.7),
])
# khăn xếp: khăn quấn nhiều lớp, nếp chéo chữ V phía trước
hat("it_head_khanxep", [
    P("M40 72 C 38 40 74 20 120 20 C 166 20 202 40 200 72 " + RIM, fill="#D64545"),
    P("M42 66 C 66 46 94 38 120 38 C 146 38 174 46 198 66", stroke="#B23636", stroke_width=6, fill="none", stroke_linecap="round"),
    P("M48 52 C 72 34 98 28 120 28 C 142 28 168 34 192 52", stroke="#E8B23A", stroke_width=4, fill="none", stroke_linecap="round"),
    P("M100 52 L 120 26 L 140 52", stroke="#B23636", stroke_width=5, fill="none", stroke_linejoin="round"),
    P("M108 52 L 120 36 L 132 52", stroke="#E8B23A", stroke_width=3, fill="none", stroke_linejoin="round"),
])
# tai nghe: vòng qua đỉnh đầu, hai bên tai là chụp tai to có đệm
hat("it_head_phones", [
    P("M48 72 C 44 28 80 4 120 4 C 160 4 196 28 192 72", stroke="#39424E", stroke_width=10, fill="none", stroke_linecap="round"),
    P("M60 40 C 76 16 100 10 120 10", stroke="#5B6573", stroke_width=3, fill="none", stroke_linecap="round", opacity=0.6),
    R(26, 56, 32, 46, 14, fill="#2A313B"), R(33, 64, 18, 30, 9, fill="#3FA9E5"),
    R(182, 56, 32, 46, 14, fill="#2A313B"), R(189, 64, 18, 30, 9, fill="#3FA9E5"),
])
# mũ lân: đỏ, viền vàng, bông vàng trên đỉnh, chấm xanh, sừng nhỏ
hat("it_head_lion", [
    P("M38 72 C 36 34 72 8 120 8 C 168 8 204 34 202 72 " + RIM.replace("40 72", "38 72"), fill="#D64545"),
    P("M38 72 C 56 57 86 49 120 49 C 154 49 184 57 202 72", stroke="#E8B23A", stroke_width=7, fill="none", stroke_linecap="round"),
    P("M60 44 C 80 32 100 28 120 28 C 140 28 160 32 180 44", stroke="#E8B23A", stroke_width=3, fill="none", opacity=0.8),
    C(84, 30, 8, fill="#3F9E63"), C(156, 30, 8, fill="#3F9E63"),
    P("M120 2 L 112 -8 L 128 -8 Z", fill="#E8B23A"),
    C(120, 12, 12, fill="#E8B23A"), C(116, 8, 4, fill="#FFFFFF", opacity=0.45),
])

# ── 2. KÍNH ĐEN: trong nhóm mặt (theo nghiêng / quay), tròng đủ to che cả mắt mở to.
SH = "#2A313B"
def lens(flip):
    f = (lambda x: 240 - x) if flip else (lambda x: x)
    d1 = f"M{f(54)} 73 C {f(54)} 68 {f(58)} 66 {f(64)} 66 L {f(100)} 66 C {f(106)} 66 {f(110)} 68 {f(110)} 73 " \
         f"L {f(108)} 104 C {f(107)} 116 {f(98)} 122 {f(84)} 122 C {f(68)} 122 {f(58)} 116 {f(56)} 104 Z"
    g1 = f"M{f(64)} 73 L {f(78)} 73 L {f(66)} 98 Z"
    return [P(d1, fill=SH), P(g1, fill="#FFFFFF", opacity=0.16)]
shades = G(lens(False) + lens(True) + [
    P("M108 74 C 114 67 126 67 132 74", stroke=SH, stroke_width=5, fill="none", stroke_linecap="round"),
    P("M55 72 L 42 77", stroke=SH, stroke_width=4, stroke_linecap="round"),
    P("M185 72 L 198 77", stroke=SH, stroke_width=4, stroke_linecap="round"),
], **{"if": "it_face_shades"})
faceshift['kids'].append(shades)

# ── Ô MẶT (còn lại): mọi món nằm trong nhóm mặt (theo đầu nghiêng / quay). Kính, khẩu
#    trang, râu… vẽ ĐÈ lên mặt; sơn tuồng và mặt nạ rồng vẽ DƯỚI mắt / mũi / miệng để
#    mắt Koa vẫn hiện (RN che mắt bằng hai vòng tròn). Toạ độ mặt: mắt (82|158, 96),
#    mắt mở to tới y 69…121, mũi 107…133 × 84…126, miệng 128…148, cằm 168.
def face_over(flag, kids): faceshift['kids'].append(G(kids, **{"if": flag}))
def face_under(flag, kids): faceshift['kids'].insert(0, G(kids, **{"if": flag}))
def temples(colour, w=4):
    return [P("M55 92 L 42 96", stroke=colour, stroke_width=w, stroke_linecap="round"),
            P("M185 92 L 198 96", stroke=colour, stroke_width=w, stroke_linecap="round")]

# kính bơi: tròng trong (thấy mắt), viền xanh dày, dây ra hai bên
face_over("it_face_goggles", temples("#2E8FCB", 6) + [
    C(82, 96, 27, fill="#8FD8F5", opacity=0.45), C(158, 96, 27, fill="#8FD8F5", opacity=0.45),
    C(82, 96, 27, fill="none", stroke="#2E8FCB", stroke_width=5), C(158, 96, 27, fill="none", stroke="#2E8FCB", stroke_width=5),
    P("M109 92 C 114 87 126 87 131 92", stroke="#2E8FCB", stroke_width=5, fill="none", stroke_linecap="round"),
    P("M66 86 C 70 78 78 75 86 75", stroke="#FFFFFF", stroke_width=3, fill="none", stroke_linecap="round", opacity=0.7),
    P("M142 86 C 146 78 154 75 162 75", stroke="#FFFFFF", stroke_width=3, fill="none", stroke_linecap="round", opacity=0.7),
])
# khẩu trang: che mũi + miệng, nếp gấp, quai vòng ra hai tai
face_over("it_face_mask", [
    P("M84 118 C 70 112 56 104 48 94", stroke="#A9B2BC", stroke_width=2.5, fill="none", stroke_linecap="round"),
    P("M156 118 C 170 112 184 104 192 94", stroke="#A9B2BC", stroke_width=2.5, fill="none", stroke_linecap="round"),
    P("M100 104 C 112 99 128 99 140 104 C 150 108 156 116 158 126 C 158 146 142 158 120 158 C 98 158 82 146 82 126 "
      "C 84 116 90 108 100 104 Z", fill="#F4F6F8", stroke="#A9B2BC", stroke_width=1.6),
    P("M90 122 C 108 118 132 118 150 122 M88 134 C 108 130 132 130 152 134 M92 146 C 108 143 132 143 148 146",
      stroke="#A9B2BC", stroke_width=1.6, fill="none", opacity=0.8),
])
# bịt mắt cướp biển: miếng bịt mắt phải, dây chéo qua trán
face_over("it_face_eyepatch", [
    P("M44 78 C 78 62 118 56 140 72", stroke="#39424E", stroke_width=4, fill="none", stroke_linecap="round"),
    P("M180 84 C 188 90 194 98 198 106", stroke="#39424E", stroke_width=4, fill="none", stroke_linecap="round"),
    P("M136 78 C 146 69 172 69 182 80 C 187 98 180 117 162 123 C 146 125 135 113 133 96 C 133 88 134 82 136 78 Z", fill="#2A313B"),
    P("M144 82 C 150 77 160 76 168 79", stroke="#FFFFFF", stroke_width=2.4, fill="none", stroke_linecap="round", opacity=0.25),
])
# râu ông già: ria mép trên miệng, chòm râu ôm quanh miệng xuống dưới cằm (miệng vẫn hiện)
face_over("it_face_beard", [
    P("M70 122 C 70 160 92 188 120 188 C 148 188 170 160 170 122 C 162 140 150 150 140 152 C 134 156 128 158 120 158 "
      "C 112 158 106 156 100 152 C 90 150 78 140 70 122 Z", fill="#F4F6F8", stroke="#A9B2BC", stroke_width=1.6),
    P("M86 160 C 90 166 96 168 100 166 M110 172 C 114 178 122 178 126 174 M138 164 C 142 168 148 166 152 160",
      stroke="#A9B2BC", stroke_width=1.6, fill="none", stroke_linecap="round", opacity=0.8),
    P("M120 129 C 110 120 94 120 87 131 C 97 128 108 133 120 135 C 132 133 143 128 153 131 C 146 120 130 120 120 129 Z",
      fill="#F4F6F8", stroke="#A9B2BC", stroke_width=1.4),
])
# sơn mặt tuồng: mảng đỏ nửa trên mặt, mày trắng, hoạ tiết vàng trên trán — DƯỚI mắt
face_under("it_face_tuong", [
    P("M50 80 C 66 58 174 58 190 80 C 192 104 182 124 162 128 C 146 130 134 120 120 120 C 106 120 94 130 78 128 "
      "C 58 124 48 104 50 80 Z", fill="#D64545", opacity=0.92),
    P("M58 74 C 72 62 94 62 104 72 C 92 69 74 70 58 80 Z", fill="#FFFFFF"),
    P("M182 74 C 168 62 146 62 136 72 C 148 69 166 70 182 80 Z", fill="#FFFFFF"),
    P("M106 64 L 120 50 L 134 64", stroke="#E8B23A", stroke_width=3.5, fill="none", stroke_linejoin="round"),
    C(120, 66, 4, fill="#E8B23A"),
    P("M50 80 C 66 58 174 58 190 80", stroke="#20242A", stroke_width=2, fill="none", opacity=0.5),
])
# kính thực tế ảo: hộp kính che kín mắt, quai trên đỉnh đầu và hai bên
face_over("it_face_vr", [
    P("M104 68 C 102 44 138 44 136 68", stroke="#39424E", stroke_width=6, fill="none", stroke_linecap="round"),
    P("M52 96 L 40 98 M188 96 L 200 98", stroke="#39424E", stroke_width=6, stroke_linecap="round"),
    R(50, 66, 140, 60, 20, fill="#2A313B"),
    R(60, 76, 120, 40, 14, fill="#4A5A72"),
    P("M68 84 C 90 78 120 78 140 82", stroke="#FFFFFF", stroke_width=3, fill="none", stroke_linecap="round", opacity=0.25),
    C(178, 74, 4, fill="#3FA9E5"),
])
# miếng dán mũi: ngang sống mũi, có lỗ thoáng
face_over("it_face_nosestrip", [
    R(99, 97, 42, 12, 6, fill="#F4F6F8", stroke="#8A94A1", stroke_width=1.4),
    C(108, 103, 1.3, fill="#A9B2BC"), C(132, 103, 1.3, fill="#A9B2BC"),
])
# kính trái tim: tròng hình tim đủ to che mắt, gọng và càng như kính đen
def heart(cx, cy=96):
    return (f"M{cx-27} {cy-8} C {cx-27} {cy-25} {cx-6} {cy-30} {cx} {cy-14} C {cx+6} {cy-30} {cx+27} {cy-25} {cx+27} {cy-8} "
            f"C {cx+27} {cy+11} {cx+9} {cy+22} {cx} {cy+29} C {cx-9} {cy+22} {cx-27} {cy+11} {cx-27} {cy-8} Z")
face_over("it_face_heart", temples("#C94A62") + [
    P(heart(82), fill="#E8657B", stroke="#C94A62", stroke_width=2.5),
    P(heart(158), fill="#E8657B", stroke="#C94A62", stroke_width=2.5),
    P("M107 88 C 113 83 127 83 133 88", stroke="#C94A62", stroke_width=4, fill="none", stroke_linecap="round"),
    P("M66 84 C 68 78 74 75 79 76", stroke="#FFFFFF", stroke_width=3, fill="none", stroke_linecap="round", opacity=0.5),
    P("M142 84 C 144 78 150 75 155 76", stroke="#FFFFFF", stroke_width=3, fill="none", stroke_linecap="round", opacity=0.5),
])
# mặt nạ rồng: mảng vàng nửa trên mặt, viền mắt đỏ, sừng xanh, râu rồng — DƯỚI mắt
face_under("it_face_dragon", [
    P("M64 64 L 50 40 M176 64 L 190 40", stroke="#3F9E63", stroke_width=7, stroke_linecap="round"),
    P("M60 122 C 44 126 36 136 34 148 M180 122 C 196 126 204 136 206 148", stroke="#D64545", stroke_width=4,
      fill="none", stroke_linecap="round"),
    P("M48 78 C 70 56 170 56 192 78 C 194 106 180 128 158 132 C 140 134 132 126 120 126 C 108 126 100 134 82 132 "
      "C 60 128 46 106 48 78 Z", fill="#E8B23A"),
    E(82, 96, 23, 28, fill="none", stroke="#D64545", stroke_width=5),
    E(158, 96, 23, 28, fill="none", stroke="#D64545", stroke_width=5),
    C(104, 68, 3, fill="#3F9E63"), C(120, 64, 3, fill="#3F9E63"), C(136, 68, 3, fill="#3F9E63"),
])

# ── 3. ÁO THUN: thân + tay áo VẼ SAU tay (cũ: tay che mất tay áo), tay áo theo từng tư thế.
TEE, TEED = "#F4F6F8", "#A9B2BC"
tee_body = G([
    P("M80 164 C 70 178 66 194 66 212 C 65 230 68 244 72 252 C 94 262 146 262 168 252 C 172 244 175 230 174 212 "
      "C 174 194 170 178 160 164 C 150 178 136 184 120 184 C 104 184 90 178 80 164 Z", fill=TEE, stroke=TEED, stroke_width=1.6),
    P("M74 246 C 96 255 144 255 166 246", stroke=TEED, stroke_width=1.6, fill="none", opacity=0.7),
    C(120, 218, 12, fill="#3FA9E5"),
    P("M114 214 C 116 210 124 210 126 214 C 126 220 120 224 120 224 C 120 224 114 220 114 214 Z", fill="#FFFFFF", opacity=0.9),
], **{"if": "it_top_tee"})
ti = [i for i, k in enumerate(body['kids']) if k.get('if') == 'it_top_tee'][0]
body['kids'].insert(ti + 1, tee_body)
def sleeve_stroke(dd, w=31):
    return [P(dd, stroke=TEED, stroke_width=w + 3, stroke_linecap="round", fill="none"),
            P(dd, stroke=TEE, stroke_width=w, stroke_linecap="round", fill="none"),
            P(dd, stroke=TEED, stroke_width=1.4, fill="none", opacity=0)]
# tay đứng yên (path tay to, không phải nét): tay áo là mảnh phủ phần vai
sl_idle_L = P("M69 168 C 58 177 50 189 46 201 C 56 209 70 212 80 208 C 85 199 90 192 92 186 C 90 172 80 163 69 168 Z",
              fill=TEE, stroke=TEED, stroke_width=1.6)
sl_idle_R = P("M171 168 C 182 177 190 189 194 201 C 184 209 170 212 160 208 C 155 199 150 192 148 186 C 150 172 160 163 171 168 Z",
              fill=TEE, stroke=TEED, stroke_width=1.6)
body['kids'].append(G([G([
    G([sl_idle_L], anim={"k": "koaArmL", "dur": 3600, "delay": 0, "ease": "io"}, o=[80, 178]),
    G([sl_idle_R], anim={"k": "koaArmR", "dur": 3600, "delay": 0, "ease": "io"}, o=[160, 178]),
], **{"if": "armsIdle"})], **{"if": "it_top_tee"}))
# tập tạ / ngồi: tay là nét 26pt → tay áo là đoạn đầu của cùng nét, rộng hơn
lift = outer('poseLift')[0]
la, lb = lift['kids'][0], lift['kids'][1]
for grp, dd in ((la, "M84 184 C 79 188 75 193 72 199"), (lb, "M156 184 C 161 188 165 193 168 199")):
    grp['kids'].insert(2, G(sleeve_stroke(dd), **{"if": "it_top_tee"}))
relax = outer('poseRelax')[0]['kids'][0]
relax['kids'].insert(2, G(sleeve_stroke("M76 182 C 71 189 67 196 65 204"), **{"if": "it_top_tee"}))
relax['kids'].append(G(sleeve_stroke("M164 182 C 169 189 173 196 175 204"), **{"if": "it_top_tee"}))

# ── Ô ÁO (còn lại): thân áo như RN (đã đúng chỗ), thêm tay áo theo từng tư thế — tay
#    áo RN nằm dưới cánh tay nên mất. Ba kiểu: "short" (cộc), "long" (tới cổ tay, chừa
#    bàn tay), "pad" (giáp vai). `body` chèn ngay sau nhóm RN của món.
TORSO_FLAGS = {}
def top_body(flag, kids):
    i = [j for j, k in enumerate(body['kids']) if k.get('if') == 'it_top_tee'][0]
    body['kids'].insert(i + 1, G(kids, **{"if": flag}))

LONG_IDLE_L = "M69 168 C 54 184 44 202 40 220 C 48 228 62 231 71 226 C 77 214 84 202 92 190 C 90 172 80 163 69 168 Z"
LONG_IDLE_R = "M171 168 C 186 184 196 202 200 220 C 192 228 178 231 169 226 C 163 214 156 202 148 190 C 150 172 160 163 171 168 Z"
CUFF_IDLE_L = "M41 219 C 49 226 62 229 71 225"
CUFF_IDLE_R = "M199 219 C 191 226 178 229 169 225"
PAD_IDLE_L = "M62 168 C 70 158 88 158 94 172 C 94 182 88 188 80 190 C 70 190 60 184 62 168 Z"
PAD_IDLE_R = "M178 168 C 170 158 152 158 146 172 C 146 182 152 188 160 190 C 170 190 180 184 178 168 Z"
# Tay dạng nét (tập tạ / ngồi): đoạn đầu (cộc) và gần hết cánh tay (dài).
STROKE = {
    "liftL": ("M84 184 C 79 188 75 193 72 199", "M84 184 C 72 194 68 204 69 212"),
    "liftR": ("M156 184 C 161 188 165 193 168 199", "M156 184 C 168 194 172 204 171 212"),
    "relaxL": ("M76 182 C 71 189 67 196 65 204", "M76 182 C 62 202 64 226 80 244"),
    "relaxR": ("M164 182 C 169 189 173 196 175 204", "M164 182 C 178 202 176 226 160 244"),
}

def sleeves(flag, kind, fill, edge, cuff=None):
    def stroke_sleeve(key):
        short, long = STROKE[key]
        if kind == "pad":
            x, y = (short.split()[0][1:], short.split()[1])
            return [E(float(x), float(y) + 2, 17, 13, fill=fill, stroke=edge, stroke_width=1.6)]
        d = short if kind == "short" else long
        out = [P(d, stroke=edge, stroke_width=34, stroke_linecap="round", fill="none"),
               P(d, stroke=fill, stroke_width=31, stroke_linecap="round", fill="none")]
        return out  # tay dạng nét: không bo tay — chấm tròn ở cổ tay trông như quả bóng
    def idle_sleeve(side):
        if kind == "short":
            return [P(sl_idle_L["a"]["d"] if side == "L" else sl_idle_R["a"]["d"], fill=fill, stroke=edge, stroke_width=1.6)]
        if kind == "long":
            out = [P(LONG_IDLE_L if side == "L" else LONG_IDLE_R, fill=fill, stroke=edge, stroke_width=1.6)]
            if cuff:
                out.append(P(CUFF_IDLE_L if side == "L" else CUFF_IDLE_R, stroke=cuff, stroke_width=6, fill="none",
                             stroke_linecap="round"))
            return out
        return [P(PAD_IDLE_L if side == "L" else PAD_IDLE_R, fill=fill, stroke=edge, stroke_width=1.6)]
    tag = {"if": flag}
    body['kids'].append(G([G([
        G(idle_sleeve("L"), anim={"k": "koaArmL", "dur": 3600, "delay": 0, "ease": "io"}, o=[80, 178]),
        G(idle_sleeve("R"), anim={"k": "koaArmR", "dur": 3600, "delay": 0, "ease": "io"}, o=[160, 178]),
    ], **{"if": "armsIdle"})], **tag))
    # dài: vẽ SAU bàn tay (circle) thì che bàn tay — chèn trước nó (index 2) như tee
    la['kids'].insert(2, G(stroke_sleeve("liftL"), **tag))
    lb['kids'].insert(2, G(stroke_sleeve("liftR"), **tag))
    relax['kids'].insert(2, G(stroke_sleeve("relaxL"), **tag))
    relax['kids'].insert(len(relax['kids']) - 1, G(stroke_sleeve("relaxR"), **tag))

NECK = "C 148 184 136 190 120 190 C 104 190 92 184 84 168 Z"
SHIRT = "M84 168 C 74 178 70 192 69 208 C 68 226 70 240 74 250 C 94 259 146 259 166 250 C 170 240 172 226 171 208 C 170 192 166 178 156 168 " + NECK
# áo ba lỗ: không tay (đúng kiểu), thêm viền nách / cổ trắng
top_body("it_top_tank", [
    P(SHIRT, fill="#3FA9E5"),
    P("M84 168 C 92 184 104 190 120 190 C 136 190 148 184 156 168", stroke="#FFFFFF", stroke_width=3, fill="none", opacity=0.9),
    P("M74 250 C 94 259 146 259 166 250", stroke="#2E8FCB", stroke_width=3, fill="none"),
])
# hoodie: mũ trùm gập sau cổ, túi kangaroo, dây rút, tay dài có bo
top_body("it_top_hoodie", [
    P(SHIRT, fill="#8A94A1"),
    P("M76 170 C 82 154 100 148 120 148 C 140 148 158 154 164 170 C 152 184 136 190 120 190 C 104 190 88 184 76 170 Z", fill="#6E7885"),
    P("M92 226 C 104 220 136 220 148 226 L 152 248 C 132 254 108 254 88 248 Z", fill="#7B8592", stroke="#6E7885", stroke_width=1.6),
    P("M112 190 L 112 214 M128 190 L 128 214", stroke="#F4F6F8", stroke_width=3, stroke_linecap="round"),
    P("M74 250 C 94 259 146 259 166 250", stroke="#6E7885", stroke_width=5, fill="none", stroke_linecap="round"),
])
sleeves("it_top_hoodie", "long", "#8A94A1", "#6E7885", cuff="#6E7885")
# áo len Noel: thân đỏ, dải trắng, cây thông; tay dài bo trắng
top_body("it_top_xmas", [
    P(SHIRT, fill="#D64545"),
    P("M70 208 C 96 214 144 214 170 208", stroke="#F4F6F8", stroke_width=7, fill="none"),
    P("M120 220 L 108 242 L 132 242 Z", fill="#3F9E63"), R(117, 242, 6, 5, 1, fill="#8A6A3B"), C(120, 218, 4, fill="#E8B23A"),
    P("M74 250 C 94 259 146 259 166 250", stroke="#F4F6F8", stroke_width=5, fill="none", stroke_linecap="round"),
])
sleeves("it_top_xmas", "long", "#D64545", "#B23636", cuff="#F4F6F8")
# áo dài: thân dài xẻ tà, cổ đứng đỏ, hoa văn; tay dài
top_body("it_top_aodai", [
    P("M84 166 C 72 180 68 198 68 216 C 68 240 72 256 78 270 C 98 278 116 276 118 270 L 122 270 C 124 276 142 278 162 270 "
      "C 168 256 172 240 172 216 C 172 198 168 180 156 166 C 148 184 134 190 120 190 C 106 190 92 184 84 166 Z", fill="#E8B23A"),
    P("M108 178 C 110 186 130 186 132 178 L 132 190 C 128 194 112 194 108 190 Z", fill="#D64545"),
    P("M120 192 C 128 206 132 222 136 238", stroke="#D64545", stroke_width=3, fill="none", stroke_linecap="round"),
    C(98, 214, 6, fill="#D64545", opacity=0.85), C(146, 232, 5, fill="#D64545", opacity=0.85), C(104, 246, 4, fill="#D64545", opacity=0.85),
])
sleeves("it_top_aodai", "long", "#E8B23A", "#C9952C")
# áo ma: tấm vải trùm, gấu lượn sóng, hai mắt đen — trùm cả vai
top_body("it_top_ghost", [
    P("M74 162 C 58 178 54 202 54 226 C 54 246 60 260 66 270 C 78 262 90 272 104 266 C 114 274 126 274 136 266 "
      "C 150 272 162 262 174 270 C 180 260 186 246 186 226 C 186 202 182 178 166 162 C 152 184 136 192 120 192 "
      "C 104 192 88 184 74 162 Z", fill="#F4F6F8", stroke="#A9B2BC", stroke_width=1.8),
    E(106, 214, 6, 8, fill="#39424E"), E(134, 214, 6, 8, fill="#39424E"),
    P("M112 236 C 116 232 124 232 128 236", stroke="#39424E", stroke_width=3, fill="none", stroke_linecap="round"),
])
sleeves("it_top_ghost", "long", "#F4F6F8", "#A9B2BC")
# áo gió: khoá kéo giữa, sọc trắng ngang ngực và tay, tay dài
top_body("it_top_windbreak", [
    P(SHIRT, fill="#3F9E63"),
    P("M120 190 L 120 256", stroke="#2F7A4C", stroke_width=4), R(116, 192, 8, 10, 2, fill="#E8B23A"),
    P("M70 222 C 96 228 144 228 170 222", stroke="#FFFFFF", stroke_width=5, fill="none", opacity=0.9),
    P("M84 168 C 92 184 104 190 120 190 C 136 190 148 184 156 168", stroke="#2F7A4C", stroke_width=5, fill="none"),
])
sleeves("it_top_windbreak", "long", "#3F9E63", "#2F7A4C", cuff="#2F7A4C")
# áo thi đấu: không tay (áo bóng rổ), viền vàng, số 1
top_body("it_top_jersey", [
    P(SHIRT, fill="#7A5BC4"),
    P("M84 168 C 92 184 104 190 120 190 C 136 190 148 184 156 168", stroke="#E8B23A", stroke_width=4, fill="none"),
    P("M114 210 L 122 202 L 122 240 M114 240 L 130 240", stroke="#F4F6F8", stroke_width=6, fill="none",
      stroke_linecap="round", stroke_linejoin="round"),
    P("M74 250 C 94 259 146 259 166 250", stroke="#E8B23A", stroke_width=3, fill="none"),
])
# áo lân: đỏ, dải vàng và xanh, tay cộc viền vàng
top_body("it_top_lion", [
    P(SHIRT, fill="#D64545"),
    P("M68 206 C 96 198 144 198 172 206", stroke="#E8B23A", stroke_width=6, fill="none"),
    P("M70 232 C 98 224 142 224 170 232", stroke="#3F9E63", stroke_width=5, fill="none"),
    C(120, 218, 9, fill="#E8B23A"),
])
sleeves("it_top_lion", "short", "#D64545", "#E8B23A")
# giáp: tấm ngực kim loại, huy hiệu vàng, giáp vai
top_body("it_top_armor", [
    P(SHIRT, fill="#4A5A72"),
    P("M120 194 L 98 214 L 120 236 L 142 214 Z", fill="#E8B23A"),
    P("M120 202 L 106 214 L 120 228 L 134 214 Z", fill="#F2C95A"),
    P("M76 244 C 96 252 144 252 164 244", stroke="#6E7E96", stroke_width=4, fill="none"),
])
sleeves("it_top_armor", "pad", "#6E7E96", "#39424E")

# ── 4. QUẦN ĐÙI: có cạp, hai ống quanh đùi; khi ngồi thì phủ lên đùi.
SHO, SHOD = "#2E8FCB", "#1F6FA3"
shorts = G([
    P("M68 234 C 92 245 148 245 172 234 C 176 250 173 264 166 273 C 154 280 136 280 126 274 C 124 268 122 264 120 264 "
      "C 118 264 116 268 114 274 C 104 280 86 280 74 273 C 67 264 64 250 68 234 Z", fill=SHO),
    P("M68 236 C 92 247 148 247 172 236", stroke=SHOD, stroke_width=6, fill="none", stroke_linecap="round"),
    P("M74 248 L 78 271", stroke="#FFFFFF", stroke_width=3, stroke_linecap="round", opacity=0.85),
    P("M166 248 L 162 271", stroke="#FFFFFF", stroke_width=3, stroke_linecap="round", opacity=0.85),
    P("M120 246 L 120 262", stroke=SHOD, stroke_width=1.6, opacity=0.6),
], **{"if": "it_bottom_short"})
bi = [i for i, k in enumerate(body['kids']) if k.get('if') == 'it_bottom_short'][0]
body['kids'].insert(bi + 1, shorts)
sit = outer('legsSit')[0]
sit['kids'].insert(1, G([
    P("M64 266 C 84 250 156 250 176 266 C 179 272 177 277 172 279 C 150 270 90 270 68 279 C 63 277 61 272 64 266 Z", fill=SHO),
    P("M68 279 C 90 270 150 270 172 279", stroke=SHOD, stroke_width=2, fill="none", opacity=0.7),
], **{"if": "it_bottom_short"}))

# ── Ô QUẦN (còn lại). Quần dài = phần hông (sau thân) + hai ống quần vẽ đè lên chân
#    (đứng: ngay sau nhóm chân, trước giày; chạy: trong từng nhóm chân có hoạt ảnh) +
#    phủ đùi khi ngồi. Quần ngắn dùng lại dáng quần đùi. RN: một khối đứng yên, chạy
#    không theo bước, ngồi thì mất.
# đứng: cả quần (hông + hai ống tới mắt cá) vẽ SAU thân; chạy: hông sau thân + hai ống
# trong nhóm chân có hoạt ảnh (ống lộ dưới thân và theo bước chân).
FULL = ("M68 234 C 92 245 148 245 172 234 C 175 254 172 274 168 290 C 156 294 138 294 128 290 C 126 278 124 270 120 270 "
        "C 116 270 114 278 112 290 C 102 294 84 294 72 290 C 68 274 65 254 68 234 Z")
HIP = ("M68 234 C 92 245 148 245 172 234 C 175 250 172 264 168 274 L 72 274 C 68 264 65 250 68 234 Z")
def pant_leg(flip):
    f = (lambda x: 240 - x) if flip else (lambda x: x)
    return (f"M{f(104)} 250 C {f(115)} 253 {f(118)} 266 {f(118)} 289 C {f(108)} 293 {f(86)} 293 {f(73)} 289 "
            f"C {f(71)} 268 {f(74)} 258 {f(79)} 254 C {f(86)} 250 {f(96)} 249 {f(104)} 250 Z")
def cuffs(colour):
    return [P("M73 287 C 86 291 104 291 112 288", stroke=colour, stroke_width=5, fill="none", stroke_linecap="round"),
            P("M167 287 C 154 291 136 291 128 288", stroke=colour, stroke_width=5, fill="none", stroke_linecap="round")]
def cuff1(flip, colour):
    f = (lambda x: 240 - x) if flip else (lambda x: x)
    return P(f"M{f(74)} 287 C {f(86)} 291 {f(106)} 291 {f(117)} 287", stroke=colour, stroke_width=5, fill="none", stroke_linecap="round")
SIT = "M66 268 C 84 252 156 252 174 268 C 182 278 176 290 160 292 C 132 296 108 296 80 292 C 64 290 58 278 66 268 Z"
def pants(flag, fill, edge, hip_extra=(), leg_extra=lambda flip: [], sit_extra=(), cuff_colour=None, opacity=1):
    tag = {"if": flag}
    j = [k for k, n in enumerate(body['kids']) if n.get('if') == 'it_bottom_short'][0]
    stand = [P(FULL, fill=fill, opacity=opacity),
             P("M120 248 L 120 268", stroke=edge, stroke_width=1.6, opacity=0.6)]
    stand += cuffs(cuff_colour) if cuff_colour else []
    stand += leg_extra(False) + leg_extra(True)
    body['kids'].insert(j + 1, G([
        G(stand, **{"if": "legsStand"}),
        G(list(hip_extra)),
    ], **tag))
    sit['kids'].insert(1, G([P(SIT, fill=fill, opacity=opacity),
                             P("M74 272 C 96 288 144 288 166 272", stroke=edge, stroke_width=2.6, fill="none", opacity=0.6)]
                            + list(sit_extra), **tag))

pants("it_bottom_legging", "#39424E", "#2A313B",
      hip_extra=[P("M68 236 C 92 247 148 247 172 236", stroke="#4A5563", stroke_width=5, fill="none", stroke_linecap="round")])
pants("it_bottom_jogger", "#8A94A1", "#6E7885", cuff_colour="#6E7885",
      hip_extra=[P("M68 236 C 92 247 148 247 172 236", stroke="#6E7885", stroke_width=6, fill="none", stroke_linecap="round"),
                 P("M112 246 C 112 252 110 256 108 258 M128 246 C 128 252 130 256 132 258", stroke="#F4F6F8", stroke_width=2,
                   fill="none", stroke_linecap="round")],
      leg_extra=lambda flip: [P(f"M{240 - 76 if flip else 76} 256 L {240 - 76 if flip else 76} 278", stroke="#F4F6F8",
                                stroke_width=3, stroke_linecap="round")])
pants("it_bottom_tetpants", "#E8B23A", "#C9952C", cuff_colour="#D64545",
      hip_extra=[P("M68 236 C 92 247 148 247 172 236", stroke="#D64545", stroke_width=5, fill="none", stroke_linecap="round"),
                 C(96, 254, 3, fill="#D64545"), C(144, 254, 3, fill="#D64545")])
pants("it_bottom_camo", "#6E7A55", "#55603F",
      hip_extra=[C(90, 252, 7, fill="#55603F"), C(150, 256, 6, fill="#8A9670"), C(124, 244, 5, fill="#55603F")],
      leg_extra=lambda flip: [C(240 - 92 if flip else 92, 264, 6, fill="#55603F"), C(240 - 104 if flip else 104, 276, 5, fill="#8A9670")],
      sit_extra=[C(92, 264, 7, fill="#55603F"), C(140, 270, 6, fill="#8A9670"), C(118, 262, 5, fill="#55603F")])
pants("it_bottom_ghostpants", "#7A5BC4", "#5B41A0", opacity=0.92,
      leg_extra=lambda flip: [P(("M{0} 280 C {1} 286 {2} 286 {3} 280 C {4} 286 {5} 286 {6} 280").format(
          *[str(240 - x if flip else x) for x in (74, 78, 84, 88, 94, 100, 106)]), stroke="#B9A6F0", stroke_width=2.5, fill="none")])
pants("it_bottom_flame", "#E8842A", "#C46A1C",
      leg_extra=lambda flip: [P(("M{0} 282 C {1} 272 {0} 266 {2} 258 C {3} 266 {4} 272 {5} 282 Z").format(
          *[str(240 - x if flip else x) for x in (86, 82, 92, 96, 100, 98)]), fill="#E8B23A"),
          P(("M{0} 282 C {1} 276 {0} 272 {2} 266 C {3} 272 {4} 276 {5} 282 Z").format(
          *[str(240 - x if flip else x) for x in (102, 100, 106, 110, 112, 110)]), fill="#D64545", opacity=0.85)])

# quần ngắn: dáng quần đùi (đã vẽ ở trên) đổi màu / viền
SHORTS = shorts['kids'][0]['a']['d']
def short_like(flag, fill, band, extra=(), sit_extra=()):
    j = [k for k, n in enumerate(body['kids']) if n.get('if') == 'it_bottom_short'][0]
    body['kids'].insert(j + 1, G([P(SHORTS, fill=fill),
        P("M68 236 C 92 247 148 247 172 236", stroke=band, stroke_width=6, fill="none", stroke_linecap="round")] + list(extra),
        **{"if": flag}))
    sit['kids'].insert(1, G([
        P("M64 266 C 84 250 156 250 176 266 C 179 272 177 277 172 279 C 150 270 90 270 68 279 C 63 277 61 272 64 266 Z", fill=fill)]
        + list(sit_extra), **{"if": flag}))
# quần Noel: đỏ, gấu lông trắng
short_like("it_bottom_xmaspants", "#D64545", "#B23636",
           extra=[P("M74 271 C 86 278 106 278 114 272 M126 272 C 134 278 154 278 166 271", stroke="#F4F6F8", stroke_width=6,
                    fill="none", stroke_linecap="round")],
           sit_extra=[P("M68 277 C 90 268 150 268 172 277", stroke="#F4F6F8", stroke_width=5, fill="none", stroke_linecap="round")])
# quần bơi: cam, sọc trắng, dây rút
short_like("it_bottom_swim", "#E8842A", "#C46A1C",
           extra=[P("M72 254 C 96 262 144 262 168 254", stroke="#F4F6F8", stroke_width=4, fill="none"),
                  P("M116 242 C 114 250 112 254 110 256 M124 242 C 126 250 128 254 130 256", stroke="#F4F6F8", stroke_width=2,
                    fill="none", stroke_linecap="round")])
# váy tutu: xoè từ eo, hai lớp bèo; ngồi thì xoè trên đùi
j = [k for k, n in enumerate(body['kids']) if n.get('if') == 'it_bottom_short'][0]
body['kids'].insert(j + 1, G([
    P("M70 236 C 92 246 148 246 170 236 C 182 246 192 258 194 268 C 178 276 160 272 150 276 C 138 270 128 278 120 272 "
      "C 112 278 102 270 90 276 C 80 272 62 276 46 268 C 48 258 58 246 70 236 Z", fill="#E8657B"),
    P("M56 262 C 66 270 78 268 90 272 C 102 266 112 274 120 268 C 128 274 138 266 150 272 C 162 268 174 270 184 262",
      stroke="#F5A0B0", stroke_width=4, fill="none", stroke_linecap="round"),
    P("M70 236 C 92 246 148 246 170 236", stroke="#C94A62", stroke_width=6, fill="none", stroke_linecap="round"),
], **{"if": "it_bottom_tutu"}))
sit['kids'].insert(1, G([
    P("M56 268 C 74 248 166 248 184 268 C 190 278 180 284 168 280 C 150 286 90 286 72 280 C 60 284 50 278 56 268 Z", fill="#E8657B"),
    P("M62 272 C 90 264 150 264 178 272", stroke="#F5A0B0", stroke_width=4, fill="none", stroke_linecap="round"),
], **{"if": "it_bottom_tutu"}))

# ── 5. GIÀY SNEAKER: to hơn, có đế, dây, sọc màu — đọc được ở cỡ 76pt.
def sneaker(flip):
    f = (lambda x: 240 - x) if flip else (lambda x: x)
    return [
        P(f"M{f(70)} 290 C {f(70)} 274 {f(80)} 264 {f(96)} 264 C {f(112)} 264 {f(122)} 274 {f(123)} 288 L {f(123)} 292 L {f(70)} 292 Z",
          fill="#FFFFFF", stroke=OUT, stroke_width=1.6),
        P(f"M{f(70)} 290 C {f(70)} 282 {f(74)} 277 {f(80)} 276 C {f(84)} 282 {f(84)} 288 {f(82)} 292 L {f(70)} 292 Z", fill="#3FA9E5"),
        P(f"M{f(123)} 290 C {f(123)} 282 {f(119)} 277 {f(113)} 276 C {f(109)} 282 {f(109)} 288 {f(111)} 292 L {f(123)} 292 Z", fill="#3FA9E5"),
        P(f"M{f(68)} 291 C {f(68)} 288 {f(70)} 287 {f(74)} 287 L {f(120)} 287 C {f(123)} 287 {f(124)} 289 {f(124)} 292 "
          f"C {f(124)} 297 {f(120)} 300 {f(114)} 300 L {f(76)} 300 C {f(70)} 300 {f(68)} 296 {f(68)} 291 Z", fill="#5B6573"),
        P(f"M{f(84)} 285 C {f(92)} 281 {f(102)} 281 {f(110)} 285", stroke="#3FA9E5", stroke_width=3.5, fill="none", stroke_linecap="round"),
        P(f"M{f(88)} 270 L {f(104)} 270 M{f(87)} 275 L {f(105)} 275", stroke=OUT, stroke_width=1.6, stroke_linecap="round"),
    ]
for g in body['kids']:
    if g['t'] == 'g' and g.get('animBind') in ('shoeAnimL', 'shoeAnimR'):
        g['kids'].append(G(sneaker(False) + sneaker(True), **{"if": "it_shoes_sneaker"}))
sit['kids'].append(G([
    E(92, 284, 17, 10, fill="#5B6573"), E(92, 283, 13, 7, fill="#FFFFFF"), E(92, 283, 7, 3.5, fill="#3FA9E5", opacity=0.8),
    E(148, 284, 17, 10, fill="#5B6573"), E(148, 283, 13, 7, fill="#FFFFFF"), E(148, 283, 7, 3.5, fill="#3FA9E5", opacity=0.8),
], **{"if": "it_shoes_sneaker"}))

# ── Ô GIÀY (còn lại): cùng khung với sneaker mới (mũ giày, đế, mặt trên có chi tiết),
#    mỗi chiếc nằm trong nhóm giày có hoạt ảnh (theo bước chạy) + hai đế khi ngồi.
def shoe_pair(flag, one, sit_one):
    for g in body['kids']:
        if g['t'] == 'g' and g.get('animBind') in ('shoeAnimL', 'shoeAnimR'):
            g['kids'].append(G(one(False) + one(True), **{"if": flag}))
    sit['kids'].append(G(sit_one(92) + sit_one(148), **{"if": flag}))
def F(flip): return (lambda x: 240 - x) if flip else (lambda x: x)
def upper(flip, top=264, colour="#FFFFFF", edge=OUT):
    f = F(flip)
    return P(f"M{f(70)} 290 C {f(70)} {top + 10} {f(80)} {top} {f(96)} {top} C {f(112)} {top} {f(122)} {top + 10} {f(123)} 288 "
             f"L {f(123)} 292 L {f(70)} 292 Z", fill=colour, stroke=edge, stroke_width=1.6)
def sole(flip, colour="#5B6573"):
    f = F(flip)
    return P(f"M{f(68)} 291 C {f(68)} 288 {f(70)} 287 {f(74)} 287 L {f(120)} 287 C {f(123)} 287 {f(124)} 289 {f(124)} 292 "
             f"C {f(124)} 297 {f(120)} 300 {f(114)} 300 L {f(76)} 300 C {f(70)} 300 {f(68)} 296 {f(68)} 291 Z", fill=colour)
def sit_sole(colour, inner, accent=None):
    def one(cx):
        out = [E(cx, 284, 17, 10, fill=colour), E(cx, 283, 13, 7, fill=inner)]
        if accent: out.append(E(cx, 283, 7, 3.5, fill=accent, opacity=0.85))
        return out
    return one

# giày chạy bộ: xanh, đế trắng dày, vạch phản quang
shoe_pair("it_shoes_runner", lambda flip: [
    upper(flip, colour="#3FA9E5", edge="#2A86BC"), sole(flip, "#F4F6F8"),
    P(("M{0} 284 C {1} 280 {2} 280 {3} 284").format(*[F(flip)(x) for x in (78, 90, 104, 118)]), stroke="#F4F6F8", stroke_width=3.5,
      fill="none", stroke_linecap="round"),
    P(("M{0} 272 L {1} 276").format(*[F(flip)(x) for x in (90, 104)]), stroke="#E8B23A", stroke_width=3, stroke_linecap="round"),
], sit_sole("#F4F6F8", "#3FA9E5"))
# bốt da: cổ cao tới bắp chân, đế sẫm, dây buộc
shoe_pair("it_shoes_boot", lambda flip: [
    P(("M{0} 290 L {0} 262 C {0} 256 {1} 254 {2} 254 L {3} 254 C {4} 254 {5} 258 {5} 266 C {6} 274 {7} 280 {7} 288 "
       "L {7} 292 L {0} 292 Z").format(*[F(flip)(x) for x in (72, 76, 82, 108, 114, 116, 122, 124)]), fill="#6B4A2E"),
    sole(flip, "#4A3220"),
    P(("M{0} 262 L {1} 266 M{0} 270 L {1} 274 M{0} 278 L {1} 282").format(*[F(flip)(x) for x in (98, 108)]),
      stroke="#C9A06A", stroke_width=2, stroke_linecap="round"),
], sit_sole("#4A3220", "#6B4A2E"))
# bốt Noel: đỏ, cổ lông trắng
shoe_pair("it_shoes_xmasboot", lambda flip: [
    P(("M{0} 290 L {0} 264 L {1} 264 C {2} 270 {3} 278 {3} 288 L {3} 292 L {0} 292 Z").format(
        *[F(flip)(x) for x in (72, 114, 120, 124)]), fill="#D64545"),
    sole(flip, "#8E2A2A"),
    R(min(F(flip)(70), F(flip)(124)), 270, 54, 10, 5, fill="#F4F6F8", stroke="#A9B2BC", stroke_width=1.6),
    C(F(flip)(86), 275, 2, fill="#E4E9EE"), C(F(flip)(104), 275, 2, fill="#E4E9EE"),
], sit_sole("#8E2A2A", "#D64545"))
# hài: đỏ, mũi cong, hoa văn vàng
shoe_pair("it_shoes_hai", lambda flip: [
    P(("M{0} 290 C {0} 282 {1} 276 {2} 276 C {3} 276 {4} 280 {5} 286 C {6} 284 {7} 280 {8} 282 C {9} 288 {10} 292 {5} 293 "
       "L {0} 293 Z").format(*[F(flip)(x) for x in (72, 80, 96, 110, 116, 120, 124, 128, 130, 128, 124)]), fill="#D64545"),
    sole(flip, "#8E2A2A"),
    C(F(flip)(96), 284, 4, fill="#E8B23A"),
    P(("M{0} 282 C {1} 279 {2} 279 {3} 282").format(*[F(flip)(x) for x in (84, 90, 102, 108)]), stroke="#E8B23A", stroke_width=2,
      fill="none"),
], sit_sole("#8E2A2A", "#D64545", "#E8B23A"))
# dép quai hậu: đế nâu, hai quai sẫm, thấy chân lông
shoe_pair("it_shoes_sandal", lambda flip: [
    sole(flip, "#8A6A3B"),
    P(("M{0} 288 C {1} 278 {2} 278 {3} 288").format(*[F(flip)(x) for x in (76, 86, 104, 116)]), stroke="#39424E", stroke_width=5,
      fill="none", stroke_linecap="round"),
    P(("M{0} 288 C {1} 282 {2} 282 {3} 288").format(*[F(flip)(x) for x in (96, 102, 112, 118)]), stroke="#39424E", stroke_width=4,
      fill="none", stroke_linecap="round"),
], sit_sole("#8A6A3B", "#BFC7CF"))
# tất cao cổ: trắng, sọc đỏ, ôm bắp chân
shoe_pair("it_shoes_socks", lambda flip: [
    P(("M{0} 290 L {0} 260 L {1} 260 C {2} 268 {3} 278 {3} 288 L {3} 292 L {0} 292 Z").format(
        *[F(flip)(x) for x in (74, 112, 118, 122)]), fill="#F4F6F8", stroke="#A9B2BC", stroke_width=1.6),
    P(("M{0} 264 L {1} 264 M{0} 271 L {2} 271").format(*[F(flip)(x) for x in (74, 113, 115)]), stroke="#D64545", stroke_width=4),
], sit_sole("#F4F6F8", "#E4E9EE"))
# giày phát sáng: đen, đế viền xanh neon, quầng sáng dưới chân
shoe_pair("it_shoes_glow", lambda flip: [
    E(F(flip)(96), 298, 30, 5, fill="#6DE3FF", opacity=0.35),
    upper(flip, colour="#2A313B", edge="#39424E"), sole(flip, "#39424E"),
    P(("M{0} 296 L {1} 296").format(*[F(flip)(x) for x in (72, 120)]), stroke="#6DE3FF", stroke_width=4, stroke_linecap="round"),
    P(("M{0} 276 L {1} 280").format(*[F(flip)(x) for x in (90, 104)]), stroke="#6DE3FF", stroke_width=3, stroke_linecap="round"),
], sit_sole("#39424E", "#2A313B", "#6DE3FF"))
# giày ma: tím trong, mép lượn như vạt áo ma
shoe_pair("it_shoes_ghostshoe", lambda flip: [
    P(("M{0} 292 C {0} 276 {1} 266 {2} 266 C {3} 266 {4} 276 {4} 292 C {5} 296 {6} 290 {7} 295 C {8} 290 {9} 296 {0} 292 Z").format(
        *[F(flip)(x) for x in (70, 80, 96, 112, 123, 116, 108, 98, 88, 78)]), fill="#7A5BC4", opacity=0.85),
    C(F(flip)(90), 280, 2.5, fill="#F4F6F8"), C(F(flip)(102), 280, 2.5, fill="#F4F6F8"),
], sit_sole("#7A5BC4", "#B9A6F0"))
# giày cánh: vàng, đôi cánh trắng ở gót
shoe_pair("it_shoes_wing", lambda flip: [
    P(("M{0} 278 C {1} 266 {2} 264 {3} 268 C {4} 272 {5} 280 {0} 284 Z").format(*[F(flip)(x) for x in (72, 60, 48, 42, 50, 62)]),
      fill="#F4F6F8", stroke="#A9B2BC", stroke_width=1.6),
    P(("M{0} 274 C {1} 270 {2} 272 {3} 276").format(*[F(flip)(x) for x in (66, 58, 52, 50)]), stroke="#A9B2BC", stroke_width=1.4,
      fill="none"),
    upper(flip, colour="#E8B23A", edge="#C9952C"), sole(flip, "#C9952C"),
], sit_sole("#C9952C", "#E8B23A", "#F4F6F8"))

# ── 6. BALO: nhìn thẳng thì thấy quai qua vai + thân balo lộ hai bên; quay / chạy thì thấy ở hông.
BP, BPD, BPL = "#2F7A4C", "#245E3B", "#3F9E63"
pack_front = G([
    P("M54 172 C 54 160 64 154 76 154 L 164 154 C 176 154 186 160 186 172 L 188 244 C 188 256 178 262 166 262 "
      "L 74 262 C 62 262 52 256 52 244 Z", fill=BP),
], **{"if": "torsoStand"})
pack_side = G([
    R(30, 168, 44, 82, 16, fill=BP), R(36, 196, 30, 28, 9, fill=BPL), P("M38 206 L 64 206", stroke=BPD, stroke_width=2),
], **{"if": "torsoRun"})
bk = [i for i, k in enumerate(body['kids']) if k.get('if') == 'it_back_backpack'][0]
body['kids'].insert(bk + 1, G([pack_front, pack_side], **{"if": "it_back_backpack"}))
straps = G([
    G([
        P("M86 162 C 82 186 81 210 84 236", stroke=BP, stroke_width=9, fill="none", stroke_linecap="round"),
        P("M154 162 C 158 186 159 210 156 236", stroke=BP, stroke_width=9, fill="none", stroke_linecap="round"),
        P("M85 206 L 155 206", stroke=BPD, stroke_width=4, stroke_linecap="round"),
        R(113, 201, 14, 10, 3, fill="#E8B23A"),
    ], **{"if": "torsoStand"}),
    G([P("M78 168 C 96 186 112 206 124 236", stroke=BP, stroke_width=9, fill="none", stroke_linecap="round")], **{"if": "torsoRun"}),
], **{"if": "it_back_backpack"})
ai = [i for i, k in enumerate(body['kids']) if k.get('if') == 'armsIdle'][0]
body['kids'].insert(ai, straps)

# ── Ô SAU LƯNG (còn lại). Túi / bình đeo như balo mới: thân lộ hai bên lưng + quai
#    qua vai (đứng), ở hông + một quai chéo (quay / chạy). Cánh mọc cao hơn vai để tay
#    không che; áo choàng phủ từ vai xuống mắt cá, khuy cài trước cổ.
def back_item(flag, behind, front=()):
    i = [k for k, n in enumerate(body['kids']) if n.get('if') == 'it_back_backpack'][0]
    body['kids'].insert(i + 1, G(behind, **{"if": flag}))
    if front:
        j = [k for k, n in enumerate(body['kids']) if n.get('if') == 'armsIdle'][0]
        body['kids'].insert(j, G(list(front), **{"if": flag}))

def worn_pack(flag, colour, dark, light, side_extra=(), straps=True, chest=True):
    behind = [
        G([P("M56 176 C 56 164 66 158 78 158 L 162 158 C 174 158 184 164 184 176 L 186 240 C 186 252 176 258 164 258 "
             "L 76 258 C 64 258 54 252 54 240 Z", fill=colour)], **{"if": "torsoStand"}),
        G([R(30, 170, 44, 80, 16, fill=colour), R(36, 196, 30, 28, 9, fill=light)] + list(side_extra), **{"if": "torsoRun"}),
    ]
    front = []
    if straps:
        stand = [P("M86 162 C 82 186 81 210 84 236", stroke=colour, stroke_width=8, fill="none", stroke_linecap="round"),
                 P("M154 162 C 158 186 159 210 156 236", stroke=colour, stroke_width=8, fill="none", stroke_linecap="round")]
        if chest: stand.append(P("M85 206 L 155 206", stroke=dark, stroke_width=4, stroke_linecap="round"))
        front = [G(stand, **{"if": "torsoStand"}),
                 G([P("M78 168 C 96 186 112 206 124 236", stroke=colour, stroke_width=8, fill="none", stroke_linecap="round")],
                   **{"if": "torsoRun"})]
    back_item(flag, behind, front)

# bình nước đeo lưng: túi xanh, ống hút vòng qua vai ra trước ngực
worn_pack("it_back_hydro", "#2E8FCB", "#1F6FA3", "#3FA9E5", chest=False)
back_item("it_back_hydro", [], [G([
    P("M150 162 C 160 176 160 196 148 210", stroke="#39424E", stroke_width=4, fill="none", stroke_linecap="round"),
    R(142, 206, 10, 8, 3, fill="#39424E")], **{"if": "torsoStand"})])
# túi quà: túi đỏ thắt nơ vàng, quai đỏ
worn_pack("it_back_giftbag", "#D64545", "#B23636", "#E36A6A", chest=False)
back_item("it_back_giftbag", [], [G([
    P("M85 206 L 155 206", stroke="#E8B23A", stroke_width=4, stroke_linecap="round"),
    P("M120 206 C 108 194 98 196 100 204 C 102 212 112 210 120 206 C 128 210 138 212 140 204 C 142 196 132 194 120 206 Z",
      fill="#E8B23A"), C(120, 206, 4, fill="#C9952C")], **{"if": "torsoStand"})])
# lì xì: bao đỏ to đeo lưng, đồng tiền vàng lộ hai bên
worn_pack("it_back_lixi", "#D64545", "#B23636", "#E8B23A", chest=False,
          side_extra=[C(51, 210, 9, fill="#E8B23A"), C(51, 210, 4, fill="#D64545")])
back_item("it_back_lixi", [], [G([
    P("M85 200 L 155 200", stroke="#B23636", stroke_width=4, stroke_linecap="round"),
    R(106, 196, 28, 36, 4, fill="#D64545", stroke="#B23636", stroke_width=1.4),
    P("M106 204 L 120 212 L 134 204", stroke="#B23636", stroke_width=1.6, fill="none"),
    C(120, 218, 7, fill="#E8B23A"), R(117.5, 215.5, 5, 5, 0.5, fill="#D64545")], **{"if": "torsoStand"})])
# bình oxy: hai bình xám dựng sau lưng, van đen trên vai
back_item("it_back_oxygen", [
    G([R(52, 150, 30, 96, 14, fill="#8A94A1"), R(158, 150, 30, 96, 14, fill="#8A94A1"),
       R(60, 138, 14, 14, 5, fill="#39424E"), R(166, 138, 14, 14, 5, fill="#39424E")], **{"if": "torsoStand"}),
    G([R(30, 160, 28, 88, 13, fill="#8A94A1"), R(37, 148, 14, 14, 5, fill="#39424E")], **{"if": "torsoRun"}),
], [G([P("M86 162 C 82 186 81 210 84 236", stroke="#5B6573", stroke_width=7, fill="none", stroke_linecap="round"),
       P("M154 162 C 158 186 159 210 156 236", stroke="#5B6573", stroke_width=7, fill="none", stroke_linecap="round"),
       P("M150 168 C 166 176 168 196 152 208", stroke="#39424E", stroke_width=4, fill="none", stroke_linecap="round")],
      **{"if": "torsoStand"})])
# ba lô phản lực: hai ống đẩy cao hơn vai, lửa cam dưới đáy
back_item("it_back_jetpack", [
    G([R(46, 140, 30, 96, 14, fill="#6E7E96"), R(164, 140, 30, 96, 14, fill="#6E7E96"),
       R(50, 132, 22, 14, 6, fill="#4A5A72"), R(168, 132, 22, 14, 6, fill="#4A5A72"),
       P("M50 236 C 54 256 64 262 61 276 C 56 266 46 258 50 236 Z", fill="#E8842A"),
       P("M190 236 C 186 256 176 262 179 276 C 184 266 194 258 190 236 Z", fill="#E8842A"),
       P("M56 238 C 58 250 62 254 60 262 C 57 256 54 250 56 238 Z", fill="#E8B23A"),
       P("M184 238 C 182 250 178 254 180 262 C 183 256 186 250 184 238 Z", fill="#E8B23A")], **{"if": "torsoStand"}),
    G([R(28, 156, 30, 88, 14, fill="#6E7E96"), R(32, 148, 22, 12, 5, fill="#4A5A72"),
       P("M34 244 C 38 262 46 268 43 280 C 38 270 30 262 34 244 Z", fill="#E8842A")], **{"if": "torsoRun"}),
], [G([P("M86 162 C 82 186 81 210 84 236", stroke="#4A5A72", stroke_width=8, fill="none", stroke_linecap="round"),
       P("M154 162 C 158 186 159 210 156 236", stroke="#4A5A72", stroke_width=8, fill="none", stroke_linecap="round"),
       P("M85 206 L 155 206", stroke="#39424E", stroke_width=4, stroke_linecap="round"), C(120, 206, 5, fill="#E8B23A")],
      **{"if": "torsoStand"})])

# cánh: mọc từ bả vai, cao hơn vai, toả ra ngoài cánh tay
def wings(flag, left, fill, edge=None, extra=()):
    right = left.replace("M", "M").split()
    def mirror(d):
        out = []
        for tok in d.split():
            head = tok[0] if tok[0].isalpha() else ""
            num = tok[1:] if head else tok
            out.append(tok)
        return d
    kids = [P(left, fill=fill, **({"stroke": edge, "stroke_width": 1.6} if edge else {})),
            {"t": "g", "tf": [["t", 240, 0], ["s", -1, 1]], "kids": [P(left, fill=fill, **({"stroke": edge, "stroke_width": 1.6} if edge else {}))]}]
    back_item(flag, kids + list(extra))
ANGEL = "M80 172 C 56 150 26 140 10 150 C 2 160 6 176 18 182 C 8 190 8 204 20 210 C 14 220 20 232 32 232 C 48 232 64 214 76 196 Z"
wings("it_back_angel", ANGEL, "#FFFFFF", edge="#A9B2BC", extra=[
    P("M22 170 C 36 170 52 176 66 186 M24 198 C 38 196 52 198 64 204", stroke="#D7DDE3", stroke_width=2, fill="none",
      stroke_linecap="round"),
    {"t": "g", "tf": [["t", 240, 0], ["s", -1, 1]], "kids": [
        P("M22 170 C 36 170 52 176 66 186 M24 198 C 38 196 52 198 64 204", stroke="#D7DDE3", stroke_width=2, fill="none",
          stroke_linecap="round")]}])
BAT = "M80 174 C 58 146 26 132 4 138 C 12 150 14 162 8 176 C 20 172 30 178 32 190 C 42 182 54 186 58 198 C 66 190 74 186 78 192 Z"
wings("it_back_bat", BAT, "#4A3A6B", extra=[
    P("M76 176 L 12 146 M76 182 L 30 186 M76 188 L 56 196", stroke="#35284F", stroke_width=2, fill="none", stroke_linecap="round"),
    {"t": "g", "tf": [["t", 240, 0], ["s", -1, 1]], "kids": [
        P("M76 176 L 12 146 M76 182 L 30 186 M76 188 L 56 196", stroke="#35284F", stroke_width=2, fill="none", stroke_linecap="round")]}])
DRAGON = "M80 172 C 60 136 28 118 2 124 C 10 138 12 150 6 166 C 20 160 30 166 30 180 C 42 170 54 174 56 188 C 64 180 74 180 78 190 Z"
wings("it_back_dragonwing", DRAGON, "#2F7A4C", extra=[
    P("M78 174 L 6 128 M78 180 L 28 176 M78 186 L 54 188", stroke="#E8B23A", stroke_width=2.5, fill="none", stroke_linecap="round"),
    {"t": "g", "tf": [["t", 240, 0], ["s", -1, 1]], "kids": [
        P("M78 174 L 6 128 M78 180 L 28 176 M78 186 L 54 188", stroke="#E8B23A", stroke_width=2.5, fill="none", stroke_linecap="round")]}])

# áo choàng (29/10, bản cũ là một mảng đỏ dưới thân, trông như váy): từ vai xoè RA NGOÀI
#    hai cánh tay để thấy được ở hai bên, gấu lượn dừng ở gối, lót sẫm lộ giữa hai chân,
#    nếp gấp dọc; khuy vàng trước cổ.
def _flip(dd): return re.sub(r'(-?\d+(?:\.\d+)?) (-?\d+(?:\.\d+)?)', lambda m: f"{240 - float(m.group(1)):g} {m.group(2)}", dd)
CAPE = ("M80 158 C 56 168 34 196 26 236 C 22 254 22 266 24 274 Q 40 266 56 276 Q 74 266 92 276 L 148 276 "
        "Q 166 266 184 276 Q 200 266 216 274 C 218 266 218 254 214 236 C 206 196 184 168 160 158 C 146 172 94 172 80 158 Z")
back_item("it_back_cape", [
    P(CAPE, fill="#B23636"),
    P("M70 204 C 62 232 60 256 62 274 L 178 274 C 180 256 178 232 170 204 Z", fill="#7E2424", opacity=0.7),
    P("M40 212 C 33 236 31 254 33 270 M58 196 C 52 222 50 248 52 272", stroke="#8E2A2A", stroke_width=2.6, fill="none",
      stroke_linecap="round"),
    P(_flip("M40 212 C 33 236 31 254 33 270 M58 196 C 52 222 50 248 52 272"), stroke="#8E2A2A", stroke_width=2.6, fill="none",
      stroke_linecap="round"),
    P("M50 184 C 40 204 34 226 33 248", stroke="#D45A5A", stroke_width=2.2, fill="none", stroke_linecap="round", opacity=0.8),
    P(_flip("M50 184 C 40 204 34 226 33 248"), stroke="#D45A5A", stroke_width=2.2, fill="none", stroke_linecap="round", opacity=0.8),
], [G([P("M86 164 C 96 176 110 180 120 180 C 130 180 144 176 154 164", stroke="#B23636", stroke_width=7, fill="none",
         stroke_linecap="round"),
       C(120, 180, 6, fill="#E8B23A", stroke="#C9952C", stroke_width=1.4)], **{"if": "torsoStand"})])

# ── 7. BÌNH NƯỚC: thân bình xuyên qua CHÍNH đầu cánh tay phải của Koa — vẽ lại đầu bàn
#     tay (cùng màu lông, không viền) đè lên giữa bình: thấy nắp ở trên, đáy ở dưới.
hand = next(n for n in walk(rig) if n.get('bind') == 'handTf')
hand['kids'].append(G([
    R(-9, -32, 18, 46, 8, fill="#3FA9E5"),
    R(-9, -32, 18, 46, 8, fill="none", stroke="#2A86BC", stroke_width=1.2),
    R(-6, -39, 12, 8, 3, fill="#39424E"),
    R(-9, -18, 18, 9, 1.5, fill="#FFFFFF", opacity=0.85),
    P("M-4 -28 L -4 8", stroke="#FFFFFF", stroke_width=2.6, stroke_linecap="round", opacity=0.35),
    P("M-14 -5 C -8 -11 8 -11 14 -4 C 17 3 11 10 0 10 C -10 10 -16 5 -16 0 C -16 -2 -15 -4 -14 -5 Z", fill=FUR),
    P("M-5 -3 C -3 1 -3 5 -5 8 M3 -4 C 5 0 5 5 3 9", stroke=FURD, stroke_width=1.3, fill="none",
      stroke_linecap="round", opacity=0.5),
], **{"if": "it_hand_bottle"}))


d["nodes"] = [prune(n) for n in d["nodes"] if id(n) not in old_groups]

# ── Ô CẦM TAY (còn lại): như bình nước — món nằm ĐÚNG ở đầu cánh tay phải (gốc
#    `handTf`), to hơn RN, và bàn tay Koa (cùng màu lông, hai nét ngón) vẽ đè lên
#    chỗ cầm: món nhô ra trên / dưới bàn tay.
PAW = [P("M-14 -5 C -8 -11 8 -11 14 -4 C 17 3 11 10 0 10 C -10 10 -16 5 -16 0 C -16 -2 -15 -4 -14 -5 Z", fill=FUR),
       P("M-5 -3 C -3 1 -3 5 -5 8 M3 -4 C 5 0 5 5 3 9", stroke=FURD, stroke_width=1.3, fill="none", stroke_linecap="round",
         opacity=0.5)]
def held(flag, under, over=()):
    hand['kids'].append(G(list(under) + PAW + list(over), **{"if": flag}))

# tạ đơn: tay cầm ngang trong lòng bàn tay, hai quả tạ hai bên
held("it_hand_dumbbell", [
    R(-24, -3, 48, 7, 3, fill="#7E8896"),
    R(-30, -13, 10, 26, 4, fill="#39424E"), R(20, -13, 10, 26, 4, fill="#39424E"),
    R(-36, -9, 7, 18, 3, fill="#2A313B"), R(29, -9, 7, 18, 3, fill="#2A313B"),
])
# khăn: vắt qua tay, hai vạt rủ xuống
held("it_hand_towel", [
    P("M-14 -4 C -18 10 -16 26 -10 36 C -4 38 2 36 4 30 C 0 20 0 8 2 -2 Z", fill="#F4F6F8", stroke="#A9B2BC", stroke_width=1.6),
    P("M4 -2 C 10 10 14 22 12 32 C 16 36 22 34 24 28 C 22 16 18 4 12 -4 Z", fill="#E4E9EE", stroke="#A9B2BC", stroke_width=1.6),
    P("M-14 26 L 2 26 M6 22 L 20 22", stroke="#3FA9E5", stroke_width=2.5, stroke_linecap="round"),
])
# dây nhảy: tay cầm đỏ trong lòng bàn tay, dây vòng xuống chạm đất
held("it_hand_rope", [
    P("M0 14 C 14 36 18 58 0 66 C -24 74 -44 60 -38 40", stroke="#39424E", stroke_width=3, fill="none", stroke_linecap="round"),
    R(-5, -18, 10, 36, 5, fill="#D64545"),
])
# kẹo gậy Noel: cán thẳng qua bàn tay, móc cong trên đầu, sọc đỏ
held("it_hand_candy", [
    P("M2 22 L 2 -18 C 2 -34 24 -34 24 -18", stroke="#F4F6F8", stroke_width=9, fill="none", stroke_linecap="round"),
    P("M2 22 L 2 -18 C 2 -34 24 -34 24 -18", stroke="#A9B2BC", stroke_width=10.5, fill="none", stroke_linecap="round", opacity=0),
    P("M2 16 L 2 12 M2 -10 L 2 -14 M4 -24 L 8 -28 M18 -30 L 20 -26 M24 -20 L 24 -16", stroke="#D64545", stroke_width=4.5,
      stroke_linecap="round"),
])
# lồng đèn: quai cầm trong tay, đèn treo phía dưới, tua vàng
held("it_hand_lantern", [
    P("M0 6 L 0 18", stroke="#39424E", stroke_width=3),
    E(0, 34, 16, 18, fill="#D64545"), E(0, 34, 10, 18, fill="#E36A6A", opacity=0.6),
    R(-9, 15, 18, 5, 2, fill="#E8B23A"), R(-9, 49, 18, 5, 2, fill="#E8B23A"),
    P("M-5 54 L -5 62 M0 54 L 0 64 M5 54 L 5 62", stroke="#E8B23A", stroke_width=2.5, stroke_linecap="round"),
    P("M0 -4 C -6 -14 6 -14 0 -4", stroke="#39424E", stroke_width=3, fill="none"),
])
# chổi phù thuỷ: cán dài chéo qua tay, bó rơm dưới đất
held("it_hand_broom", [
    P("M-6 -40 L 6 40", stroke="#8A6A3B", stroke_width=5, stroke_linecap="round"),
    P("M4 34 C 18 40 22 58 12 66 C 0 70 -10 62 -8 40 Z", fill="#C4901F"),
    P("M2 44 L 0 64 M8 44 L 8 66 M-2 42 L -6 60", stroke="#A57A18", stroke_width=1.6, stroke_linecap="round"),
    G([R(-1, 32, 12, 6, 2, fill="#D64545")], tf=[["r", 10, 5, 35]]),
])
# bao lì xì: kẹp giữa ngón, nửa trên nhô khỏi bàn tay
held("it_hand_redenv", [
    R(-12, -34, 24, 34, 4, fill="#D64545", stroke="#B23636", stroke_width=1.4),
    P("M-12 -26 L 0 -18 L 12 -26", stroke="#B23636", stroke_width=1.6, fill="none"),
    C(0, -12, 6, fill="#E8B23A"),
])
# cúp: chân cúp trong lòng bàn tay, thân cúp vàng phía trên
held("it_hand_trophy", [
    P("M-16 -42 L 16 -42 L 13 -22 C 11 -10 -11 -10 -13 -22 Z", fill="#E8B23A"),
    P("M-16 -38 C -28 -38 -28 -22 -14 -22 M16 -38 C 28 -38 28 -22 14 -22", stroke="#C4901F", stroke_width=3.5, fill="none"),
    R(-4, -12, 8, 10, 1, fill="#C4901F"),
    P("M-8 -36 C -8 -28 -6 -24 -2 -20", stroke="#FFFFFF", stroke_width=2.5, fill="none", stroke_linecap="round", opacity=0.5),
], over=[R(-14, 8, 28, 8, 3, fill="#C4901F")])
# que pháo hoa: que dài qua tay, chùm tia sáng ở đầu
held("it_hand_sparkler", [
    P("M0 18 L 0 -30", stroke="#39424E", stroke_width=4, stroke_linecap="round"),
    G([P("M0 -32 L 0 -50"), P("M0 -32 L -14 -46"), P("M0 -32 L 14 -46"), P("M0 -32 L -20 -30"), P("M0 -32 L 20 -30"),
       P("M0 -32 L -10 -20"), P("M0 -32 L 10 -20")],
      a={"stroke": "#E8B23A", "stroke-width": 3, "stroke-linecap": "round"}),
    C(0, -32, 5, fill="#FFF6D6"),
])

# ── Đồ cầm tay ẩn khi tập tạ: hai tay đang cầm tạ (RN: đồ chồng lên quả tạ).
#    `handFree` do `KoaRender.flags` đặt — không nằm trong cờ golden của RN.
hand_g = next(n for n in walk(rig) if n.get('bind') == 'handTf')
hand_g['if'] = 'handFree'

# ── MẮT THIỀN (20/10, Kiệt chọn mock B `docs/design/mocks/koa-meditate-eyes.html`):
#    Koa ngồi thiền lúc "ngủ" — mắt khép: hàng mi cong xuống, nếp mí nhạt phía trên,
#    một nét mi ở khoé ngoài. Cờ `eyesMeditate` (native, chỉ có khi biểu cảm `meditate`).
#    Chèn cùng chỗ với các nhóm mắt RN (trước lông mày), để kính / đồ mặt vẫn đè lên.
def meditate_eye(cx, outer):
    return [
        P(f"M{cx-13} 90 Q{cx} 84 {cx+13} 90", stroke="#9AA4AE", stroke_width=3, stroke_linecap="round", fill="none"),
        P(f"M{cx-17} 100 Q{cx} 113 {cx+17} 100", stroke="#20242A", stroke_width=4.5, stroke_linecap="round", fill="none"),
        P(f"M{cx+17*outer} 100 l{4*outer} 3", stroke="#20242A", stroke_width=3.5, stroke_linecap="round", fill="none"),
    ]
bi = next(i for i, k in enumerate(faceshift['kids']) if k.get('if') == 'browArc')
faceshift['kids'].insert(bi, G(meditate_eye(82, -1) + meditate_eye(158, 1), **{"if": "eyesMeditate"}))

# ── VÓC DÁNG THEO HẠNG (20/10, Kiệt duyệt `docs/design/mocks/koa-rank-evolution.html`):
#    6 hạng → vai rộng ra, eo gọn chữ V, bắp tay dày + dang theo vai; nét cơ cùng tông
#    lông. Mọi thứ BÁM theo Koa: nét trên tay nằm TRONG nhóm hoạt ảnh của cánh tay, tay
#    áo / đồ cầm tay nhận cùng phép biến đổi hạng với cánh tay, thân áo nở theo vai,
#    nét bụng / đai nằm trong thân (thở theo). Cờ do `KoaRender.flags` đặt từ cấp:
#    `rk1…rk5` (hạng ≥ n), `rkE0…rkE5` (đúng hạng n), `armRankL/R`, `topRank`, `handRank`.
RANK_T = [0, .18, .4, .6, .82, 1]
LINE, SH = "#A3ACB6", "#C8CFD6"
# Thân "B" (23/10, Kiệt chọn): hẹp ngay dưới đầu rồi phình dần xuống bụng, như bản vẽ
# mẫu (`native/assets/mascots/koa-construction-manual.png`); thân export cũ rộng ~108 ngay
# ở vai nên trông thẳng. Hạng cao vẫn nở vai, gọn eo như 20/10, trên dáng mới.
#
# VẼ LẠI 23/12 (Kiệt: "vẽ lại koa ở các cấp độ cho đẹp hơn hiện tại nhìn hơi kì"). Trước đó cấp cao là nét gạch trên
# tay (như vết xước), múi bụng hình nút bấm, vệt phấn trắng ở bàn tay và đai trễ xuống chân. Nay DÁNG nói trước: vai và
# lưng xô rộng dần, eo thon, tay dày; cơ chỉ là mảng bóng mềm cùng màu lông (không nét, không đường viền; không vẽ ngực — Kiệt 23/12): tay từ cấp
# 2, bốn múi ở cấp 4, sáu múi từ cấp 5, cấp 6 to và nét nhất.
def rank_torso(t):
    L = lambda x: f"{120 - x:g}"; R_ = lambda x: f"{120 + x:g}"
    if t == 0:
        return (f"M120 140 C {L(19)} 140 {L(34)} 150 {L(38)} 167 C {L(42)} 184 {L(56)} 202 {L(55)} 226 "
                f"C {L(55)} 234 {L(54)} 240 {L(53)} 244 C {L(49)} 264 92 279 120 279 C 148 279 {R_(49)} 264 {R_(53)} 244 "
                f"C {R_(54)} 240 {R_(55)} 234 {R_(55)} 226 C {R_(56)} 202 {R_(42)} 184 {R_(38)} 167 "
                f"C {R_(34)} 150 {R_(19)} 140 120 140 Z")
    # vai (y 167) → xô (y 200, chỗ rộng nhất) → eo (y 240) → hông nối vào chân; một đường cong trơn, không gãy;
    # cầu vai nâng theo cấp để lấp khía giữa đỉnh tay và má
    sh, lat, waist = 40 + 20 * t, 54 + 9 * t, 52 - 6.5 * t
    half = lambda X: (f"{X(sh + 7)} 178 {X(lat)} 186 {X(lat)} 200 ", f"{X(lat)} 218 {X(waist)} 228 {X(waist)} 244 ")
    a, b = half(L), half(R_)
    back = lambda X: (f"C {X(waist)} 228 {X(lat)} 218 {X(lat)} 200 C {X(lat)} 186 {X(sh + 7)} 178 {X(sh)} 167 ")
    return (f"M120 140 C {L(19 + 4 * t)} 140 {L(36 + 17 * t)} {150 - 9 * t:g} {L(sh)} 167 C {a[0]}C {a[1]}"
            f"C {L(waist - 2)} 264 92 279 120 279 C 148 279 {R_(waist - 2)} 264 {R_(waist)} 244 "
            f"{back(R_)}C {R_(36 + 17 * t)} {150 - 9 * t:g} {R_(19 + 4 * t)} 140 120 140 Z")
def stroke(dd, w=2.4, c=LINE, o=1):
    a = dict(stroke=c, stroke_width=w, stroke_linecap="round", fill="none")
    if o != 1: a['opacity'] = o
    return P(dd, **a)
def mx(dd):
    return re.sub(r'(-?\d+(?:\.\d+)?) (-?\d+(?:\.\d+)?)', lambda m: f"{240 - float(m.group(1)):g} {m.group(2)}", dd)
SOFT = "#98A3AF"
def soft(dd, o=.4, c=SOFT): return P(dd, fill=c, opacity=o)
def arm_marks(left):
    """Đáy bắp tay: một mảng bóng thuôn đi từ mép ngoài vào, tắt trước khi chạm thân (thân che lên tay nên mảng nào chạm
    thân sẽ bị cắt vuông). Một mảng là đủ: hai mảng song song trông như sọc áo."""
    f = (lambda d: d) if left else mx
    d_ = f("M40 213 C 48 214 56 209 61 200 C 60 211 51 220 38 219 Z")
    return [G([soft(d_, .3)], **{"if": "rk1"}), G([soft(d_, .16)], **{"if": "rk4"})]

# ---- Nét mặt vẽ thêm (01/11, Kiệt: "bạn đc phép vẽ thêm"): miệng nghỉ và ba khẩu hình nói.
# Cùng màu, cùng nét với miệng gốc; chỉ hiện khi cờ bật nên các nét mặt cũ không đổi.
INK, TONGUE = "#20242A", "#E8657B"
face_over("mouthSoft", [P("M108 133 Q120 144 132 133", stroke=INK, stroke_width=4.5, stroke_linecap="round", fill="none")])
# Nhếch mép thè lưỡi: mặt thách đểu lúc Koa kéo thẻ lên.
face_over("mouthTease", [
    P("M107 131 Q122 146 137 128 Q124 136 107 131 Z", fill=INK),
    E(128, 140, 5.5, 5, fill=TONGUE)])
face_over("mouthSay1", [
    P("M111 131 Q120 135 129 131 Q128 141 120 143 Q112 141 111 131 Z", fill=INK),
    E(120, 139.5, 5.5, 2.8, fill=TONGUE)])
face_over("mouthSay2", [
    P("M109 130 Q120 134 131 130 Q131 146 120 149 Q109 146 109 130 Z", fill=INK),
    E(120, 144, 7, 3.6, fill=TONGUE)])
face_over("mouthSay3", [
    P("M106 132 Q120 137 134 132 Q131 140 120 141 Q109 140 106 132 Z", fill=INK),
    E(120, 138.5, 7, 1.8, fill=TONGUE)])

# ---- Mặt tập gym vẽ thêm (05/11, Kiệt duyệt thư viện storyboard `docs/koa-v2/gallery/v8-pose-library/`:
# "Đạt, đưa vào app"). Một nguồn duy nhất: `docs/koa-v2/blender/koa_faces_gym.py`. Mỗi mặt là TRỌN mắt / mày /
# miệng / dấu phụ trong một cờ `faceGym<Tên>`; biểu cảm ấy tắt mắt, mày, miệng gốc (mũi và má gốc vẫn vẽ).
sys.path.insert(0, str(ROOT / "docs/koa-v2/blender"))
from koa_faces_gym import FACES as GYM_FACES
def _short(dd):
    return re.sub(r"-?\d+\.\d{3,}", lambda m: f"{float(m.group(0)):.2f}".rstrip("0").rstrip("."), dd)
def gym_shape(sh):
    a = {"fill": sh.get("fill", "none")}
    if sh.get("stroke"):
        a.update(stroke=sh["stroke"], stroke_width=sh["width"], stroke_linecap="round", stroke_linejoin="round")
    return P(_short(sh["d"]), **a)
for _name, _shapes in GYM_FACES.items():
    face_over("faceGym" + _name.capitalize(), [gym_shape(sh) for sh in _shapes])
# ---- Nét mặt cho cảnh sửa đồ (06/11, Kiệt: "cho phép vẽ thêm nhiều biểu cảm mới… đáng yêu hài hước").
# Cùng nét mực, cùng màu lưỡi với miệng gốc; chỉ hiện khi cờ bật.
TONGUE_LINE, SWEAT, SWEAT_LINE = "#C85060", "#9ED8FF", "#5BB2E6"
def ink(dd, w=5): return P(dd, stroke=INK, stroke_width=w, stroke_linecap="round", stroke_linejoin="round", fill="none")
# hốt hoảng: miệng méo nhe hàm răng trên
face_over("mouthYikes", [
    P("M100 131 Q110 126 120 130 Q130 126 140 131 Q141 146 120 149 Q99 146 100 131 Z", fill=INK),
    P("M103 133 Q111 129 120 132 Q129 129 137 133 L136 139 Q120 136 104 139 Z", fill="#FFFFFF")])
# tập trung (vẽ lại 06/11, Kiệt chọn A trong 3 mẫu): lưỡi thè lệch xuống mép phải, có rãnh giữa + đốm sáng;
# môi trên đè lên gốc lưỡi. Mắt nheo (mí dưới đẩy lên theo viền mắt), mày hạ thấp lượn sóng.
def lower_lid(cx):
    return [P(f"M{cx - 17} 104 Q{cx} 95 {cx + 17} 104 A18 23.5 0 0 1 {cx - 17} 104 Z", fill=FUR),   # theo đúng viền mắt, không che má
            ink(f"M{cx - 17} 104 Q{cx} 98 {cx + 17} 104", 3.5)]
face_over("mouthTongue", [   # Kiệt chọn kiểu A (06/11): thè lệch mép phải, môi trên đè lên gốc lưỡi
    P("M122 134 Q121 146 129 149 Q138 151 140 142 Q141 134 135 130 Z", fill="#F08A9A", stroke=TONGUE_LINE, stroke_width=2),
    P("M130 135 Q131 141 132 145", stroke=TONGUE_LINE, stroke_width=1.8, stroke_linecap="round", fill="none"),
    E(136, 139, 2, 3, fill="#FFFFFF", opacity=0.7),
    ink("M104 131 Q118 141 138 129", 5)])
face_over("browFocus", lower_lid(82) + lower_lid(158) + [
    ink("M67 69 Q75 62 83 66 Q90 70 97 65", 5.5), ink("M173 69 Q165 62 157 66 Q150 70 143 65", 5.5)])
# thở hổn hển: há miệng, lưỡi thè dài nhún theo nhịp thở
face_over("mouthPant", [
    P("M106 129 Q120 133 134 129 Q133 146 120 149 Q107 146 106 129 Z", fill=INK),
    G([P("M111 139 Q120 136 129 139 Q131 159 120 163 Q109 159 111 139 Z", fill=TONGUE, stroke=TONGUE_LINE, stroke_width=1.6),
       P("M120 143 L120 157", stroke=TONGUE_LINE, stroke_width=1.6, stroke_linecap="round")],
      anim={"k": "koaPantTongue", "dur": 420, "delay": 0, "ease": "io"}, o=[120, 139])])
# nhắm tịt "> <" và mím méo
face_over("eyesSqueeze", [ink("M70 84 L95 96 L70 108", 6.5), ink("M170 84 L145 96 L170 108", 6.5)])
face_over("mouthWince", [ink("M106 137 Q113 131 120 137 Q127 143 134 137", 5)])
# chao đảo: miệng lượn sóng
face_over("mouthWavy", [ink("M98 137 q5.5 -6 11 0 t11 0 t11 0 t11 0", 4.5)])
# chóng mặt (06/11): mắt xoắn ốc trên nền trắng của mắt
face_over("eyesSpiral", [E(82, 96, 18, 23.5, fill="#FFFFFF"), E(158, 96, 18, 23.5, fill="#FFFFFF"),
    ink("M82.0 96.0 L82.3 96.1 L82.5 96.4 L82.6 96.8 L82.5 97.3 L82.3 97.7 L81.9 98.1 L81.3 98.3 L80.7 98.3 L80.0 98.0 L79.4 97.4 L78.9 96.6 L78.6 95.5 L78.6 94.2 L78.9 92.9 L79.5 91.7 L80.4 90.7 L81.6 90.0 L83.0 89.7 L84.4 90.0 L85.8 90.7 L87.0 92.0 L88.0 93.7 L88.5 95.8 L88.6 98.1 L88.1 100.4 L87.2 102.6 L85.7 104.4 L83.8 105.7 L81.7 106.3 L79.4 106.1 L77.1 105.1 L75.1 103.4 L73.5 101.0 L72.5 98.0 L72.1 94.7 L72.5 91.3 L73.6 88.1 L75.5 85.3 L77.9 83.2 L80.8 81.9 L83.9 81.7 L87.1 82.5 L90.0 84.5 L92.4 87.4 L94.1 91.1 L95.0 95.3 L95.0 99.8 L93.9 104.2 L91.9 108.1 L89.1 111.3 L85.6 113.5 L81.7 114.4 L77.7 114.0 L73.8 112.1 L70.4 109.0 L67.8 104.8 L66.1 99.8 L65.6 94.3 L66.3 88.7 L68.2 83.5", 3.6), ink("M158.0 96.0 L158.3 95.9 L158.5 95.6 L158.6 95.2 L158.5 94.7 L158.3 94.3 L157.9 93.9 L157.3 93.7 L156.7 93.7 L156.0 94.0 L155.4 94.6 L154.9 95.4 L154.6 96.5 L154.6 97.8 L154.9 99.1 L155.5 100.3 L156.4 101.3 L157.6 102.0 L159.0 102.3 L160.4 102.0 L161.8 101.3 L163.0 100.0 L164.0 98.3 L164.5 96.2 L164.6 93.9 L164.1 91.6 L163.2 89.4 L161.7 87.6 L159.8 86.3 L157.7 85.7 L155.4 85.9 L153.1 86.9 L151.1 88.6 L149.5 91.0 L148.5 94.0 L148.1 97.3 L148.5 100.7 L149.6 103.9 L151.5 106.7 L153.9 108.8 L156.8 110.1 L159.9 110.3 L163.1 109.5 L166.0 107.5 L168.4 104.6 L170.1 100.9 L171.0 96.7 L171.0 92.2 L169.9 87.8 L167.9 83.9 L165.1 80.7 L161.6 78.5 L157.7 77.6 L153.7 78.0 L149.8 79.9 L146.4 83.0 L143.8 87.2 L142.1 92.2 L141.6 97.7 L142.3 103.3 L144.2 108.5", 3.6)])
# giọt mồ hôi ở thái dương: trượt xuống rồi mờ, lặp
face_over("showSweat", [G([
    P("M190 72 C 197 84 201 91 201 97 a11 11 0 0 1 -22 0 C 179 91 183 84 190 72 Z", fill=SWEAT, stroke=SWEAT_LINE, stroke_width=2.5),
    E(186, 94, 2.6, 4.2, fill="#FFFFFF", opacity=0.85)],
    anim={"k": "koaSweat", "dur": 1500, "delay": 0, "ease": "io"}, o=[190, 92])])
# Khung hoạt ảnh riêng của app (bản RN đã bỏ, Kiệt 06/11): giọt mồ hôi trượt xuống rồi mờ; lưỡi nhún theo nhịp thở.
d['keyframes']['koaSweat'] = {"tf": [{"o": 0, "ops": [["t", 0, -4], ["s", 0.7, 0.7]], "to": [["t", 0, 0], ["s", 1, 1]]},
                                     {"o": 0.25, "ops": [["t", 0, 0], ["s", 1, 1]], "to": [["t", 0, 16], ["s", 1, 1]]},
                                     {"o": 1, "ops": [["t", 0, 16], ["s", 1, 1]]}],
                              "op": [{"o": 0, "v": 0}, {"o": 0.15, "v": 1}, {"o": 0.75, "v": 1}, {"o": 1, "v": 0}]}
d['keyframes']['koaPantTongue'] = {"tf": [{"o": 0, "ops": [["s", 1, 0.9]], "to": [["s", 1, 1.1]]},
                                          {"o": 0.5, "ops": [["s", 1, 1.1]], "to": [["s", 1, 0.9]]}, {"o": 1, "ops": [["s", 1, 0.9]]}]}

# Dáng cầm tạ: tay CHỈ xoay ở vai (23/12, Kiệt khoanh: "hạ vai thì bị hở 1 khúc ở cổ"). Bản RN cho cả cánh tay trượt
# xuống 14 đơn vị lúc nghỉ: vai rời khỏi cằm, tay tuột khỏi ống áo, rồi bật lên khi hết vòng. Ba lần nâng, rồi nghỉ ở
# góc thấp nhất; góc nghỉ 16° khép vào thân nên cũng không còn khe giữa tạ và hông.
CURL_REST, CURL_UP = 16, 28
for name, side in (("koaCurlA14", -1), ("koaCurlB14", 1)):
    low, high = [["r", side * CURL_REST]], [["r", side * CURL_UP]]
    d['keyframes'][name] = {"tf": [
        *({"o": i / 10, "ops": low if i % 2 == 0 else high, "to": high if i % 2 == 0 else low} for i in range(6)),
        {"o": 0.6, "ops": low, "to": low}, {"o": 1, "ops": low}]}

# 1. Thân: torso_front đứng → 6 biến thể theo hạng (hạng 0 = nguyên bản).
torso_stand = next(n for n in walk(rig) if n.get('if') == 'torsoStand' and any(k.get('id') == 'torso_front' for k in n.get('kids', [])))
ti = next(i for i, k in enumerate(torso_stand['kids']) if k.get('id') == 'torso_front')
tf0 = torso_stand['kids'][ti]
variants = []
for r, t in enumerate(RANK_T):
    v = json.loads(json.dumps(tf0))
    v['a']['d'] = rank_torso(t)
    if r: v.pop('id', None)
    variants.append(G([v], **{"if": f"rkE{r}"}))
torso_stand['kids'][ti:ti + 1] = variants

# 2. Cơ bụng + đường chữ V: trong TORSO, ngay sau bụng; chỉ khi thân đứng.
torso = next(n for n in walk(rig) if n.get('id') == 'TORSO')
bi_ = next(i for i, k in enumerate(torso['kids']) if k.get('id') == 'belly')
def crease(y, w, o):
    """Một ngấn bụng: hai cung thuôn, cong xuống như đáy của múi cơ."""
    left = f"M117.4 {y} C 112 {y + 3.4:g} {120 - w + 5:g} {y + 3.6:g} {120 - w:g} {y - 2:g} C {120 - w + 5:g} {y + 6.6:g} 112 {y + 6.4:g} 117.4 {y} Z"
    return [soft(left, o), soft(mx(left), o)]
def abs_(rows, bottom, o):
    top = rows[0] - 12
    groove = soft(f"M120 {top} Q122 {(top + bottom) / 2:g} 120 {bottom} Q118 {(top + bottom) / 2:g} 120 {top} Z", o + .1)
    return [groove] + [x for y, w in zip(rows, (24, 23, 19)) for x in crease(y, w, o)]
torso['kids'].insert(bi_ + 1, G([G([
    G(abs_([216, 235], 252, .3), **{"if": "rkE3"}),
    G(abs_([213, 231, 249], 262, .36), **{"if": "rkE4"}),
    G(abs_([213, 231, 249], 262, .44), **{"if": "rkE5"}),
], bind="bellyTurn")], **{"if": "torsoStand"}))

# 3. Tay đứng: mỗi cánh tay + nét của nó vào MỘT nhóm hoạt ảnh (nét đi theo tay),
#    rồi cả bên vào nhóm biến đổi hạng.
arms_g = next(n for n in walk(rig) if n.get('id') == 'ARMS' and any(k.get('id') == 'arm_left_upper' for k in n.get('kids', [])))
def side_of(n):
    m = re.search(r'M\s*(-?[\d.]+)', (n.get('a') or {}).get('d', ''))
    return 'L' if (m and float(m.group(1)) < 120) else 'R'
left, right = [], []
for k in arms_g['kids']:
    if k.get('id') in ('arm_left_upper', 'arm_right_upper'):
        isl = k['id'] == 'arm_left_upper'
        anim, o = k.pop('anim'), k.pop('o')
        grp = G([k] + arm_marks(isl), anim=anim, o=o)
        (left if isl else right).append(grp)
    else:
        (left if side_of(k) == 'L' else right).append(k)
arms_g['kids'] = [G(left, bind="armRankL"), G(right, bind="armRankR")]

# 4. Tay áo (tư thế đứng, mọi áo): nhóm mang hoạt ảnh koaArmL / koaArmR → bọc thêm
#    biến đổi hạng của đúng bên. Thân áo (nhóm áo không chứa tay áo) nở theo vai.
def wrap_arm_anims(n):
    kids = []
    for k in n.get('kids', []):
        wrap_arm_anims(k)
        a = (k.get('anim') or {}).get('k')
        if a in ('koaArmL', 'koaArmR') and k is not arms_g and k not in left and k not in right:
            k = G([k], bind="armRankL" if a == 'koaArmL' else "armRankR")
        kids.append(k)
    if 'kids' in n: n['kids'] = kids
wrap_arm_anims(body)
def has_arm_anim(n): return any((x.get('anim') or {}).get('k') in ('koaArmL', 'koaArmR') for x in walk(n))
body['kids'] = [G([k], bind="topRank") if (k.get('if', '').startswith('it_top_') and not has_arm_anim(k)) else k
                for k in body['kids']]

# 5. Đồ cầm tay (tư thế đứng): theo cánh tay phải.
hand_free = next(n for n in walk(rig) if n.get('if') == 'handFree')
hp = next((pn, i) for pn in walk(rig) for i, k in enumerate(pn.get('kids', [])) if k is hand_free)
hp[0]['kids'][hp[1]] = G([G([hand_free], bind="handFit")], bind="handRank")

# 6. (Đai lưng tập tạ của hạng 5 đã bỏ — Kiệt 23/12: "bỏ đai lưng đi".)

# ── ĐỒ GYM ÔM DÁNG (20/10, Kiệt duyệt `docs/design/mocks/koa-gym-fits.html`): áo / quần /
#    giày vẽ BẰNG CHÍNH ĐƯỜNG VIỀN của Koa — vải = bộ phận ∩ vùng (gấu, cổ tay, cổ chân),
#    nên không món nào vượt ra ngoài viền và dáng Koa giữ nguyên. Thân áo theo đúng biến
#    thể thân của hạng; tay áo nằm TRONG nhóm hoạt ảnh của cánh tay; ống quần / giày trên
#    chân đứng. Tư thế đứng / quay / tập tạ / ngồi dùng thân mới; tay áo và chân
#    ở tập tạ / ngồi giữ nét ôm cũ, đổi màu theo món.
GYM_TOPS, GYM_BOTTOMS, GYM_SHOES = ("tank tee hoodie xmas aodai ghost windbreak jersey lion armor".split(),
                                    "short legging jogger xmaspants tetpants tutu camo swim ghostpants flame".split(),
                                    "sneaker runner boot xmasboot hai sandal socks glow ghostshoe wing".split())
gym_flags = {f"it_top_{i}" for i in GYM_TOPS} | {f"it_bottom_{i}" for i in GYM_BOTTOMS} | {f"it_shoes_{i}" for i in GYM_SHOES}
# đổi màu nét ôm cũ (tập tạ / ngồi) của các món đổi màu
RECOLOR = {
    "it_top_tee": {"#F4F6F8": "#2A2A2D", "#A9B2BC": "#1A1A1C", "#FFFFFF": "#2A2A2D"},
    "it_top_tank": {"#3FA9E5": "#7C8571", "#2E8FCB": "#5F6757"},
    "it_bottom_short": {"#2E8FCB": "#1D1E21", "#1F6FA3": "#111214"},
    # hoodie / jogger trùng màu lông Koa (#8A94A1) → xám than, tách khỏi người
    "it_top_hoodie": {"#8A94A1": "#565D67", "#6E7885": "#3F454E"},
    "it_bottom_jogger": {"#8A94A1": "#6A707A", "#6E7885": "#535861"},
}

def _strip_body(n):
    kids = []
    for k in n.get('kids', []):
        if k.get('if') in gym_flags:
            continue
        _strip_body(k)
        kids.append(k)
    if 'kids' in n: n['kids'] = kids
_strip_body(body)
for n in walk(rig):
    f = n.get('if')
    if f in RECOLOR:
        for x in walk(n):
            a = x.get('a') or {}
            for key in ('fill', 'stroke'):
                if a.get(key) in RECOLOR[f]: a[key] = RECOLOR[f][a[key]]

TORSO_D = rank_torso(0)
RUN_D = next(n for n in walk(rig) if n.get('id') == 'torso_front_run')['a']['d']
ARM_D = {s_: next(n for n in walk(rig) if n.get('id') == f'arm_{s_}_upper')['a']['d'] for s_ in ('left', 'right')}
LEG_D = {s_: next(n for n in walk(rig) if n.get('id') == f'leg_{s_}_lower')['a']['d'] for s_ in ('left', 'right')}
_cid = [0]
def above(y, c=10): return f"M-10 -10 H250 V{y} Q120 {y + c} -10 {y} Z"
def below(y, c=10): return f"M-10 {y} Q120 {y + c} 250 {y} V330 H-10 Z"
def band(y1, y2): return f"M-10 {y1} H250 V{y2} H-10 Z"
def cut(y): return f"M-10 -10 H250 V{y} H-10 Z"
def ln(dd, c, w=2, o=1): return stroke(dd, w=w, c=c, o=o)
def cloth(shape, region, fill, edge, details=(), shade=True, opacity=1, outline=False):
    """Vải = `shape` (bộ phận của Koa) ∩ `region`; không bao giờ ra ngoài viền.

    `outline` (tay áo, Kiệt 29/10 "nét áo ở tay trái chưa phủ hết"): vải cắt đúng theo
    hình cánh tay nằm chồng lên cánh tay cùng hình → răng cưa ở mép để lọt một viền sáng
    màu lông. Thêm nét viền vải ĐÈ lên mép (chỉ cắt theo gấu), phủ kín viền ấy."""
    _cid[0] += 1
    a_, b_ = f"gymA{_cid[0]}", f"gymB{_cid[0]}"
    inner = [R(-10, -10, 260, 340, 0, fill=fill)]
    if shade:
        inner += [R(-10, 140, 260, 40, 0, fill="#FFFFFF", opacity=0.08), R(-10, 236, 260, 80, 0, fill="#000000", opacity=0.10)]
    inner += [P(shape, fill="none", stroke=edge, stroke_width=2.4)] + list(details)
    g = G([{"t": "clipPath", "id": a_, "kids": [P(shape)]}, {"t": "clipPath", "id": b_, "kids": [P(region)]},
           G([G(inner, a={"clip-path": f"url(#{b_})"})], a={"clip-path": f"url(#{a_})"})])
    if outline:
        g["kids"].append(G([P(shape, fill="none", stroke=edge, stroke_width=3.2)], a={"clip-path": f"url(#{b_})"}))
    if opacity != 1: g['a'] = {"opacity": opacity}
    return g
def torso_cloth(region, fill, edge, details=(), opacity=1):
    """Một bản cho mỗi biến thể thân theo hạng + một bản cho thân quay 3/4."""
    out = [G([cloth(rank_torso(t) if r else TORSO_D, region, fill, edge, details, opacity=opacity)], **{"if": f"rkE{r}"})
           for r, t in enumerate(RANK_T)]
    return [G(out, **{"if": "torsoStand"}), G([cloth(RUN_D, region, fill, edge, details, opacity=opacity)], **{"if": "torsoRun"})]
def legs_cloth(region_l, fill, edge, details_l=(), opacity=1, shade=False):
    return [cloth(LEG_D['left'], region_l, fill, edge, details_l, shade=shade, opacity=opacity),
            cloth(LEG_D['right'], mx(region_l) if region_l.startswith('M-10') is False else region_l, fill, edge,
                  [ {**d_, 'a': {**d_['a'], 'd': mx(d_['a']['d'])}} if d_.get('t') == 'path' else d_ for d_ in details_l],
                  shade=shade, opacity=opacity)]

# ── thiết kế từng món (màu riêng của món; ba món "gym" + áo thun theo kiểu gym)
HEM = lambda y: ln(f"M60 {y} Q120 {y + 14} 180 {y}", "#000000", 2.4, 0.25)
def logo(y=214, c="#5A5A60"):
    return {"t": "text", "a": {"x": 120, "y": y, "text-anchor": "middle", "font-family": "Helvetica Neue", "font-weight": "800",
                               "font-size": 10, "letter-spacing": 2, "fill": c, "text": "ASCND"}}
STRINGER = ("M74 150 L 92 150 L 98 178 C 104 196 136 196 142 178 L 148 150 L 166 150 C 160 176 162 198 172 214 "
            "L 180 262 Q120 274 60 262 L 68 214 C 78 198 80 176 74 150 Z")
TOPS = {
    # món: (vùng thân, màu, viền, chi tiết thân, cắt tay (None = không tay), chi tiết tay)
    "tank": (STRINGER, "#7C8571", "#5F6757",
             [ln("M98 178 C 104 196 136 196 142 178", "#5F6757", 2.6), ln("M74 150 C 80 176 78 198 68 214", "#5F6757", 2.2),
              ln("M166 150 C 160 176 162 198 172 214", "#5F6757", 2.2), ln("M112 216 l8 -7 l8 7", "#E7EAE2", 2.2)], None, []),
    "tee": (above(258), "#2A2A2D", "#1A1A1C", [HEM(258), ln("M100 168 Q120 180 140 168", "#3A3A3E", 3), logo()], 204,
            [ln("M20 204 L 220 204", "#1A1A1C", 2.4)]),
    "hoodie": (above(250), "#565D67", "#3F454E",
               [ln("M60 250 Q120 264 180 250", "#3F454E", 4), P("M92 218 L 148 218 L 150 238 L 90 238 Z", fill="none", stroke="#3F454E", stroke_width=1.6),
                ln("M84 170 Q120 196 156 170", "#3F454E", 6, 0.8), ln("M110 180 L 108 200", "#F4F6F8", 1.8), ln("M130 180 L 132 200", "#F4F6F8", 1.8)],
               232, [ln("M20 229 L 220 229", "#3F454E", 4)]),
    "xmas": (above(256), "#C84343", "#A63434",
             [ln("M64 204 L 80 196 L 96 204 L 112 196 L 128 204 L 144 196 L 160 204 L 176 196", "#F4F6F8", 3),
              ln("M64 216 L 176 216", "#F4F6F8", 2), ln("M60 256 Q120 270 180 256", "#F4F6F8", 5)], 232, [ln("M20 229 L 220 229", "#F4F6F8", 5)]),
    "aodai": (above(279, 0), "#E8B23A", "#C9952C",
              [ln("M104 170 L 104 178 Q120 184 136 178 L 136 170", "#C9952C", 3), ln("M120 182 C 132 186 142 196 146 206", "#C9952C", 2),
               ln("M70 232 L 76 270", "#C9952C", 1.8), ln("M170 232 L 164 270", "#C9952C", 1.8)], 232, [ln("M20 230 L 220 230", "#C9952C", 2.4)]),
    "ghost": (above(279, 0), "#F1F2F4", "#C9CED4",
              [E(106, 208, 6, 9, fill="#2B2F36"), E(134, 208, 6, 9, fill="#2B2F36"), E(120, 230, 5, 6, fill="#2B2F36", opacity=0.7),
               ln("M66 262 Q78 254 90 262 Q102 270 114 262 Q126 254 138 262 Q150 270 162 262 Q170 256 176 260", "#C9CED4", 2)], 236, []),
    "windbreak": (above(256), "#3F9E63", "#2F7A4C",
                  [ln("M120 172 L 120 256", "#2F7A4C", 3), ln("M120 172 L 120 256", "#D9DDE1", 1, 0.7),
                   ln("M100 168 L 120 182 L 140 168", "#2F7A4C", 3), ln("M60 256 Q120 270 180 256", "#2F7A4C", 4)],
                  232, [ln("M20 229 L 220 229", "#2F7A4C", 4), ln("M58 190 L 43 222", "#F4F6F8", 2.4), ln("M182 190 L 197 222", "#F4F6F8", 2.4)]),
    "jersey": (above(258), "#7A5BC4", "#5E44A0",
               [ln("M100 168 L 120 186 L 140 168", "#E8B23A", 3.4), ln("M114 210 L 122 202 L 122 240 M114 240 L 130 240", "#F4F6F8", 6),
                ln("M60 258 Q120 272 180 258", "#E8B23A", 3)], 206, [ln("M20 206 L 220 206", "#E8B23A", 3)]),
    "lion": (above(258), "#D64545", "#B23636",
             [ln("M64 206 Q120 194 176 206", "#E8B23A", 6), ln("M66 232 Q120 222 174 232", "#3F9E63", 5), C(120, 218, 9, fill="#E8B23A"),
              ln("M60 258 Q120 272 180 258", "#E8B23A", 4)], 206, [ln("M20 206 L 220 206", "#E8B23A", 4)]),
    "armor": (above(256), "#6E7E96", "#39424E",
              [ln("M120 176 L 120 256", "#39424E", 2), ln("M72 214 Q120 206 168 214", "#39424E", 2), ln("M70 238 Q120 230 170 238", "#39424E", 2),
               P("M120 194 L 104 210 L 120 226 L 136 210 Z", fill="#E8B23A"), C(80, 196, 2.4, fill="#C9CED4"), C(160, 196, 2.4, fill="#C9CED4")],
              196, [ln("M20 196 L 220 196", "#39424E", 3), C(60, 184, 2.2, fill="#C9CED4"), C(180, 184, 2.2, fill="#C9CED4")]),
}
BOTTOMS = {
    # món: (eo y, màu, viền, chi tiết hông, cắt ống chân y, chi tiết ống trái, độ mờ)
    "short": (250, "#1D1E21", "#111214", [ln("M60 252 Q120 266 180 252", "#2E3034", 3)], 276,
              [ln("M60 276 L 120 276", "#111214", 2.4), ln("M78 258 L 76 270", "#3A3C41", 1.6)], 1),
    "jogger": (246, "#6A707A", "#535861", [ln("M60 248 Q120 262 180 248", "#535861", 3), ln("M118 252 L 118 262", "#F4F6F8", 1.6)], 284,
               [ln("M60 280 L 120 280", "#535861", 4)], 1),
    "legging": (248, "#39424E", "#2A313B", [ln("M60 250 Q120 264 180 250", "#2A313B", 3)], 287, [ln("M80 262 C 78 272 78 280 80 287", "#55606E", 1.6)], 1),
    "camo": (246, "#6E7A55", "#55603F", [E(92, 262, 9, 5, fill="#55603F"), E(146, 266, 10, 5, fill="#8A9670"), E(124, 272, 7, 4, fill="#55603F"),
             ln("M60 248 Q120 262 180 248", "#55603F", 3)], 284,
             [E(96, 268, 6, 4, fill="#8A9670"), P("M80 262 L 92 262 L 92 274 L 80 274 Z", fill="none", stroke="#55603F", stroke_width=1.4), ln("M60 280 L 120 280", "#55603F", 4)], 1),
    "xmaspants": (250, "#D64545", "#B23636", [ln("M60 252 Q120 266 180 252", "#B23636", 3)], 276, [ln("M60 274 L 120 274", "#F4F6F8", 5)], 1),
    "tetpants": (246, "#E8B23A", "#C9952C", [ln("M60 248 Q120 262 180 248", "#D64545", 3)], 284, [ln("M60 280 L 120 280", "#D64545", 5)], 1),
    "tutu": (248, "#E8657B", "#C94A62", [ln("M62 250 Q120 264 178 250", "#C94A62", 4), ln("M64 262 Q78 256 92 262 Q106 268 120 262 Q134 256 148 262 Q162 268 176 262", "#F5A0B0", 3),
             ln("M66 272 Q80 266 94 272 Q108 278 120 272 Q132 266 146 272 Q160 278 174 272", "#F5A0B0", 3)], 266, [], 1),
    "swim": (252, "#E8842A", "#C46A1C", [ln("M60 254 Q120 268 180 254", "#F4F6F8", 4)], 272, [ln("M60 270 L 120 270", "#F4F6F8", 2.4)], 1),
    "ghostpants": (248, "#7A5BC4", "#5B41A0", [ln("M60 250 Q120 264 180 250", "#5B41A0", 3)], 287, [ln("M60 284 L 120 284", "#5B41A0", 3)], 0.92),
    "flame": (246, "#E8842A", "#C46A1C", [ln("M60 248 Q120 262 180 248", "#C46A1C", 3)], 284,
              [P("M72 284 L 78 270 L 84 280 L 92 266 L 98 280 L 106 268 L 112 284 Z", fill="#F2C94C")], 1),
}
SHOES = {
    # món: (từ y, màu, viền, chi tiết chân trái)
    "sneaker": (276, "#F4F4F2", "#CFCFCB", [ln("M60 289 L 120 289", "#D9D9D6", 4), ln("M84 284 C 92 282 100 282 108 286", "#1D1E21", 2.2)]),
    "runner": (276, "#3FA9E5", "#2E8FCB", [ln("M60 289 L 120 289", "#F4F6F8", 4), ln("M82 285 L 90 283 M94 285 L 102 283", "#F4F6F8", 2)]),
    "boot": (268, "#7A5236", "#5C3D27", [ln("M60 289 L 120 289", "#3E2A1C", 4), ln("M92 272 L 104 272 M92 278 L 104 278", "#E9D8C0", 1.6)]),
    "xmasboot": (268, "#D64545", "#B23636", [R(60, 266, 70, 7, 3, fill="#F4F6F8"), ln("M60 289 L 120 289", "#7A2A2A", 4)]),
    "hai": (279, "#2B2F36", "#1A1D22", [ln("M84 287 C 92 284 100 284 106 288", "#E8B23A", 2), C(96, 288, 2, fill="#D64545")]),
    "sandal": (286, "#8A6A4A", "#6A4E34", [ln("M78 280 L 112 280", "#8A6A4A", 3), ln("M60 291 L 120 291", "#6A4E34", 3)]),
    "socks": (262, "#F6F6F4", "#D9D9D6", [ln("M60 274 L 120 274", "#1D1E21", 1.4), ln("M60 277 L 120 277", "#1D1E21", 1.4)]),
    "glow": (276, "#1D1E21", "#0F1012", [ln("M60 290 L 120 290", "#22E3FF", 3), ln("M84 285 L 104 285", "#22E3FF", 1.6, 0.8)]),
    "ghostshoe": (276, "#F1F2F4", "#C9CED4", [E(92, 287, 2, 2.6, fill="#2B2F36"), E(100, 287, 2, 2.6, fill="#2B2F36")]),
    "wing": (272, "#F4F6F8", "#C9CED4", [P("M76 280 C 80 272 88 270 96 274 C 90 276 86 280 84 284 Z", fill="#E8B23A"), ln("M60 289 L 120 289", "#E8B23A", 3)]),
}

# hông quần → áo sau TORSO; ống quần / giày trên chân đứng; tay áo trong nhóm cánh tay
ti_ = next(i for i, k in enumerate(body['kids']) if k.get('id') == 'TORSO')
fit_bottoms = [G(torso_cloth(below(waist), c, e, det, op), **{"if": f"it_bottom_{k}"}) for k, (waist, c, e, det, _, _, op) in BOTTOMS.items()]
fit_tops = [G(torso_cloth(reg, c, e, det), **{"if": f"it_top_{k}"}) for k, (reg, c, e, det, _, _) in TOPS.items()]
body['kids'][ti_ + 1:ti_ + 1] = fit_bottoms + fit_tops
legs_g = next(n for n in walk(rig) if n.get('id') == 'LEGS' and any(k.get('id') == 'leg_left_lower' for k in n.get('kids', [])))
for k, (_, c, e, _, cuty, det_l, op) in BOTTOMS.items():
    legs_g['kids'].append(G([cloth(LEG_D['left'], cut(cuty), c, e, det_l, shade=False, opacity=op),
                             cloth(LEG_D['right'], cut(cuty), c, e, [ {**d_, 'a': {**d_['a'], 'd': mx(d_['a']['d'])}} if d_.get('t') == 'path' else
                                                                       {**d_, 'a': {**d_['a'], **({'cx': 240 - d_['a']['cx']} if 'cx' in d_['a'] else {}),
                                                                                    **({'x': 240 - d_['a']['x'] - d_['a'].get('width', 0)} if 'x' in d_['a'] else {})}}
                                                                       for d_ in det_l], shade=False, opacity=op)],
                            **{"if": f"it_bottom_{k}"}))
def mirror_node(d_):
    a_ = dict(d_['a'])
    if d_.get('t') == 'path': a_['d'] = mx(a_['d'])
    if 'cx' in a_: a_['cx'] = 240 - a_['cx']
    if 'x' in a_: a_['x'] = 240 - a_['x'] - a_.get('width', 0)
    return {**d_, 'a': a_}
# Đế (29/10, Kiệt: giày quá mỏng): rộng hơn bàn chân một chút và thấp hơn đáy chân, để
# đọc ra là một chiếc giày chứ không phải dải màu ở đáy chân. Tất / giày ma không có đế.
SOLE = {"sneaker": "#5B6573", "runner": "#F4F6F8", "boot": "#3E2A1C", "xmasboot": "#7A2A2A", "hai": "#8E2A2A",
        "sandal": "#6A4E34", "glow": "#22E3FF", "wing": "#C9952C"}
SOLE_D = ("M68 292 C 68 290 70 289 74 289 L 116 289 C 120 289 121 290 121 292 L 121 294 C 121 297 118 298 114 298 "
          "L 75 298 C 71 298 68 297 68 294 Z")
for k, (fromy, c, e, det_l) in SHOES.items():
    soles = []
    if k in SOLE:
        soles = [P(SOLE_D, fill=SOLE[k]), P(mx(SOLE_D), fill=SOLE[k]),
                 ln("M72 296 L 117 296", "#000000", 1.4, 0.18), ln(mx("M72 296 L 117 296"), "#000000", 1.4, 0.18)]
        if k == "glow":
            soles = [E(94, 299, 30, 4, fill="#6DE3FF", opacity=0.35), E(146, 299, 30, 4, fill="#6DE3FF", opacity=0.35)] + soles
    legs_g['kids'].append(G([cloth(LEG_D['left'], below(fromy, 0), c, e, det_l, shade=False),
                             cloth(LEG_D['right'], below(fromy, 0), c, e, [mirror_node(d_) for d_ in det_l], shade=False)]
                            + soles, **{"if": f"it_shoes_{k}"}))
for side in ('left', 'right'):
    grp = next(n for n in walk(rig) if (n.get('anim') or {}).get('k') == ('koaArmL' if side == 'left' else 'koaArmR')
               and any(k.get('id') == f'arm_{side}_upper' for k in n.get('kids', [])))
    sleeves_ = []
    for k, (_, c, e, _, cuty, det_a) in TOPS.items():
        if cuty is None: continue
        det = det_a if side == 'left' else [mirror_node(d_) for d_ in det_a]
        sleeves_.append(G([cloth(ARM_D[side], cut(cuty), c, e, det, shade=False, outline=True)], **{"if": f"it_top_{k}"}))
    # vệt bóng trong tay (RN để đứng yên ngoài nhóm hoạt ảnh) vào cùng nhóm → đi theo tay;
    # thứ tự: tay → vệt bóng → nét cơ → tay áo (áo che nét cơ, như áo thật).
    side_g = next(n for n in walk(rig) if any(k is grp for k in n.get('kids', [])))
    shading = [k for k in side_g['kids'] if k is not grp]
    side_g['kids'] = [grp]
    grp['kids'][1:1] = shading
    grp['kids'] += sleeves_

# ── TỦ ĐỒ TẬP CAO CẤP (21/12, Kiệt duyệt mock 6 bộ): `premium.py` vẽ lại các món cũ và thêm món mới. Chạy trong một
#    bản sao của tên ở đây (tên màu của nó không đè tên của tệp này); cây `d` là chung nên thay đổi ở lại.
premium = dict(globals())
exec(compile((Path(__file__).parent / "premium.py").read_text(), "premium.py", "exec"), premium)

# ── TAY SAU THÂN + NÉT BÁM VIỀN (20/10, Kiệt: ở hạng cao nét trên tay lòi ra ngoài người,
#    tay trên nên nằm sau thân). (a) Mọi nét / vệt bóng / phấn trên cánh tay bị cắt theo
#    CHÍNH viền cánh tay (cùng nhóm hoạt ảnh + biến đổi hạng) → không bao giờ ra ngoài tay.
#    (b) Tay đứng vẽ SAU thân và áo: phần tay trên chồng lên thân bị thân che. (c) Thân có
#    nét viền hai bên (theo đúng biến thể thân của hạng) để tách thân khỏi tay cùng màu lông.
for side in ('left', 'right'):
    grp = next(n for n in walk(rig) if (n.get('anim') or {}).get('k') == ('koaArmL' if side == 'left' else 'koaArmR')
               and any(k.get('id') == f'arm_{side}_upper' for k in n.get('kids', [])))
    keep = [k for k in grp['kids'] if k.get('id') == f'arm_{side}_upper' or k.get('if', '').startswith(('it_top_', 'it_hand_'))]
    marks = [k for k in grp['kids'] if not any(k is x for x in keep)]
    cid = f"armClip{side[0].upper()}"
    grp['kids'] = [keep[0], {"t": "clipPath", "id": cid, "kids": [P(ARM_D[side])]},
                   G(marks, a={"clip-path": f"url(#{cid})"})] + keep[1:]
arms_idle = next(k for k in body['kids'] if k.get('if') == 'armsIdle')
body['kids'].remove(arms_idle)
body['kids'].insert(next(i for i, k in enumerate(body['kids']) if k.get('id') == 'TORSO'), arms_idle)
# (c) cũ — nét viền hai bên thân — bỏ ngày 23/10 (Kiệt: thân B "bỏ nét cũ đi").
# Vệt bóng RN trong cánh tay (`M71.5 192 …`) vẽ theo mép thân cũ; thân B hẹp hơn nên nó
# lộ ra thành một nét thẳng — bỏ luôn.
for n in walk({'kids': d['nodes']}):
    if 'kids' in n:
        n['kids'] = [k for k in n['kids'] if not re.match(r'M(71\.5|168\.5) 192 ', (k.get('a') or {}).get('d', ''))]

# ── HAI BÀN CHÂN RIÊNG (29/10, Koa biết đi trong phòng): `LEGS` tách thành `FOOT_L` /
#    `FOOT_R`, mỗi bên một nhóm có `bind` (`footL` / `footR`) để app dời, nhấc, nghiêng
#    từng bàn chân. Không đổi nét vẽ nào: chỉ gom lại theo bên. Đồ mặc ở chân (quần, giày,
#    đế) tách làm hai nhóm cùng `if`. Bên = toạ độ x đầu tiên của mảnh (< 120 là trái).
def first_x(n):
    for m in walk(n):
        a = m.get('a') or {}
        if m.get('t') == 'clipPath': continue
        if 'd' in a and m.get('t') == 'path':
            return float(re.match(r'\s*M\s*(-?[\d.]+)', a['d']).group(1))
        if 'cx' in a: return float(a['cx'])
        if 'x' in a and 'width' in a and float(a['width']) < 200: return float(a['x']) + float(a['width']) / 2
    raise SystemExit(f"không biết bên của mảnh chân: {json.dumps(n)[:120]}")
def leg_side(n):
    """Mảnh (hay nhóm cloth) thuộc bên nào; nhóm đồ có `if` thì tách theo con."""
    return 'L' if first_x(n) < 120 else 'R'
feet = {'L': [], 'R': []}
for k in legs_g['kids']:
    if (k.get('if') or '').startswith('it_'):
        parts = {'L': [], 'R': []}
        for x in k['kids']: parts[leg_side(x)].append(x)
        for s_ in 'LR':
            assert parts[s_], f"{k['if']} thiếu bên {s_}"
            feet[s_].append({**{a: v for a, v in k.items() if a != 'kids'}, 'kids': parts[s_]})
    else:
        feet[leg_side(k)].append(k)
legs_g['kids'] = [G(feet['L'], id='FOOT_L', bind='footL'), G(feet['R'], id='FOOT_R', bind='footR')]

# ---- Mí mắt vẽ lại (Kiệt 21/11: "mí mắt của koa cũng chưa đạt nên phải vẽ lại") ----
# Mí cũ (cảnh RN) là nửa elip BẰNG KHÍT mắt đặt lên trên: viền khử răng cưa của lòng trắng lộ thành một nét
# mảnh trên mí; mí nặng là nửa elip ấy dời xuống 8 → hở hai vệt trắng phía trên; mép mí là nhát cắt thẳng.
# Mí mới = phần của mắt (nới 1,5 để phủ kín viền) nằm TRÊN mép mí cong (bậc hai: đầu trong / giữa / đuôi),
# tính sẵn thành đường khép kín (không cần clip); đường mi đậm ở giữa, thuôn hai đầu, có vẩy mi ở đuôi mắt.
import math
LID_CY, LID_RX, LID_RY = 96, 18, 23.5
LID_EYES = [(82, -1), (158, 1)]  # tâm x, phía đuôi mắt
LID_TYPES = {
    "lidsHalf": dict(inner=-2, mid=0, outer=1.5, w=4.4),            # tự tin / gắng sức / suy nghĩ
    "lidsHeavy": dict(inner=4, mid=7, outer=9, w=4.6, bag=True),    # mệt / buồn ngủ
    "lidsSad": dict(inner=-13, mid=-6, outer=-1, w=3.8),            # buồn: đầu trong cao, đuôi thấp
}
def _r(v): return f"{v:.2f}".rstrip("0").rstrip(".")
def lid_kids(p):
    kids = []
    for cx, side in LID_EYES:
        xi, xo = cx - side * (LID_RX + 2), cx + side * (LID_RX + 2)
        yi, ym, yo = LID_CY + p["inner"], LID_CY + p["mid"], LID_CY + p["outer"]
        cyc = 2 * ym - (yi + yo) / 2
        def edge_y(x):
            t = (x - xi) / (xo - xi); u = 1 - t
            return u * u * yi + 2 * u * t * cyc + t * t * yo
        ex, ey = LID_RX + 1.5, LID_RY + 1.5
        top, bot = [], []
        N = 48
        for i in range(N + 1):
            x = cx - ex + 2 * ex * i / N
            dx = (x - cx) / ex
            h = ey * math.sqrt(max(0.0, 1 - dx * dx))
            yt, yb = LID_CY - h, LID_CY + h
            yl = min(edge_y(x), yb)
            if yl <= yt + 0.05: continue
            top.append((x, yt)); bot.append((x, yl))
        pts = top + bot[::-1]
        kids.append(P("M" + " L".join(f"{_r(x)} {_r(y)}" for x, y in pts) + " Z", fill="#BFC7CF"))
        # đường mi: dải theo mép mí, dày nhất lệch về đuôi, thuôn hai đầu
        M = 18; up, dn = [], []
        for i in range(M + 1):
            t = i / M; u = 1 - t
            x = u * u * xi + 2 * u * t * cx + t * t * xo
            y = u * u * yi + 2 * u * t * cyc + t * t * yo
            dxt = 2 * u * (cx - xi) + 2 * t * (xo - cx); dyt = 2 * u * (cyc - yi) + 2 * t * (yo - cyc)
            l = math.hypot(dxt, dyt) or 1; nx, ny = -dyt / l, dxt / l
            k = math.sin(math.pi * min(1, t * 0.85 + 0.08)) * (0.55 + 0.45 * t)
            hw = p["w"] / 2 * max(0.25, k)
            up.append((x - nx * hw, y - ny * hw)); dn.append((x + nx * hw, y + ny * hw))
        ring = up + dn[::-1]
        d = "M" + " L".join(f"{_r(x)} {_r(y)}" for x, y in ring) + " Z"
        # (Kiệt 21/11: bỏ vẩy mi ở đuôi mắt — "nét thừa phía ngoài cùng của mí")
        kids.append(P(d, fill="#20242A"))
        if p.get("bag"):
            kids.append(P(f"M{_r(cx - 11)} {_r(LID_CY + LID_RY + 3)} Q{_r(cx)} {_r(LID_CY + LID_RY + 8)} {_r(cx + 11)} {_r(LID_CY + LID_RY + 3)}",
                          stroke="#A9B2BC", **{"stroke-width": 2.2, "stroke-linecap": "round", "fill": "none"}))
    return kids
lid_done = set()
for k in faceshift['kids']:
    if k.get('if') in LID_TYPES:
        k['kids'] = lid_kids(LID_TYPES[k['if']]); lid_done.add(k['if'])
assert lid_done == set(LID_TYPES), f"thiếu nhóm mí: {set(LID_TYPES) - lid_done}"

# ── NẮP CHỚP MẮT THEO TỪNG MẮT (Kiệt 21/11: "gộp mắt và mí … ít bị lỗi"). Cảnh RN: mỗi nhóm chớp (koaBlink /
#     koaBlink2) là hai elip nắp 19 × 25 của CẢ hai mắt. Mặt mắt to (`eyesWide`: plead) có lớp mắt `koaPop`
#     19,5 × 25,5 phồng tới ×1,07 quanh tâm mặt → nắp không phủ hết, nhắm mắt hở viền trắng. Giờ mỗi nhóm chớp
#     là hai nhóm con, MỖI MẮT MỘT NHÓM (nắp của mắt nào ở với mắt ấy — KoaRender tách hai mắt chớp lệch theo
#     từng con), mỗi nhóm thêm nắp lớn phủ lòng trắng mắt to lúc phồng nhất, chỉ hiện khi `eyesWide`.
POP_MAX = max(op[1] for fr in d['keyframes']['koaPop']['tf'] for key in ('ops', 'to') for op in fr.get(key, []) if op[0] == 's')
pop = next(n for n in walk(faceshift) if (n.get('anim') or {}).get('k') == 'koaPop')
po = pop['o']
pop_whites = [k['a'] for k in pop['kids'] if k['t'] == 'ellipse' and k['a'].get('fill') == '#FFFFFF' and k['a']['rx'] >= 14]
assert len(pop_whites) == 2, pop_whites
def wide_cover(w, pad=1.0):
    # phủ lòng trắng ở MỌI mức phồng ×1 … ×POP_MAX (lúc chưa phồng mép trong mắt nằm xa tâm mặt hơn)
    xs, ys = [], []
    for i in range(9):
        k = 1 + (POP_MAX - 1) * i / 8
        cx = po[0] + (w['cx'] - po[0]) * k; cy = po[1] + (w['cy'] - po[1]) * k
        xs += [cx - w['rx'] * k, cx + w['rx'] * k]; ys += [cy - w['ry'] * k, cy + w['ry'] * k]
    cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    rx, ry = (max(xs) - min(xs)) / 2 + pad, (max(ys) - min(ys)) / 2 + pad
    for i in range(9):  # kiểm: mọi điểm trên viền lòng trắng, mọi mức phồng, nằm trong nắp
        k = 1 + (POP_MAX - 1) * i / 8
        for j in range(72):
            t = j / 72 * 2 * math.pi
            x = po[0] + (w['cx'] + w['rx'] * math.cos(t) - po[0]) * k
            y = po[1] + (w['cy'] + w['ry'] * math.sin(t) - po[1]) * k
            assert ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1, (k, j)
    r2 = lambda v: round(v, 2)
    return r2(cx), r2(cy), r2(rx), r2(ry)
blink_done = 0
for n in walk(faceshift):
    if (n.get('anim') or {}).get('k') not in ('koaBlink', 'koaBlink2') or 'k-lash' in str(n.get('a', {}).get('class', '')):
        continue
    covers = n['kids']
    assert len(covers) == 2 and all(c['t'] == 'ellipse' for c in covers), n
    eyes = []
    for c in sorted(covers, key=lambda c: c['a']['cx']):
        w = min(pop_whites, key=lambda w: abs(w['cx'] - c['a']['cx']))
        cx, cy, rx, ry = wide_cover(w)
        big = E(cx, cy, rx, ry, fill=c['a']['fill'])
        eyes.append(G([c, G([big], **{"if": "eyesWide"})]))
    n['kids'] = eyes
    blink_done += 1
assert blink_done == 2, blink_done

# Mọi món đã vẽ lại phải xuất hiện đúng một lần trở lên trong cây mới.
flags_in = {n.get('if') for n in walk({'kids': d['nodes']})}
missing = sorted(gone - flags_in)
assert not missing, f"thiếu bản vẽ mới: {missing}"

# ── CHỈ GIỮ ĐỒ ĐANG BÁN (21/12, Kiệt: chỉ đồ tập, không đồ cầm tay). Hình của món đã rút không vào cảnh app: món rút
#    không thể hiện lại dù tủ đồ cũ còn ghi đang mặc, và cảnh nhẹ đi (đọc + dựng nhanh hơn). Bản vẽ của chúng vẫn ở
#    phía trên và trong `KoaSceneData.swift`; bán lại thì thêm vào đây. Test `KoaWardrobeTests` so danh sách này với
#    `MascotShop.onSale`.
LIVE = {f"it_{slot}_{i}" for slot, ids in {
    "head": "band cap runcap beanie phones tet", "top": "tank tee jersey hoodie halfzip tet",
    "bottom": "short squat split jogger legging tet", "shoes": "sneaker lifter runner slide trail tet",
    "back": "hydro", "hand": "wrap"}.items() for i in ids.split()} | premium["COSTUMES"]   # + đồ theo trang, không bán
missing = sorted(LIVE - flags_in)
assert not missing, f"món đang bán chưa có hình: {missing}"
def only_live(n):
    if "kids" not in n: return
    kept = []
    for k in n["kids"]:
        if k.get("if", "").startswith("it_") and k["if"] not in LIVE: continue
        had = bool(k.get("kids"))
        only_live(k)
        if had and not k["kids"]: continue  # nhóm chỉ chứa món đã rút
        kept.append(k)
    n["kids"] = kept
root = {"kids": d["nodes"]}
only_live(root)
d["nodes"] = root["kids"]
text = json.dumps(d["nodes"])
def used_defs(n):
    if "kids" not in n: return
    n["kids"] = [k for k in n["kids"] if not (k["t"] in ("clipPath", "linearGradient", "radialGradient")
                                              and k.get("id") and f"#{k['id']}" not in text)]
    for k in n["kids"]: used_defs(k)
    n["kids"] = [k for k in n["kids"] if not (k["t"] == "defs" and not k.get("kids"))]
used_defs(root)
d["nodes"] = root["kids"]
# khung hoạt ảnh chỉ hai dáng đã bỏ mới dùng
playing = {(n.get("anim") or {}).get("k") for n in walk(root)}
for name in ("koaRunBody18", "koaRunArm18", "koaRunLegA18", "koaRunLegB18", "koaSpeedLine", "koaDust", "koaStretchArc",
             "koaStretchArc2", "koaStretchSway", "koaSweatR", "koaSweatUp"):
    assert name not in playing, name
    del d["keyframes"][name]

for n in walk({'kids': d['nodes']}):
    for k, v in (n.get('a') or {}).items():
        assert isinstance(v, (str, int, float)), f"thuộc tính {k} phải là chuỗi / số: {v!r}"
out = json.dumps(d, ensure_ascii=False, separators=(',', ':'))
if '"##' in out: raise SystemExit("chuỗi thô của Swift sẽ gãy")
DST.write_text(f"""// SINH TỰ ĐỘNG — đừng sửa tay.
// Nguồn: KoaSceneData.swift (cảnh RN) + tools/koa-wardrobe/build.py (tủ đồ vẽ lại).
// Sinh lại: python3 tools/koa-wardrobe/build.py (từ apps/ios).

extension KoaScene {{
  static let wardrobeJSON = ##"{out}"##
}}
""")
print(f"ok: {DST.name}, {len(LIVE)} món, {len(out) // 1024} KB")
