"""Generate the original 256-pixel shared bio-recovery suit atlas."""
from pathlib import Path
from random import Random
from PIL import Image, ImageDraw, ImageFont
import math


ROOT = Path(__file__).resolve().parent
rng = Random(717)
atlas = Image.new("RGB", (256, 256))


def material(rect, base, grain=6, edge_wear=0):
    x, y, w, h = rect
    tile = Image.new("RGB", (w, h))
    pixels = tile.load()
    clusters = [[rng.randint(-grain, grain) for _ in range((w + 7) // 8)]
                for _ in range((h + 7) // 8)]
    for v in range(h):
        for u in range(w):
            noise = clusters[v // 8][u // 8] + rng.randint(-grain // 2, grain // 2)
            edge = min(v, h - v - 1)
            if edge < edge_wear:
                noise -= int((edge_wear - edge) * 0.8)
            pixels[u, v] = tuple(max(0, min(255, c + noise)) for c in base)
    draw = ImageDraw.Draw(tile)
    for _ in range(12 if w >= 128 else 5):
        u = rng.randrange(2, w - 3)
        v = rng.choice([rng.randrange(2, max(4, h // 4)), rng.randrange(h * 3 // 4, h - 2)])
        shade = tuple(max(0, c - rng.randint(9, 19)) for c in base)
        draw.line((u, v, min(w - 2, u + rng.randrange(1, 5)), v + rng.randrange(0, 2)), fill=shade)
    if w == 128:
        # A bonded seam with rubbed edges and shadow under the folded ends.
        for u in (3, w - 5):
            draw.line((u, 0, u, h - 1), fill=tuple(int(c*.68) for c in base), width=2)
            draw.line((u+2, 0, u+2, h-1), fill=tuple(c+8 for c in base))
        for v in (7, h - 10):
            draw.line((0, v, w-1, v), fill=tuple(int(c*.74) for c in base))
    atlas.paste(tile, (x, y))


material((0, 0, 128, 128), (177, 138, 50), 7, 11)
material((128, 0, 128, 128), (51, 54, 56), 5, 12)
material((0, 128, 64, 64), (32, 34, 35), 4, 8)
material((64, 128, 64, 64), (41, 40, 39), 5, 9)
material((0, 192, 64, 64), (80, 82, 78), 7, 5)
material((64, 192, 64, 64), (203, 197, 164), 3, 5)
material((128, 192, 64, 64), (50, 51, 49), 4, 8)
material((192, 192, 64, 64), (128, 99, 38), 4, 5)
material((128, 128, 64, 64), (171, 128, 40), 4, 6)
material((192, 128, 64, 64), (162, 126, 48), 3, 6)

# Industrial biohazard patch, drawn as a simple three-lobed stencil.
draw = ImageDraw.Draw(atlas)
draw.rectangle((130, 130, 189, 189), outline=(55, 46, 25), width=2)
center = (160, 160)
ink = (29, 28, 24)
for angle in (270, 30, 150):
    a = math.radians(angle)
    x = int(center[0] + math.cos(a) * 12)
    y = int(center[1] + math.sin(a) * 12)
    draw.ellipse((x-13, y-13, x+13, y+13), fill=ink)
    draw.ellipse((x-8, y-8, x+8, y+8), fill=(171, 128, 40))
draw.ellipse((153, 153, 167, 167), fill=ink)
draw.ellipse((157, 157, 163, 163), fill=(171, 128, 40))

try:
    symbol_font = ImageFont.truetype("seguisym.ttf", 52)
    # Prefer the conventional biohazard symbol wherever the operating system supplies it.
    draw.rectangle((132, 132, 187, 187), fill=(171, 128, 40))
    draw.text((160, 160), "☣", font=symbol_font, fill=ink, anchor="mm")
except OSError:
    pass

# Pixel-number employee plate; the exact seven-segment-like shape remains legible at a distance.
draw.rectangle((194, 130, 253, 189), outline=(65, 53, 28), width=2)
digits = [
    ["111", "101", "101", "101", "111"],
    ["111", "001", "010", "010", "010"],
]
for i, digit in enumerate(digits):
    for yy, row in enumerate(digit):
        for xx, pixel in enumerate(row):
            if pixel == "1":
                u, v = 201 + 25 * i + xx * 6, 145 + yy * 6
                draw.rectangle((u, v, u + 5, v + 5), fill=(29, 28, 24))

atlas.save(ROOT / "bio_recovery_atlas.png", optimize=True)
print("Bio recovery atlas: 256 x 256")
