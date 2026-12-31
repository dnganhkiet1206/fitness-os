# Dựng một chiếc iPhone trong cùng studio với cảnh tập rồi quay nó xoay từ cạnh ra mặt trước. Chạy bằng render-film.sh phone.
# Ra NNN.png (màn hình để đen, chỉ có phản chiếu) và quad.json: bốn góc màn hình ở từng khung, để trang ghép ảnh màn hình thật vào.
import bpy, sys, math, json
from mathutils import Vector as V
from bpy_extras.object_utils import world_to_camera_view as ndc
a = sys.argv[sys.argv.index('--') + 1:]; out = a[0]; C = json.load(open(a[1]))
bpy.ops.wm.read_factory_settings(use_empty=True)
s = bpy.context.scene

def mat(n, c, r, m=0, coat=0):
  M = bpy.data.materials.new(n); M.use_nodes = True; b = M.node_tree.nodes['Principled BSDF']
  b.inputs['Base Color'].default_value = (*c, 1); b.inputs['Roughness'].default_value = r; b.inputs['Metallic'].default_value = m; b.inputs['Coat Weight'].default_value = coat
  return M
def slab(n, w, h, r, d, y, bevel, M):
  c = bpy.data.curves.new(n, 'CURVE'); c.dimensions = '2D'; c.fill_mode = 'BOTH'; c.extrude = d / 2 - bevel; c.bevel_depth = bevel; c.bevel_resolution = 8
  p = c.splines.new('POLY'); pts = []; r2 = r - bevel; w2, h2 = w / 2 - bevel, h / 2 - bevel; K = 40
  for q in range(4):
    cx, cy = (w2 - r2) * (1, -1, -1, 1)[q], (h2 - r2) * (1, 1, -1, -1)[q]
    for k in range(K + 1):
      t = (q + k / K) * math.pi / 2; x, z = math.cos(t), math.sin(t)  # góc bo liên tục như máy thật
      e = 2 / 2.5; pts.append((cx + r2 * math.copysign(abs(x) ** e, x), cy + r2 * math.copysign(abs(z) ** e, z)))
  p.points.add(len(pts) - 1)
  for q, (x, z) in zip(p.points, pts): q.co = (x, z, 0, 1)
  p.use_cyclic_u = True; o = bpy.data.objects.new(n, c); s.collection.objects.link(o); c.materials.append(M)
  o.rotation_euler = (math.pi / 2, 0, 0); o.location = (0, y, 0); return o
# đơn vị: 1 = 10 cm. Mặt trước nhìn về -Y.
metal, glass = mat('metal', (.16, .16, .17), .3, 1), mat('glass', (.003, .003, .004), .09)
dark = mat('dark', (.01, .01, .012), .5)
W, H = .719, 1.5
slab('frame', W, H, .125, .0875, 0, .018, metal)
slab('front', W - .02, H - .02, .116, .006, -.0438, .0025, glass)
slab('back', W - .02, H - .02, .116, .006, .0438, .0025, mat('back', (.03, .03, .033), .35))
for x, z, h in ((-1, .4, .05), (-1, .25, .1), (-1, .12, .1), (1, .22, .16)):
  o = slab('key', .034, h, .0165, .012, 0, .003, metal); o.rotation_euler = (math.pi / 2, 0, math.pi / 2); o.location = (x * (W / 2 + .001), 0, z)
SW, SH = .672, .672 * 2622 / 1206
corners = [V((x * SW / 2, -.0470, z * SH / 2)) for x, z in ((-1, 1), (1, 1), (1, -1), (-1, -1))]

def area(n, loc, sx, sy, e, c):
  l = bpy.data.lights.new(n, 'AREA'); l.shape = 'RECTANGLE'; l.size = sx; l.size_y = sy; l.energy = e; l.color = c
  o = bpy.data.objects.new(n, l); s.collection.objects.link(o); o.location = loc; o.rotation_euler = (-V(loc)).to_track_quat('-Z', 'Y').to_euler()
area('right', (2.2, 1.0, 0), .4, 7, 150, (1, .93, .86)); area('left', (-2.2, .9, 0), .4, 7, 130, (.8, .89, 1))
area('top', (0, .5, 2.4), 1.6, .4, 40, (1, .96, .92)); area('key', (-2.6, -2.2, 0), .2, 7, 16, (1, 1, 1)); area('ember', (1.2, -.8, -2.2), 1.6, .5, 22, (1, .36, .08))
w = bpy.data.worlds.new('w'); s.world = w; w.use_nodes = True; w.node_tree.nodes['Background'].inputs[1].default_value = 0
s.render.engine = 'BLENDER_EEVEE'; s.eevee.taa_render_samples = C.get('taa', 48); s.eevee.use_raytracing = True
s.view_settings.view_transform = 'AgX'; s.view_settings.look = 'AgX - Medium High Contrast'
s.render.resolution_x = C['w']; s.render.resolution_y = C['h']
cam = bpy.data.objects.new('C', bpy.data.cameras.new('C')); s.collection.objects.link(cam); s.camera = cam; cam.data.lens = 85
K = C['keys']
def at(p):
  i = max(0, min(len(K) - 2, sum(1 for k in K if k[0] <= p) - 1)); a_, b_ = K[i], K[i + 1]; u = (p - a_[0]) / (b_[0] - a_[0]); u = u * u * (3 - 2 * u)
  return [x + (y - x) * u for x, y in zip(a_[1:], b_[1:])]
quad = []
for k in range(C['n']):
  az, el, roll, dist = at(k / (C['n'] - 1)); A, E = math.radians(az), math.radians(el)
  cam.location = V((math.sin(A) * math.cos(E), -math.cos(A) * math.cos(E), math.sin(E))) * dist
  cam.rotation_euler = ((-cam.location).to_track_quat('-Z', 'Y').to_matrix() @ __import__('mathutils').Matrix.Rotation(math.radians(roll), 3, 'Z')).to_euler()
  bpy.context.view_layer.update()
  quad.append([round(v, 4) for c in corners for q in [ndc(s, cam, c)] for v in (q.x, 1 - q.y)])
  if C.get('only') and k not in C['only']: continue
  s.render.filepath = f'{out}/{k:03d}.png'; bpy.ops.render.render(write_still=True)
json.dump(quad, open(f'{out}/quad.json', 'w'))
