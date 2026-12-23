#!/usr/bin/env python3
"""Deterministic baker for the Dual-Grid 4x4 RG16 SDF Mask Atlas (512x512).

Layout:
  - Atlas size: 512x512 pixels (4x4 grid of 128x128 tile slots)
  - Inner mask: 124x124 pixels surrounded by a 2px clamped gutter on all 4 sides
  - Format: RG16 little-endian unsigned 16-bit normalized (4 bytes/pixel = 1,048,576 bytes)
    * Channel R: organic curved Euclidean SDF (0.5 = 32768 = zero-contour)
    * Channel G: crisp 45/90-degree beveled architectural SDF (0.5 = 32768 = zero-contour)
  - Bit order (frozen contract): TL = 1, TR = 2, BL = 4, BR = 8
  - Saddle cases (0110 = 6, 1001 = 9): disjoint union of opposite corner lobes with
    a clean separation channel through the cell center (0.5, 0.5).

Outputs:
  - assets/tiles/sdf_atlas_rg16.bin
  - assets/tiles/sdf_atlas_preview.png
  - assets/tiles/sdf_atlas_manifest.lua
"""

import math
import os
import struct
from PIL import Image

ATLAS_SIZE = 512
GRID_COUNT = 4
SLOT_SIZE = 128
GUTTER = 2
INNER_SIZE = SLOT_SIZE - 2 * GUTTER

MASK_TL = 1
MASK_TR = 2
MASK_BL = 4
MASK_BR = 8


def clamp01(v: float) -> float:
    if v < 0.0:
        return 0.0
    if v > 1.0:
        return 1.0
    return v


def sd_corner_organic(u: float, v: float, cx: float, cy: float) -> float:
    dx = u - cx
    dy = v - cy
    return 0.5 - math.sqrt(dx * dx + dy * dy)


def sd_corner_bevel(u: float, v: float, cx: float, cy: float) -> float:
    return 0.5 - (abs(u - cx) + abs(v - cy))


def eval_mask_sdf(mask: int, u: float, v: float, organic: bool) -> float:
    """Returns signed distance in [-0.5, +0.5] with 0.0 on the zero-contour.

    All 16 masks guarantee exact C0 continuity along all four shared edges
    (u=0, u=1, v=0, v=1) and pass through edge midpoints at sd = 0.0.
    """
    corner_fn = sd_corner_organic if organic else sd_corner_bevel

    if mask == 0:
        return -0.5
    if mask == 15:
        return 0.5

    # Single active corner
    if mask == MASK_TL:
        return corner_fn(u, v, 0.0, 0.0)
    if mask == MASK_TR:
        return corner_fn(u, v, 1.0, 0.0)
    if mask == MASK_BL:
        return corner_fn(u, v, 0.0, 1.0)
    if mask == MASK_BR:
        return corner_fn(u, v, 1.0, 1.0)

    # Full edges (exact straight midline)
    if mask == (MASK_TL | MASK_TR):
        return 0.5 - v
    if mask == (MASK_BL | MASK_BR):
        return v - 0.5
    if mask == (MASK_TL | MASK_BL):
        return 0.5 - u
    if mask == (MASK_TR | MASK_BR):
        return u - 0.5

    # Saddle cases: disjoint opposite corner lobes with clean central channel
    if mask == (MASK_TR | MASK_BL):
        return max(corner_fn(u, v, 1.0, 0.0), corner_fn(u, v, 0.0, 1.0))
    if mask == (MASK_TL | MASK_BR):
        return max(corner_fn(u, v, 0.0, 0.0), corner_fn(u, v, 1.0, 1.0))

    # Three active corners: exact negated complement of the single missing corner
    inv = 15 ^ mask
    if inv == MASK_TL:
        return -corner_fn(u, v, 0.0, 0.0)
    if inv == MASK_TR:
        return -corner_fn(u, v, 1.0, 0.0)
    if inv == MASK_BL:
        return -corner_fn(u, v, 0.0, 1.0)
    if inv == MASK_BR:
        return -corner_fn(u, v, 1.0, 1.0)

    return 0.0


def bake_atlas(out_dir: str) -> None:
    os.makedirs(out_dir, exist_ok=True)
    raw = bytearray(ATLAS_SIZE * ATLAS_SIZE * 4)  # RG16 = 4 bytes/pixel
    preview = Image.new("RGB", (ATLAS_SIZE, ATLAS_SIZE))
    preview_px = preview.load()

    pack_into = struct.pack_into
    for mask in range(16):
        col = mask % GRID_COUNT
        row = mask // GRID_COUNT
        ox = col * SLOT_SIZE
        oy = row * SLOT_SIZE
        for py in range(SLOT_SIZE):
            # Clamp gutter pixels to the inner [0, 1] domain
            iy = min(max(py - GUTTER, 0), INNER_SIZE - 1)
            v = (iy + 0.5) / INNER_SIZE
            ay = oy + py
            row_off = ay * ATLAS_SIZE
            for px in range(SLOT_SIZE):
                ix = min(max(px - GUTTER, 0), INNER_SIZE - 1)
                u = (ix + 0.5) / INNER_SIZE
                ax = ox + px

                r_val = clamp01(0.5 + eval_mask_sdf(mask, u, v, True))
                g_val = clamp01(0.5 + eval_mask_sdf(mask, u, v, False))

                r16 = int(round(r_val * 65535.0))
                g16 = int(round(g_val * 65535.0))
                byte_off = (row_off + ax) * 4
                pack_into("<HH", raw, byte_off, r16, g16)

                # Preview highlights zero-contour (0.5) in blue
                contour = 1.0 - min(1.0, abs(r_val - 0.5) * 40.0)
                preview_px[ax, ay] = (
                    int(round(r_val * 255.0)),
                    int(round(g_val * 255.0)),
                    int(round(contour * 255.0)),
                )

    bin_path = os.path.join(out_dir, "sdf_atlas_rg16.bin")
    with open(bin_path, "wb") as f:
        f.write(raw)

    png_path = os.path.join(out_dir, "sdf_atlas_preview.png")
    preview.save(png_path)

    manifest_path = os.path.join(out_dir, "sdf_atlas_manifest.lua")
    with open(manifest_path, "w", encoding="utf-8") as f:
        f.write(
            f"""-- Auto-generated by scripts/bake_sdf_atlas.py. Do not edit manually.
return {{
    rawPath = "assets/tiles/sdf_atlas_rg16.bin",
    previewPath = "assets/tiles/sdf_atlas_preview.png",
    format = "rg16",
    atlasSize = {ATLAS_SIZE},
    gridCount = {GRID_COUNT},
    slotSize = {SLOT_SIZE},
    gutter = {GUTTER},
    innerSize = {INNER_SIZE},
    maskBits = {{ TL = 1, TR = 2, BL = 4, BR = 8 }},
}}
"""
        )

    print(
        f"Baked RG16 SDF atlas: {bin_path} ({len(raw)} bytes), "
        f"{png_path}, {manifest_path}"
    )


if __name__ == "__main__":
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    bake_atlas(os.path.join(repo_root, "assets", "tiles"))
