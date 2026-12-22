"""Premium wardrobe mock for Koa (21/12/2026): not in the app until Kiet approves it.

Mock tủ đồ fitness cao cấp của Koa. Ghép `premium.py` vào một BẢN SAO của tools/koa-wardrobe/build.py rồi dựng ảnh
bằng `resvg` (brew install resvg); không đụng cảnh thật của app. Chạy ngay trong thư mục này (build_new.py, new.swift.txt, *.svg là tệp sinh ra, đừng commit):

    python3 make.py && python3 build_new.py && python3 sheet.py
"""
from pathlib import Path
R=str(Path(__file__).resolve().parents[4])
s=open(R+'/tools/koa-wardrobe/build.py').read()
def sub(a,b):
    global s
    assert s.count(a)==1,(s.count(a),a); s=s.replace(a,b)
sub('ROOT = Path(__file__).resolve().parents[2]',f'ROOT = Path("{R}")')
sub('DST = ROOT / "Packages/ASCNDKit/Sources/ASCNDCore/Koa/KoaWardrobeData.swift"','DST = Path("new.swift.txt")')
sub('# hông quần → áo → (đai) sau TORSO;','exec(compile(open("premium.py").read(),"premium.py","exec"))\n# hông quần → áo → (đai) sau TORSO;')
sub('fit_tops = [G(torso_cloth(reg, c, e, det), **{"if": f"it_top_{k}"}) for k, (reg, c, e, det, _, _) in TOPS.items()]',
 'fit_tops = [G((ptorso if k.startswith("p_") else torso_cloth)(reg, c, e, det) + TOP_EXTRA.get(k, []), **{"if": f"it_top_{k}"}) for k, (reg, c, e, det, _, _) in TOPS.items()]')
sub('fit_bottoms = [G(torso_cloth(below(waist), c, e, det, op)','fit_bottoms = [G((ptorso if k.startswith("p_") else torso_cloth)(below(waist), c, e, det, op)')
sub('cloth(ARM_D[side], cut(cuty), c, e, det, shade=False, outline=True)','cloth(ARM_D[side], armcut(side, cuty) if k.startswith("p_") else cut(cuty), c, e, det, shade=False, outline=True)')
sub('    legs_g[\'kids\'].append(G([cloth(LEG_D[\'left\'], below(fromy, 0), c, e, det_l, shade=False),','    if k.startswith("p_"): continue\n    legs_g[\'kids\'].append(G([cloth(LEG_D[\'left\'], below(fromy, 0), c, e, det_l, shade=False),')
sub('for side in (\'left\', \'right\'):\n    grp = next(n for n in walk(nodes[3]) if (n.get(\'anim\') or {}).get(\'k\') == (\'koaArmL\' if side == \'left\' else \'koaArmR\')\n               and any(k.get(\'id\') == f\'arm_{side}_upper\' for k in n.get(\'kids\', [])))\n    sleeves_ = []',
 'for k_, one in P_SHOES.items():\n    legs_g["kids"].append(G([G(one), G([mnode(n) for n in one])], **{"if": f"it_shoes_{k_}"}))\nfor side in (\'left\', \'right\'):\n    grp = next(n for n in walk(nodes[3]) if (n.get(\'anim\') or {}).get(\'k\') == (\'koaArmL\' if side == \'left\' else \'koaArmR\')\n               and any(k.get(\'id\') == f\'arm_{side}_upper\' for k in n.get(\'kids\', [])))\n    grp["kids"].append(G([cloth(ARM_D[side], WRAPD if side == "left" else mir(WRAPD), CLAY, CLAYD, WRAPL if side == "left" else [mnode(n) for n in WRAPL], shade=False, outline=True)], **{"if": "it_hand_p_wrap"}))\n    sleeves_ = []')
sub('det = det_a if side == \'left\' else [mirror_node(d_) for d_ in det_a]','det = det_a if side == \'left\' else [(mnode if k.startswith("p_") else mirror_node)(d_) for d_ in det_a]')
s=s.replace("{**d_, 'a': {**d_['a'], 'd': mx(d_['a']['d'])}} if d_.get('t') == 'path' else\n","mnode(d_) if k.startswith('p_') else {**d_, 'a': {**d_['a'], 'd': mx(d_['a']['d'])}} if d_.get('t') == 'path' else\n")
open('build_new.py','w').write(s)
