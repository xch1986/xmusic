# -*- coding: utf-8 -*-
"""生成 LunaTV Native 启动图标（蓝底 + 播放三角 + 光晕）。"""
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}


def make(size):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, size - 1, size - 1], radius=int(size * 0.22),
                        fill=(18, 32, 60, 255))
    # 播放三角
    cx, cy = size * 0.52, size * 0.5
    r = size * 0.26
    d.polygon([
        (cx - r * 0.55, cy - r),
        (cx - r * 0.55, cy + r),
        (cx + r * 0.85, cy),
    ], fill=(77, 163, 255, 255))
    # 光点
    d.ellipse([size * 0.20, size * 0.18, size * 0.30, size * 0.28],
              fill=(255, 214, 102, 255))
    return img


for folder, s in SIZES.items():
    path = os.path.join(ROOT, "app", "src", "main", "res", folder)
    os.makedirs(path, exist_ok=True)
    img = make(s)
    img.save(os.path.join(path, "ic_launcher.png"))
    img.save(os.path.join(path, "ic_launcher_round.png"))
print("icons generated")
