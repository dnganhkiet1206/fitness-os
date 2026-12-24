#!/usr/bin/env python3
"""Tiếng Koa tập tạ trong phòng (Kiệt 24/12: "thêm cả hiệu ứng animation phù hợp dễ nghe").

Tự tổng hợp cùng bảng tiếng với `reaction.py`: bánh tạ bọc cao su nên tiếng chạm là một tiếng trầm, mềm; kim loại chỉ
là một tiếng leng rất khẽ, đã lọc hết phần chói.

Chạy: python3 tools/koa-sound/lift.py (cần numpy). Ghi ASCND/Resources/Sounds/koa-lift-*.wav.
"""
import numpy as np
from reaction import bandnoise, bell, env, exhale, lowpass, mix, t_, write


def thud(freq, sec, decay):
    """Cao su chạm sàn: nốt trầm tụt nhẹ, thêm chút hơi."""
    t = t_(sec)
    f = freq * (1 + 0.5 * np.exp(-t / 0.018))
    x = np.sin(2 * np.pi * np.cumsum(f) / 44100) * env(t, 0.005, decay)
    return x + 0.18 * bandnoise(sec, 120, 700) * env(t, 0.004, 0.03)


def clink(freq, sec=0.3):
    return lowpass(bell(freq, sec, 0.06, attack=0.006, bright=0.18), 2600)


if __name__ == "__main__":
    # nắm tạ: một tiếng leng khẽ
    write("koa-lift-grip", mix(0.36, (clink(659.26), 0, 0.7), (clink(987.77), 0.045, 0.35)), 0.34)
    # bánh tạ chạm bục
    write("koa-lift-set", mix(0.42, (thud(82, 0.4, 0.09), 0, 1), (clink(493.88), 0.02, 0.12)), 0.5)
    # đặt tạ xuống lúc xong bài
    write("koa-lift-down", mix(0.55, (thud(98, 0.35, 0.08), 0, 0.8), (thud(82, 0.35, 0.08), 0.09, 0.6), (clink(659.26), 0.03, 0.14)), 0.45)
    # thở ra ở đỉnh động tác
    write("koa-lift-breath", lowpass(exhale(0.6), 1100), 0.3)
