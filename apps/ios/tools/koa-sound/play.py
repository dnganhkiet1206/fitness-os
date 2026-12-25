#!/usr/bin/env python3
"""Tiếng các cảnh Koa diễn trên bục (Kiệt 24/12: `KoaPlay`): nhảy dây, bóng tập, hắt hơi, nhạc nhún nhảy.

Cùng bảng tiếng với `reaction.py`: gỗ ấm, chuông mềm, tiếng gió lọc êm. Nhạc 100 nhịp / phút, 24 phách, đúng nhịp với
`KoaPlay.beat`; trống chỉ là tiếng gỗ trầm và tiếng lắc rất khẽ.

Chạy: python3 tools/koa-sound/play.py (cần numpy), rồi python3 tools/koa-sound/master.py.
"""
import numpy as np
from lift import thud
from reaction import RATE, bandnoise, bell, env, lowpass, mix, t_, wood, write

BEAT = 0.6
E3, GS3, A3, B3, CS4, E4, FS4, GS4, A4, B4, CS5, E5, FS5, GS5 = (
    164.81, 207.65, 220.0, 246.94, 277.18, 329.63, 369.99, 415.30, 440.0, 493.88, 554.37, 659.26, 739.99, 830.61)


def rope():
    """Dây lướt sàn: một cái quẹt ngắn kèm tiếng gõ nhỏ."""
    sweep = bandnoise(0.16, 700, 2600) * env(t_(0.16), 0.03, 0.035)
    return mix(0.2, (lowpass(sweep, 2600), 0, 0.7), (wood(392, 0.1, 0.018), 0.028, 0.35))


def roll(sec=0.95):
    """Bóng cao su lăn trên gỗ: ầm rất nhẹ, chao theo vòng lăn."""
    t = t_(sec)
    x = lowpass(bandnoise(sec, 70, 420), 420) * (0.6 + 0.4 * np.sin(2 * np.pi * 7.5 * t))
    return x * np.sin(np.pi * np.minimum(1, t / sec)) ** 0.8


def bounce():
    """Bóng nảy."""
    return thud(132, 0.3, 0.06)


def sneeze():
    """Hắt hơi nhỏ xíu: chữ "chíu" — hơi gió ngắn rồi một nốt hạ."""
    air = bandnoise(0.22, 1200, 4200) * env(t_(0.22), 0.006, 0.05)
    t = t_(0.24)
    f = 760 * np.exp(-t / 0.16) + 250
    voice = np.sin(2 * np.pi * np.cumsum(f) / RATE) * env(t, 0.008, 0.06)
    return lowpass(mix(0.34, (air, 0, 0.55), (voice, 0.02, 0.8)), 3600)


def sniff():
    """Hít mũi hai cái rồi lấy hơi."""
    s = lowpass(bandnoise(0.12, 900, 2600) * np.sin(np.pi * t_(0.12) / 0.12) ** 2, 2600)
    long = lowpass(bandnoise(0.42, 700, 2200) * (t_(0.42) / 0.42) ** 1.6, 2200)
    long[-900:] *= np.linspace(1, 0, 900)
    return mix(0.86, (s, 0, 0.5), (s, 0.17, 0.6), (long, 0.4, 0.7))


def bass(freq, sec=0.42):
    t = t_(sec)
    return (np.sin(2 * np.pi * freq * t) + 0.25 * np.sin(4 * np.pi * freq * t)) * env(t, 0.008, 0.16)


def groove():
    """24 phách: vòng E – C#m – A – B bằng mộc cầm, bass gỗ, tiếng lắc khẽ; kết ở hợp âm chủ đúng cú nhảy cuối."""
    parts = []
    chords = [(E3 / 2, [E4, GS4, B4]), (CS4 / 4, [E4, GS4, CS5]), (A3 / 2, [E4, A4, CS5]), (B3 / 2, [FS4, B4, FS4])]
    tune = {4: E5, 5: B4, 5.5: CS5, 6: E5, 7: GS5, 8: FS5, 9: E5, 9.5: CS5, 10: B4, 11: CS5, 12: E5, 12.5: FS5, 13: GS5,
            14: E5, 15: CS5, 16: B4, 16.5: B4, 17: CS5, 17.5: CS5, 18: E5, 18.5: FS5, 19: GS5}
    for b in range(0, 20):
        root, notes = chords[(b // 4) % 4]
        at = b * BEAT
        if b % 2 == 0 or b >= 16:
            parts.append((bass(root * 2), at, 0.5))
        parts.append((thud(70, 0.22, 0.05), at, 0.34 if b % 2 == 0 else 0.12))
        shaker = lowpass(bandnoise(0.07, 3000, 6500) * env(t_(0.07), 0.01, 0.018), 5200)
        parts.append((shaker, at + BEAT / 2, 0.1))
        # hợp âm nảy ở nửa phách
        for n in notes:
            parts.append((wood(n, 0.24, 0.07), at + BEAT / 2, 0.13))
    for b, n in tune.items():
        parts.append((bell(n, 0.8, 0.2, bright=0.12), b * BEAT, 0.3))
    # kết: rải lên rồi ngân lúc Koa tiếp đất (phách 20,23)
    for i, n in enumerate([E4, GS4, B4, E5]):
        parts.append((wood(n, 0.3, 0.08), (19.4 + i * 0.2) * BEAT, 0.24))
    end = 19.4 * BEAT + 0.5
    for n, g in [(E3, 0.3), (E4, 0.26), (B4, 0.24), (GS5, 0.22)]:
        parts.append((bell(n, 2.0, 0.65, bright=0.1), end, g))
    parts.append((thud(70, 0.3, 0.07), end, 0.45))
    return lowpass(mix(14.3, *parts), 6000)


if __name__ == "__main__":
    write("koa-play-rope", rope(), 0.32)
    write("koa-play-roll", roll(), 0.34)
    write("koa-play-bounce", bounce(), 0.42)
    write("koa-play-sneeze", sneeze(), 0.4)
    write("koa-play-sniff", sniff(), 0.26)
    write("koa-play-groove", groove(), 0.5)
