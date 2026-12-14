#!/usr/bin/env python3
"""Draw the MacPick mark: one warm monogram on near-black, nothing else."""

import os
from PIL import Image, ImageDraw

SIZE = 1024
BG = (27, 27, 25, 255)
MARK = (244, 241, 232, 255)

image = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
draw = ImageDraw.Draw(image)

# The icon is deliberately flat: one field, one line.
draw.rounded_rectangle((82, 82, 942, 942), radius=208, fill=BG)

points = [(312, 700), (312, 340), (512, 548), (712, 340), (712, 700)]
width = 42
draw.line(points, fill=MARK, width=width, joint="curve")

# Pillow squares off line ends; round them by hand.
for x, y in (points[0], points[-1]):
    draw.ellipse(
        (x - width // 2, y - width // 2, x + width // 2, y + width // 2),
        fill=MARK,
    )

outdir = "Resources/AppIcon.iconset"
os.makedirs(outdir, exist_ok=True)
for size, names in {
    16: ["icon_16x16.png"],
    32: ["icon_16x16@2x.png", "icon_32x32.png"],
    64: ["icon_32x32@2x.png"],
    128: ["icon_128x128.png"],
    256: ["icon_128x128@2x.png", "icon_256x256.png"],
    512: ["icon_256x256@2x.png", "icon_512x512.png"],
    1024: ["icon_512x512@2x.png"],
}.items():
    resized = image.resize((size, size), Image.LANCZOS)
    for name in names:
        resized.save(os.path.join(outdir, name), "PNG")

image.save("Resources/AppIcon-1024.png", "PNG")
print("wrote iconset and 1024 png")
