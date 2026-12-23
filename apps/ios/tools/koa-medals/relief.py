"""Cuts the dies: one height map per medal. uv run --with numpy,scipy,pillow,scikit-image python relief.py <out> [key…]

Khắc khuôn: mỗi huy chương một bản đồ độ cao; `strike.py` đúc chúng thành kim loại.
"""
import sys
from pathlib import Path

import numpy as np

from medals import FACE, MAKE, TIER

if __name__ == "__main__":
    assert len(set(FACE.values())) == len(FACE), "hai huy chương trùng nét mặt"
    dst = Path(sys.argv[1])
    dst.mkdir(parents=True, exist_ok=True)
    for key in sys.argv[2:] or list(MAKE):
        np.savez(dst / f"{key}.npz", tier=TIER[key], **MAKE[key]().maps())
        print(key, flush=True)
