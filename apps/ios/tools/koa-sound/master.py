#!/usr/bin/env python3
"""Soát và làm sạch mọi tiếng của Koa (21/12/2026, Kiệt: "âm thanh kì quặc").

Đo cả 51 tệp thì thấy ba lỗi kỹ thuật làm tiếng nghe "tách", "bụp" trên loa điện thoại:
- tệp bắt đầu ở biên độ lớn (bước chân, đồng xu, tích tắc…: mẫu đầu tới 0,3) → tiếng tách lúc phát;
- tệp dừng khi sóng chưa về 0 (giọng blip, đồng xu, phản ứng) → tiếng tách lúc hết;
- `koa-creak` lệch DC +0,05 → tiếng bụp ở đầu và cuối.

Luật cho tiếng một lần (theo cách các bộ SFX chuyên nghiệp soát: DC, đỉnh, khoảng lặng, fade):
- bỏ lệch DC (trừ trung bình) nếu |DC| > 0,002;
- fade-in cosin 1,5 ms nếu mẫu đầu khác 0 — đủ ngắn để giữ tiếng gõ, đủ dài để hết tách;
- fade-out cosin 12 ms nếu đuôi chưa về 0;
- đỉnh không quá -1 dBFS.
Tiếng nền lặp (`koa-amb-*`, `koa-snore`) KHÔNG fade (sẽ hở chỗ nối): chỉ kiểm chỗ nối và DC.

Tệp trên 100 KB (tiếng nền, xe xa, ngáy, xong buổi, kỷ lục) nén thành `.m4a` AAC 64 kbit/s bằng `afconvert` của
macOS (23/12, cho app nhẹ): 3,4 MB còn 0,6 MB, giải nén ra đúng số mẫu nên chỗ nối vòng lặp không hở.

Chạy sau mọi lần tạo lại tiếng (`koala.py`, `room.py`, `reaction.py`, `voice.py`):
  python3 tools/koa-sound/master.py          # sửa tại chỗ (chạy lại nhiều lần không đổi gì)
  python3 tools/koa-sound/master.py --check  # chỉ kiểm, thoát 1 nếu còn lỗi
"""
import pathlib
import subprocess
import sys
import wave

import numpy as np

HERE = pathlib.Path(__file__).resolve().parent
SOUNDS = HERE.parents[1] / "ASCND/Resources/Sounds"
LOOPS = {"koa-amb-day", "koa-amb-night", "koa-snore"}
DC_MAX = 0.002
EDGE_MAX = 0.004  # biên độ mẫu đầu / cuối coi như "về 0" (≈ -48 dBFS)
SEAM_MAX = 0.02
PEAK_MAX = 10 ** (-1 / 20)
FADE_IN = 0.0015
FADE_OUT = 0.012


def read(path):
    with wave.open(str(path)) as w:
        assert w.getsampwidth() == 2, f"{path.name}: chỉ hỗ trợ 16-bit"
        rate, ch = w.getframerate(), w.getnchannels()
        a = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(np.float64) / 32768
    return (a.reshape(-1, ch) if ch > 1 else a.reshape(-1, 1)), rate


def write(path, a, rate):
    with wave.open(str(path), "wb") as w:
        w.setnchannels(a.shape[1])
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(np.round(np.clip(a, -1, 32767 / 32768) * 32768).astype("<i2").tobytes())


def problems(name, a):
    out = []
    dc = np.abs(a.mean(axis=0)).max()
    if dc > DC_MAX:
        out.append(f"DC {dc:.4f}")
    if np.abs(a).max() > PEAK_MAX + 1e-4:
        out.append("đỉnh > -1 dBFS")
    if name in LOOPS:
        if np.abs(a[0] - a[-1]).max() > SEAM_MAX:
            out.append("chỗ nối vòng lặp hở")
    else:
        if np.abs(a[0]).max() > EDGE_MAX:
            out.append(f"đầu {np.abs(a[0]).max():.3f}")
        if np.abs(a[-1]).max() > EDGE_MAX:
            out.append(f"cuối {np.abs(a[-1]).max():.3f}")
    return out


def clean(name, a, rate):
    if np.abs(a.mean(axis=0)).max() > DC_MAX:
        a = a - a.mean(axis=0)
    if name not in LOOPS:
        n_in = max(2, int(FADE_IN * rate))
        n_out = max(2, int(FADE_OUT * rate))
        if np.abs(a[0]).max() > EDGE_MAX:
            a[:n_in] *= (0.5 - 0.5 * np.cos(np.linspace(0, np.pi, n_in)))[:, None]
        if np.abs(a[-1]).max() > EDGE_MAX:
            a[-n_out:] *= (0.5 + 0.5 * np.cos(np.linspace(0, np.pi, n_out)))[:, None]
    peak = np.abs(a).max()
    if peak > PEAK_MAX:
        a = a * (PEAK_MAX / peak)
    return a


def main():
    check = "--check" in sys.argv
    bad = 0
    for path in sorted(SOUNDS.glob("*.wav")):
        name = path.stem
        a, rate = read(path)
        found = problems(name, a)
        if not found:
            continue
        if check:
            bad += 1
            print(f"{name}: {', '.join(found)}")
            continue
        a = clean(name, a, rate)
        left = problems(name, a)
        write(path, a, rate)
        print(f"{name}: sửa {', '.join(found)}" + (f" — CÒN {', '.join(left)}" if left else ""))
        bad += bool(left)
    if not check:
        for path in sorted(SOUNDS.glob("*.wav")):
            if path.stat().st_size > 100_000:
                out = path.with_suffix(".m4a")
                subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "-b", "64000", "-q", "127", "-s", "0", path, out], check=True)
                path.unlink()
                print(f"{path.stem}: nén còn {out.stat().st_size // 1000} KB")
    print("ok" if not bad else f"{bad} tệp còn lỗi")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
