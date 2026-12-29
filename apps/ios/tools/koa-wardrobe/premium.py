"""Premium training wardrobe (Kiet approved the mock on 21/12/2026: six sets, real training gear only).

Every garment is cut from Koa's own outline (torso, arms, legs), so nothing leaves the silhouette and the clothes
follow each limb: standing, turned, lifting and sitting. Run by `build.py`, inside its
namespace, after the older wardrobe has been placed; items that existed before keep their key and lose their old
drawing here.

Tủ đồ tập cao cấp (Kiệt duyệt mock 21/12: 6 bộ, chỉ đồ tập thật; mock ở `docs/design/mocks/koa-wardrobe-premium/`).
Vải cắt theo đúng viền thân / tay / chân của Koa nên không lòi ra ngoài và đi theo tay chân ở mọi dáng. Món cũ giữ
khoá, bỏ hình cũ. Không có đồ cầm tay (Kiệt 21/12: tay Koa cử động thì đồ cầm không hợp lý); băng cổ tay là đồ đeo.
"""
# ruff: noqa: F821 (chạy bằng exec trong build.py, dùng các hàm vẽ của nó)

# ── MÀU: ít, trầm, dùng chung giữa các bộ để phối chéo được ─────────────────────────────────────────────────────────────
INK,INKL,INKE="#1E1F24","#32353C","#121317"
BONE,BONED,BONEL="#EDE6D8","#CFC5B3","#F8F4EC"
GRAPH,GRAPHD,GRAPHL="#42464F","#2D3037","#5A5F6A"
CLAY,CLAYD,CLAYL="#B9593A","#8E4028","#D97A56"
NAVY,NAVYD="#23345A","#17233F"
FOREST,FORESTD,FORESTL="#2F4F44","#1E362E","#45695C"
CRIM,CRIMD,CRIML="#A9262F","#7C1820","#C7434B"
GOLD,GOLDD="#DDB058","#A67C2C"
WHITE="#F7F7F5"; GUM="#B98755"; STEEL="#C4C9D0"


# ── HÀM VẼ ──────────────────────────────────────────────────────────────────────────────────────────────────────────────
def mir(dd):
    out=[];xs=True
    for tok in re.findall(r'[A-Za-z]|-?\d+(?:\.\d+)?',dd):
        if tok.isalpha(): out.append(tok); xs=True
        else:
            out.append(f"{240-float(tok):g}" if xs else tok); xs=not xs
    return ' '.join(out)
def mnode(n):
    n=json.loads(json.dumps(n)); a=n.get('a') or {}
    if n['t']=='path': a['d']=mir(a['d'])
    if 'cx' in a: a['cx']=240-a['cx']
    if 'x' in a: a['x']=240-a['x']-a.get('width',0)
    if n.get('tf'):
        n['tf']=[[o[0],-o[1],*o[2:]] if o[0]=='t' else ([o[0],-o[1],240-o[2],o[3]] if len(o)>3 else o) for o in n['tf']]
    n['kids']=[mnode(k) for k in n['kids']] if 'kids' in n else None
    if n['kids'] is None: del n['kids']
    return n
def both(ns): return list(ns)+[mnode(n) for n in ns]
def mark(x,y,s,c,o=1):
    pts=[(-6,5),(-1.7,-5),(1.7,-5),(6,5),(3,5),(0,-1.8),(-3,5)]
    return P("M"+" L".join(f"{x+px*s:g} {y+py*s:g}" for px,py in pts)+" Z",fill=c,opacity=o)
def sh(dd,o=0.16,c="#000000"): return P(dd,fill=c,opacity=o)
SIDE=both([sh("M56 160 C 76 186 72 236 92 292 L 50 292 L 50 160 Z",0.18)])
def body_shade(hi=0.07):
    # sáng một bên vai, nếp vải ở nách — không đốm tròn, không nếp cong giống miệng cười
    return SIDE+[P("M76 150 C 72 184 74 214 82 246 L 92 248 C 84 214 84 186 90 150 Z",fill="#FFFFFF",opacity=hi*1.3),
        *both([ln("M68 206 C 73 210 78 211 83 209","#000000",1.7,0.22),ln("M67 213 C 71 216 74 217 77 216","#000000",1.5,0.16)])]
def hem(y,c="#000000",o=0.32):
    return [ln(f"M56 {y-1} Q120 {y+11} 184 {y-1}",c,1.1,o), ln(f"M56 {y+2} Q120 {y+14} 184 {y+2}",c,1.1,o)]
def ribs(y0,h,c,o=0.35,x0=62,x1=180,step=6):
    out=[]
    for x in range(x0,x1,step):
        q=12*(1-((x-120)/64)**2)*0.5
        out.append(ln(f"M{x} {y0+q:g} L{x} {y0+h+q:g}",c,1.2,o))
    return out
def collar(c,w=5.5,edge="#000000"):
    return [ln("M88 160 C 94 194 146 194 152 160",edge,w+2.4,0.30), ln("M88 160 C 94 194 146 194 152 160",c,w)]
def acut(y0): return f"M-10 -10 L 130 -10 L 130 {y0+34} L -10 {y0-36} Z"      # vuông góc với cánh tay
def aline(y,c,w=2,o=1): return ln(f"M-10 {y-36} L 130 {y+34}",c,w,o)
def armcut(side,y): return acut(y) if side=='left' else mir(acut(y))
ASH=[sh("M30 196 C 40 214 40 232 36 250 L 20 250 L 20 190 Z",0.16), sh("M92 176 C 84 200 74 216 66 240 L 96 240 Z",0.18)]
def blossom(x,y,r,c,cc,o=1):
    out=[]
    for i in range(5):
        t=-math.pi/2+i*2*math.pi/5
        out.append(C(round(x+math.cos(t)*r*0.62,2),round(y+math.sin(t)*r*0.62,2),round(r*0.46,2),fill=c,opacity=o))
    return out+[C(x,y,round(r*0.30,2),fill=cc,opacity=o)]

def ptorso(region, fill, edge, details=(), opacity=1):
    out = [G([cloth(rank_torso(t), region, fill, edge, details, shade=False, opacity=opacity)], **{"if": f"rkE{r}"}) for r, t in enumerate(RANK_T)]
    return [G(out, **{"if": "torsoStand"}), G([cloth(RUN_D, region, fill, edge, details, shade=False, opacity=opacity)], **{"if": "torsoRun"})]


# ── BỎ HÌNH CŨ của các món vẽ lại ───────────────────────────────────────────────────────────────────────────────────────
REDRAWN_AGAIN = {f"it_{slot}_{i}" for slot, ids in {
    "head": "band cap beanie phones", "top": "tank tee hoodie jersey", "bottom": "short jogger legging",
    "shoes": "sneaker runner", "back": "hydro"}.items() for i in ids.split()}
for n in list(walk({"kids": d["nodes"]})):
    if "kids" in n: n["kids"] = [k for k in n["kids"] if k.get("if") not in REDRAWN_AGAIN]

# ── ĐẦU: trước nhóm mặt, trong toạ độ đầu ───────────────────────────────────────────────────────────────────────────────
def wear_head(name, kids):
    at = next(i for i, k in enumerate(headrig["kids"]) if k.get("id") == "FACE")
    headrig["kids"].insert(at, G([G(kids, tf=[["t", 0, 11]])], **{"if": f"it_head_{name}"}))
D0="M50 66 C 46 26 78 5 120 5 C 162 5 194 26 190 66 C 170 55 146 50 120 50 C 94 50 70 55 50 66 Z"
def dome_shade(e): return [sh("M50 66 C 46 26 78 5 120 5 C 84 12 66 32 64 60 Z",0.14),sh("M190 66 C 194 26 162 5 120 5 C 156 12 174 32 176 60 Z",0.20),
    P("M78 24 C 90 14 104 11 116 11",stroke="#FFFFFF",stroke_width=3.4,fill="none",stroke_linecap="round",opacity=0.16)]
wear_head("cap",[P(D0,fill=INK,stroke=INKE,stroke_width=1.4)]+dome_shade(INKE)+
    [P("M92 9 C 80 20 76 36 77 53 M148 9 C 160 20 164 36 163 53",stroke="#4A4E57",stroke_width=1.4,fill="none"),
     P("M96 50.8 C 96 28 144 28 144 50.8 Z",fill="#AEB8C2"),P("M98 51 C 99 32 141 32 142 51 Z",fill=FUR),
     P("M111 49 C 110 40 114 34 118 31 C 117 37 119 39 122 33 C 124 30 128 31 127 35 C 126 40 129 40 131 38 C 132 43 130 47 128 50 Z",fill="#CBD3DA",stroke="#A9B2BC",stroke_width=1),
     P("M50 66 C 70 55 94 50 120 50 C 146 50 170 55 190 66 L 190.4 58 C 170 47 146 42 120 42 C 94 42 70 47 49.6 58 Z",fill=INKL),
     R(108,42.6,24,7,2,fill=BONE),mark(120,46.2,0.52,INK),
     *[C(x,46.6+abs(x-120)*0.05,1.3,fill=STEEL) for x in (92,99,141,148)],
     C(120,5.5,4.2,fill=BONE)])
wear_head("runcap",[P("M54 60 C 50 24 80 7 120 7 C 160 7 190 24 186 60 C 168 48 146 45 120 45 C 94 45 72 48 54 60 Z",fill=BONE,stroke=BONED,stroke_width=1.4),
     P("M88 11 C 80 22 78 34 79 47 L 161 47 C 162 34 160 22 152 11 C 142 8 98 8 88 11 Z",fill=BONEL),
     P("M88 11 C 80 22 78 34 79 47 M152 11 C 160 22 162 34 161 47",stroke=BONED,stroke_width=1.6,fill="none"),
     sh("M186 60 C 190 24 160 7 126 7 C 158 14 172 32 173 53 Z",0.10),
     *[C(x,y,1.1,fill=BONED) for x,y in ((66,36),(70,30),(66,43),(174,36),(170,30),(174,43))],
     mark(120,28,1.7,NAVY),
     P("M60 55 C 78 40 162 40 180 55 C 172 62 148 57.5 120 57.5 C 92 57.5 68 62 60 55 Z",fill=NAVY),
     P("M66 54 C 84 45 156 45 174 54",stroke="#4B6090",stroke_width=1.6,fill="none",stroke_linecap="round",opacity=0.9),C(120,7,3.6,fill=NAVY)])
def sweat(c,e,l,emblem):
    return [P("M47 57 C 62 40 90 32 120 32 C 150 32 178 40 193 57 L 198 74 C 180 58 151 51 120 51 C 89 51 60 58 42 74 Z",fill=c,stroke=e,stroke_width=1.5),
     P("M45 63 C 61 46 90 37.6 120 37.6 C 150 37.6 179 46 195 63",stroke=l,stroke_width=2,fill="none"),
     P("M43.4 69 C 60 53 90 45.6 120 45.6 C 150 45.6 180 53 196.6 69",stroke=l,stroke_width=2,fill="none"),
     sh("M47 57 C 53 50 60 45 68 42 L 64 60 C 55 64 48 69 42 74 Z",0.10),sh("M193 57 C 187 50 180 45 172 42 L 176 60 C 185 64 192 69 198 74 Z",0.14)]+emblem
wear_head("band",sweat(BONE,BONED,INK,[R(109,34,22,15,3,fill=INK),mark(120,41.6,1.05,BONE)]))
wear_head("tet",sweat(CRIM,CRIMD,GOLD,[C(120,41.6,10,fill=CRIM)]+blossom(120,41.6,9.4,GOLD,CRIMD)))
BE="M46 58 C 42 18 78 0 120 0 C 162 0 198 18 194 58 C 172 44 146 40 120 40 C 94 40 68 44 46 58 Z"
CU="M40 73 C 38 60 42 50 48 45 C 68 32 94 28 120 28 C 146 28 172 32 192 45 C 198 50 202 60 200 73 C 180 57 152 51 120 51 C 88 51 60 57 40 73 Z"
def cuffribs():
    out=[]
    for i in range(-9,10):
        x=120+i*8.2; t=abs(i)/9
        y0=28+17*t**2; y1=51+20*t**2
        out.append(P(f"M{x:.1f} {y0+1.5:.1f} L {120+i*8.75:.1f} {y1-1.5:.1f}",stroke=FORESTD,stroke_width=1.5,opacity=0.75,stroke_linecap="round"))
    return out
wear_head("beanie",[P(BE,fill=FOREST,stroke=FORESTD,stroke_width=1.4)]+
     [P(f"M{120+i*15:.0f} {30+abs(i)*2} C {120+i*14:.0f} 18 {120+i*10:.0f} 8 {120+i*5:.0f} 1.5",stroke=FORESTD,stroke_width=1.6,fill="none",opacity=0.7) for i in range(-4,5)]+
     dome_shade(FORESTD)[:2]+[P(CU,fill=FORESTL,stroke=FORESTD,stroke_width=1.4)]+cuffribs()+[R(107,32,26,15,2.4,fill=CLAY,stroke=CLAYD,stroke_width=1),mark(120,39.4,1.0,BONE)])
# tai nghe (Kiệt 21/12: "tai nghe cho fit đầu hơn"): vòng đeo đi SÁT đường cong đỉnh đầu (`head_front`), đè lên gốc
# chỏm tóc; chụp tai áp vào hai bên đầu, đệm chạm má, không còn vòng cao bay trên đầu.
BANDL = "M42.5 92 C 42 74 48 62 56 53 C 62.5 45.8 69 41.2 77 38 C 91 32.4 106 30.4 120 30.4"
BANDR = "C 134 30.4 149 32.4 163 38 C 171 41.2 177.5 45.8 184 53 C 192 62 198 74 197.5 92"
wear_head("phones", [
    ln(f"{BANDL} {BANDR}", "#868C95", 8.6), ln(f"{BANDL} {BANDR}", STEEL, 5.8),
    ln("M75 38.8 C 90 32.6 106 30.4 120 30.4 C 134 30.4 150 32.6 165 38.8", GRAPHD, 12),
    ln("M80 34.6 C 92 30.2 105 28.2 117 28", "#FFFFFF", 1.8, 0.28),
    ] + both([G([
        R(40, 62, 13.5, 46, 6.6, fill=GRAPHD), R(42.4, 66, 3, 38, 1.5, fill="#FFFFFF", opacity=0.10),
        R(35.5, 60, 9, 12, 3, fill=STEEL, stroke="#868C95", stroke_width=1),
        R(22, 60, 22, 50, 10.5, fill=BONE, stroke="#BDB3A1", stroke_width=1.5),
        R(25.6, 64.5, 14.8, 41, 7.4, fill="#F7F2E8"),
        ln("M28.4 73 C 28.6 69.6 30.4 67.8 33 67.6", "#FFFFFF", 2.2), mark(33, 85, 0.85, "#A89C87"),
    ], tf=[["t", 2.5, 0], ["r", 5, 46, 85]])]))

# ── ÁO: (vùng thân, màu, viền, chi tiết thân, cắt tay hay None, chi tiết tay) ───────────────────────────────────────────
ST2=("M80 150 L 97 150 L 101 176 C 106 200 134 200 139 176 L 143 150 L 160 150 C 156 180 160 200 176 214 "
     "L 184 247 Q120 261 56 247 L 64 214 C 80 200 84 180 80 150 Z")
SING=("M76 150 L 99 150 L 102 174 C 106 194 134 194 138 174 L 141 150 L 164 150 C 160 178 163 196 178 208 "
     "L 184 247 Q120 261 56 247 L 62 208 C 77 196 80 178 76 150 Z")
P_TOPS={
 "tee":(above(244,12),INK,INKE,body_shade()+collar(INKL)+hem(241,"#FFFFFF",0.16)+[mark(143,209,0.95,BONE)],206,
    ASH+[aline(203,"#FFFFFF",1.1,0.16),aline(200.6,"#FFFFFF",1.1,0.16)]),
 "tank":(ST2,GRAPH,GRAPHD,body_shade(0.06)+hem(242)+[ln("M80 150 C 84 180 80 200 64 214",BONE,3.4),ln("M160 150 C 156 180 160 200 176 214",BONE,3.4),
    ln("M97 150 L 101 176 C 106 200 134 200 139 176 L 143 150",BONE,3.4),mark(120,222,1.9,BONE)],None,[]),
 "jersey":(SING,BONE,BONED,body_shade(0.25)+both([P("M56 208 L 66 206 C 76 222 80 240 82 262 L 50 262 Z",fill=NAVY)])+
    [P("M56 211 Q120 221 184 211 L 184 226 Q120 236 56 226 Z",fill=NAVY),ln("M56 208.4 Q120 218.4 184 208.4",CLAY,2),ln("M56 228.8 Q120 238.8 184 228.8",CLAY,2),
     ln("M76 150 C 80 178 77 196 62 208",NAVY,3),ln("M164 150 C 160 178 163 196 178 208",NAVY,3),ln("M99 150 L 102 174 C 106 194 134 194 138 174 L 141 150",NAVY,3),
     mark(120,223.4,1.0,BONE)],None,[]),
 "hoodie":(above(250,12),BONE,BONED,body_shade(0.25)+[P("M88 219 C 98 216 142 216 152 219 L 160 243 C 146 249 94 249 80 243 Z",fill="#E2D9C8",stroke="#B9AD98",stroke_width=1.5),
    ln("M90 221 C 90 231 86 237 82 242","#A89C87",1.8),ln("M150 221 C 150 231 154 237 158 242","#A89C87",1.8),
    P("M50 243 Q120 257 190 243 L 190 262 Q120 276 50 262 Z",fill="#DED4C2")]+ribs(246,12,"#A89C87",0.55)+[mark(145,209,0.85,INK)],238,
    ASH+[P("M-10 192 L 130 262 L 130 280 L -10 210 Z",fill="#DED4C2"),aline(229,"#A89C87",1.5,0.7)]),
 "halfzip":(above(247,12),FOREST,FORESTD,body_shade(0.07)+both([P("M50 206 C 74 214 80 236 84 270 L 44 270 Z",fill=FORESTD),ln("M94 168 C 90 186 82 198 66 208",FORESTL,1.8,0.9)])+
    hem(243,"#FFFFFF",0.14)+[ln("M120 176 L 120 214",INKE,4.4),ln("M120 176 L 120 213",STEEL,1.6),R(117.6,211,4.8,9,1.8,fill=CLAYL),mark(145,213,0.85,BONE)],239,
    ASH+[P("M-10 195 L 130 265 L 130 282 L -10 212 Z",fill=FORESTD),aline(231.5,FORESTL,1.4,0.8)]),
 "tet":(above(244,12),CRIM,CRIMD,body_shade(0.08)+collar(CRIMD,5.5)+[ln("M85.5 160 C 92 197.5 148 197.5 154.5 160",GOLD,1.5)]+
    blossom(90,226,13,CRIML,CRIMD,0.42)+blossom(78,206,6.5,CRIML,CRIMD,0.36)+
    [ln("M56 242 Q120 254 184 242",GOLD,1.8)]+blossom(144,209,7.2,GOLD,CRIMD),206,ASH+[aline(202.5,GOLD,1.9)]),
}
def hoodpile(c,e,inn):
    return [P("M74 176 C 78 160 162 160 166 176 C 164 190 144 201 120 201 C 96 201 76 190 74 176 Z",fill=c,stroke=e,stroke_width=1.6),
            P("M84 172 C 92 188 106 193.5 120 193.5 C 134 193.5 148 188 156 172 Z",fill=inn),
            ]
TOP_EXTRA={"hoodie":hoodpile("#E7DFD0","#C3B8A4","#CABFAB")+[ln("M109 196 C 107 204 108 210 107 217",INK,2.1),ln("M131 196 C 133 204 132 210 133 217",INK,2.1),
              R(105.4,215,3.4,5.4,1.2,fill=STEEL),R(131.2,215,3.4,5.4,1.2,fill=STEEL)],
           "halfzip":[P("M88 166 C 88 184 104 192 120 192 C 136 192 152 184 152 166 Z",fill=FOREST,stroke=FORESTD,stroke_width=1.6),
              P("M118.4 176 L 121.6 176 L 121.6 193 L 118.4 193 Z",fill=STEEL),ln("M92 176 C 98 187 109 189.5 117 189.8",FORESTL,1.3,0.9),ln("M148 176 C 142 187 131 189.5 123 189.8",FORESTL,1.3,0.9)]}

# ── QUẦN: (eo y, màu, viền, chi tiết hông, cắt ống y, chi tiết ống trái, độ mờ) ─────────────────────────────────────────
def waist(c,o=1): return [ln("M56 240 Q120 254 184 240",c,5,o)]
CRO=[ln("M120 256 L 120 282","#000000",1.8,0.30)]
P_BOT={
 "short":(236,INK,INKE,SIDE+waist(INKL)+CRO+both([ln("M76 246 C 78 258 80 268 84 280",BONE,2.2)]),277,[ln("M60 274 L 122 274","#FFFFFF",1.1,0.2),ln("M75 254 C 74 262 74 268 75 277",BONE,2.4)],1),
 "squat":(236,CLAY,CLAYD,SIDE+waist(CLAYD)+CRO+[mark(146,262,0.8,BONE)],277,[ln("M60 274 L 122 274",CLAYD,1.4,0.8)],1),
 "split":(236,NAVY,NAVYD,SIDE+waist(NAVYD)+CRO+both([ln("M72 250 C 82 258 88 268 90 284",BONE,2.6)]),275,[ln("M60 272 L 122 272",BONE,1.8)],1),
 "jogger":(236,GRAPH,GRAPHD,SIDE+waist(GRAPHD)+CRO+[ln("M115 250 L 113 262",BONE,1.8),ln("M125 250 L 127 262",BONE,1.8)]+both([ln("M78 250 C 82 256 86 260 88 268",GRAPHD,1.8)]),285,
    [P("M60 277 L 124 277 L 124 290 L 60 290 Z",fill=GRAPHD)]+[ln(f"M{x} 278 L {x} 286",GRAPHL,1.1,0.7) for x in range(76,118,5)],1),
 "legging":(236,FORESTD,"#14241E",SIDE+waist("#14241E")+CRO+both([ln("M74 250 C 80 258 84 266 86 280",FORESTL,1.8)]),286,
    [P("M60 271 L 124 271 L 124 292 L 60 292 Z",fill=INK),ln("M60 270 L 124 270",FORESTL,1.6),ln("M77 274 C 76 279 76 283 77 287",STEEL,1.8,0.9)],1),
 "tet":(236,INK,INKE,SIDE+waist(CRIMD)+CRO+both([ln("M75 246 C 77 258 79 268 83 280",CRIM,5),ln("M78.4 246 C 80.4 258 82.4 268 86.4 280",GOLD,1.4)]),277,[ln("M60 274 L 122 274",GOLD,1.3,0.9)],1),
}

# ── GIÀY ────────────────────────────────────────────────────────────────────────────────────────────────────────────────
UP="M68 293 C 65 283 69 273 80 270 L 106 269 C 114 271 119 281 119 293 Z"
MID="M64 291.5 C 64 289 66 288 69 288 L 115.5 288 C 118 288 119.6 289.4 119.6 291.6 L 119.6 295 C 119.6 298.6 117 300.4 113 300.4 L 71 300.4 C 67 300.4 64 298.4 64 295 Z"
TOE="M75 290 C 76 281 83 277.5 93 277.5 C 103 277.5 110 281 111 290 Z"
def shoe(up,ue,toe,mid,extra=(),out=None,lace=None):
    n=[P(UP,fill=up,stroke=ue,stroke_width=1.5),P(TOE,fill=toe)]
    if lace: n+=[ln("M85 273.6 L 101 273.6",lace,1.9),ln("M84 277 L 102 277",lace,1.9)]
    n+=[P(MID,fill=mid)]
    if out: n+=[P("M64 296 L 119.6 296 C 119.4 299 117 300.8 113 300.8 L 71 300.8 C 67 300.8 64.2 299 64 296 Z",fill=out)]
    return n+[ln("M66 291 L 118 291","#FFFFFF",1.2,0.35)]+list(extra)
P_SHOES={
 "sneaker":shoe(BONE,BONED,"#DDD3C1",WHITE,[ln("M71 286 L 76 277",INK,2.6),ln("M75.5 287 L 80 279",INK,2.6)],GUM,BONED),
 "lifter":shoe(INK,INKE,INKL,"#CFA06A",[P("M67.5 279 C 80 275 106 275 118 279 L 118.6 285 C 106 281 80 281 66.6 285 Z",fill=CLAY),R(100,277.4,8,6,1.6,fill=STEEL),
      ln("M66 294 L 118 294","#9A6F3F",1.2,0.9)],"#2A2622"),
 "runner":shoe(WHITE,"#CDD3DA","#E8ECF0",CLAYL,[ln("M69 286 L 78 275",NAVY,3.2),ln("M75 287.2 L 82 278",CLAYL,2),ln("M66 295 C 84 291 100 291 118 296","#FFFFFF",1.8,0.75)],NAVYD,NAVY),
 "slide":[P("M74 262 L 114 262 L 118 292 L 70 292 Z",fill=WHITE,stroke="#D3D6D8",stroke_width=1.3)]+[ln(f"M{x} 264 L {x} 280","#C9CDD1",1.1,0.8) for x in range(80,114,6)]+
      [P("M66 290 C 66 280 78 277.5 93 277.5 C 108 277.5 118.6 280 118.6 290 L 118.6 292 L 66 292 Z",fill=INK),P(MID,fill=INKL),ln("M66 291.4 L 118 291.4","#FFFFFF",1.1,0.2),mark(93,283,0.75,BONE)],
 "trail":shoe(FOREST,FORESTD,INK,INKL,[ln("M70 287 L 78 276",CLAYL,2.4)]+[R(x,299,5,3.4,1,fill=INKE) for x in range(67,115,8)],INKE,CLAYL),
 "tet":shoe(CRIM,CRIMD,BONE,BONEL,[ln("M70.5 286 L 76 276.6",GOLD,2.6),ln("M75 287 L 80 279",GOLD,2.6)],GOLDD,GOLD),
}


# ── LƯNG: áo khoác nước chạy bộ, hai bình mềm trước ngực ────────────────────────────────────────────────────────────────
FL=[P("M78 160 C 78 176 74 190 73 206 C 72 222 74 234 77 246 L 96 246 C 98 230 97 210 98 194 C 99 180 100 170 100 160 Z",fill=INK,stroke=INKE,stroke_width=1.3),
    R(78.5,196,15,32,6,fill="#A9CBE0"),R(78.5,210,15,18,6,fill="#7FB2D2"),P("M82 200 L 82 222",stroke="#FFFFFF",stroke_width=2,opacity=0.7,stroke_linecap="round"),
    R(83,188,6,9,2.4,fill=CLAYL),P("M76.5 218 L 96.5 218 L 96.5 240 C 90 243 82 243 77.5 240 Z",fill=INKL),ln("M77 218.4 L 96.4 218.4",CLAYL,2)]
back_item("it_back_hydro",[P("M60 172 C 60 164 70 160 80 160 L 160 160 C 170 160 180 164 180 172 L 182 238 C 182 246 176 250 168 250 L 72 250 C 64 250 58 246 58 238 Z",fill=INKL)],
    [G(both(FL)+[ln("M97 200 L 143 200",INKL,3),R(115,197,10,6,1.8,fill=CLAYL),ln("M97 224 L 143 224",INKL,3),R(115,221,10,6,1.8,fill=CLAYL)],bind="bellyTurn")])  # theo bụng khi quay nghiêng


# ── ĐỒ THEO TRANG (24/12): thêm vào các bảng trên trước khi ghép ──
exec(compile((Path(__file__).parent / "costume.py").read_text(), "costume.py", "exec"), globals())

# ── GHÉP VÀO KOA ───────────────────────────────────────────────────────────────────────────────────────
# Thân: quần rồi áo ngay sau TORSO (đai hạng 5 và quai áo khoác nước nằm trên áo).
at_ = next(i for i, k in enumerate(body["kids"]) if k.get("id") == "TORSO") + 1
body["kids"][at_:at_] = (
    [G(ptorso(below(w_), c, e, det, op), **{"if": f"it_bottom_{k}"}) for k, (w_, c, e, det, _, _, op) in P_BOT.items()]
    + [G(ptorso(reg, c, e, det) + TOP_EXTRA.get(k, []), **{"if": f"it_top_{k}"}) for k, (reg, c, e, det, _, _) in P_TOPS.items()]
    + [G([G(v, bind="bellyTurn")], **{"if": f"it_back_{k}"}) for k, v in NECK.items()])

# Chân đứng (`LEGS`, bàn chân có `bind` nên đồ đi theo từng chân).
for k, (_, c, e, _, cuty, det_l, op) in P_BOT.items():
    legs_g["kids"].append(G([cloth(LEG_D["left"], cut(cuty), c, e, det_l, shade=False, opacity=op),
                             cloth(LEG_D["right"], cut(cuty), c, e, [mnode(x) for x in det_l], shade=False, opacity=op)],
                            **{"if": f"it_bottom_{k}"}))
for k, one in P_SHOES.items():
    legs_g["kids"].append(G([G(one), G([mnode(x) for x in one])], **{"if": f"it_shoes_{k}"}))

# Ngồi: quần phủ đùi theo đúng hình chân ngồi; quần ngắn chừa cẳng chân. Nếp giữa hai chân nằm DƯỚI quần, mỗi quần
# tự vẽ nếp cùng màu (trước là một nét xám sáng chạy ngang quần đen).
SITLEG = sit["kids"][0]["a"]["d"]
crease = next(k for k in sit["kids"] if (k.get("a") or {}).get("d", "").startswith("M74 272"))
sit["kids"].remove(crease); sit["kids"].insert(1, crease)
SHORT_SIT = "M40 236 H200 V287 C 178 285 172 274 146 271 Q120 268 94 271 C 68 274 62 285 40 287 Z"
HEM_SIT = "M196 287 C 178 285 172 274 146 271 Q120 268 94 271 C 68 274 62 285 44 287"
SIT_HEM = {"short": INKL, "squat": CLAYD, "split": BONE, "tet": GOLD} | COSTUME_SIT_HEM
for k, (_, c, e, _, _, _, op) in P_BOT.items():
    short_ = k in SIT_HEM
    more = [ln(HEM_SIT, SIT_HEM[k], 2.2)] if short_ else [ln("M74 272 C 96 288 144 288 166 272", e, 2.6, 0.9)]
    if k == "jogger": more += both([ln("M62 288 C 70 292 78 293 86 293", GRAPHD, 5)])
    if k == "legging": more += both([ln("M62 287 C 70 292 78 293 86 293", INK, 6)])
    sit["kids"].insert(2, G([cloth(SITLEG, SHORT_SIT if short_ else below(200), c, e, more, shade=False, opacity=op)],
                            **{"if": f"it_bottom_{k}"}))
# đế giày nhìn từ dưới lên khi ngồi: (đế, lớp giữa, vân)
SOLES = {"sneaker": (GUM, "#D2A878", BONE), "lifter": ("#2A2622", "#CFA06A", CLAY), "runner": (NAVYD, CLAYL, WHITE),
         "slide": (INK, INKL, GRAPHL), "trail": (INKE, FOREST, CLAYL), "tet": (GOLDD, CRIM, GOLD)} | COSTUME_SOLES
for k, (out_, mid_, tread) in SOLES.items():
    one = [E(92, 284, 17.5, 11, fill=out_), E(92, 283.4, 13.6, 7.8, fill=mid_),
           ln("M84 281.4 C 89 279.6 95 279.6 100 281.4", tread, 1.8, 0.9), ln("M84 286 C 89 287.8 95 287.8 100 286", tread, 1.8, 0.9)]
    sit["kids"].append(G(both(one), **{"if": f"it_shoes_{k}"}))

# Cánh tay. Đứng: tay áo cắt theo đúng cánh tay, trong nhóm hoạt ảnh của tay; băng cổ tay nằm dưới tay áo dài.
def on_curve(p, t):
    q = [(1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3]
    return sum(k * u[0] for k, u in zip(q, p)), sum(k * u[1] for k, u in zip(q, p))
def wrist_wrap(y0, y1, grow=1.1, sag=3.6):
    """Băng cổ tay của tay buông (Kiệt 28/12: bản cũ trùm bàn tay, hai góc nhọn chìa ra ngoài). Nằm trên bàn tay, hai
    mép ngoài đi theo viền cánh tay, hai mép ngang võng về phía bàn tay như một vòng tròn nhìn hơi từ trên xuống."""
    outer = ((68, 171), (51, 188), (40, 208), (37, 228)); inner = ((89, 199), (79, 209), (72, 220), (65, 234))   # hai cạnh của ARM_D
    ts = [i / 400 for i in range(401)]
    def across(y):                                       # đường vuông góc với tay, bắt đầu ở cạnh ngoài tại độ cao y
        a = min((on_curve(outer, t) + (t,) for t in ts), key=lambda u: abs(u[1] - y))
        b = min((on_curve(inner, t) + (t,) for t in ts), key=lambda u: abs(u[1] - a[1] - 0.5 * (u[0] - a[0])))
        return a, b
    push = lambda u, s_: (u[0] + s_ * grow * 0.9, u[1] + s_ * grow * 0.45)
    dot = lambda u: f"{u[0]:.1f} {u[1]:.1f}"
    def band(y):                                         # một vòng ngang: đầu, điểm võng, cuối
        a, b = across(y); a_, b_ = push(a, -1), push(b, 1)
        return a_, ((a_[0] + b_[0]) / 2 - 0.45 * sag * 2, (a_[1] + b_[1]) / 2 + 0.9 * sag * 2), b_, a[2], b[2]
    top, low = band(y0), band(y1); steps = [i / 5 for i in range(1, 5)]
    side = lambda c, t0, t1, s_: " ".join("L " + dot(push(on_curve(c, t0 + (t1 - t0) * k), s_)) for k in steps)
    d_ = (f"M{dot(top[0])} Q {dot(top[1])} {dot(top[2])} {side(inner, top[4], low[4], 1)} L {dot(low[2])} "
          f"Q {dot(low[1])} {dot(low[0])} {side(outer, low[3], top[3], -1)} Z")
    ring = lambda y: (lambda r: f"M{dot(r[0])} Q {dot(r[1])} {dot(r[2])}")(band(y))
    def at(y, k):
        a, m, b = band(y)[:3]; return tuple((1 - k) ** 2 * a[i] + 2 * k * (1 - k) * m[i] + k * k * b[i] for i in (0, 1))
    return d_, [ln(ring(y0 + (y1 - y0) * k), CLAYD, 1.4, 0.8) for k in (0.27, 0.5, 0.73)], [ln(f"M{dot(at(y0 + 2.6, 0.24))} L {dot(at(y1 - 2.6, 0.24))}", BONE, 2.6)]
WRAP_D, WRAP_RINGS, WRAP_TAB = wrist_wrap(204, 219)
def wrap_hang(side):
    d_ = WRAP_D if side == "left" else mir(WRAP_D); id_ = f"wrap_{side}"
    return G([{"t": "clipPath", "id": id_, "kids": [P(d_)]},
              G([R(-10, -10, 260, 340, 0, fill=CLAY)] + flat(WRAP_RINGS + WRAP_TAB, side), a={"clip-path": f"url(#{id_})"}),
              P(d_, fill="none", stroke=CLAYD, stroke_width=1.8, stroke_linejoin="round")], **{"if": "it_hand_wrap"})
def flat(ns, side): return list(ns) if side == "left" else [mnode(x) for x in ns]
def arm_cloth(shape, side, reg, c, e, det): return cloth(shape, reg if side == "left" else mir(reg), c, e, flat(det, side), shade=False, outline=True)
SLEEVES = [
    (f"it_top_{k}", acut(cy), c, e, det) for k, (_, c, e, _, cy, det) in P_TOPS.items() if cy is not None]
for side in ("left", "right"):
    grp = next(n for n in walk(rig) if (n.get("anim") or {}).get("k") == ("koaArmL" if side == "left" else "koaArmR")
               and any(k.get("id") == f"arm_{side}_upper" for k in n.get("kids", [])))
    grp["kids"] += [wrap_hang(side)] + [G([arm_cloth(ARM_D[side], side, reg, c, e, det)], **{"if": f}) for f, reg, c, e, det in SLEEVES]

# Tập tạ / ngồi: cánh tay là một nét cong 26pt → tay áo là đoạn đầu của CHÍNH đường cong ấy, cắt vuông ở gấu.
def sub(p, a, b):
    """Đoạn [a, b] của đường cong bậc ba `p`."""
    lerp = lambda u, v, t: (u[0] + (v[0] - u[0]) * t, u[1] + (v[1] - u[1]) * t)
    def cut_(q, t):
        x, y_, z = lerp(q[0], q[1], t), lerp(q[1], q[2], t), lerp(q[2], q[3], t)
        m_, n_ = lerp(x, y_, t), lerp(y_, z, t); s_ = lerp(m_, n_, t)
        return (q[0], x, m_, s_), (s_, n_, z, q[3])
    q = cut_(p, b)[0]
    q = cut_(q, a / b)[1] if a else q
    f_ = lambda u: f"{u[0]:.1f} {u[1]:.1f}"
    return f"M{f_(q[0])} C {f_(q[1])} {f_(q[2])} {f_(q[3])}"
def flat_ln(dd, c, w, o=1): return P(dd, stroke=c, stroke_width=w, fill="none", **({} if o == 1 else {"opacity": o}))
LIFT = ((84, 184), (70, 196), (66, 212), (76, 222)); SITARM = ((76, 182), (58, 208), (68, 240), (94, 254))
flipx = lambda p: tuple((240 - x, y_) for x, y_ in p)
def limb_sleeve(p, c, e, t, bands):
    x, y_ = p[0]
    return [flat_ln(sub(p, 0.12, t), e, 33), C(x, y_, 15, fill=c), flat_ln(sub(p, 0, t), c, 30)] + [flat_ln(sub(p, a, b), k, 30.4, o) for a, b, k, o in bands]
def wrap_on(p):
    # chỉ rộng hơn cánh tay (26) một chút, kẻo hai đầu vuông chìa ra ngoài (28/12)
    # tay ngồi dài gấp đôi tay cầm tạ → băng chiếm phần ngắn hơn của đường cong, bề rộng thật như nhau
    a, b = (0.68, 0.86) if p in (SITARM, flipx(SITARM)) else (0.56, 0.86)
    at = lambda t: a + (b - a) * t
    return [flat_ln(sub(p, a, b), CLAYD, 28.8), flat_ln(sub(p, at(0.07), at(0.93)), CLAY, 27)] + [
        flat_ln(sub(p, at(t), at(t + 0.07)), CLAYD, 27, 0.8) for t in (0.27, 0.5, 0.73)]
LIMB = {  # áo: (màu, viền, tới đâu trên cánh tay, dải gấu)
    "tee": (INK, INKE, 0.46, [(0.40, 0.415, "#FFFFFF", 0.2)]),
    "tet": (CRIM, CRIMD, 0.46, [(0.41, 0.44, GOLD, 1)]),
    "hoodie": (BONE, BONED, 0.84, [(0.72, 0.84, "#DED4C2", 1), (0.715, 0.73, "#A89C87", 0.7)]),
    "halfzip": (FOREST, FORESTD, 0.84, [(0.73, 0.84, FORESTD, 1), (0.725, 0.74, FORESTL, 0.8)]),
} | COSTUME_LIMB
def on_limb(draw):
    """(nhóm cha, vị trí chèn trước bàn tay, hình) cho từng cánh tay dạng nét."""
    hand_at = lambda g_, x: next(i for i, k in enumerate(g_["kids"]) if k["t"] == "circle" and k["a"]["cx"] == x)
    return [(la, hand_at(la, 78), draw(LIFT)), (lb, hand_at(lb, 162), draw(flipx(LIFT))),
            (relax, hand_at(relax, 96), draw(SITARM)), (relax, hand_at(relax, 144), draw(flipx(SITARM)))]
for flag, draw in [("it_hand_wrap", wrap_on)] + [
        (f"it_top_{k}", lambda p, v=v: limb_sleeve(p, *v)) for k, v in LIMB.items()]:
    for i in range(4):
        parent, at_, kids_ = on_limb(draw)[i]
        parent["kids"].insert(at_, G(kids_, **{"if": flag}))
