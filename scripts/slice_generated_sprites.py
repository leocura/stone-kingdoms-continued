#!/usr/bin/env python3
"""
Slice the generated 4x3 Stone Kingdoms missing-sprites sheet into individual
game-ready transparent PNGs sized to match existing repository assets.

Usage:
  python3 scripts/slice_generated_sprites.py [path/to/sheet.png]
"""

from __future__ import annotations

import sys
from pathlib import Path
import numpy as np
from PIL import Image

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SHEET = REPO_ROOT / "assets" / "other" / "generated_missing_sprites_sheet.png"

# Row/Col layout (4 columns x 3 rows) with target repo paths and sizing rules:
#   ("max_dim", N) -> scale longest side to N px preserving aspect ratio
#   ("width", N)   -> scale width to N px preserving aspect ratio
SPRITE_SPECS = [
    # Row 0: P0 UI Icons & Gate Overlay
    (0, 0, "assets/ui/fortifications/wooden/wooden_stairs_ab.png", ("max_dim", 64)),
    (0, 1, "assets/ui/gallows_ab.png", ("max_dim", 80)),
    (0, 2, "assets/ui/gibbet_ab.png", ("max_dim", 80)),
    (0, 3, "assets/tiles/generated/large_portcullis_closed.png", ("max_dim", 96)),
    # Row 1: P0/P1 Fire VFX & Moat/Pitch Tiles
    (1, 0, "assets/tiles/generated/building_fire_loop_1.png", ("max_dim", 96)),
    (1, 1, "assets/tiles/generated/building_fire_loop_2.png", ("max_dim", 96)),
    (1, 2, "assets/tiles/generated/moat_trench_tile.png", ("width", 126)),
    (1, 3, "assets/tiles/generated/pitch_ditch_tile.png", ("width", 126)),
    # Row 2: P1 Siege Action-Bar UI Icons
    (2, 0, "assets/ui/siege/siege_catapult_ab.png", ("max_dim", 72)),
    (2, 1, "assets/ui/siege/siege_trebuchet_ab.png", ("max_dim", 72)),
    (2, 2, "assets/ui/siege/siege_ram_ab.png", ("max_dim", 72)),
    (2, 3, "assets/ui/siege/siege_tower_ab.png", ("max_dim", 72)),
]


def find_row_intervals(fg: np.ndarray, expected: int = 3) -> list[tuple[int, int]]:
    row_counts = fg.sum(axis=1)
    empty_y = np.where(row_counts == 0)[0]
    splits = np.where(np.diff(empty_y) > 1)[0]
    bands = [b for b in np.split(empty_y, splits + 1) if len(b) > 5]
    # Keep internal separator bands (not touching top or bottom edges)
    h = fg.shape[0]
    internal = [b for b in bands if b[0] > 50 and b[-1] < h - 50]
    if len(internal) != expected - 1:
        # Fallback to equal division
        step = h // expected
        return [(i * step, (i + 1) * step if i < expected - 1 else h) for i in range(expected)]
    cuts = [0] + [int((b[0] + b[-1]) // 2) for b in internal] + [h]
    return list(zip(cuts[:-1], cuts[1:]))


def find_col_intervals(fg_row: np.ndarray, expected: int = 4) -> list[tuple[int, int]]:
    w = fg_row.shape[1]
    col_counts = fg_row.sum(axis=0)
    # Find the cleanest cut near each expected 1/4, 2/4, 3/4 seam
    cuts = [0]
    for i in range(1, expected):
        approx = int(round(w * i / expected))
        lo = max(0, approx - w // 10)
        hi = min(w, approx + w // 10)
        window = col_counts[lo:hi]
        zero_idx = np.where(window == 0)[0]
        if len(zero_idx) > 0:
            # Pick center of widest contiguous zero run in window
            splits = np.where(np.diff(zero_idx) > 1)[0]
            runs = np.split(zero_idx, splits + 1)
            best = max(runs, key=len)
            cut = lo + int((best[0] + best[-1]) // 2)
        else:
            cut = lo + int(np.argmin(window))
        cuts.append(cut)
    cuts.append(w)
    return list(zip(cuts[:-1], cuts[1:]))


def clean_and_crop(cell: Image.Image, alpha_threshold: int = 16) -> Image.Image:
    arr = np.array(cell.convert("RGBA"))
    # Zero out faint background alpha noise
    mask = arr[:, :, 3] <= alpha_threshold
    arr[mask, 3] = 0
    ys, xs = np.where(arr[:, :, 3] > 0)
    if len(xs) == 0 or len(ys) == 0:
        raise ValueError("Empty cell encountered while slicing sprite sheet.")
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    return Image.fromarray(arr[y0:y1, x0:x1], mode="RGBA")


def resize_sprite(img: Image.Image, rule: tuple[str, int]) -> Image.Image:
    kind, target = rule
    w, h = img.size
    if kind == "max_dim":
        scale = target / max(w, h)
    elif kind == "width":
        scale = target / w
    else:
        raise ValueError(f"Unknown resize rule: {rule}")
    new_w = max(1, int(round(w * scale)))
    new_h = max(1, int(round(h * scale)))
    return img.resize((new_w, new_h), Image.Resampling.LANCZOS)


def main() -> int:
    sheet_path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_SHEET
    if not sheet_path.exists():
        print(f"Error: sprite sheet not found at {sheet_path}", file=sys.stderr)
        return 1

    sheet = Image.open(sheet_path).convert("RGBA")
    arr = np.array(sheet)
    fg = arr[:, :, 3] > 16

    row_intervals = find_row_intervals(fg, expected=3)
    col_intervals_by_row = [
        find_col_intervals(fg[y0:y1, :], expected=4) for (y0, y1) in row_intervals
    ]

    print(f"Slicing {sheet_path} ({sheet.width}x{sheet.height})...")
    for r, c, rel_out, rule in SPRITE_SPECS:
        y0, y1 = row_intervals[r]
        x0, x1 = col_intervals_by_row[r][c]
        cell = sheet.crop((x0, y0, x1, y1))
        cropped = clean_and_crop(cell)
        final_img = resize_sprite(cropped, rule)

        out_path = REPO_ROOT / rel_out
        out_path.parent.mkdir(parents=True, exist_ok=True)
        final_img.save(out_path, format="PNG", optimize=True)
        print(
            f"  [R{r+1}C{c+1}] {rel_out} "
            f"(raw {cropped.width}x{cropped.height} -> {final_img.width}x{final_img.height})"
        )

    print(f"Done: exported {len(SPRITE_SPECS)} sprites.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
