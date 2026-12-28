# Đúc logo nổi lên dụng cụ 3D: đường viền lấy từ BrandMark của app, dựng thành khối thép dày khoảng 2 mm.
import bpy, numpy as np
from mathutils import Vector, Matrix
def contours(path):
  im=bpy.data.images.load(path); w,h=im.size; al=np.array(im.pixels[:],dtype=np.float32).reshape(h,w,4)[:,:,3]; al=np.pad(al,1)
  seg={}
  def ip(p,q):
    va,vb=al[p[1],p[0]],al[q[1],q[0]]; t=(.5-va)/(vb-va); return (p[0]+(q[0]-p[0])*t,p[1]+(q[1]-p[1])*t)
  for y in range(al.shape[0]-1):
    for x in range(al.shape[1]-1):
      c=[(x,y),(x+1,y),(x+1,y+1),(x,y+1)]; b=[al[p[1],p[0]]>.5 for p in c]
      if all(b) or not any(b): continue
      cut=[(i,b[i]) for i in range(4) if b[i]!=b[(i+1)%4]]
      key=lambda i:(min(c[i],c[(i+1)%4]),max(c[i],c[(i+1)%4]))
      for i,o in zip([i for i,v in cut if v],[i for i,v in cut if not v]): seg[key(i)]=(key(o),ip(c[i],c[(i+1)%4]))
  L=[]
  while seg:
    k,(n,p)=seg.popitem(); r=[p]
    while n in seg: n,p=seg.pop(n); r.append(p)
    if len(r)>8: L.append(r)
  X=[p[0] for r in L for p in r]; Y=[p[1] for r in L for p in r]; cx,cy=(min(X)+max(X))/2,(min(Y)+max(Y))/2; k=1/(max(X)-min(X))
  def sm(r):
    q=np.array(r)
    for _ in range(2): q=(np.roll(q,1,0)+2*q+np.roll(q,-1,0))/4
    return q
  return [[((x-cx)*k,(y-cy)*k) for x,y in sm(r)] for r in L]
def steel(c,r):
  M=bpy.data.materials.new('LogoSteel'); M.use_nodes=True; b=[n for n in M.node_tree.nodes if n.type=='BSDF_PRINCIPLED'][0]
  b.inputs['Base Color'].default_value=(*c,1); b.inputs['Metallic'].default_value=.55; b.inputs['Roughness'].default_value=r; return M
def cast(LG,o,pt,n,up,size,mat_,thick=.003):
  c=bpy.data.curves.new('Logo','CURVE'); c.dimensions='2D'; c.fill_mode='BOTH'; c.extrude=thick/size; c.bevel_depth=.006; c.bevel_resolution=2
  for r in LG:
    sp=c.splines.new('POLY'); sp.points.add(len(r)-1); sp.use_cyclic_u=True
    for p,(x,y) in zip(sp.points,r): p.co=(x,y,0,1)
  c.materials.append(mat_); g=bpy.data.objects.new('Logo',c); bpy.context.scene.collection.objects.link(g); g.parent=o
  n=Vector(n).normalized(); up=(Vector(up)-n*Vector(up).dot(n)).normalized(); rt=up.cross(n)
  m=Matrix((rt,up,n)).transposed().to_4x4(); m.translation=Vector(pt); g.matrix_local=m@Matrix.Scale(size,4); return g
def hit(o,p,n):
  ok,loc,nn,_=o.ray_cast(Vector(p)+Vector(n)*.5,-Vector(n)); return (loc,nn) if ok else (None,None)
def brand(path):
  LG=contours(path); ST=steel((.78,.78,.8),.34); bpy.context.view_layer.update(); print('LOGO rings',[len(r) for r in LG])
  for o in list(bpy.context.scene.objects):
    if o.type!='MESH' or o.hide_render: continue
    if o.name.startswith('Barbell_Plate'):
      # Một logo, ở nửa trên, chỉ trên mặt NGOÀI của đĩa (Kiệt 27/12: "logo in 1 cái thôi", "chỉ có ở mặt ngoài bánh tạ").
      P=[q for q in bpy.context.scene.objects if q.type=='MESH' and q.name.startswith('Barbell_Plate')]
      mid=lambda q:q.matrix_world@(sum((Vector(v) for v in q.bound_box),Vector())/8)
      out=mid(o)-sum((mid(q) for q in P),Vector())/len(P); ax=o.matrix_world.to_3x3().col[0]
      for x in ((1,) if ax.dot(out)>0 else (-1,)):
        # Khoảng trống giữa trụ (bán kính 0,102) và vòng cam (0,177): logo nằm gọn, không bị trụ che.
        l,n=hit(o,(0,0,.1395),(x,0,0))
        if l: cast(LG,o,l,(x,0,0),(0,0,1),.082,ST); print('PLATE',x,l,n)
    if o.name.startswith('Dumbbell'):
      for x in (1,-1):
        l,n=hit(o,(0,0,0),(x,0,0)); print('DB',l,n)
        if l: cast(LG,o,l,(x,0,0),(0,0,1),.07,ST)['spin']=True
    if o.name=='Bench_Pad' and o.dimensions.z>.5:
      l,n=hit(o,(0,0,1.03),(0,1,0)); print('PAD',l,n)
      if l: cast(LG,o,l,n,(0,0,1),.12,ST)
def upright(cam):
  # Đầu tạ lục giác: xoay logo từng nấc 60° cho đứng nhất với máy quay (tạ thật cầm kiểu nào cũng được).
  import math
  U=cam.matrix_world.to_3x3().col[1]
  for g in bpy.context.scene.objects:
    if g.get('spin'):
      m0=g.matrix_local.copy(); best=max(range(6),key=lambda k:((g.parent.matrix_world@(m0@Matrix.Rotation(math.radians(60*k),4,'Z'))).to_3x3().col[1].normalized()).dot(U))
      g.matrix_local=m0@Matrix.Rotation(math.radians(60*best),4,'Z')
