"""Costumes Koa wears on single pages of the app (Kiet 24/12/2026). They are never sold and never appear in Koa's room.

Same cloth, colours and cutting as `premium.py`, whose tables this file extends before the garments are attached.

Đồ theo trang (Kiệt 24/12: "koa ở các trang sẽ mặc đồ riêng mà trong phòng mascot k có phù hợp với ngữ cảnh"): áo ngủ ở
Giấc ngủ, áo blouse ở Chỉ số, đồ bếp ở Dinh dưỡng, áo HLV ở Giáo án… Không bán, không vào phòng. Nơi nào mặc gì:
`KoaCostume.swift`. Đồ đeo quanh cổ dùng ô `back` (cùng chỗ với áo khoác nước, nên không bao giờ chồng nhau).
"""
# ruff: noqa: F821 (chạy bằng exec trong premium.py)

LAV,LAVD,LAVL="#8088BC","#5C6496","#A7AEDA"
TEAL,TEALD="#3F8E8B","#2B6765"
LINEN,LINEND="#F7F7F5","#C6CCD4"

# ── ÁO ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────
def buttons(xs, ys, c, e): return [C(x, y, 2.5, fill=c, stroke=e, stroke_width=0.8) for x in xs for y in ys]
COSTUME_TOPS = {
 "pajama": (above(250,12),LAV,LAVD,[ln(f"M{x} 150 L {x+(x-120)*0.12:g} 262",LAVL,2.2,0.55) for x in range(66,180,12) if abs(x-120)>4]+body_shade(0.07)+
    [ln("M120 180 L 120 258",LAVD,1.8,0.8)]+buttons([125],[206,220,234],BONEL,LAVD)+[P("M138 212 L 158 212 L 158 229 C 152 233 144 233 138 229 Z",fill=LAV,stroke=LAVD,stroke_width=1.3),
     P("M150 216 C 145 217 144 224 149 226 C 143 227 140 219 146 216 Z",fill=GOLD)],238,
    ASH+[aline(y,LAVL,2,0.5) for y in (186,196,206,216,226)]+[P("M-10 195 L 130 265 L 130 282 L -10 212 Z",fill=LAVD)]),
 "coat": (above(256,12),LINEN,LINEND,body_shade(0.25)+[P("M97 150 L 143 150 L 127 262 L 113 262 Z",fill=TEAL),sh("M97 150 L 107 150 L 118 262 L 113 262 Z",0.14),
     P("M106 176 L 120 200 L 134 176 Z",fill=TEALD),ln("M97 150 L 113 262",LINEND,1.8),ln("M143 150 L 127 262",LINEND,1.8),
     P("M94 158 L 78 168 L 88 192 L 84 198 L 107 224 Z",fill="#FFFFFF",stroke=LINEND,stroke_width=1.4),P("M146 158 L 162 168 L 152 192 L 156 198 L 133 224 Z",fill="#FFFFFF",stroke=LINEND,stroke_width=1.4),
     P("M144 226 L 164 225 L 165 240 L 145 241 Z",fill="#FFFFFF",stroke=LINEND,stroke_width=1.3),ln("M150 230 L 150 221",CLAY,2.6),ln("M156 230 L 156 222",NAVY,2.6)],240,
    ASH+[aline(231,LINEND,1.5,0.9)]),
 "chef": (above(248,12),LINEN,LINEND,body_shade(0.25)+[ln("M104 186 C 100 210 100 232 102 258",LINEND,1.6)]+buttons([110,136],[212,226,240],INKL,INK)+
     [P("M88 160 C 94 194 146 194 152 160 L 158 160 C 152 202 88 202 82 160 Z",fill="#FFFFFF",stroke=LINEND,stroke_width=1.3)],238,
    ASH+[P("M-10 195 L 130 265 L 130 282 L -10 212 Z",fill="#FFFFFF"),aline(229,LINEND,1.5,0.9)]),
 "polo": (above(244,12),NAVY,NAVYD,body_shade(0.08)+hem(241,"#FFFFFF",0.14)+[P("M114 186 L 126 186 L 126 214 L 114 214 Z",fill=NAVYD)]+buttons([120],[199,208],BONE,NAVYD)+
     [P("M84 160 C 90 184 104 194 117 196 L 110 208 C 94 202 80 186 78 162 Z",fill=BONE,stroke=BONED,stroke_width=1.2),P("M156 160 C 150 184 136 194 123 196 L 130 208 C 146 202 160 186 162 162 Z",fill=BONE,stroke=BONED,stroke_width=1.2)],206,ASH+[aline(202.5,BONE,2.6)]),
 "lifter": (SING,CRIM,CRIMD,body_shade(0.08)+both([P("M56 206 L 65 205 C 74 222 78 240 80 262 L 50 262 Z",fill=INK),ln("M65 205 C 74 222 78 240 80 262",GOLD,1.8)])+
     [ln("M76 150 C 80 178 77 196 62 208",GOLD,2.6),ln("M164 150 C 160 178 163 196 178 208",GOLD,2.6),ln("M99 150 L 102 174 C 106 194 134 194 138 174 L 141 150",GOLD,2.6),mark(120,221,1.9,BONEL)],None,[]),
}
def track(c, e, stripe, trim):
    """Warm-up jacket worn on the podium: full zip, stand collar, one band across the chest, same cloth on body and sleeves."""
    return (above(250,12),c,e,body_shade(0.08)+[P("M50 213 L 120 229 L 190 213 L 190 221 L 120 237 L 50 221 Z",fill=stripe),ln("M50 225 L 120 241 L 190 225",trim,2),
        P("M88 160 C 94 194 146 194 152 160 L 158 160 C 152 203 88 203 82 160 Z",fill=stripe,stroke=e,stroke_width=1.2),P("M50 243 Q120 257 190 243 L 190 262 Q120 276 50 262 Z",fill=e),ln("M56 242.6 Q120 255 184 242.6",trim,1.6),ln("M120 178 L 120 246",e,4.6),ln("M120 178 L 120 246",STEEL,1.6),mark(143,209,0.8,stripe)],240,
        ASH+[P("M-10 196 L 130 266 L 130 282 L -10 212 Z",fill=e),aline(231.5,trim,1.8)])
COSTUME_TOPS |= {
 "track": track(CRIM,CRIMD,BONE,GOLD),
 "podium": track(NAVY,NAVYD,BONE,CLAYL),
 "suit": (above(254,12),INK,INKE,body_shade(0.09)+[P("M92 150 L 148 150 L 120 226 Z",fill=LINEN),P("M92 150 L 80 162 L 90 190 L 84 194 L 117 232 L 120 224 Z",fill=INKL,stroke=INKE,stroke_width=1.2),
     P("M148 150 L 160 162 L 150 190 L 156 194 L 123 232 L 120 224 Z",fill=INKL,stroke=INKE,stroke_width=1.2),ln("M120 230 L 120 262",INKE,1.8),C(124.5,238,2.4,fill=GOLD),P("M142 214 L 156 212 L 155 218 L 143 219.6 Z",fill=GOLD)],240,
     ASH+[P("M-10 199 L 130 269 L 130 282 L -10 212 Z",fill=LINEN)]),
 "knit": (above(249,12),CLAY,CLAYD,body_shade(0.07)+[P("M50 208 Q120 221 190 208 L 190 230 Q120 243 50 230 Z",fill=BONE)]+
     [P(f"M{x} {219.4+6*(1-((x-120)/64)**2):.1f} l 5 -5 l 5 5 l -5 5 Z",fill=CLAYD) for x in range(59,180,14)]+[P("M50 242 Q120 256 190 242 L 190 262 Q120 276 50 262 Z",fill=CLAYD)]+ribs(245,12,CLAYL,0.6)+
     [ln("M86 160 C 92 197 148 197 154 160",CLAYD,8)],238,ASH+[P("M-10 194 L 130 264 L 130 282 L -10 212 Z",fill=CLAYD),aline(229.6,BONE,2.4)]),
 "train": (above(244,12),TEAL,TEALD,body_shade(0.09)+both([P("M50 200 C 70 210 80 230 84 262 L 44 262 Z",fill=TEALD)])+collar(BONE,4.6)+hem(241,"#FFFFFF",0.16)+[mark(120,216,1.5,BONE)],206,ASH+[aline(202.5,BONE,2.2)]),
}
P_TOPS.update(COSTUME_TOPS)
COSTUME_LIMB = {
    "pajama": (LAV, LAVD, 0.84, [(0.72, 0.84, LAVD, 1)]), "coat": (LINEN, LINEND, 0.84, [(0.74, 0.755, LINEND, 0.9)]),
    "chef": (LINEN, LINEND, 0.84, [(0.72, 0.735, LINEND, 0.9)]), "polo": (NAVY, NAVYD, 0.46, [(0.40, 0.44, BONE, 1)]),
    "track": (CRIM, CRIMD, 0.84, [(0.73, 0.84, CRIMD, 1), (0.715, 0.735, GOLD, 1)]), "podium": (NAVY, NAVYD, 0.84, [(0.73, 0.84, NAVYD, 1), (0.715, 0.735, CLAYL, 1)]),
    "suit": (INK, INKE, 0.84, [(0.78, 0.84, LINEN, 1)]), "knit": (CLAY, CLAYD, 0.84, [(0.72, 0.84, CLAYD, 1), (0.70, 0.72, BONE, 1)]),
    "train": (TEAL, TEALD, 0.46, [(0.40, 0.43, BONE, 1)]),
}

# ── QUẦN ────────────────────────────────────────────────────────────────────────────────────────────────────────────────
P_BOT.update({
 "pajama": (236,LAV,LAVD,SIDE+waist(LAVD)+CRO+both([ln(f"M{x} 246 L {x+2} 292",LAVL,2.2,0.5) for x in (76,88,100,112)]),286,[ln(f"M{x} 250 L {x} 290",LAVL,2.2,0.5) for x in (78,90,102,114)],1),
 "coach": (236,BONE,BONED,SIDE+waist(BONED)+CRO+both([ln("M76 246 C 78 258 80 268 84 280",NAVY,2.4)]),277,[ln("M60 274 L 122 274",BONED,1.3,0.8)],1),
 "track": (236,CRIM,CRIMD,SIDE+waist(CRIMD)+CRO+both([ln("M74 246 C 77 260 80 270 84 292",BONE,3)]),286,[ln("M75 250 C 74 264 74 276 76 290",BONE,3),P("M60 281 L 124 281 L 124 292 L 60 292 Z",fill=CRIMD)],1),
 "podium": (236,NAVY,NAVYD,SIDE+waist(NAVYD)+CRO+both([ln("M74 246 C 77 260 80 270 84 292",BONE,3)]),286,[ln("M75 250 C 74 264 74 276 76 290",BONE,3),P("M60 281 L 124 281 L 124 292 L 60 292 Z",fill=NAVYD)],1),
 "suit": (236,INK,INKE,SIDE+waist(INKE)+CRO,288,[ln("M92 256 L 92 288",INKL,1.6)],1),
 "lifter": (232,CRIM,CRIMD,SIDE+CRO+both([ln("M72 246 C 80 256 86 266 88 284",GOLD,2)]),277,[ln("M60 273.4 L 122 273.4",GOLD,1.8)],1),
})
COSTUME_SIT_HEM = {"coach": BONED, "lifter": GOLD}

# dép bông đi với đồ ngủ
P_SHOES["slipper"]=[P("M68 293 C 64 279 74 269 93 269 C 112 269 121 279 118 293 Z",fill=LAV,stroke=LAVD,stroke_width=1.5),P("M76 274 C 84 268 102 268 110 274 C 104 279 82 279 76 274 Z",fill=BONEL,stroke=BONED,stroke_width=1),
     P(MID,fill=BONE),ln("M66 291 L 118 291","#FFFFFF",1.2,0.5)]
P_SHOES["oxford"]=shoe(INKL,INKE,INK,INKE,[ln("M80 287 C 84 281 102 281 106 287",GRAPHL,1.4)],"#6B4A2E",GRAPHL)
COSTUME_SOLES = {"oxford": ("#6B4A2E", INK, GRAPHL), "slipper": (BONE, LAV, BONED)}

# ── ĐẦU ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────
# mũ ngủ: chóp mềm đổ sang phải, bông ở đầu
wear_head("nightcap",[P("M48 60 C 48 24 82 4 122 4 C 160 4 190 18 206 44 C 216 60 220 78 216 92 C 208 80 200 70 190 64 C 168 50 146 46 120 46 C 94 46 70 50 48 60 Z",fill=LAV,stroke=LAVD,stroke_width=1.4)]+
     [ln("M84 14 C 78 26 76 38 78 50",LAVL,2.2,0.55),ln("M112 5 C 108 18 107 32 108 46",LAVL,2.2,0.55),ln("M142 6 C 146 20 148 34 148 48",LAVL,2.2,0.55),ln("M172 18 C 180 32 184 44 184 60",LAVL,2.2,0.55),ln("M192 30 C 202 44 208 58 211 76",LAVL,2.2,0.45)]+
     [sh("M150 8 C 176 14 200 36 210 66 C 214 78 216 86 216 92 C 208 80 200 70 190 64 C 186 40 172 20 150 8 Z",0.12),
      P("M40 73 C 38 62 42 53 48 50 C 68 40 94 36 120 36 C 146 36 172 40 192 50 C 198 53 202 62 200 73 C 180 57 152 51 120 51 C 88 51 60 57 40 73 Z",fill=BONE,stroke=BONED,stroke_width=1.4),
      C(217,96,10,fill=BONEL,stroke=BONED,stroke_width=1.4),ln("M212 92 C 214 89 217 88 220 88","#FFFFFF",2,0.9)])
# mũ đầu bếp: ba múi phồng trên đai thẳng
wear_head("chef",[P("M62 44 C 42 40 40 12 62 6 C 66 -14 96 -20 112 -10 C 128 -22 160 -20 170 -2 C 196 0 202 34 180 44 L 178 58 C 160 51 142 49 120 49 C 98 49 80 51 62 58 Z",fill=LINEN,stroke=LINEND,stroke_width=1.5),
      ln("M88 38 C 86 22 82 14 76 8",LINEND,2,0.8),ln("M120 36 C 120 20 118 6 112 -6",LINEND,2,0.8),ln("M152 38 C 154 24 160 12 168 6",LINEND,2,0.8),
      sh("M170 -2 C 196 0 202 34 180 44 L 178 58 C 172 55 166 53 160 52 C 172 40 178 18 170 -2 Z",0.07),
      P("M56 68 C 55 56 56 46 60 40 C 78 34 98 31.6 120 31.6 C 142 31.6 162 34 180 40 C 184 46 185 56 184 68 C 166 56 146 51 120 51 C 94 51 74 56 56 68 Z",fill="#FFFFFF",stroke=LINEND,stroke_width=1.5),
      mark(120,41.4,1.05,CLAY)])
# mũ HLV: lưỡi hướng trước, đai kem
wear_head("coach",[P("M54 60 C 50 24 80 7 120 7 C 160 7 190 24 186 60 C 168 48 146 45 120 45 C 94 45 72 48 54 60 Z",fill=NAVY,stroke=NAVYD,stroke_width=1.4)]+
     [ln("M88 11 C 80 22 78 34 79 47",NAVYD,1.6),ln("M152 11 C 160 22 162 34 161 47",NAVYD,1.6),sh("M186 60 C 190 24 160 7 126 7 C 158 14 172 32 173 53 Z",0.18),
      P("M70 24 C 84 14 100 11 112 11",stroke="#FFFFFF",stroke_width=3.2,fill="none",stroke_linecap="round",opacity=0.16),mark(120,28,1.7,BONE),
      P("M60 55 C 78 40 162 40 180 55 C 172 62 148 57.5 120 57.5 C 92 57.5 68 62 60 55 Z",fill=BONE,stroke=BONED,stroke_width=1.2),C(120,7,3.6,fill=BONE)])
# kính râm và kính bảo hộ gác trên trán: mắt Koa vẫn thấy đủ nét mặt
def on_brow(glass, rim, shine):
    lens="M72 30 C 84 25 104 23 113 25 C 116 38 108 49 94 50 C 80 51 71 44 72 30 Z"
    return [ln("M47 60 C 52 48 60 38 73 32",rim,5),ln("M193 60 C 188 48 180 38 167 32",rim,5)]+both([P(lens,fill=glass,stroke=rim,stroke_width=3.4),
        ln("M80 42 L 92 29",shine,3,0.55)])+[ln("M112 29 C 117 26 123 26 128 29",rim,4.4)]
wear_head("shades",on_brow("#2B2E36",INKE,"#FFFFFF"))
wear_head("goggles",on_brow("#BFE3EA",TEALD,"#FFFFFF"))

# ── ĐEO QUANH CỔ (ô `back`) ─────────────────────────────────────────────────────────────────────────────────────────────
def cord(c,w=2.6,y=212): return [ln(f"M90 164 C 94 188 108 {y-8} 120 {y}",c,w),ln(f"M150 164 C 146 188 132 {y-8} 120 {y}",c,w)]
TAPE="#E7C24C"; TAPED="#A98722"
def strip(dd,c,e,w): return [ln(dd,e,w+2.4),ln(dd,c,w)]
def bez(p,t):
    u=1-t; return tuple(u**3*p[0][i]+3*u*u*t*p[1][i]+3*u*t*t*p[2][i]+t**3*p[3][i] for i in (0,1))
def ticks(p,c,w,n):
    out=[]
    for i in range(1,n):
        x,y=bez(p,i/n); x2,y2=bez(p,i/n+0.01); m_=math.hypot(x2-x,y2-y); nx,ny=-(y2-y)/m_,(x2-x)/m_; k=w if i%4==0 else w*0.55
        out.append(ln(f"M{x-nx*w:.1f} {y-ny*w:.1f} L {x-nx*w+nx*k:.1f} {y-ny*w+ny*k:.1f}",c,1.2,0.9))
    return out
TL=((92,162),(96,186),(101,212),(101,244)); TR=((148,162),(145,180),(140,202),(139,224))
def pth(p): return "M%g %g C %g %g %g %g %g %g"%tuple(v for q in p for v in q)
NECK = {
 "tape": strip(pth(TL),TAPE,TAPED,10)+ticks(TL,INK,4.6,22)+strip(pth(TR),TAPE,TAPED,10)+ticks(TR,INK,4.6,17)+[R(95,241,12,6,1.6,fill=STEEL,stroke="#868C95",stroke_width=1),R(133,221,12,6,1.6,fill=STEEL,stroke="#868C95",stroke_width=1)],
 "whistle": cord(CLAY)+[C(120,213,3.2,fill="none",stroke=STEEL,stroke_width=2),P("M108 217 L 132 217 L 132 223 L 125 223 C 127 232 120 237 114 235 C 108 233 107 226 108 217 Z",fill=GOLD,stroke=GOLDD,stroke_width=1.4),C(115.6,227,3.2,fill=GOLDD)],
 "medal": [P("M84 162 L 96 162 L 124 208 L 116 214 Z",fill=CRIM,stroke=CRIMD,stroke_width=1),P("M156 162 L 144 162 L 116 208 L 124 214 Z",fill=CRIML,stroke=CRIMD,stroke_width=1),ln("M90 162 L 120 211",BONE,2),ln("M150 162 L 120 211",BONE,2),
     C(120,224,15,fill=GOLD,stroke=GOLDD,stroke_width=2),C(120,224,11,fill="none",stroke=GOLDD,stroke_width=1.2),P("M109 219 C 111 213 115 210 120 210",stroke="#FFF1C6",stroke_width=2.4,fill="none",stroke_linecap="round"),mark(120,224.6,1.25,GOLDD)],
 "towel": both([P("M84 160 L 100 160 C 101 184 105 206 108 236 L 92 238 C 90 210 86 186 84 160 Z",fill=BONEL,stroke=BONED,stroke_width=1.5),P("M90.4 220 L 106.4 218.4 L 107 224.4 L 91 226 Z",fill=CLAY),
     ln("M91.6 230.6 L 107.4 229",CLAY,1.6),ln("M94 172 C 96 188 98 202 99 214",BONED,1.4,0.7)]),
 "steth": [ln("M92 162 C 90 190 104 204 120 206","#2F3743",4.4),ln("M148 162 C 150 190 136 204 120 206","#2F3743",4.4),ln("M120 206 C 120 224 128 232 138 230","#2F3743",4.4),ln("M94 170 C 96 188 106 199 116 202","#7C8796",1.3,0.8),
     C(144,229,8.6,fill=STEEL,stroke="#868C95",stroke_width=1.6),C(144,229,5,fill="#E7EBEF")],
}
BIB="M96 184 L 144 184 C 146 200 154 210 168 214 L 176 264 Q120 276 64 264 L 72 214 C 86 210 94 200 96 184 Z"
# nơ của bộ vest
NECK["bow"]=[P("M118 196 L 102 187 C 99 194 99 201 102 208 Z",fill=GOLD,stroke=GOLDD,stroke_width=1.3),P("M122 196 L 138 187 C 141 194 141 201 138 208 Z",fill=GOLD,stroke=GOLDD,stroke_width=1.3),R(115.6,191.6,8.8,11,3,fill=GOLD,stroke=GOLDD,stroke_width=1.3)]
def apron(c,e,trim):
    return ptorso(BIB,c,c,[P(BIB,fill="none",stroke=e,stroke_width=3),ln("M92 233 L 148 233",trim,1.6,0.9),P("M92 233 L 148 233 L 146 251 C 130 255 110 255 94 251 Z",fill=e,opacity=0.45),mark(120,210,1.5,trim)])+[
        ln("M97 186 C 94 176 92 168 92 160",e,4),ln("M143 186 C 146 176 148 168 148 160",e,4)]
NECK["apron"]=apron(CLAY,CLAYD,BONE)
NECK["grocer"]=apron(FOREST,FORESTD,BONE)

COSTUMES = {f"it_{slot}_{i}" for slot, ids in {"head": "nightcap chef coach shades goggles", "top": "pajama coat chef polo lifter track podium suit knit train",
    "bottom": "pajama coach lifter track podium suit", "shoes": "slipper oxford", "back": "tape whistle medal towel steth bow apron grocer"}.items() for i in ids.split()}
