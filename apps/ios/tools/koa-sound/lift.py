#!/usr/bin/env python3
"""Tiếng Koa tập tạ trong phòng (Kiệt 24/12: "thêm cả hiệu ứng animation phù hợp dễ nghe").

Tự tổng hợp cùng bảng tiếng với `reaction.py`: bánh tạ bọc cao su nên tiếng chạm là một tiếng trầm, mềm; kim loại chỉ
là một tiếng leng rất khẽ, đã lọc hết phần chói.

Loa điện thoại gần như không phát được dưới 200 Hz, nên mỗi cú chạm có thêm phần thân 200–900 Hz (Kiệt 24/12: "koa khi nâng cử
tạ và dumbbells k có hiệu ứng âm thanh hả").

Chạy: python3 tools/koa-sound/lift.py (cần numpy). Ghi ASCND/Resources/Sounds/koa-lift-*.wav.
"""
import numpy as np
from reaction import bandnoise, bell, env, exhale, lowpass, mix, t_, write


def thud(freq, sec, decay):
    """Cao su chạm sàn: nốt trầm tụt nhẹ, thân gỗ của bục ở giữa dải để loa nhỏ cũng nghe ra."""
    t = t_(sec)
    f = freq * (1 + 0.5 * np.exp(-t / 0.018))
    x = np.sin(2 * np.pi * np.cumsum(f) / 44100) * env(t, 0.005, decay)
    x += 0.55 * np.sin(2 * np.pi * freq * 2.9 * t) * env(t, 0.004, decay * 0.6)
    x += 0.3 * np.sin(2 * np.pi * freq * 5.3 * t) * env(t, 0.003, decay * 0.35)
    return x + 0.4 * bandnoise(sec, 220, 1100) * env(t, 0.003, 0.035)


def iron(freq, sec=0.3, decay=0.07):
    """Hai miếng gang chạm nhau: các hoạ âm lệch, tắt nhanh, lọc hết phần chói."""
    t = t_(sec)
    x = sum(g * np.sin(2 * np.pi * freq * r * t) * env(t, 0.002, decay * d) for r, g, d in ((1, 1, 1), (1.52, 0.6, 0.8), (2.31, 0.45, 0.5), (3.17, 0.25, 0.3)))
    return lowpass(x + 0.25 * bandnoise(sec, 700, 2600) * env(t, 0.001, 0.012), 3200)


if __name__ == "__main__":
    # nắm tạ: tay khép vào cán, gang khẽ chạm hai lần
    write("koa-lift-grip", mix(0.36, (iron(620, decay=0.05), 0, 0.8), (iron(760, decay=0.04), 0.07, 0.45)), 0.45)
    # đòn tạ dài: bánh tạ xê nhẹ ở đáy động tác gánh
    write("koa-lift-bar", mix(0.4, (iron(410), 0, 0.8), (iron(455), 0.055, 0.5), (iron(410), 0.13, 0.22)), 0.42)
    # tạ đơn: một tiếng gang gọn
    write("koa-lift-bell", mix(0.28, (iron(540, 0.26, 0.055), 0, 0.8), (thud(150, 0.2, 0.03), 0, 0.35)), 0.42)
    # bánh tạ chạm bục
    write("koa-lift-set", mix(0.45, (thud(96, 0.42, 0.09), 0, 1), (iron(410), 0.015, 0.4), (iron(455), 0.08, 0.16)), 0.6)
    # đặt tạ xuống lúc xong bài
    write("koa-lift-down", mix(0.6, (thud(110, 0.35, 0.08), 0, 0.8), (thud(96, 0.38, 0.08), 0.1, 0.65), (iron(470), 0.03, 0.35), (iron(410), 0.13, 0.2)), 0.55)
    # thở ra ở đỉnh động tác
    write("koa-lift-breath", lowpass(exhale(0.6), 1900), 0.5)
