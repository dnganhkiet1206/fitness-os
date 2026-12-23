"""Metal colours: turns a die's maps into base colour and surface. numpy only, used by `strike.py` and `solid.py`.

Màu kim loại: từ bản đồ khuôn ra màu nền và độ nhám. Ảnh phẳng và huy chương 3D dùng chung nên hai thứ cùng một màu.
"""
import numpy as np

METAL = {  # (kim loại chính, nền, kim loại phụ, lớp sẫm trong rãnh)
    "bronze": ((0.62, 0.30, 0.145), (0.20, 0.080, 0.036), (0.86, 0.58, 0.27), (0.035, 0.014, 0.007)),
    "silver": ((0.66, 0.68, 0.70), (0.115, 0.122, 0.135), (0.84, 0.60, 0.28), (0.018, 0.020, 0.024)),
    "gold": ((0.90, 0.57, 0.19), (0.25, 0.098, 0.022), (0.98, 0.86, 0.64), (0.050, 0.020, 0.004)),
    "platinum": ((0.76, 0.77, 0.80), (0.030, 0.031, 0.037), (0.95, 0.62, 0.23), (0.010, 0.010, 0.013)),
}
GEM = {  # đá quý theo nhóm
    # ghim hạng: đúng màu của hạng (`MascotRules.ranks`)
    "rank_rookie": (0.30, 0.34, 0.42), "rank_active": (0.0, 0.62, 0.30), "rank_prime": (0.0, 0.22, 0.95), "rank_peak": (0.34, 0.05, 0.75),
    "rank_apex": (0.85, 0.20, 0.0), "rank_legend": (0.95, 0.55, 0.0),
    "streak": (0.70, 0.004, 0.02), "workouts": (0.85, 0.005, 0.03), "pr": (0.40, 0.03, 0.95), "steps": (0.0, 0.50, 0.16),
    "food": (0.35, 0.62, 0.02), "water": (0.0, 0.16, 0.95), "sleep": (0.10, 0.06, 0.85), "weigh": (0.0, 0.55, 0.55),
}
FAMILY = {"first_workout": "workouts", "first_pr": "pr", "pr_5": "pr", "first_meal": "food", "meals_50": "food", "meals_250": "food"}


def blur(a, n):
    k = np.ones(n) / n
    for _ in range(2):
        a = np.apply_along_axis(lambda v: np.convolve(v, k, "same"), 0, a)
        a = np.apply_along_axis(lambda v: np.convolve(v, k, "same"), 1, a)
    return a


def paint(key, tier, h, relief, dark, tone, gem):
    """→ (màu tuyến tính, nhám, độ kim loại). Các bản đồ cùng cỡ, chừng 900 ô mỗi chiều."""
    base, ground, accent, patina = (np.array(c, np.float32) for c in METAL[tier])
    # rãnh và chân hình nổi đọng lớp sẫm; chỗ cao được đánh bóng nên sáng
    cav = np.clip((blur(h, 15) - h) * 13, 0, 1) * 0.86
    mix = np.clip(np.maximum(cav, dark * 0.95), 0, 1)[..., None]
    r_, t_, g_ = np.clip(blur(relief, 3), 0, 1)[..., None], np.clip(blur(tone, 3), 0, 1)[..., None], gem[..., None]
    body = base * (1 - t_) + accent * t_
    col = (ground * (1 - r_) + body * r_) * (1 - mix) + patina * mix
    family = next(f for f in GEM if f in FAMILY.get(key, key))
    col = col * (1 - g_) + np.array(GEM[family], np.float32) * g_
    # mép cao bị mài mòn nên sáng hơn; mặt kim loại xỉn không đều
    edge_ = np.clip((h - blur(h, 9)) * 16, 0, 1)[..., None]
    col = col * (1 + 0.55 * edge_ * (1 - g_))
    spots = blur(np.random.default_rng(7).standard_normal(h.shape), 13)
    spots = spots / np.abs(spots).max()
    col = col * (1 + 0.16 * spots[..., None] * (1 - g_))
    rough = 0.05 * spots + (0.44 * (1 - relief) + 0.33 * relief + 0.28 * mix[..., 0]) * (1 - gem) + 0.12 * gem
    return col, rough, (1 - 0.5 * dark) * (1 - gem)
