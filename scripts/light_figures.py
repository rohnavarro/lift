"""Cuts the sheets of the 3D exercises (white ground, start and end side by side) into Figures/light, with no ground.

python3 scripts/light_figures.py FOLDER_WITH_ID.png  (needs pillow and numpy; Figures/README.md says how to make the sheets)
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image

out = Path(__file__).parent.parent / "Figures/light"
out.mkdir(exist_ok=True)
for sheet in sorted(Path(sys.argv[1]).glob("*.png")):
    image = np.asarray(Image.open(sheet).convert("RGB"), dtype=float) / 255
    width = image.shape[1] // 2
    for index in range(2):
        half = image[:, index * width:(index + 1) * width]
        # The least ink that, over white, gives the same color back.
        alpha = 1 - half.min(axis=2, keepdims=True)
        alpha[alpha < 0.02] = 0
        color = np.where(alpha > 0, (half - (1 - alpha)) / np.maximum(alpha, 1e-6), 0).clip(0, 1)
        rgba = (np.concatenate([color, alpha], axis=2) * 255).round().astype("uint8")
        Image.fromarray(rgba).save(out / f"{sheet.stem}-{index}.webp", quality=72, alpha_quality=80, method=6)
