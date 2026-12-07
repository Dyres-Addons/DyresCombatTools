"""Draw the swing timer's rounded Tactical frame. Python 3, standard library only.

Two 32 x 32, 32-bit TGAs, white with alpha, so Swing.lua tints them with
SetVertexColor and draws them as 9-slices (Texture:SetTextureSliceMargins):

- Textures/TacticalFill.tga: a filled rounded rectangle (the box's background).
- Textures/TacticalEdge.tga: the same shape's outline, STROKE pixels wide (the
  box's border, green or red by range).

Each pixel is the coverage of a rounded rectangle's signed distance field,
supersampled SUPERSAMPLE x SUPERSAMPLE times, so the output is deterministic.
Our own art (Dyre, 2026-12-06: "The "tactical" skin with the red border; it's
corners need to be rounded"); nothing is copied. Run it with no arguments to
write the files, or with --check to compare them with the committed files.
"""

import argparse
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
SIZE = 32
# The corner radius and the border's width, in pixels at 100% size.
RADIUS = 6
STROKE = 2
# Swing.lua's slice margins (TACTICAL_SLICE): the corner part of each side.
SLICE = 8
SUPERSAMPLE = 4
FILES = {"fill": "Textures/TacticalFill.tga", "edge": "Textures/TacticalEdge.tga"}


def rounded_distance(x, y):
    """Signed distance from (x, y) to the edge of the rounded square: below 0 inside."""
    half = SIZE / 2
    qx = abs(x - half) - (half - RADIUS)
    qy = abs(y - half) - (half - RADIUS)
    outside = (max(qx, 0.0) ** 2 + max(qy, 0.0) ** 2) ** 0.5
    return outside + min(max(qx, qy), 0.0) - RADIUS


def coverage(px, py, inside):
    hits = 0
    for sy in range(SUPERSAMPLE):
        for sx in range(SUPERSAMPLE):
            x = px + (sx + 0.5) / SUPERSAMPLE
            y = py + (sy + 0.5) / SUPERSAMPLE
            if inside(rounded_distance(x, y)):
                hits += 1
    return round(255 * hits / (SUPERSAMPLE * SUPERSAMPLE))


def shapes():
    return {
        "fill": lambda d: d <= 0,
        "edge": lambda d: -STROKE < d <= 0,
    }


def tga(alpha_rows):
    """An uncompressed 32-bit TGA, top-left origin, white pixels with this alpha."""
    header = bytearray(18)
    header[2] = 2
    header[12:14] = SIZE.to_bytes(2, "little")
    header[14:16] = SIZE.to_bytes(2, "little")
    header[16] = 32
    header[17] = 0x28
    pixels = bytearray()
    for row in alpha_rows:
        for alpha in row:
            pixels += bytes((255, 255, 255, alpha))
    return bytes(header) + bytes(pixels)


def render():
    images = {}
    for key, inside in shapes().items():
        rows = [[coverage(x, y, inside) for x in range(SIZE)] for y in range(SIZE)]
        images[FILES[key]] = tga(rows)
    return images


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="compare with the committed files; write nothing")
    args = parser.parse_args(argv)
    images = render()
    if args.check:
        stale = [name for name, data in images.items() if (ROOT / name).read_bytes() != data]
        for name in stale:
            print(f"{name} is not this script's output", file=sys.stderr)
        return 1 if stale else 0
    for name, data in images.items():
        (ROOT / name).write_bytes(data)
        print(f"wrote {name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
