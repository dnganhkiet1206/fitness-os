"""Exports the 3D medals. uv run --with numpy,scipy,pillow python solid.py <maps> <out>

Xuất huy chương 3D cho app: `<khoá>.medalsolid` (lưới độ cao, khoảng cách tới mép, chỗ khắc chữ mặt sau; nén zlib thô) và ba ảnh
`<khoá>_color`, `_normal`, `_rough` (PNG, `pack.sh` đổi sang HEIC). App dựng khối từ lưới bằng `MedalSolid` trong lõi.
"""
import struct
import sys
import zlib
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as nd

from paint import paint

N, GRID, TEX = 1024, 208, 640
RISE = .20 / .94  # cùng độ nổi với `strike.py`; nửa cạnh khung = 1
src, dst = Path(sys.argv[1]), Path(sys.argv[2])
dst.mkdir(parents=True, exist_ok=True)


def shrink(a, n):
    return np.asarray(Image.fromarray(a.astype(np.float32)).resize((n, n), Image.LANCZOS if n > 300 else Image.BILINEAR), np.float32)


def plaque(inside):
    """Khung chữ nhật lớn nhất nằm lọt trong mặt sau, tỉ lệ ngang trên dọc từ 1 tới 2.6."""
    k = 8
    m = nd.binary_erosion(inside, iterations=26)[::k, ::k].astype(np.int32)
    s = np.pad(m, ((1, 0), (1, 0))).cumsum(0).cumsum(1)
    best = (0, 0, 0, 0, 0)
    for ratio in (1, 1.3, 1.7, 2.1, 2.6):
        for h in range(6, 100):
            w = round(h * ratio)
            if w >= m.shape[1] or h >= m.shape[0]:
                break
            full = (s[h:, w:] - s[:-h, w:] - s[h:, :-w] + s[:-h, :-w]) == w * h
            if not full.any():
                break
            if w * h > best[0]:
                y, x = np.nonzero(full)
                i = np.argmin(np.hypot(x + w / 2 - m.shape[1] / 2, y + h / 2 - m.shape[0] / 2))
                best = (w * h, x[i] * k, y[i] * k, w * k, h * k)
    return best[1:]


for f in sorted(src.glob("*.npz")):
    key = f.stem
    if key.startswith("rank_"):
        continue
    z = np.load(f)
    inside = z["edge"] > .5
    out, near = nd.distance_transform_edt(~nd.binary_erosion(inside, iterations=2), return_indices=True)
    fill = lambda a: a[near[0], near[1]]  # kéo giá trị ở mép ra ngoài, để mép không bị hút xuống 0
    h, relief, dark, tone, gem = (fill(z[n]) for n in ("h", "relief", "dark", "tone", "gem"))
    col, rough, _ = paint(key, str(z["tier"]), h, relief, dark, tone, gem)
    col = np.clip(col, 0, 1)
    srgb = np.where(col <= .0031308, col * 12.92, 1.055 * np.power(np.maximum(col, 1e-6), 1 / 2.4) - .055)
    img = lambda a: Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8))
    img(srgb).resize((TEX, TEX), Image.LANCZOS).save(dst / f"{key}_color.png")
    img(rough).resize((TEX // 2, TEX // 2), Image.LANCZOS).save(dst / f"{key}_rough.png")
    gy, gx = np.gradient(nd.gaussian_filter(h, .8) * RISE * N / 2)
    n = np.stack([shrink(-gx, TEX), shrink(gy, TEX), np.ones((TEX, TEX), np.float32)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    img(n * .5 + .5).save(dst / f"{key}_normal.png")
    # khoảng cách có dấu tới mép, tính bằng ô lưới; dương là trong
    cell = (N - 1) / (GRID - 1)
    dist = (nd.distance_transform_edt(inside) - nd.distance_transform_edt(~inside)) / cell
    at = np.linspace(0, N - 1, GRID)
    pick = lambda a: nd.map_coordinates(a, np.meshgrid(at, at, indexing="ij"), order=1)
    # khối chỉ giữ dáng lớn, nét nhỏ nằm ở ảnh pháp tuyến: sườn dốc trên lưới thưa sẽ thành răng cưa
    height = pick(nd.gaussian_filter(h, 9))
    top = float(height.max())
    body = struct.pack("<Hf4H", GRID, top * RISE, *(int(v) for v in plaque(inside)))
    body += (np.clip(height / top, 0, 1) * 255 + .5).astype(np.uint8).tobytes()
    body += np.clip(128 + pick(dist) * 16, 0, 255).astype(np.uint8).tobytes()
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    (dst / f"{key}.medalsolid").write_bytes(c.compress(body) + c.flush())
    print(key, plaque(inside), flush=True)
