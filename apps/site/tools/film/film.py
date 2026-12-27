# Quay cảnh tập cho trang chủ từ cảnh gốc của Motion Kit (dữ liệu của ASCND). Chạy bằng render-film.sh.
# Tham số: thư mục ra, tệp cấu hình (khổ, số khung, mốc máy quay). Không sửa tệp .blend nào.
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

def body():
  M=bpy.data.materials['EVS_Body']; nt=M.node_tree; im={n.name:n.image for n in nt.nodes if n.type=='TEX_IMAGE'}; nt.nodes.clear(); N=nt.nodes.new; L=nt.links.new
  b=N('ShaderNodeBsdfPrincipled'); L(b.outputs[0],N('ShaderNodeOutputMaterial').inputs[0])
  b.inputs['Base Color'].default_value=(.1,.1,.11,1); b.inputs['Roughness'].default_value=.4
  t=N('ShaderNodeTexImage'); t.image=im['EVS Muscle Sculpt Normal']; t.image.colorspace_settings.name='Non-Color'; nm=N('ShaderNodeNormalMap'); nm.inputs[0].default_value=1.6; L(t.outputs[0],nm.inputs[1]); L(nm.outputs[0],b.inputs['Normal'])
  h=N('ShaderNodeTexImage'); h.image=im['EVS Highlight Map']; h.image.colorspace_settings.name='Non-Color'; sp=N('ShaderNodeSeparateColor'); L(h.outputs[0],sp.inputs[0])
  g=N('ShaderNodeMath'); g.operation='MULTIPLY_ADD'; L(sp.outputs[1],g.inputs[0]); g.inputs[1].default_value=.3; L(sp.outputs[0],g.inputs[2])
  f=N('ShaderNodeLayerWeight'); f.inputs[0].default_value=.35; inv=N('ShaderNodeMath'); inv.operation='MULTIPLY_ADD'; L(f.outputs[1],inv.inputs[0]); inv.inputs[1].default_value=-1.15; inv.inputs[2].default_value=1
  L(nm.outputs[0],f.inputs[1])
  e=N('ShaderNodeMath'); e.operation='MULTIPLY'; L(g.outputs[0],e.inputs[0]); L(inv.outputs[0],e.inputs[1])
  v=N('ShaderNodeMath'); v.operation='MULTIPLY'; L(e.outputs[0],v.inputs[0]); v.name='effort'; v.use_clamp=False; v.inputs[1].default_value=0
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
C=json.load(open(a[1])); W,H,N=C['w'],C['h'],C['n']; only=C.get('only'); passes=C.get('passes')
cam=bpy.data.objects.new('C',bpy.data.cameras.new('C')); s.collection.objects.link(cam); s.camera=cam
s.render.resolution_x=W; s.render.resolution_y=H; s.eevee.taa_render_samples=C.get('taa',32)
K=C['keys']
def at(p):
  # Catmull-Rom qua cac moc: may quay khong khung lai o moi moc
  i=max(0,min(len(K)-2,sum(1 for k in K if k[0]<=p)-1)); k0,k1=K[i],K[i+1]; u=(p-k0[0])/(k1[0]-k0[0]); r=[]
  for j in range(1,len(k0)):
    m=lambda q:0 if q==0 or q==len(K)-1 else (K[q+1][j]-K[q-1][j])/(K[q+1][0]-K[q-1][0])
    h=k1[0]-k0[0]; r.append((2*u**3-3*u**2+1)*k0[j]+(u**3-2*u**2+u)*h*m(i)+(-2*u**3+3*u**2)*k1[j]+(u**3-u**2)*h*m(i+1))
  return r
V=Vector
def light(T,d,on=(1,1,1,1),e=1):
  side=V((d.y,-d.x,0)); P=lambda f_,s_,z: tuple(T+d*f_+side*s_+V((0,0,z)))
  L=[('a',P(1.3,1.9,.7),.35,2.4,170,(1,.93,.86)),('b',P(1.2,-1.9,.6),.35,2.4,140,(.8,.89,1)),('t',P(.3,0,2.2),1.4,.5,45,(1,.96,.92)),('k',P(-1.6,-1.6,1.2),1.2,1.2,26,(1,1,1))]
  return [area(n,l,T,x,y,w_*o*e,c) for (n,l,x,y,w_,c),o in zip(L,on) if o]
def one(p,name,on=(1,1,1,1)):
  fr,az,z,dist,lens,tx,tz,sh,ef=at(p); effort.inputs[1].default_value=max(0,ef); f=int(math.floor(fr)); s.frame_set(f,subframe=fr-f)
  A=math.radians(az); T=V((tx,0,tz)); cam.location=T+V((math.cos(A)*dist,math.sin(A)*dist,z-tz)); D=T-cam.location
  cam.rotation_euler=D.to_track_quat('-Z','Y').to_euler(); cam.data.lens=lens; cam.data.shift_y=sh
  d=D.copy(); d.z=0; d.normalize(); rig=light(V((0,0,1.05)),d,on)
  s.render.filepath=f'{out}/{name}.png'; bpy.ops.render.render(write_still=True)
  for r in rig: bpy.data.objects.remove(r)
if passes:
  for n,on in (('left',(0,1,0,0)),('right',(1,0,0,0)),('top',(0,0,1,1))): one(0,'pass-'+n,on)
for k in range(N):
  if only and k not in only: continue
  one(k/(N-1),f'{k:03d}')
