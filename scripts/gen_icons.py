#!/usr/bin/env python3
"""Generate Lingji app icons for Windows (.ico) and Android (mipmap PNGs)."""
from PIL import Image, ImageDraw
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PINE = (31, 46, 41, 255)
ACCENT = (217, 81, 43, 255)
ACCENT_DEEP = (176, 62, 29, 255)
CREAM = (244, 239, 227, 255)


def draw_icon(size: int, rounded: bool = True, circle: bool = False) -> Image.Image:
    scale = 4
    s = size * scale
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0) if rounded or circle else PINE)
    d = ImageDraw.Draw(img)
    if circle:
        d.ellipse([0, 0, s - 1, s - 1], fill=PINE)
        pad = int(s * 0.17)
        d.ellipse([pad, pad, s - pad, s - pad], fill=ACCENT)
        inner = int(s * 0.17)
    elif rounded:
        r = int(s * 0.24)
        d.rounded_rectangle([0, 0, s - 1, s - 1], radius=r, fill=PINE)
        pad = int(s * 0.13)
        d.rounded_rectangle([pad, pad, s - 1 - pad, s - 1 - pad], radius=int(s * 0.18), fill=ACCENT)
        inner = pad
    else:
        pad = int(s * 0.13)
        d.rounded_rectangle([pad, pad, s - 1 - pad, s - 1 - pad], radius=int(s * 0.2), fill=ACCENT)
        inner = pad
    # subtle vertical accent gradient by overlaying darker bottom half on the orange plate
    plate_top = inner
    plate_bottom = s - inner
    grad = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grad)
    for y in range(plate_top, plate_bottom):
        t = (y - plate_top) / max(1, plate_bottom - plate_top)
        col = tuple(int(ACCENT[i] * (1 - t) + ACCENT_DEEP[i] * t) for i in range(3)) + (255,)
        gd.line([(0, y), (s, y)], fill=col)
    mask = Image.new("L", (s, s), 0)
    md = ImageDraw.Draw(mask)
    if circle:
        md.ellipse([pad, pad, s - pad, s - pad], fill=255)
    else:
        md.rounded_rectangle([pad, pad, s - 1 - pad, s - 1 - pad], radius=int(s * 0.18), fill=255)
    img.paste(grad, (0, 0), mask)
    d = ImageDraw.Draw(img)

    # waveform bars
    bars = [0.34, 0.56, 0.84, 0.60, 0.36]
    bar_w = int(s * 0.062)
    gap = int(s * 0.045)
    total = len(bars) * bar_w + (len(bars) - 1) * gap
    x = (s - total) // 2
    cy = s // 2
    max_h = s * 0.44
    for f in bars:
        h = int(max_h * f)
        d.rounded_rectangle([x, cy - h // 2, x + bar_w, cy + h // 2], radius=bar_w // 2, fill=CREAM)
        x += bar_w + gap
    return img.resize((size, size), Image.LANCZOS)


def main():
    win_dir = os.path.join(ROOT, "platforms", "windows", "Lingji.Windows")
    os.makedirs(win_dir, exist_ok=True)
    ico_path = os.path.join(win_dir, "lingji.ico")
    base = draw_icon(256, rounded=True)
    base.save(ico_path, format="ICO", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    print("wrote", ico_path)

    res = os.path.join(ROOT, "platforms", "android", "app", "src", "main", "res")
    densities = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for d, px in densities.items():
        folder = os.path.join(res, f"mipmap-{d}")
        os.makedirs(folder, exist_ok=True)
        draw_icon(px, rounded=False).save(os.path.join(folder, "ic_launcher.png"))
        draw_icon(px, circle=True).save(os.path.join(folder, "ic_launcher_round.png"))
    # Play Store style 512 icon for reference
    docs = os.path.join(ROOT, "docs")
    draw_icon(512, rounded=False).save(os.path.join(docs, "icon-512.png"))
    print("wrote Android mipmaps and docs/icon-512.png")


if __name__ == "__main__":
    main()
