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
  mx=N('ShaderNodeMix'); mx.data_type='RGBA'; mx.inputs[6].default_value=(.1,.1,.11,1); mx.inputs[7].default_value=(.85,.1,.008,1); k_=N('ShaderNodeMath'); k_.operation='MULTIPLY'; k_.use_clamp=True; k_.inputs[1].default_value=1.7; L(g.outputs[0],k_.inputs[0]); L(k_.outputs[0],mx.inputs[0]); L(mx.outputs[2],b.inputs['Base Color'])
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
import os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); import logo; logo.brand(os.path.join(os.path.dirname(os.path.abspath(__file__)),'../../../apps/ios/ASCND/Resources/Assets.xcassets/BrandMark.imageset/brand-mark-light.png'))
RIG={'dark':[(1.3,1.9,.7,.35,2.4,170,(1,.93,.86)),(1.2,-1.9,.6,.35,2.4,140,(.8,.89,1)),(.3,0,2.2,1.4,.5,45,(1,.96,.92)),(-1.6,-1.6,1.2,1.2,1.2,26,(1,1,1))],
     'light':[(1.2,1.9,.9,.5,2.4,120,(1,.95,.9)),(1.1,-1.9,.8,.5,2.4,105,(.9,.95,1)),(.1,0,2.3,2.4,1.6,95,(1,1,1)),(-1.9,-1.3,1.2,2,2,60,(1,.98,.95)),(-1.9,1.3,.6,2,2,30,(.95,.97,1))]}
for q in C['shots']:
  f=F0+(F1-F0)*q['t']; s.frame_set(int(f)); bpy.context.view_layer.update(); P=points(q.get('skip','~'))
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
  z=q.get('zoom',1); d/=z; cam.location=T+u*d+Y*q.get('dy',0)+X*q.get('dx',0)
  bpy.context.view_layer.update(); logo.upright(cam)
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
