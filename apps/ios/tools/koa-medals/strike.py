"""Strikes the height maps in metal (Blender, Cycles). blender -b -P strike.py -- <in> <out> <size> [key…]

Đúc bản đồ độ cao thành kim loại cổ: nền rèn búa sẫm, hình nổi mòn sáng mép, rãnh đọng lớp gỉ; hạng cao nhất là thép đen, bạc và vàng cũ.
"""
import sys
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paint import paint


args = sys.argv[sys.argv.index("--") + 1:]
src, dst, size = Path(args[0]), Path(args[1]), int(args[2])
keys = args[3:] or sorted(f.stem for f in src.glob("*.npz"))
dst.mkdir(parents=True, exist_ok=True)


bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = "CYCLES"
try:
    pr = bpy.context.preferences.addons["cycles"].preferences
    pr.compute_device_type = "METAL"
    pr.get_devices()
    for d in pr.devices:
        d.use = True
    sc.cycles.device = "GPU"
except Exception as e:
    print("CPU", e)
sc.cycles.samples = 96
sc.cycles.use_denoising = True
sc.cycles.max_bounces = 5
sc.render.film_transparent = True
sc.render.resolution_x = sc.render.resolution_y = size
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_mode = "RGBA"
sc.view_settings.view_transform = "Khronos PBR Neutral"
sc.view_settings.exposure = 0.0

cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
cam.data.type = "ORTHO"
cam.data.ortho_scale = 1.94
cam.location = (0, 0, 4)
sc.collection.objects.link(cam)
sc.camera = cam


def panel(name, loc, size_, power, color=(1, 1, 1)):
    l = bpy.data.lights.new(name, "AREA")
    l.shape, l.size, l.size_y, l.energy, l.color = "RECTANGLE", size_[0], size_[1], power, color
    o = bpy.data.objects.new(name, l)
    o.location = loc
    from mathutils import Vector
    o.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(o)


# ánh sáng chụp sản phẩm: một hộp mềm lớn trên trái, dải mảnh bên phải, hắt nhẹ từ dưới
panel("key", (-2.2, 2.8, 3.2), (3.4, 2.6), 235, (1, 0.98, 0.95))
panel("rim", (3.4, 0.8, 1.3), (0.7, 3.4), 85, (0.93, 0.96, 1))
panel("fill", (0.4, -3.6, 1.7), (3.6, 0.8), 55, (0.9, 0.93, 1))
panel("top", (0.6, 0.6, 5.0), (2.4, 2.4), 42)
w = bpy.data.worlds.new("w")
sc.world = w
w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.13, 0.135, 0.15, 1)

G = 900  # lưới đúc
SCALE = 2.0 / 1024


def material():
    mt = bpy.data.materials.new("metal")
    mt.use_nodes = True
    nt = mt.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Metallic"].default_value = 1
    c = nt.nodes.new("ShaderNodeVertexColor")
    c.layer_name = "col"
    r = nt.nodes.new("ShaderNodeVertexColor")
    r.layer_name = "rough"
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(c.outputs[0], b.inputs["Base Color"])
    nt.links.new(r.outputs[0], sep.inputs[0])
    nt.links.new(sep.outputs[0], b.inputs["Roughness"])
    nt.links.new(sep.outputs[1], b.inputs["Metallic"])
    nt.links.new(sep.outputs[2], b.inputs["Coat Weight"])
    b.inputs["Coat Roughness"].default_value = 0.08
    return mt


mat = material()


def sample(a, xs):
    """Lấy mẫu song tuyến về lưới G × G."""
    i = np.clip(np.floor(xs).astype(int), 0, 1022)
    f = (xs - i).astype(np.float32)
    a = a[:, i] * (1 - f) + a[:, i + 1] * f
    return a[i, :] * (1 - f)[:, None] + a[i + 1, :] * f[:, None]


for key in keys:
    z = np.load(src / f"{key}.npz")
    tier = str(z["tier"])
    xs = np.linspace(0, 1023, G)
    h, relief, dark, tone, gem, edge, field = (sample(z[n], xs) for n in ("h", "relief", "dark", "tone", "gem", "edge", "field"))
    X, Y = np.meshgrid((xs - 511.5) * SCALE * 0.94, -(xs - 511.5) * SCALE * 0.94)
    co = np.stack([X, Y, h * 0.20], -1).reshape(-1, 3)
    idx = np.arange(G * G).reshape(G, G)
    quads = np.stack([idx[1:, :-1], idx[1:, 1:], idx[:-1, 1:], idx[:-1, :-1]], -1)
    keep = (edge[1:, :-1] > .5) & (edge[1:, 1:] > .5) & (edge[:-1, 1:] > .5) & (edge[:-1, :-1] > .5)
    quads = quads[keep]
    me = bpy.data.meshes.new(key)
    me.vertices.add(len(co))
    me.vertices.foreach_set("co", co.astype(np.float32).ravel())
    me.loops.add(quads.size)
    me.loops.foreach_set("vertex_index", quads.astype(np.int32).ravel())
    me.polygons.add(len(quads))
    me.polygons.foreach_set("loop_start", np.arange(0, quads.size, 4, dtype=np.int32))
    me.update(calc_edges=True)
    me.polygons.foreach_set("use_smooth", np.ones(len(quads), bool))
    col, rough, metal = paint(key, tier, h, relief, dark, tone, gem)
    props = np.stack([rough, metal, gem], -1)
    for name, val in (("col", col), ("rough", props)):
        at = me.color_attributes.new(name, "FLOAT_COLOR", "POINT")
        at.data.foreach_set("color", np.concatenate([val, np.ones(h.shape + (1,))], -1).astype(np.float32).ravel())
    me.materials.append(mat)
    ob = bpy.data.objects.new(key, me)
    sc.collection.objects.link(ob)
    sc.render.filepath = str(dst / f"{key}.png")
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(ob)
    bpy.data.meshes.remove(me)
    print("STRUCK", key, flush=True)
