#!/usr/bin/env python3
"""Procedural pixel-art terrain atlas packer for Stone Kingdoms Continued (Pass C).

Generates:
  - assets/tiles/terrain_v2_atlas.png  (1024x1024 RGBA, 1 px extruded gutter per tile)
  - assets/tiles/terrain_v2_manifest.lua (Lua manifest with exact pixel UVs)

Deterministic output (seeded RNG), 100% copyright-clean, and exact 2:1 isometric
32x16 diamond geometry (256-pixel exact plane tiling with zero gaps or overlap).
"""

from __future__ import annotations

import math
import os
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np
from PIL import Image, ImageFilter

ATLAS_SIZE = 1024
DETAIL_ATLAS_W = 1024
DETAIL_ATLAS_H = 512
MATERIAL_SIZE = 256
GUTTER = 1

REPO_ROOT = Path(__file__).resolve().parent.parent
SOURCES_DIR = REPO_ROOT / "assets" / "tiles" / "terrain_v2_sources"
OUT_PNG = REPO_ROOT / "assets" / "tiles" / "terrain_v2_atlas.png"
OUT_DETAIL_PNG = REPO_ROOT / "assets" / "tiles" / "terrain_v2_detail_atlas.png"
OUT_CONTACT_AO_PNG = REPO_ROOT / "assets" / "tiles" / "terrain_v2_sprite_contact_ao.png"
OUT_MACRO_CLOUD_PNG = REPO_ROOT / "assets" / "tiles" / "terrain_v2_macro_cloud.png"
OUT_LUT_DIR = REPO_ROOT / "assets" / "tiles"
OUT_LUA = REPO_ROOT / "assets" / "tiles" / "terrain_v2_manifest.lua"


def make_diamond_mask(w: int = 32, h: int = 16) -> np.ndarray:
    """Exact 256-pixel 32x16 isometric diamond mask that partitions Z^2 under (+16,+8) and (-16,+8)."""
    mask = np.zeros((h, w), dtype=bool)
    for y in range(h):
        ry = y if y < h // 2 else (h - 1 - y)
        x0 = 15 - 2 * ry
        x1 = 16 + 2 * ry
        mask[y, x0 : x1 + 1] = True
    return mask


DIAMOND_MASK = make_diamond_mask(32, 16)

# Bayer 4x4 ordered dithering threshold matrix normalized to [0, 1)
BAYER4 = (
    np.array(
        [
            [0, 8, 2, 10],
            [12, 4, 14, 6],
            [3, 11, 1, 9],
            [15, 7, 13, 5],
        ],
        dtype=np.float32,
    )
    / 16.0
)


def hex_rgb(code: str) -> Tuple[int, int, int]:
    code = code.lstrip("#")
    return (int(code[0:2], 16), int(code[2:4], 16), int(code[4:6], 16))


def make_ground_tile(
    palette: List[Tuple[int, int, int]],
    seed: int,
    tuft_color: Tuple[int, int, int] | None = None,
    pebble_color: Tuple[int, int, int] | None = None,
    tuft_density: float = 0.06,
    pebble_density: float = 0.0,
) -> np.ndarray:
    """Synthesize one 32x16 medieval pixel-art isometric ground diamond."""
    rng = np.random.default_rng(seed)
    img = np.zeros((16, 32, 4), dtype=np.uint8)

    # Low-frequency smooth patch variation + crisp pixel noise
    yy, xx = np.mgrid[0:16, 0:32].astype(np.float32)
    phase_x = float(rng.uniform(0, 6.28))
    phase_y = float(rng.uniform(0, 6.28))
    wave = (
        np.sin(xx * 0.35 + phase_x) * 0.5
        + np.cos(yy * 0.55 + phase_y) * 0.5
        + np.sin((xx + yy * 2.0) * 0.25 + phase_x * 0.7) * 0.35
    )
    noise = rng.normal(0.0, 0.35, size=(16, 32)).astype(np.float32)
    field = wave * 0.55 + noise
    # Quantize to palette indices
    norm = np.clip((field + 1.4) / 2.8, 0.0, 0.999)
    idx = (norm * len(palette)).astype(np.int32)

    pal_arr = np.array(palette, dtype=np.uint8)
    rgb = pal_arr[idx]

    # Subtle medieval pixel-art grass tufts (2-pixel vertical accent)
    if tuft_color is not None and tuft_density > 0.0:
        t_roll = rng.random((16, 32))
        for y in range(1, 15):
            for x in range(1, 31):
                if DIAMOND_MASK[y, x] and t_roll[y, x] < tuft_density:
                    rgb[y, x] = tuft_color
                    if DIAMOND_MASK[y - 1, x]:
                        # Slightly lighter tip
                        rgb[y - 1, x] = np.clip(
                            np.array(tuft_color, dtype=np.int32) + 14, 0, 255
                        ).astype(np.uint8)

    # Subtle pebbles / rock flecks
    if pebble_color is not None and pebble_density > 0.0:
        p_roll = rng.random((16, 32))
        for y in range(1, 15):
            for x in range(1, 31):
                if DIAMOND_MASK[y, x] and p_roll[y, x] < pebble_density:
                    rgb[y, x] = pebble_color
                    if x + 1 < 32 and DIAMOND_MASK[y, x + 1] and p_roll[y, x] < pebble_density * 0.5:
                        rgb[y, x + 1] = np.clip(
                            np.array(pebble_color, dtype=np.int32) - 18, 0, 255
                        ).astype(np.uint8)

    img[:, :, :3] = rgb
    img[:, :, 3] = np.where(DIAMOND_MASK, 255, 0).astype(np.uint8)
    return img


def make_water_tile(palette: List[Tuple[int, int, int]], seed: int, glint: bool = True) -> np.ndarray:
    """Synthesize one 32x16 water diamond with richer blue-teal gradient and ripple bands."""
    rng = np.random.default_rng(seed)
    img = np.zeros((16, 32, 4), dtype=np.uint8)
    yy, xx = np.mgrid[0:16, 0:32].astype(np.float32)
    phase = float(rng.uniform(0, 6.28))
    ripple = (
        np.sin(xx * 0.45 + yy * 0.25 + phase) * 0.55
        + np.cos(xx * 0.22 - yy * 0.65 + phase * 1.3) * 0.45
        + rng.normal(0.0, 0.16, size=(16, 32))
    )
    norm = np.clip((ripple + 1.1) / 2.2, 0.0, 0.999)
    pal_arr = np.array(palette, dtype=np.uint8)
    rgb = pal_arr[(norm * len(palette)).astype(np.int32)]

    if glint:
        # Subtle horizontal specular ripple highlights
        for _ in range(3):
            ry = int(rng.integers(3, 13))
            rx = int(rng.integers(6, 23))
            length = int(rng.integers(2, 5))
            for dx in range(length):
                if rx + dx < 32 and DIAMOND_MASK[ry, rx + dx]:
                    rgb[ry, rx + dx] = np.clip(
                        rgb[ry, rx + dx].astype(np.int32) + np.array([18, 28, 30]), 0, 255
                    ).astype(np.uint8)

    img[:, :, :3] = rgb
    img[:, :, 3] = np.where(DIAMOND_MASK, 255, 0).astype(np.uint8)
    return img


def _diamond_edge_distances() -> Dict[str, np.ndarray]:
    """Compute normalized inward distance [0..1] from each of the 4 cardinal edges of a 32x16 diamond.

    Isometric mapping:
      N (gx, gy-1) -> top-right edge:    (x - 15.5)/16 - (y - 7.5)/8  near +1
      E (gx+1, gy) -> bottom-right edge: (x - 15.5)/16 + (y - 7.5)/8  near +1
      S (gx, gy+1) -> bottom-left edge: -(x - 15.5)/16 + (y - 7.5)/8  near +1
      W (gx-1, gy) -> top-left edge:    -(x - 15.5)/16 - (y - 7.5)/8  near +1
    """
    yy, xx = np.mgrid[0:16, 0:32].astype(np.float32)
    u = (xx - 15.5) / 15.5
    v = (yy - 7.5) / 7.5
    return {
        "N": np.clip(1.0 - (u - v), 0.0, 2.0) * 0.5,
        "E": np.clip(1.0 - (u + v), 0.0, 2.0) * 0.5,
        "S": np.clip(1.0 - (-u + v), 0.0, 2.0) * 0.5,
        "W": np.clip(1.0 - (-u - v), 0.0, 2.0) * 0.5,
    }


EDGE_DIST = _diamond_edge_distances()


def make_transition_mask(bitmask: int) -> np.ndarray:
    """Create a 32x16 smooth organic feathered transition alpha mask for cardinal bitmask 0..15.

    Bits: N=1, E=2, S=4, W=8.
    White RGB (255,255,255) with smoothstep-feathered continuous alpha (0..255)
    for depth-tested alpha-blended biome transitions without hard diamond edges.
    """
    img = np.zeros((16, 32, 4), dtype=np.uint8)
    if bitmask == 0:
        return img

    yy, xx = np.mgrid[0:16, 0:32].astype(np.float32)
    # Multi-frequency organic wobble so biome edges meander naturally
    wobble = (
        np.sin(xx * 0.65 + bitmask * 1.1) * 0.075
        + np.cos(yy * 0.95 - bitmask * 0.7) * 0.075
        + np.sin((xx + yy) * 0.42 + bitmask * 0.5) * 0.045
    )

    strength = np.zeros((16, 32), dtype=np.float32)
    for bit, key in ((1, "N"), (2, "E"), (4, "S"), (8, "W")):
        if bitmask & bit:
            d = np.maximum(0.0, EDGE_DIST[key] + wobble)
            # Soft feather across ~56% of the diamond inward from the edge
            t = np.clip(1.0 - d / 0.56, 0.0, 1.0)
            edge_w = t * t * (3.0 - 2.0 * t)
            strength = np.maximum(strength, edge_w)

    alpha = np.where(DIAMOND_MASK, np.clip(strength * 255.0, 0, 255), 0).astype(np.uint8)
    img[:, :, :3] = 255
    img[:, :, 3] = alpha
    return img


def make_inner_corner_mask(corner: str) -> np.ndarray:
    """Create a 32x16 smooth feathered inner-corner transition mask for NE, SE, SW, or NW."""
    img = np.zeros((16, 32, 4), dtype=np.uint8)
    yy, xx = np.mgrid[0:16, 0:32].astype(np.float32)
    tips = {
        "NE": (30.5, 7.5),
        "SE": (15.5, 15.0),
        "SW": (0.5, 7.5),
        "NW": (15.5, 0.0),
    }
    tx, ty = tips[corner]
    dist = np.sqrt(((xx - tx) / 10.0) ** 2 + ((yy - ty) / 5.2) ** 2)
    t = np.clip(1.0 - dist, 0.0, 1.0)
    strength = t * t * (3.0 - 2.0 * t)
    alpha = np.where(DIAMOND_MASK, np.clip(strength * 255.0, 0, 255), 0).astype(np.uint8)
    img[:, :, :3] = 255
    img[:, :, 3] = alpha
    return img


def make_water_foam_mask(bitmask: int) -> np.ndarray:
    """Create a 32x16 shoreline foam overlay for water tiles bordering dry land (N=1, E=2, S=4, W=8)."""
    img = np.zeros((16, 32, 4), dtype=np.uint8)
    if bitmask == 0:
        return img

    yy, xx = np.mgrid[0:16, 0:32].astype(np.float32)
    wobble = np.sin(xx * 0.8 + yy * 0.6 + bitmask) * 0.04
    strength = np.zeros((16, 32), dtype=np.float32)
    for bit, key in ((1, "N"), (2, "E"), (4, "S"), (8, "W")):
        if bitmask & bit:
            d = EDGE_DIST[key] + wobble
            edge_w = np.clip(1.0 - d / 0.24, 0.0, 1.0)
            strength = np.maximum(strength, edge_w)

    bayer = np.tile(BAYER4, (4, 8))
    # Bright foam crest right at the shore + lighter froth slightly inward
    crest = DIAMOND_MASK & (strength > 0.58)
    froth = DIAMOND_MASK & (strength > (bayer * 0.65 + 0.18)) & (~crest)
    img[crest] = np.array([224, 240, 244, 235], dtype=np.uint8)
    img[froth] = np.array([174, 214, 224, 175], dtype=np.uint8)
    return img


def make_cliff_strata(
    side: str,
    seed: int,
    iron_vein: bool = False,
) -> np.ndarray:
    """Create a seamlessly vertically tileable 16x32 stratified rock cliff face.

    Lifted rock shadow floor (#2e2a23 - #464037), crisp horizontal strata & vertical fissures.
    """
    rng = np.random.default_rng(seed)
    h, w = 32, 16
    img = np.zeros((h, w, 4), dtype=np.uint8)

    if side == "left":
        # Cool shadow-side rock palette (lifted floor #2e2a23..#635d54)
        palette = [
            hex_rgb("#2e2a23"),
            hex_rgb("#3b3730"),
            hex_rgb("#48433b"),
            hex_rgb("#575249"),
            hex_rgb("#686258"),
        ]
    else:
        # Warm sun-side rock palette (#464037..#8a7e6d)
        palette = [
            hex_rgb("#464037"),
            hex_rgb("#585045"),
            hex_rgb("#6b6254"),
            hex_rgb("#7d7262"),
            hex_rgb("#918471"),
        ]

    pal_arr = np.array(palette, dtype=np.uint8)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)

    # Periodic in y (period = 32) so vertical tiling has ZERO seam!
    theta = (yy / h) * 2.0 * math.pi
    strata = (
        np.sin(theta * 3.0 + float(rng.uniform(0, 6.28))) * 0.55
        + np.sin(theta * 6.0 + xx * 0.25 + float(rng.uniform(0, 6.28))) * 0.30
        + np.cos(xx * 0.45 + float(rng.uniform(0, 6.28))) * 0.20
        + rng.normal(0.0, 0.22, size=(h, w))
    )
    norm = np.clip((strata + 1.2) / 2.4, 0.0, 0.999)
    rgb = pal_arr[(norm * len(palette)).astype(np.int32)]

    # Crisp horizontal rock strata cracks (periodic)
    for _ in range(3):
        cy = int(rng.integers(0, h))
        for x in range(w):
            dy = int(round(math.sin(x * 0.5 + cy) * 0.8))
            py = (cy + dy) % h
            rgb[py, x] = pal_arr[0]
            # Highlight ledge just below crack
            rgb[(py + 1) % h, x] = pal_arr[min(len(palette) - 1, 3)]

    # Vertical rock fissures
    for _ in range(2):
        cx = int(rng.integers(2, w - 2))
        y_start = int(rng.integers(0, h))
        length = int(rng.integers(6, 14))
        for step in range(length):
            py = (y_start + step) % h
            px = int(np.clip(cx + (step % 3 == 0 and int(rng.integers(-1, 2)) or 0), 1, w - 2))
            rgb[py, px] = pal_arr[0]

    # Optional iron-ore vein variant
    if iron_vein:
        rust_dark = hex_rgb("#6b3822")
        rust_mid = hex_rgb("#944e2b")
        ore_glint = hex_rgb("#b87a4b")
        for _ in range(2):
            vx = int(rng.integers(3, w - 3))
            vy = int(rng.integers(0, h))
            for step in range(10):
                py = (vy + step) % h
                px = int(np.clip(vx + int(round(math.sin(step * 0.7) * 1.5)), 1, w - 2))
                rgb[py, px] = rust_mid if step % 3 != 0 else ore_glint
                if px + 1 < w:
                    rgb[py, px + 1] = rust_dark

    img[:, :, :3] = rgb
    img[:, :, 3] = 255
    return img


def make_cliff_lip(side: str, seed: int) -> np.ndarray:
    """Create a 16x8 overhanging grass/earth lip cap at the top edge of a cliff."""
    rng = np.random.default_rng(seed)
    h, w = 8, 16
    img = np.zeros((h, w, 4), dtype=np.uint8)
    grass_pal = [hex_rgb("#4d6934"), hex_rgb("#5e7d3f"), hex_rgb("#6e8e49")]
    earth_pal = [hex_rgb("#594938"), hex_rgb("#46392c")]
    if side == "left":
        grass_pal = [tuple(max(0, int(c * 0.85)) for c in col) for col in grass_pal]
        earth_pal = [tuple(max(0, int(c * 0.85)) for c in col) for col in earth_pal]

    for x in range(w):
        overhang = int(rng.integers(2, 5))
        for y in range(overhang):
            img[y, x, :3] = grass_pal[int(rng.integers(0, len(grass_pal)))]
            img[y, x, 3] = 255
        if overhang < h:
            img[overhang, x, :3] = earth_pal[0]
            img[overhang, x, 3] = 255
        if overhang + 1 < h and rng.random() < 0.6:
            img[overhang + 1, x, :3] = earth_pal[1]
            img[overhang + 1, x, 3] = 220
    return img


def make_cliff_base(side: str, seed: int) -> np.ndarray:
    """Create a 16x8 talus/rubble base skirt anchoring a cliff into the lower ground."""
    rng = np.random.default_rng(seed)
    h, w = 8, 16
    img = np.zeros((h, w, 4), dtype=np.uint8)
    talus_pal = [
        hex_rgb("#3d372e"),
        hex_rgb("#4e463b"),
        hex_rgb("#5f5648"),
        hex_rgb("#6c6252"),
    ]
    if side == "left":
        talus_pal = [tuple(max(0, int(c * 0.84)) for c in col) for col in talus_pal]

    for x in range(w):
        pile_h = int(rng.integers(3, 7))
        for y in range(h - pile_h, h):
            # Subtle shadow at the very bottom grounding the talus
            if y == h - 1:
                img[y, x, :3] = talus_pal[0]
                img[y, x, 3] = 235
            else:
                img[y, x, :3] = talus_pal[int(rng.integers(1, len(talus_pal)))]
                img[y, x, 3] = 255
    return img


def make_cliff_corner(seed: int) -> np.ndarray:
    """Create a 6x32 weathered rocky bevel strip for outer cliff corners (no bright pipe look)."""
    rng = np.random.default_rng(seed)
    h, w = 32, 6
    img = np.zeros((h, w, 4), dtype=np.uint8)
    fissure_col = hex_rgb("#2e2a23")
    left_col = hex_rgb("#484239")
    mid_col = hex_rgb("#5e564a")
    bevel_col = hex_rgb("#746a5b")
    right_col = hex_rgb("#665d50")

    # Irregular horizontal strata notches so the corner breaks up naturally
    notches = set(int(rng.integers(0, h)) for _ in range(5))
    for y in range(h):
        if y in notches:
            img[y, 1:5, :3] = fissure_col
            img[y, 1:5, 3] = 210
            continue
        jitter = int(rng.integers(0, 4))
        img[y, 0, :3] = left_col
        img[y, 0, 3] = 95
        img[y, 1, :3] = left_col if jitter != 0 else mid_col
        img[y, 1, 3] = 195
        img[y, 2, :3] = mid_col if jitter != 1 else bevel_col
        img[y, 2, 3] = 235
        img[y, 3, :3] = bevel_col if jitter < 2 else right_col
        img[y, 3, 3] = 235
        img[y, 4, :3] = right_col
        img[y, 4, 3] = 175
        img[y, 5, :3] = right_col
        img[y, 5, 3] = 85
    return img


def make_slope_skirt(kind: str, side: str, seed: int) -> np.ndarray:
    """Create a 16x10 gentle grass or dirt/mountain bevel skirt for 1..3 height deltas."""
    rng = np.random.default_rng(seed)
    h, w = 10, 16
    img = np.zeros((h, w, 4), dtype=np.uint8)
    if kind == "grass":
        pal = [hex_rgb("#506c35"), hex_rgb("#5f7e3f"), hex_rgb("#6e8e49"), hex_rgb("#7a9952")]
    else:
        pal = [hex_rgb("#615342"), hex_rgb("#72634f"), hex_rgb("#82715b"), hex_rgb("#8f7e67")]

    scale = 0.84 if side == "left" else 1.03
    for y in range(h):
        grad = 1.0 - (y / float(h)) * 0.16
        for x in range(w):
            base = pal[int(rng.integers(0, len(pal)))]
            col = [int(np.clip(c * scale * grad, 0, 255)) for c in base]
            img[y, x, :3] = col
            img[y, x, 3] = 255
    return img


def make_submerged_bank(side: str, seed: int) -> np.ndarray:
    """Create a 16x8 wet rock bank skirt for elevated water tiles bordering lower dry land."""
    rng = np.random.default_rng(seed)
    h, w = 8, 16
    img = np.zeros((h, w, 4), dtype=np.uint8)
    pal = [hex_rgb("#263c42"), hex_rgb("#324d52"), hex_rgb("#3e5858"), hex_rgb("#4b615d")]
    scale = 0.85 if side == "left" else 1.02
    for y in range(h):
        for x in range(w):
            base = pal[int(rng.integers(0, len(pal)))]
            img[y, x, :3] = [int(np.clip(c * scale, 0, 255)) for c in base]
            img[y, x, 3] = 255
    return img


class AtlasPacker:
    """Row-based shelf packer with 1 px extruded border gutters."""

    def __init__(self, size: int = ATLAS_SIZE, gutter: int = GUTTER) -> None:
        self.size = size
        self.gutter = gutter
        self.canvas = np.zeros((size, size, 4), dtype=np.uint8)
        self.cursor_x = 0
        self.cursor_y = 0
        self.row_h = 0

    def add(self, tile: np.ndarray) -> Tuple[int, int, int, int]:
        th, tw = tile.shape[0], tile.shape[1]
        g = self.gutter
        cell_w = tw + 2 * g
        cell_h = th + 2 * g

        if self.cursor_x + cell_w > self.size:
            self.cursor_x = 0
            self.cursor_y += self.row_h
            self.row_h = 0

        if self.cursor_y + cell_h > self.size:
            raise RuntimeError(f"Atlas overflow at ({self.cursor_x}, {self.cursor_y})")

        ix = self.cursor_x + g
        iy = self.cursor_y + g

        # Interior pixels
        self.canvas[iy : iy + th, ix : ix + tw] = tile

        # 1 px extruded gutter on all 4 sides + 4 corners
        if g > 0:
            self.canvas[iy - g : iy, ix : ix + tw] = tile[0:1, :]
            self.canvas[iy + th : iy + th + g, ix : ix + tw] = tile[th - 1 : th, :]
            self.canvas[iy : iy + th, ix - g : ix] = tile[:, 0:1]
            self.canvas[iy : iy + th, ix + tw : ix + tw + g] = tile[:, tw - 1 : tw]
            self.canvas[iy - g : iy, ix - g : ix] = tile[0, 0]
            self.canvas[iy - g : iy, ix + tw : ix + tw + g] = tile[0, tw - 1]
            self.canvas[iy + th : iy + th + g, ix - g : ix] = tile[th - 1, 0]
            self.canvas[iy + th : iy + th + g, ix + tw : ix + tw + g] = tile[th - 1, tw - 1]

        self.cursor_x += cell_w
        if cell_h > self.row_h:
            self.row_h = cell_h

        return (ix, iy, tw, th)


def format_rect(rect: Tuple[int, int, int, int]) -> str:
    return f"{{ x = {rect[0]}, y = {rect[1]}, w = {rect[2]}, h = {rect[3]} }}"



# ---------------------------------------------------------------------------
# Pass C9 Material Processing, Detail-Normal Derivation, Grounding & LUTs
# ---------------------------------------------------------------------------

def _box_blur_periodic(arr: np.ndarray, radius: int) -> np.ndarray:
    """Fast periodic box blur (2-pass separable) for lighting neutralization."""
    k = 2 * radius + 1
    out = arr.astype(np.float32)
    for axis in (0, 1):
        pad_width = [(0, 0)] * out.ndim
        pad_width[axis] = (radius, radius)
        padded = np.pad(out, pad_width, mode="wrap")
        csum = np.cumsum(padded, axis=axis)
        if axis == 0:
            zero = np.zeros((1,) + padded.shape[1:], dtype=np.float32)
            csum = np.concatenate([zero, csum], axis=0)
            out = (csum[k:] - csum[:-k]) / float(k)
        else:
            zero = np.zeros((padded.shape[0], 1) + padded.shape[2:], dtype=np.float32)
            csum = np.concatenate([zero, csum], axis=1)
            out = (csum[:, k:] - csum[:, :-k]) / float(k)
    return out


def neutralize_lighting_and_wrap(rgb: np.ndarray, strength: float = 0.55) -> np.ndarray:
    """Remove low-frequency illumination drift and enforce seamless periodic borders."""
    f = rgb.astype(np.float32)
    h, w, _ = f.shape
    # High-pass mean-luminance normalization (periodic low-pass subtraction)
    luma = 0.299 * f[:, :, 0] + 0.587 * f[:, :, 1] + 0.114 * f[:, :, 2]
    low_luma = _box_blur_periodic(luma, max(8, w // 12))
    mean_luma = float(np.mean(luma))
    delta = (mean_luma - low_luma) * strength
    f = np.clip(f + delta[:, :, None], 0.0, 255.0)

    # Periodic 50%-offset edge cross-fade over a narrow 10% border band
    half_h, half_w = h // 2, w // 2
    rolled = np.roll(np.roll(f, half_h, axis=0), half_w, axis=1)
    band = max(8, int(w * 0.10))
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dx = np.minimum(xx, (w - 1) - xx) / float(band)
    dy = np.minimum(yy, (h - 1) - yy) / float(band)
    wx = np.clip(dx, 0.0, 1.0)
    wy = np.clip(dy, 0.0, 1.0)
    # Smoothstep inward weight (0 at outer edge, 1 inside interior)
    wx = wx * wx * (3.0 - 2.0 * wx)
    wy = wy * wy * (3.0 - 2.0 * wy)
    interior = np.minimum(wx, wy)
    # Blend only near the outer seam toward the 50%-offset interior
    seam_blend = 0.5 * (1.0 - interior)
    f = f * (1.0 - seam_blend[:, :, None]) + rolled * seam_blend[:, :, None]
    return np.clip(f, 0.0, 255.0).astype(np.uint8)


def derive_micro_height_and_detail(
    rgb: np.ndarray,
    normal_strength: float = 2.4,
    sparkle_bias: float = 0.0,
    is_cutout: bool = False,
    alpha_mask: np.ndarray | None = None,
) -> Tuple[np.ndarray, np.ndarray]:
    """Compute micro-height [0..255] and tangent-space detail normal RGBA [RG=Nxy, B=roughness/sparkle, A=cavity/height]."""
    f = rgb.astype(np.float32) / 255.0
    luma = 0.299 * f[:, :, 0] + 0.587 * f[:, :, 1] + 0.114 * f[:, :, 2]
    local_mean = _box_blur_periodic(luma, 5)
    local_contrast = luma - local_mean

    # Micro-height: combine broad elevation cues (luma) + sharp micro-relief (local contrast)
    height = luma * 0.62 + np.clip(local_contrast * 2.2 + 0.5, 0.0, 1.0) * 0.38
    h_min = float(np.percentile(height, 2))
    h_max = float(np.percentile(height, 98))
    if h_max > h_min + 1e-4:
        height = np.clip((height - h_min) / (h_max - h_min), 0.0, 1.0)
    else:
        height = np.full_like(luma, 0.5)

    # Periodic Sobel derivative for tangent-space detail normal
    p = np.pad(height, 1, mode="wrap")
    gx = (
        (p[:-2, 2:] + 2.0 * p[1:-1, 2:] + p[2:, 2:])
        - (p[:-2, :-2] + 2.0 * p[1:-1, :-2] + p[2:, :-2])
    )
    gy = (
        (p[2:, :-2] + 2.0 * p[2:, 1:-1] + p[2:, 2:])
        - (p[:-2, :-2] + 2.0 * p[:-2, 1:-1] + p[:-2, 2:])
    )
    nx = -gx * normal_strength
    ny = -gy * normal_strength
    nz = np.ones_like(nx)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    nx *= inv_len
    ny *= inv_len

    # Roughness / sparkle channel (B): higher on bright micro-facets for snow/ice, matte for rock/turf
    rough_or_sparkle = np.clip(
        sparkle_bias + np.maximum(0.0, local_contrast * 3.5) * (0.45 + 0.55 * sparkle_bias),
        0.0,
        1.0,
    )

    # Cavity / micro-height backup (A): cavity AO for seamless materials, micro-height for alpha cutouts
    if is_cutout:
        detail_a = height
        if alpha_mask is not None:
            m = alpha_mask.astype(np.float32) / 255.0
            detail_a = detail_a * m
    else:
        cavity = np.clip(0.55 + local_contrast * 2.5, 0.15, 1.0)
        detail_a = cavity

    detail = np.zeros((rgb.shape[0], rgb.shape[1], 4), dtype=np.uint8)
    detail[:, :, 0] = np.clip((nx * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)
    detail[:, :, 1] = np.clip((ny * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)
    detail[:, :, 2] = np.clip(rough_or_sparkle * 255.0, 0, 255).astype(np.uint8)
    detail[:, :, 3] = np.clip(detail_a * 255.0, 0, 255).astype(np.uint8)

    micro_h_u8 = np.clip(height * 255.0, 0, 255).astype(np.uint8)
    return micro_h_u8, detail


def load_or_synthesize_material(
    name: str,
    filename: str,
    fallback_rgb: Tuple[int, int, int],
    is_cutout: bool,
    normal_strength: float,
    sparkle_bias: float,
) -> Tuple[np.ndarray, np.ndarray]:
    """Load generated 1K material sheet, neutralize/wrap/downsample to 256x256, and derive micro-height + detail."""
    src_path = SOURCES_DIR / filename
    if src_path.exists():
        im = Image.open(src_path)
        im = im.convert("RGBA" if is_cutout else "RGB")
        im = im.resize((MATERIAL_SIZE, MATERIAL_SIZE), Image.Resampling.LANCZOS)
        # Subtle unsharp mask so brush grain matches sprite texel density at 1.0x zoom
        if is_cutout:
            rgb_im = im.convert("RGB").filter(ImageFilter.UnsharpMask(radius=1.0, percent=65, threshold=2))
            rgb = np.array(rgb_im, dtype=np.uint8)
            alpha = np.array(im.getchannel("A"), dtype=np.uint8)
        else:
            if name == "slate_cliff_rock":
                rgb_im = im.filter(ImageFilter.UnsharpMask(radius=0.85, percent=95, threshold=1))
            else:
                rgb_im = im.filter(ImageFilter.UnsharpMask(radius=1.0, percent=65, threshold=2))
            rgb = neutralize_lighting_and_wrap(np.array(rgb_im, dtype=np.uint8))
            alpha = None
    else:
        rng = np.random.default_rng(abs(hash(name)) % (2**31))
        base = np.array(fallback_rgb, dtype=np.float32)
        noise = rng.normal(0.0, 12.0, size=(MATERIAL_SIZE, MATERIAL_SIZE, 3))
        rgb = np.clip(base[None, None, :] + noise, 0, 255).astype(np.uint8)
        if is_cutout:
            yy, xx = np.mgrid[0:MATERIAL_SIZE, 0:MATERIAL_SIZE].astype(np.float32)
            dist = np.hypot((xx - 127.5) / 100.0, (yy - 127.5) / 100.0)
            alpha = np.clip((1.0 - dist) * 255.0, 0, 255).astype(np.uint8)
        else:
            alpha = None

    micro_h, detail = derive_micro_height_and_detail(
        rgb,
        normal_strength=normal_strength,
        sparkle_bias=sparkle_bias,
        is_cutout=is_cutout,
        alpha_mask=alpha,
    )
    albedo_rgba = np.zeros((MATERIAL_SIZE, MATERIAL_SIZE, 4), dtype=np.uint8)
    albedo_rgba[:, :, :3] = rgb
    albedo_rgba[:, :, 3] = alpha if is_cutout and alpha is not None else micro_h
    return albedo_rgba, detail


def generate_sprite_contact_ao(path: Path, size: int = 64) -> None:
    """Generate 64x64 soft elliptical radial contact AO puddle for grounded sprites."""
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    u = (xx - (size - 1) * 0.5) / (size * 0.46)
    v = (yy - (size - 1) * 0.5) / (size * 0.28)
    r = np.sqrt(u * u + v * v)
    falloff = np.clip(1.0 - r, 0.0, 1.0)
    alpha = (falloff * falloff * (3.0 - 2.0 * falloff)) * 0.72
    img = np.zeros((size, size, 4), dtype=np.uint8)
    img[:, :, 0] = 28
    img[:, :, 1] = 36
    img[:, :, 2] = 52
    img[:, :, 3] = np.clip(alpha * 255.0, 0, 255).astype(np.uint8)
    Image.fromarray(img, mode="RGBA").save(path, optimize=True)


def generate_macro_cloud_variation(path: Path, size: int = 256) -> None:
    """Generate 256x256 seamless periodic low-frequency cloud/albedo variation noise."""
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    tx = (xx / float(size)) * (2.0 * math.pi)
    ty = (yy / float(size)) * (2.0 * math.pi)
    field = (
        0.42 * np.sin(tx * 1.0 + ty * 1.0 + 0.4) * np.cos(tx * 1.0 - ty * 2.0 + 1.1)
        + 0.28 * np.sin(tx * 2.0 - ty * 1.0 + 2.3) * np.cos(tx * 3.0 + ty * 2.0 + 0.7)
        + 0.18 * np.sin(tx * 4.0 + ty * 3.0 + 1.9) * np.cos(tx * 2.0 - ty * 5.0 + 2.8)
        + 0.12 * np.sin(tx * 6.0 - ty * 5.0 + 0.2)
    )
    norm = np.clip(field * 0.52 + 0.5, 0.0, 1.0)
    v = np.clip(norm * 255.0, 0, 255).astype(np.uint8)
    img = np.stack([v, v, v, np.full_like(v, 255)], axis=-1)
    Image.fromarray(img, mode="RGBA").save(path, optimize=True)


def generate_seasonal_luts(out_dir: Path) -> Dict[str, str]:
    """Generate four 256x16 (16x16x16 3D strip) seasonal color-grading LUTs."""
    lut_specs = {
        "Winter": {
            "filename": "terrain_v2_lut_winter.png",
            "lift": np.array([-0.015, -0.005, 0.020]),
            "gain": np.array([1.01, 1.02, 1.05]),
            "sat": 0.94,
            "contrast": 1.05,
        },
        "Spring": {
            "filename": "terrain_v2_lut_spring.png",
            "lift": np.array([0.000, 0.006, 0.002]),
            "gain": np.array([1.01, 1.03, 0.99]),
            "sat": 1.05,
            "contrast": 1.03,
        },
        "Summer": {
            "filename": "terrain_v2_lut_summer.png",
            "lift": np.array([0.008, 0.004, -0.008]),
            "gain": np.array([1.04, 1.02, 0.96]),
            "sat": 1.06,
            "contrast": 1.04,
        },
        "Autumn": {
            "filename": "terrain_v2_lut_autumn.png",
            "lift": np.array([0.010, -0.002, -0.014]),
            "gain": np.array([1.06, 0.99, 0.91]),
            "sat": 1.02,
            "contrast": 1.06,
        },
    }
    paths: Dict[str, str] = {}
    size = 16
    for season, cfg in lut_specs.items():
        strip = np.zeros((size, size * size, 4), dtype=np.uint8)
        for b in range(size):
            for g in range(size):
                for r in range(size):
                    col = np.array([r, g, b], dtype=np.float32) / float(size - 1)
                    # Gentle S-curve contrast around mid-grey
                    col = np.clip((col - 0.5) * cfg["contrast"] + 0.5, 0.0, 1.0)
                    # Saturation adjustment
                    luma = 0.299 * col[0] + 0.587 * col[1] + 0.114 * col[2]
                    col = luma + (col - luma) * cfg["sat"]
                    # Lift & Gain
                    col = np.clip(col * cfg["gain"] + cfg["lift"], 0.0, 1.0)
                    x = b * size + r
                    strip[g, x, :3] = np.clip(col * 255.0 + 0.5, 0, 255).astype(np.uint8)
                    strip[g, x, 3] = 255
        out_path = out_dir / cfg["filename"]
        Image.fromarray(strip, mode="RGBA").save(out_path, optimize=True)
        paths[season] = f"assets/tiles/{cfg['filename']}"
    return paths


def build_atlas() -> None:
    packer = AtlasPacker(ATLAS_SIZE, GUTTER)

    # 1. Base ground diamonds (9 land biomes x 8 variants)
    ground_specs = [
        ("abundant_grass", ["#56753b", "#608142", "#6a8c48", "#74964f"], "#486430", None, 0.08, 0.0),
        ("scarce_grass", ["#78844c", "#838f54", "#8e995d", "#969f65"], "#697541", "#8c826b", 0.05, 0.02),
        ("yellow_grass", ["#99944e", "#a59f56", "#b0aa5f", "#bab368"], "#868040", None, 0.06, 0.0),
        ("orange_grass", ["#a47a44", "#b0844b", "#bb8e53", "#c4975c"], "#8c6536", None, 0.05, 0.01),
        ("pitch_grass", ["#4a523c", "#545d44", "#5e674d", "#677055"], "#3d4431", "#3a3933", 0.04, 0.03),
        ("mountain_grass_b", ["#5d6b4e", "#677556", "#728060", "#7c896a"], "#4e5b41", "#7a756a", 0.05, 0.04),
        ("dirt", ["#7a654b", "#867054", "#917a5d", "#9b8466"], None, "#6b5842", 0.0, 0.05),
        ("beach", ["#b8a678", "#c4b284", "#cfbd8f", "#d8c79a"], None, "#a39166", 0.0, 0.04),
        ("land_stones_1_white_rock", ["#758152", "#848e5e", "#959a72", "#a8aa90"], "#5f6e3f", "#c8c5ba", 0.04, 0.09),
    ]

    ground_rects: Dict[str, List[Tuple[int, int, int, int]]] = {}
    for b_idx, (name, hex_pals, tuft_hex, peb_hex, t_dens, p_dens) in enumerate(ground_specs):
        pals = [hex_rgb(c) for c in hex_pals]
        tuft = hex_rgb(tuft_hex) if tuft_hex else None
        peb = hex_rgb(peb_hex) if peb_hex else None
        ground_rects[name] = []
        for v in range(8):
            tile = make_ground_tile(pals, seed=1000 + b_idx * 100 + v, tuft_color=tuft, pebble_color=peb, tuft_density=t_dens, pebble_density=p_dens)
            ground_rects[name].append(packer.add(tile))

    # 2. Transition alpha masks (16 cardinal bitmasks + 4 inner corners)
    trans_cardinal: Dict[int, Tuple[int, int, int, int]] = {}
    for mask in range(16):
        trans_cardinal[mask] = packer.add(make_transition_mask(mask))

    trans_corners: Dict[str, Tuple[int, int, int, int]] = {}
    for corner in ("NE", "SE", "SW", "NW"):
        trans_corners[corner] = packer.add(make_inner_corner_mask(corner))

    # 3. Water tiles (3 water biomes x 4 variants) + 16 shoreline foam masks
    water_specs = [
        ("sea_deep", ["#1a3e4a", "#1e4652", "#234f5c", "#285866"], True),
        ("sea_walkable", ["#255763", "#2b606c", "#326975", "#39727e"], True),
        ("sea_beach", ["#316973", "#3b747d", "#478087", "#568c90"], False),
    ]
    water_rects: Dict[str, List[Tuple[int, int, int, int]]] = {}
    for w_idx, (name, hex_pals, glint) in enumerate(water_specs):
        pals = [hex_rgb(c) for c in hex_pals]
        water_rects[name] = []
        for v in range(4):
            tile = make_water_tile(pals, seed=3000 + w_idx * 100 + v, glint=glint)
            water_rects[name].append(packer.add(tile))

    foam_rects: Dict[int, Tuple[int, int, int, int]] = {}
    for mask in range(16):
        foam_rects[mask] = packer.add(make_water_foam_mask(mask))

    # 4. Cliff kit (left/right faces + iron vein, lip caps, base talus, corner ridge, submerged banks)
    cliff_left = [packer.add(make_cliff_strata("left", seed=5000 + v, iron_vein=False)) for v in range(4)]
    cliff_left_iron = packer.add(make_cliff_strata("left", seed=5099, iron_vein=True))
    cliff_right = [packer.add(make_cliff_strata("right", seed=5100 + v, iron_vein=False)) for v in range(4)]
    cliff_right_iron = packer.add(make_cliff_strata("right", seed=5199, iron_vein=True))
    cliff_corner = [packer.add(make_cliff_corner(seed=5200 + v)) for v in range(4)]

    cliff_lip_left = [packer.add(make_cliff_lip("left", seed=5300 + v)) for v in range(4)]
    cliff_lip_right = [packer.add(make_cliff_lip("right", seed=5400 + v)) for v in range(4)]
    cliff_base_left = [packer.add(make_cliff_base("left", seed=5500 + v)) for v in range(4)]
    cliff_base_right = [packer.add(make_cliff_base("right", seed=5600 + v)) for v in range(4)]

    submerged_left = [packer.add(make_submerged_bank("left", seed=5700 + v)) for v in range(2)]
    submerged_right = [packer.add(make_submerged_bank("right", seed=5800 + v)) for v in range(2)]

    # 5. Slope skirts (1..3 height delta: 4 grass + 4 dirt/mountain, left & right)
    slope_grass_left = [packer.add(make_slope_skirt("grass", "left", seed=6000 + v)) for v in range(4)]
    slope_grass_right = [packer.add(make_slope_skirt("grass", "right", seed=6100 + v)) for v in range(4)]
    slope_dirt_left = [packer.add(make_slope_skirt("dirt", "left", seed=6200 + v)) for v in range(4)]
    slope_dirt_right = [packer.add(make_slope_skirt("dirt", "right", seed=6300 + v)) for v in range(4)]

    # 6. Pass C9 seamless 256x256 material sheets + native-alpha resource overlays + detail atlas
    assert packer.cursor_y + packer.row_h <= 256, (
        f"Legacy tiles exceeded y=256 ({packer.cursor_y + packer.row_h})"
    )
    detail_canvas = np.zeros((DETAIL_ATLAS_H, DETAIL_ATLAS_W, 4), dtype=np.uint8)
    material_specs = [
        ("snow_wind_ripples", "snow_wind_ripples.jpg", (232, 237, 242), False, 2.0, 0.65),
        ("slate_cliff_rock", "slate_cliff_rock.jpg", (112, 106, 96), False, 1.9, 0.0),
        ("talus_scree_rubble", "talus_scree_rubble.jpg", (102, 89, 74), False, 2.8, 0.12),
        ("basin_ice_floor", "basin_ice_floor.jpg", (48, 82, 98), False, 2.2, 0.72),
        ("temperate_turf_soil", "temperate_turf_soil.jpg", (96, 126, 66), False, 2.1, 0.08),
        ("ore_iron_cluster", "ore_iron_cluster.png", (72, 76, 84), True, 3.0, 0.28),
        ("stone_boulder_cluster", "stone_boulder_cluster.png", (166, 162, 152), True, 2.8, 0.14),
    ]
    material_rects: Dict[str, Tuple[Tuple[int, int, int, int], Tuple[int, int, int, int], int]] = {}
    for idx, (m_name, fname, fb_rgb, is_cutout, n_str, sp_bias) in enumerate(material_specs):
        albedo_rgba, detail_rgba = load_or_synthesize_material(
            m_name, fname, fb_rgb, is_cutout, n_str, sp_bias
        )
        col_i = idx % 4
        row_i = idx // 4
        ax = col_i * MATERIAL_SIZE
        ay = 256 + row_i * MATERIAL_SIZE
        dx = col_i * MATERIAL_SIZE
        dy = row_i * MATERIAL_SIZE
        packer.canvas[ay : ay + MATERIAL_SIZE, ax : ax + MATERIAL_SIZE] = albedo_rgba
        detail_canvas[dy : dy + MATERIAL_SIZE, dx : dx + MATERIAL_SIZE] = detail_rgba
        material_rects[m_name] = (
            (ax, ay, MATERIAL_SIZE, MATERIAL_SIZE),
            (dx, dy, MATERIAL_SIZE, MATERIAL_SIZE),
            idx + 1,
        )

    # Save PNGs
    OUT_PNG.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(packer.canvas, mode="RGBA").save(OUT_PNG, optimize=True)
    Image.fromarray(detail_canvas, mode="RGBA").save(OUT_DETAIL_PNG, optimize=True)
    generate_sprite_contact_ao(OUT_CONTACT_AO_PNG)
    generate_macro_cloud_variation(OUT_MACRO_CLOUD_PNG)
    lut_paths = generate_seasonal_luts(OUT_LUT_DIR)

    # Emit Lua manifest
    lines: List[str] = [
        "-- Auto-generated by scripts/build_terrain_atlas.py. Do not hand-edit.",
        "return {",
        '    atlasPath = "assets/tiles/terrain_v2_atlas.png",',
        f"    atlasWidth = {ATLAS_SIZE},",
        f"    atlasHeight = {ATLAS_SIZE},",
        '    detailAtlasPath = "assets/tiles/terrain_v2_detail_atlas.png",',
        f"    detailAtlasWidth = {DETAIL_ATLAS_W},",
        f"    detailAtlasHeight = {DETAIL_ATLAS_H},",
        '    contactAoPath = "assets/tiles/terrain_v2_sprite_contact_ao.png",',
        '    macroCloudPath = "assets/tiles/terrain_v2_macro_cloud.png",',
        f"    gutter = {GUTTER},",
        "    ground = {",
    ]
    for name, rects in ground_rects.items():
        lines.append(f'        ["{name}"] = {{')
        for r in rects:
            lines.append(f"            {format_rect(r)},")
        lines.append("        },")
    lines.append("    },")

    lines.append("    water = {")
    for name, rects in water_rects.items():
        lines.append(f'        ["{name}"] = {{')
        for r in rects:
            lines.append(f"            {format_rect(r)},")
        lines.append("        },")
    lines.append("        foam = {")
    for mask in range(16):
        lines.append(f"            [{mask}] = {format_rect(foam_rects[mask])},")
    lines.append("        },")
    lines.append("    },")

    lines.append("    transitions = {")
    lines.append("        cardinal = {")
    for mask in range(16):
        lines.append(f"            [{mask}] = {format_rect(trans_cardinal[mask])},")
    lines.append("        },")
    lines.append("        corners = {")
    for corner in ("NE", "SE", "SW", "NW"):
        lines.append(f'            ["{corner}"] = {format_rect(trans_corners[corner])},')
    lines.append("        },")
    lines.append("    },")

    def emit_list(indent: str, key: str, rects: List[Tuple[int, int, int, int]]) -> None:
        lines.append(f"{indent}{key} = {{")
        for r in rects:
            lines.append(f"{indent}    {format_rect(r)},")
        lines.append(f"{indent}}},")

    lines.append("    cliffs = {")
    emit_list("        ", "left", cliff_left)
    lines.append(f"        leftIron = {format_rect(cliff_left_iron)},")
    emit_list("        ", "right", cliff_right)
    lines.append(f"        rightIron = {format_rect(cliff_right_iron)},")
    emit_list("        ", "corner", cliff_corner)
    emit_list("        ", "lipLeft", cliff_lip_left)
    emit_list("        ", "lipRight", cliff_lip_right)
    emit_list("        ", "baseLeft", cliff_base_left)
    emit_list("        ", "baseRight", cliff_base_right)
    emit_list("        ", "submergedLeft", submerged_left)
    emit_list("        ", "submergedRight", submerged_right)
    lines.append("    },")

    lines.append("    slopes = {")
    emit_list("        ", "grassLeft", slope_grass_left)
    emit_list("        ", "grassRight", slope_grass_right)
    emit_list("        ", "dirtLeft", slope_dirt_left)
    emit_list("        ", "dirtRight", slope_dirt_right)
    lines.append("    },")

    lines.append("    materials = {")
    for m_name, (a_rect, d_rect, mat_id) in material_rects.items():
        lines.append(f'        ["{m_name}"] = {{')
        lines.append(f"            id = {mat_id},")
        lines.append(f"            albedo = {format_rect(a_rect)},")
        lines.append(f"            detail = {format_rect(d_rect)},")
        lines.append("        },")
    lines.append("    },")

    lines.append("    luts = {")
    for season, lpath in lut_paths.items():
        lines.append(f'        ["{season}"] = "{lpath}",')
    lines.append("    },")
    lines.append("}")
    lines.append("")

    OUT_LUA.write_text("\n".join(lines), encoding="utf-8")
    print(f"Wrote {OUT_PNG} ({OUT_PNG.stat().st_size} bytes) and {OUT_LUA} ({OUT_LUA.stat().st_size} bytes)")


if __name__ == "__main__":
    build_atlas()
