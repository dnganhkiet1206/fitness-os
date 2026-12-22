import json,re,html
LAB=34
HAND='translate(178,236)'
ON_STAND={'legsStand','armsIdle','torsoStand','rkE0','handFree','eyesOpen'}
FACES={'happy':{'mouthSmile','browRaised'},'content':{'mouthSoft','browArc'},'grin':{'eyesArc','browArc','mouthGrin'}}
SKIP={'koaBlink','koaBlink2','koaHeart','koaPop','koaDust','koaSpeedLine'}
def op(o):
    k=o[0]
    return {'t':lambda:f"translate({o[1]},{o[2] if len(o)>2 else 0})",'r':lambda:f"rotate({' '.join(map(str,o[1:]))})",
            's':lambda:f"scale({' '.join(map(str,o[1:]))})"}[k]()
def attrs(a):
    return ''.join(f' {k}="{html.escape(str(v))}"' for k,v in a.items() if k not in('text','class'))
def emit(n,on,uid):
    c=n.get('if')
    if c and c not in on: return ''
    if (n.get('anim') or {}).get('k') in SKIP: return ''
    a=dict(n.get('a') or {})
    for k in list(a):
        if k=='clip-path': a[k]=a[k].replace('url(#','url(#'+uid)
    t=n['t']; tf=' '.join(op(o) for o in n.get('tf',[]) or [])
    if n.get('bind')=='handTf': tf='translate(12,4) '+HAND
    if tf: a['transform']=tf
    kids=''.join(emit(k,on,uid) for k in n.get('kids',[]))
    if t=='clipPath': return f'<clipPath id="{uid}{n["id"]}">{kids}</clipPath>'
    if t=='defs': return f'<defs>{kids}</defs>'
    if t=='text': return f'<text{attrs(a)}>{html.escape(str(a.get("text","")))}</text>'
    if t=='g': return f'<g{attrs(a)}>{kids}</g>'
    return f'<{t}{attrs(a)}/>'
def figure(nodes,worn,face='content',uid='k',extra=()):
    on=set(ON_STAND)|FACES[face]|set(extra)|{f'it_{k}' for k in worn}
    if face=='grin': on.discard('eyesOpen')
    if any(w.startswith('head_') and w not in('head_phones',) for w in worn): on.discard('browRaised'); on.add('browArc') if face=='happy' else None
    return ''.join(emit(n,on,uid) for n in nodes)
def load(path):
    s=open(path).read(); return json.loads(re.search(r'##"(.*)"##',s,re.S).group(1))
def grid(nodes,cells,cols,path,scale=1.6,bg='#1B1A22',vb='14 0 212 312',cw=212,ch=312,lab=True):
    import subprocess
    rows=(len(cells)+cols-1)//cols; W=cols*cw; H=rows*(ch+(LAB if lab else 0)); out=[]
    x0,y0=map(float,vb.split()[:2])
    for i,(l,w,f) in enumerate(cells):
        x=(i%cols)*cw; y=(i//cols)*(ch+(LAB if lab else 0))
        out.append(f'<g transform="translate({x-x0},{y-y0})">{figure(nodes,w,f,uid=f"c{i}_")}</g>')
        if lab and '|' in l:
            a,b=l.split('|'); out.append(f'<text x="{x+cw/2}" y="{y+ch+9}" font-family="Helvetica Neue" font-weight="700" font-size="11.5" fill="#F4EFE5" text-anchor="middle">{html.escape(a)}</text><text x="{x+cw/2}" y="{y+ch+22}" font-family="Helvetica Neue" font-size="7.6" fill="#A9A6B2" text-anchor="middle">{html.escape(b)}</text>')
        elif lab: out.append(f'<text x="{x+cw/2}" y="{y+ch+12}" font-family="Helvetica Neue" font-size="12" fill="#EDE8DF" text-anchor="middle">{html.escape(l)}</text>')
    svg=f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W*scale}" height="{H*scale}"><rect width="{W}" height="{H}" fill="{bg}"/>{"".join(out)}</svg>'
    open(path+'.svg','w').write(svg)
    subprocess.run(['resvg',path+'.svg',path+'.png'],check=True)
