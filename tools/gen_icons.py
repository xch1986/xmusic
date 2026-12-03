# -*- coding: utf-8 -*-
"""生成 LunaTV Shell 启动图标（深蓝紫底 + 月牙 + 星点），无需外部素材。"""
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
BG = (26, 22, 58, 255)


def make(size):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, size - 1, size - 1], radius=int(size * 0.22), fill=BG)

    cx, cy = size * 0.47, size * 0.47
    r = size * 0.27
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 255, 255, 255))
    d.ellipse([cx - r * 0.45, cy - r * 1.15, cx + r * 1.55, cy + r * 0.85], fill=BG)

    sr = size * 0.045
    sx, sy = size * 0.76, size * 0.24
    d.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=(255, 214, 102, 255))

    return img


for folder, s in SIZES.items():
    path = os.path.join(ROOT, "app", "src", "main", "res", folder)
    os.makedirs(path, exist_ok=True)
    img = make(s)
    img.save(os.path.join(path, "ic_launcher.png"))
    img.save(os.path.join(path, "ic_launcher_round.png"))

print("icons generated")
