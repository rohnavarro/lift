"""Draws the app icon: a barbell whose bar is a motion wave. Needs Pillow (installed with matplotlib)."""

import math
from pathlib import Path

from PIL import Image, ImageDraw

SIZE, SCALE = 1024, 4
OUT = Path(__file__).parent.parent / "Shared/Assets.xcassets/AppIcon.appiconset/icon.png"

s = SIZE * SCALE
image = Image.new("RGB", (s, s), "#12151C")
draw = ImageDraw.Draw(image)
u = s / 1024
lime, white = "#C6F432", "#F4F6F8"
for side in (-1, 1):
    for x, half, width in ((262, 190, 74), (350, 120, 60)):
        cx = 512 + side * x
        draw.rounded_rectangle([(cx - width / 2) * u, (512 - half) * u, (cx + width / 2) * u, (512 + half) * u], 30 * u, fill=white)
# Content stays inside the circle that watchOS cuts out of the square.
points = []
for i in range(1201):
    p = i / 1200
    envelope = math.sin(math.pi * p) ** 0.7
    points.append(((262 + 500 * p) * u, (512 - 135 * envelope * math.sin(6 * math.pi * p)) * u))
for x, y in points:
    draw.ellipse([x - 21 * u, y - 21 * u, x + 21 * u, y + 21 * u], fill=lime)
image.resize((SIZE, SIZE), Image.LANCZOS).save(OUT)
