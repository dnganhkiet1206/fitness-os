# Chụp ảnh tĩnh nền trong cho màn Tập luyện từ cảnh gốc Motion Kit (dữ liệu của ASCND). Không sửa tệp .blend.
# blender -b <bài>_master.blend -P still.py -- <thư mục ra> <shots.json>
import bpy,sys,math
from mathutils import Vector
a=sys.argv[sys.argv.index('--')+1:]; out=a[0]
s=bpy.context.scene
for o in list(s.objects):
  if o.type=='LIGHT' or o.name=='EVS_Floor': o.hide_render=True
def mat(n,c,r,m=0,spec=.5):
  M=bpy.data.materials.get(n)
  if not M: return
  M.use_nodes=True; nt=M.node_tree; nt.nodes.clear()
  b=nt.nodes.new('ShaderNodeBsdfPrincipled'); u=nt.nodes.new('ShaderNodeOutputMaterial'); nt.links.new(b.outputs[0],u.inputs[0])
  b.inputs['Base Color'].default_value=(*c,1); b.inputs['Roughness'].default_value=r; b.inputs['Metallic'].default_value=m

# Màu da mô hình: than chì mặc định; `skin` trong shots.json để thử màu khác.
import json
SKIN=(*json.load(open(a[1])).get('skin',(.1,.1,.11)),1)
def body():
  M=bpy.data.materials['EVS_Body']; nt=M.node_tree; im={n.name:n.image for n in nt.nodes if n.type=='TEX_IMAGE'}; nt.nodes.clear(); N=nt.nodes.new; L=nt.links.new
  b=N('ShaderNodeBsdfPrincipled'); L(b.outputs[0],N('ShaderNodeOutputMaterial').inputs[0])
  b.inputs['Base Color'].default_value=SKIN; b.inputs['Roughness'].default_value=.4
  t=N('ShaderNodeTexImage'); t.image=im['EVS Muscle Sculpt Normal']; t.image.colorspace_settings.name='Non-Color'; nm=N('ShaderNodeNormalMap'); nm.inputs[0].default_value=1.6; L(t.outputs[0],nm.inputs[1]); L(nm.outputs[0],b.inputs['Normal'])
  h=N('ShaderNodeTexImage'); h.image=im['EVS Highlight Map']; h.image.colorspace_settings.name='Non-Color'; sp=N('ShaderNodeSeparateColor'); L(h.outputs[0],sp.inputs[0])
  g=N('ShaderNodeMath'); g.operation='MULTIPLY_ADD'; L(sp.outputs[1],g.inputs[0]); g.inputs[1].default_value=.3; L(sp.outputs[0],g.inputs[2])
  f=N('ShaderNodeLayerWeight'); f.inputs[0].default_value=.35; inv=N('ShaderNodeMath'); inv.operation='MULTIPLY_ADD'; L(f.outputs[1],inv.inputs[0]); inv.inputs[1].default_value=-1.15; inv.inputs[2].default_value=1
  L(nm.outputs[0],f.inputs[1])
  e=N('ShaderNodeMath'); e.operation='MULTIPLY'; L(g.outputs[0],e.inputs[0]); L(inv.outputs[0],e.inputs[1])
  v=N('ShaderNodeMath'); v.operation='MULTIPLY'; L(e.outputs[0],v.inputs[0]); v.name='effort'; v.use_clamp=False; v.inputs[1].default_value=0
  mx=N('ShaderNodeMix'); mx.data_type='RGBA'; mx.inputs[6].default_value=SKIN; mx.inputs[7].default_value=(.85,.1,.008,1); k_=N('ShaderNodeMath'); k_.operation='MULTIPLY'; k_.use_clamp=True; k_.inputs[1].default_value=1.7; L(g.outputs[0],k_.inputs[0]); L(k_.outputs[0],mx.inputs[0]); L(mx.outputs[2],b.inputs['Base Color'])
  b.inputs['Emission Color'].default_value=(1,.13,.012,1); L(v.outputs[0],b.inputs['Emission Strength']); return v
effort=body()
mat('EVS_Apparel',(.012,.012,.014),.8)
mat('EVS_Metal',(.6,.6,.62),.22,1); mat('EVS_Knurl',(.35,.35,.37),.4,1); mat('EVS_Plate',(.02,.02,.022),.45); mat('EVS_PlateAccent',(.95,.2,.02),.4)
mat('EVS_Pad',(.02,.02,.022),.5); mat('EVS_Frame',(.03,.03,.033),.35,.6)
def area(n,loc,tgt,sx,sy,e,c):
  l=bpy.data.lights.new(n,'AREA'); l.shape='RECTANGLE'; l.size=sx; l.size_y=sy; l.energy=e; l.color=c
  o=bpy.data.objects.new(n,l); s.collection.objects.link(o); o.location=loc
  o.rotation_euler=(Vector(tgt)-Vector(loc)).to_track_quat('-Z','Y').to_euler(); return o
w=s.world or bpy.data.worlds.new('w'); s.world=w; w.use_nodes=True
for n in w.node_tree.nodes:
  if n.type=='BACKGROUND': n.inputs[0].default_value=(0,0,0,1); n.inputs[1].default_value=0
s.render.engine='BLENDER_EEVEE'; s.eevee.taa_render_samples=32; s.render.film_transparent=False
s.view_settings.view_transform='AgX'; 
try: s.view_settings.look='AgX - Medium High Contrast'
except Exception as e: print(e)


import json
s.render.film_transparent=True; s.render.image_settings.file_format='PNG'; s.render.image_settings.color_mode='RGBA'
C=json.load(open(a[1])); V=Vector
cam=bpy.data.objects.new('C',bpy.data.cameras.new('C')); s.collection.objects.link(cam); s.camera=cam
s.render.resolution_x=C['w']; s.render.resolution_y=C['h']; s.eevee.taa_render_samples=C.get('taa',32)
if C.get('cut'):
  import bmesh
  o=bpy.data.objects['Bench_Frame']; bm=bmesh.new(); bm.from_mesh(o.data)
  bmesh.ops.delete(bm,geom=[v for v in bm.verts if abs(v.co.x)>.35],context='VERTS'); bm.to_mesh(o.data); bm.free()
F0,F1=s.frame_start,s.frame_end
def points(skip='~'):
  dg=bpy.context.evaluated_depsgraph_get(); P=[]
  for o in s.objects:
    if o.type!='MESH' or o.hide_render or skip in o.name: continue
    e=o.evaluated_get(dg); m=e.to_mesh(); W=e.matrix_world; vs=m.vertices; st=max(1,len(vs)//600)
    P+=[W@vs[i].co for i in range(0,len(vs),st)]; e.to_mesh_clear()
  return P
import os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); import logo
if not C.get('hide'): logo.brand(os.path.join(os.path.dirname(os.path.abspath(__file__)),'../../../apps/ios/ASCND/Resources/Assets.xcassets/BrandMark.imageset/brand-mark-light.png'))
for o in s.objects:
  if C.get('hide') and any(o.name.startswith(h) for h in C['hide']): o.hide_render=True
if C.get('primary') is not None:
  # Người tạo dáng (bài chưa có hình 3D riêng): tô nhóm cơ theo tên thay cho bản đồ của bài gốc.
  root=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..'); sys.path.insert(0,root)
  from pathlib import Path; from evs import muscles as MU
  MAPS={}
  def light_up(names):
    k='-'.join(names)
    if k not in MAPS:
      f=Path(bpy.app.tempdir)/('hl%d.png'%len(MAPS)); MU.write_highlight_map(Path(root)/'characters/master_character_003/muscle_atlas',f,names,[],[],size=2048,fibers=True); MAPS[k]=bpy.data.images.load(str(f)); MAPS[k].colorspace_settings.name='Non-Color'
    for n in bpy.data.materials['EVS_Body'].node_tree.nodes:
      if n.type=='TEX_IMAGE' and ('HighlightMap' in n.image.name or n.image.name.startswith('hl')): n.image=MAPS[k]
if C.get('primary') is not None:
  # Quần che cơ mông: nhóm mông thì vải sáng lên đúng chỗ ấy (phía sau, giữa hông và đùi).
  sm=bpy.data.materials['EVS_Apparel'].node_tree; N=sm.nodes.new; L=sm.links.new; pr=[n for n in sm.nodes if n.type=='BSDF_PRINCIPLED'][0]
  def rng(src,a,b):
    m=N('ShaderNodeMapRange'); m.interpolation_type='SMOOTHSTEP'; m.inputs[1].default_value=a; m.inputs[2].default_value=b; L(src,m.inputs[0]); return m.outputs[0]
  def mul(a,b):
    m=N('ShaderNodeMath'); m.operation='MULTIPLY'; L(a,m.inputs[0]); L(b,m.inputs[1]) if b else None; return m
  gp=N('ShaderNodeSeparateXYZ'); L(N('ShaderNodeNewGeometry').outputs['Position'],gp.inputs[0])
  ax=N('ShaderNodeMath'); ax.operation='ABSOLUTE'; L(gp.outputs[0],ax.inputs[0])
  k=mul(mul(rng(gp.outputs[1],.04,.09),rng(gp.outputs[2],.80,.86)).outputs[0],mul(rng(gp.outputs[2],1.04,.98),rng(ax.outputs[0],.004,.03)).outputs[0])
  SG=mul(k.outputs[0],None); sx_=N('ShaderNodeMix'); sx_.data_type='RGBA'; sx_.inputs[6].default_value=(.012,.012,.014,1); sx_.inputs[7].default_value=(.85,.1,.008,1); L(SG.outputs[0],sx_.inputs[0]); L(sx_.outputs[2],pr.inputs['Base Color'])
  pr.inputs['Emission Color'].default_value=(1,.13,.012,1); se=N('ShaderNodeMath'); se.operation='MULTIPLY'; se.inputs[1].default_value=.35; L(SG.outputs[0],se.inputs[0]); L(se.outputs[0],pr.inputs['Emission Strength'])
  # Đùi trước vẽ riêng: bản đồ cơ để hở khe và cắt ngang trên gối. Ba bó (thẳng, ngoài, trong) liền nhau, rãnh mờ
  # ở giữa, bó trong xuống thấp thành giọt nước, sợi cơ chạy chéo.
  import numpy as np
  body=bpy.data.objects['MasterBody']; rig=bpy.data.objects['MasterRig']; me=body.data; co=np.empty(len(me.vertices)*3,np.float32); me.vertices.foreach_get('co',co); co=co.reshape(-1,3)
  W2=rig.matrix_world.inverted()@body.matrix_world; co=co@np.array(W2.to_3x3()).T+np.array(W2.translation)
  dow=np.full(len(co),2,np.float32); ang=np.full(len(co),180,np.float32)
  for side in ('l','r'):
    h=np.array(rig.data.bones['thigh_'+side].head_local); kn=np.array(rig.data.bones['calf_'+side].head_local); ax_=kn-h; Lg=np.linalg.norm(ax_); ax_/=Lg
    r=co-h; t=r@ax_/Lg; r=r-(r@ax_)[:,None]*ax_; fr=np.array([0,-1.,0]); fr-=fr@ax_*ax_; fr/=np.linalg.norm(fr); inn=np.cross(ax_,fr); inn*=-np.sign(inn[0]*h[0]) or 1
    a=np.degrees(np.arctan2(r@inn,r@fr))-14; near=(np.sign(co[:,0])==np.sign(h[0]))&(t>0)&(t<1.15)&(np.linalg.norm(r,axis=1)<.16)
    dow=np.where(near,t,dow); ang=np.where(near,a,ang)
  # bụng: |x| và quãng cong quanh thân tính từ giữa bụng (s); ngoài thân thì đẩy ra xa
  trunk=(co[:,2]>.95)&(co[:,2]<1.36)&(np.abs(co[:,0])<.19); arc=np.where(trunk,.13*np.arctan2(np.abs(co[:,0]),np.maximum(-co[:,1]+.02,-.05)),9)
  for nm,v in (('thigh_t',dow),('thigh_a',ang),('ab_x',np.where(trunk,np.abs(co[:,0]),9)),('ab_s',arc),('ab_z',co[:,2])):
    at=me.attributes.get(nm) or me.attributes.new(nm,'FLOAT','POINT'); at.data.foreach_set('value',v.astype(np.float32))
  bm=bpy.data.materials['EVS_Body'].node_tree; BN=bm.nodes.new; BL=bm.links.new
  tex=[n for n in bm.nodes if n.type=='TEX_IMAGE' and 'HighlightMap' in n.image.name][0]; outs=[l.to_socket for l in tex.outputs[0].links]
  def attr(n): x=BN('ShaderNodeAttribute'); x.attribute_name=n; return x.outputs['Fac']
  def op(o,*v):
    m=BN('ShaderNodeMath'); m.operation=o
    for i,x in enumerate(v):
      if isinstance(x,(int,float)): m.inputs[i].default_value=x
      else: BL(x,m.inputs[i])
    return m.outputs[0]
  def ss(a,b,x):
    m=BN('ShaderNodeMapRange'); m.interpolation_type='SMOOTHSTEP'; m.inputs[1].default_value=a; m.inputs[2].default_value=b; BL(x,m.inputs[0]); return m.outputs[0]
  t,a=attr('thigh_t'),attr('thigh_a'); fc=BN('ShaderNodeFloatCurve'); cu=fc.mapping.curves[0]
  LOW=[(-110,.66),(-75,.82),(-45,.885),(-12,.85),(12,.85),(30,.93),(50,.965),(80,.90),(110,.72)]
  for x,y in LOW[1:-1]: cu.points.new((x+110)/220,y)
  cu.points[0].location=(0,LOW[0][1]); cu.points[-1].location=(1,LOW[-1][1]); fc.mapping.update(); BL(op('DIVIDE',op('ADD',a,110),220),fc.inputs[1]); low=fc.outputs[0]
  edge=op('MULTIPLY',ss(.012,-.012,op('SUBTRACT',t,low)),op('MULTIPLY',ss(98,88,a),ss(-108,-96,a)))
  # rãnh hai bên cơ thẳng đùi: khép dần về phía gối
  g=op('ADD',14,op('MULTIPLY',op('SUBTRACT',1,t),26)); off=op('SUBTRACT',op('ABSOLUTE',a),g); groove=op('MULTIPLY',ss(4.5,.8,op('ABSOLUTE',off)),ss(.25,.45,t))
  rf=op('ADD',op('MULTIPLY',op('ABSOLUTE',a),.30),op('MULTIPLY',t,5)); vm=op('ADD',op('MULTIPLY',t,30),op('MULTIPLY',op('ABSOLUTE',a),.12)); out_=ss(-.4,.4,off)
  pha=op('ADD',op('MULTIPLY',rf,op('SUBTRACT',1,out_)),op('MULTIPLY',vm,out_))
  wave=op('POWER',op('ADD',op('MULTIPLY',op('SINE',op('MULTIPLY',pha,6.2832)),.5),.5),2.0)
  val=op('MULTIPLY',edge,op('MULTIPLY',op('SUBTRACT',.96,op('MULTIPLY',wave,.24)),op('SUBTRACT',1,op('MULTIPLY',groove,.6))))
  # Bụng vẽ riêng: sáu múi bo góc khớp với khối cơ có sẵn trên người (rãnh ngang ở 1.193 và 1.128 m), cơ liên sườn hai bên
  # chạy chéo, mép trên bám theo bờ sườn.
  mul=lambda *v: v[0] if len(v)==1 else op('MULTIPLY',v[0],mul(*v[1:]))
  mn=lambda a,b: op('MINIMUM',a,b); ab=lambda x: op('ABSOLUTE',x); sub=lambda a,b: op('SUBTRACT',a,b); add=lambda a,b: op('ADD',a,b)
  x,sa,z=attr('ab_x'),attr('ab_s'),attr('ab_z')
  w=add(.050,op('MULTIPLY',ss(1.05,1.20,z),.019)); gx=mn(sub(x,.0024),sub(w,x))
  bow=op('MULTIPLY',ss(.0,.06,x),.006)                       # rãnh ngang hơi cong lên phía ngoài
  zb=sub(z,bow); gz=mn(sub(mn(ab(sub(zb,1.193)),ab(sub(zb,1.128))),.0018),sub(1.252,zb)); r=.013
  rd=lambda g: op('POWER',op('MAXIMUM',sub(r,g),0),2.0)
  d=sub(r,op('SQRT',add(rd(gx),rd(gz))))
  hair=lambda ph,k: sub(1,op('MULTIPLY',op('POWER',add(op('MULTIPLY',op('SINE',op('MULTIPLY',ph,6.2832)),.5),.5),2.0),k))
  pack=mul(ss(.0,.0045,d),add(.80,op('MULTIPLY',ss(.002,.013,d),.18)),hair(op('DIVIDE',x,.0042),.13))
  diag=sub(z,op('MULTIPLY',sa,.75)); fing=op('DIVIDE',add(diag,.004),.034); saw=op('FRACT',fing); seam=ss(.0,.13,mn(saw,sub(1,saw)))
  rib=add(1.236,op('MULTIPLY',ss(.07,.17,sa),.040)); tooth=op('MULTIPLY',op('POWER',ab(sub(op('FRACT',op('DIVIDE',sa,.036)),.5)),1.5),.035)
  side=mul(ss(.0,.006,sub(x,add(w,.0032))),ss(.0,.006,sub(sub(rib,tooth),z)),ss(.235,.205,sa),hair(op('DIVIDE',diag,.0058),.20),add(.70,op('MULTIPLY',seam,.30)),.80)
  AB=BN('ShaderNodeMix'); BL(val,AB.inputs[2]); BL(add(pack,side),AB.inputs[3]); AB.inputs[0].default_value=0; val=AB.outputs[0]; AB=AB.inputs[0]
  cc=BN('ShaderNodeCombineColor'); BL(val,cc.inputs[0]); mx=BN('ShaderNodeMix'); mx.data_type='RGBA'; BL(tex.outputs[0],mx.inputs[6]); BL(cc.outputs[0],mx.inputs[7]); TH=mx.inputs[0]; TH.default_value=0
  for o in outs: BL(mx.outputs[2],o)
REST={}
def strike(pose):
  # Dáng đứng không tập động tác nào: đặt tay / khuỷu / chân (toạ độ thế giới, bên trái; bên phải đối xứng), xoay thêm vài khớp (độ).
  if not pose: return
  from mathutils import Euler,Matrix
  r=bpy.data.objects['MasterRig']; r.animation_data.action=None
  for n in ('l','r'):
    # tay thôi bám theo tạ; bàn tay nối thẳng cẳng tay
    for b in (r.pose.bones['ctl_hand_'+n],r.pose.bones['ctl_elbow_'+n]):
      for c in list(b.constraints): b.constraints.remove(c)
    h=r.pose.bones['hand_'+n]
    for c in list(h.constraints): h.constraints.remove(c)
  # mỗi dáng bắt đầu lại từ tư thế gốc: góc xoay thêm của dáng trước không cộng dồn
  for n,m in REST.items(): r.pose.bones[n].matrix_basis=m
  for b in r.pose.bones: REST.setdefault(b.name,b.matrix_basis.copy())
  bpy.context.view_layer.update()
  sx=1 if (r.matrix_world@r.pose.bones['ctl_hand_l'].head).x>0 else -1
  for k,v in pose.items():
    if k in ('hand','elbow','foot','knee'):
      for side,m in (('l',sx),('r',-sx)):
        b=r.pose.bones['ctl_%s_%s'%(k,side)]; M=(r.matrix_world@b.matrix).copy(); w=v.get(side,v['at']) if isinstance(v,dict) else v
        M.translation=Vector((w[0]*m,w[1],w[2])); b.matrix=r.matrix_world.inverted()@M; bpy.context.view_layer.update()
    else:
      b=r.pose.bones[k]; b.matrix_basis=b.matrix_basis@Euler([math.radians(x) for x in v]).to_matrix().to_4x4()
      bpy.context.view_layer.update()
RIG={'dark':[(1.3,1.9,.7,.35,2.4,170,(1,.93,.86)),(1.2,-1.9,.6,.35,2.4,140,(.8,.89,1)),(.3,0,2.2,1.4,.5,45,(1,.96,.92)),(-1.6,-1.6,1.2,1.2,1.2,26,(1,1,1))],
     'light':[(1.2,1.9,.9,.5,2.4,120,(1,.95,.9)),(1.1,-1.9,.8,.5,2.4,105,(.9,.95,1)),(.1,0,2.3,2.4,1.6,95,(1,1,1)),(-1.9,-1.3,1.2,2,2,60,(1,.98,.95)),(-1.9,1.3,.6,2,2,30,(.95,.97,1))]}
for q in C['shots']:
  f=F0+(F1-F0)*q['t']; s.frame_set(int(f)); strike(C.get('poses',{}).get(q.get('pose'))); bpy.context.view_layer.update(); P=points(q.get('skip','~'))
  A=math.radians(q['az']); el=math.radians(q.get('el',6)); P=[p for p in P if p.z>=q.get('zmin',-1)]; u=V((math.cos(A)*math.cos(el),math.sin(A)*math.cos(el),math.sin(el)))
  lo=V([min(p[i] for p in P) for i in range(3)]); hi=V([max(p[i] for p in P) for i in range(3)]); T=(lo+hi)/2
  cam.data.lens=q.get('lens',75); cam.rotation_euler=(-u).to_track_quat('-Z','Y').to_euler(); cam.location=T+u*6; bpy.context.view_layer.update()
  M=cam.matrix_world.to_3x3(); X,Y=M.col[0],M.col[1]; asp=C['h']/C['w']; tx=18/cam.data.lens; ty=tx*asp
  if asp>1: ty=18/cam.data.lens; tx=ty/asp
  d=3
  for _ in range(6):
    c=T+u*d; xs=[]; ys=[]
    for p in P:
      r=p-c; z=-r.dot(u); xs.append(r.dot(X)/z/tx); ys.append(r.dot(Y)/z/ty)
    k=max((max(xs)-min(xs))/2,(max(ys)-min(ys))/2)/.95
    T+=X*((max(xs)+min(xs))/2*tx*d)+Y*((max(ys)+min(ys))/2*ty*d); d*=k
  if C.get('primary') is not None:
    light_up(q['primary']); TH.default_value=1 if q.get('thigh') or q.get('abs') else 0; AB.default_value=1 if q.get('abs') else 0; SG.inputs[1].default_value=1 if q.get('glutes') else 0
  z=q.get('zoom',1); d/=z; cam.location=T+u*d+Y*q.get('dy',0)+X*q.get('dx',0)
  bpy.context.view_layer.update(); (None if C.get('hide') else logo.upright(cam))
  D=(-u).copy(); D.z=0; D.normalize(); side=V((D.y,-D.x,0)); B=V((T.x,T.y,(lo.z+hi.z)/2+.1)); effort.inputs[1].default_value=q.get('ef',.35 if q.get('m')=='light' else 1.3)
  rig=[area('L%d'%i,tuple(B+D*r[0]+side*r[1]+V((0,0,r[2]))),B,r[3],r[4],r[5],r[6]) for i,r in enumerate(RIG[q.get('m','dark')])]
  if q.get('plate'):
    # Đèn riêng cho mặt đĩa tạ và logo ở nền tối (light linking), không chạm vào người tập.
    pc=bpy.data.collections.get('PlateOnly') or bpy.data.collections.new('PlateOnly')
    for o in s.objects:
      if (o.name.startswith('Barbell_Plate') or (o.parent and o.parent.name.startswith('Barbell_Plate'))) and o.name not in pc.objects: pc.objects.link(o)
    pl=area('LP',tuple(T-D*2.2+V((0,0,1.0))),T,2.2,2.2,q['plate'],(1,.97,.93)); pl.light_linking.receiver_collection=pc; rig.append(pl)
  s.render.filepath=out+'/'+q['n']+'.png'; bpy.ops.render.render(write_still=True)
  for r in rig: bpy.data.objects.remove(r)
print('RANGE',F0,F1,[ (o.name) for o in s.objects if o.type=='MESH' and not o.hide_render][:12])
