#!/usr/bin/env python3
"""Deterministic pure-Python (PIL-only, no numpy) baker for the 256x256
Dual-Grid + SDF Terrain ArrayImage layers (Phase 3).

Outputs:
  - assets/tiles/terrain_array/layer_0_void.png .. layer_7_courtyard.png (256x256 RGBA)
  - assets/tiles/terrain_array_manifest.lua
  - assets/tiles/terrain_array_preview.png (4x2 RGB + height-proxy contact sheet)

Alpha channel packs a height proxy derived from the layer's RGB:
  h = clamp(0.65 * luma(RGB) + 0.35 * local_contrast(RGB), 0.0, 1.0)
with optional selective inversion (h = 1.0 - h) for dark-crevice/dark-stone
materials so physically raised stones hold higher h than recessed mortar seams.
"""

import math
import os
import random
from PIL import Image, ImageChops, ImageEnhance, ImageFilter

LAYER_SIZE = 256
REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES_DIR = os.path.join(REPO_ROOT, "assets", "tiles", "terrain_v2_sources")
OUT_DIR = os.path.join(REPO_ROOT, "assets", "tiles", "terrain_array")
MANIFEST_PATH = os.path.join(REPO_ROOT, "assets", "tiles", "terrain_array_manifest.lua")
PREVIEW_PATH = os.path.join(REPO_ROOT, "assets", "tiles", "terrain_array_preview.png")

# Frozen contract matching terrain/TerrainConfig.lua BIOMES (index = biome_id)
BIOME_SPECS = [
    {"id": 0, "name": "void",      "priority": 0, "isWater": False, "isArchitectural": False, "allowRotation": True,  "invertHeight": False},
    {"id": 1, "name": "water",     "priority": 1, "isWater": True,  "isArchitectural": False, "allowRotation": True,  "invertHeight": False},
    {"id": 2, "name": "mud",       "priority": 2, "isWater": False, "isArchitectural": False, "allowRotation": True,  "invertHeight": False},
    {"id": 3, "name": "sand",      "priority": 3, "isWater": False, "isArchitectural": False, "allowRotation": True,  "invertHeight": False},
    {"id": 4, "name": "dirt",      "priority": 4, "isWater": False, "isArchitectural": False, "allowRotation": True,  "invertHeight": False},
    {"id": 5, "name": "grass",     "priority": 5, "isWater": False, "isArchitectural": False, "allowRotation": True,  "invertHeight": False},
    {"id": 6, "name": "cobble",    "priority": 6, "isWater": False, "isArchitectural": True,  "allowRotation": False, "invertHeight": True},
    {"id": 7, "name": "courtyard", "priority": 7, "isWater": False, "isArchitectural": True,  "allowRotation": False, "invertHeight": False},
]


def clamp01(v: float) -> float:
    if v < 0.0:
        return 0.0
    if v > 1.0:
        return 1.0
    return v


def clamp255(v: float) -> int:
    if v <= 0.0:
        return 0
    if v >= 255.0:
        return 255
    return int(round(v))


def make_seamless(img: Image.Image, blend_width: int = 44) -> Image.Image:
    """Offsets image by half-size and crossfades smoothly with original using a
    cosine-feathered center mask so all opposite edges wrap seamlessly."""
    w, h = img.size
    shifted = ImageChops.offset(img, w // 2, h // 2)
    mask = Image.new("L", (w, h), 0)
    mpx = mask.load()
    half_w = w * 0.5
    half_h = h * 0.5
    bw = float(max(4, blend_width))
    for y in range(h):
        dy = min(y, h - 1 - y)
        wy = 1.0 if dy >= bw else 0.5 - 0.5 * math.cos(math.pi * (dy / bw))
        # Center crossfade keeps edges from shifted image (which are continuous across wrap)
        for x in range(w):
            dx = min(x, w - 1 - x)
            wx = 1.0 if dx >= bw else 0.5 - 0.5 * math.cos(math.pi * (dx / bw))
            # Mask 255 selects original inside interior; 0 selects shifted near seam
            mpx[x, y] = clamp255(wx * wy * 255.0)
    # Suppress large-scale brightness gradients via periodic low-pass subtraction
    result = Image.composite(img, shifted, mask)
    return result


def neutralize_lighting(img: Image.Image, strength: float = 0.50) -> Image.Image:
    """Removes uneven directional shading using a periodic Gaussian high-pass lift."""
    w, h = img.size
    tiled = Image.new("RGB", (w * 3, h * 3))
    for ty in range(3):
        for tx in range(3):
            tiled.paste(img, (tx * w, ty * h))
    blurred = tiled.filter(ImageFilter.GaussianBlur(radius=24)).crop((w, h, w * 2, h * 2))

    # Mean RGB of the tile
    px_s = img.load()
    px_b = blurred.load()
    sr = sg = sb = 0
    total = w * h
    for y in range(h):
        for x in range(w):
            r, g, b = px_s[x, y]
            sr += r
            sg += g
            sb += b
    mr = sr / total
    mg = sg / total
    mb = sb / total

    out = Image.new("RGB", (w, h))
    px_o = out.load()
    for y in range(h):
        for x in range(w):
            r, g, b = px_s[x, y]
            br, bg, bb = px_b[x, y]
            nr = r + (mr - br) * strength
            ng = g + (mg - bg) * strength
            nb = b + (mb - bb) * strength
            px_o[x, y] = (clamp255(nr), clamp255(ng), clamp255(nb))
    return out


def tint_and_grade(
    img: Image.Image,
    mul_rgb: tuple[float, float, float],
    add_rgb: tuple[float, float, float] = (0.0, 0.0, 0.0),
    saturation: float = 1.0,
    contrast: float = 1.0,
) -> Image.Image:
    if saturation != 1.0:
        img = ImageEnhance.Color(img).enhance(saturation)
    if contrast != 1.0:
        img = ImageEnhance.Contrast(img).enhance(contrast)
    w, h = img.size
    src = img.load()
    out = Image.new("RGB", (w, h))
    dst = out.load()
    mr, mg, mb = mul_rgb
    ar, ag, ab = add_rgb
    for y in range(h):
        for x in range(w):
            r, g, b = src[x, y]
            dst[x, y] = (
                clamp255(r * mr + ar),
                clamp255(g * mg + ag),
                clamp255(b * mb + ab),
            )
    return out


def load_source_tile(filename: str, fallback_rgb: tuple[int, int, int], seed: int) -> Image.Image:
    path = os.path.join(SOURCES_DIR, filename)
    if os.path.exists(path):
        im = Image.open(path).convert("RGB")
        im = im.resize((LAYER_SIZE, LAYER_SIZE), Image.Resampling.LANCZOS)
        im = neutralize_lighting(im, strength=0.48)
        im = make_seamless(im, blend_width=40)
        return im
    rng = random.Random(seed)
    im = Image.new("RGB", (LAYER_SIZE, LAYER_SIZE))
    px = im.load()
    br, bg, bb = fallback_rgb
    for y in range(LAYER_SIZE):
        for x in range(LAYER_SIZE):
            n = rng.randint(-12, 12)
            px[x, y] = (clamp255(br + n), clamp255(bg + n), clamp255(bb + n))
    return im


def periodic_value_noise(size: int, freq: int, seed: int) -> list[list[float]]:
    rng = random.Random(seed)
    grid = [[rng.random() for _ in range(freq)] for _ in range(freq)]
    out = [[0.0] * size for _ in range(size)]
    inv = freq / float(size)
    for y in range(size):
        fy = y * inv
        iy0 = int(math.floor(fy)) % freq
        iy1 = (iy0 + 1) % freq
        ty = fy - math.floor(fy)
        sy = ty * ty * (3.0 - 2.0 * ty)
        row0 = grid[iy0]
        row1 = grid[iy1]
        for x in range(size):
            fx = x * inv
            ix0 = int(math.floor(fx)) % freq
            ix1 = (ix0 + 1) % freq
            tx = fx - math.floor(fx)
            sx = tx * tx * (3.0 - 2.0 * tx)
            a = row0[ix0] + (row0[ix1] - row0[ix0]) * sx
            b = row1[ix0] + (row1[ix1] - row1[ix0]) * sx
            out[y][x] = a + (b - a) * sy
    return out


def build_void_layer() -> Image.Image:
    n = periodic_value_noise(LAYER_SIZE, 8, 1001)
    im = Image.new("RGB", (LAYER_SIZE, LAYER_SIZE))
    px = im.load()
    for y in range(LAYER_SIZE):
        for x in range(LAYER_SIZE):
            v = int(round(18 + n[y][x] * 14))
            px[x, y] = (v, v, v + 3)
    return im


def build_water_layer() -> Image.Image:
    base = load_source_tile("basin_ice_floor.jpg", (40, 92, 140), 1002)
    graded = tint_and_grade(base, (0.28, 0.58, 0.88), (6.0, 26.0, 48.0), saturation=1.15, contrast=0.88)
    n1 = periodic_value_noise(LAYER_SIZE, 8, 2001)
    n2 = periodic_value_noise(LAYER_SIZE, 16, 2002)
    px = graded.load()
    for y in range(LAYER_SIZE):
        for x in range(LAYER_SIZE):
            r, g, b = px[x, y]
            ripple = (n1[y][x] * 0.65 + n2[y][x] * 0.35) - 0.5
            px[x, y] = (
                clamp255(r + ripple * 24.0),
                clamp255(g + ripple * 36.0),
                clamp255(b + ripple * 42.0),
            )
    return graded


def build_mud_layer() -> Image.Image:
    base = load_source_tile("temperate_turf_soil.jpg", (76, 58, 42), 1003)
    graded = tint_and_grade(base, (0.62, 0.50, 0.36), (10.0, 6.0, 2.0), saturation=0.58, contrast=1.18)
    n = periodic_value_noise(LAYER_SIZE, 12, 3001)
    px = graded.load()
    for y in range(LAYER_SIZE):
        for x in range(LAYER_SIZE):
            r, g, b = px[x, y]
            # Slight wet sheen darkening in troughs
            damp = 0.85 + n[y][x] * 0.30
            px[x, y] = (clamp255(r * damp), clamp255(g * damp), clamp255(b * damp))
    return graded


def build_sand_layer() -> Image.Image:
    base = load_source_tile("snow_wind_ripples.jpg", (196, 174, 122), 1004)
    graded = tint_and_grade(base, (0.94, 0.83, 0.56), (12.0, 6.0, -4.0), saturation=0.95, contrast=0.92)
    grain = periodic_value_noise(LAYER_SIZE, 32, 4001)
    px = graded.load()
    for y in range(LAYER_SIZE):
        for x in range(LAYER_SIZE):
            r, g, b = px[x, y]
            g_off = (grain[y][x] - 0.5) * 18.0
            px[x, y] = (clamp255(r + g_off), clamp255(g + g_off * 0.9), clamp255(b + g_off * 0.7))
    return graded


def build_dirt_layer() -> Image.Image:
    base = load_source_tile("talus_scree_rubble.jpg", (128, 96, 62), 1005)
    turf = load_source_tile("temperate_turf_soil.jpg", (120, 92, 60), 1006)
    blended = Image.blend(base, turf, 0.45)
    return tint_and_grade(blended, (0.92, 0.71, 0.48), (12.0, 4.0, -6.0), saturation=0.72, contrast=1.06)


def build_grass_layer() -> Image.Image:
    base = load_source_tile("temperate_turf_soil.jpg", (84, 128, 58), 1007)
    graded = tint_and_grade(base, (0.86, 1.08, 0.62), (0.0, 12.0, -4.0), saturation=1.18, contrast=1.05)
    n = periodic_value_noise(LAYER_SIZE, 16, 5001)
    px = graded.load()
    for y in range(LAYER_SIZE):
        for x in range(LAYER_SIZE):
            r, g, b = px[x, y]
            var = (n[y][x] - 0.5) * 20.0
            px[x, y] = (
                clamp255(r + var * 0.7),
                clamp255(g + var * 1.1),
                clamp255(b + var * 0.5),
            )
    return graded


def build_cobble_layer() -> Image.Image:
    """Periodic dark-basalt cobblestone texture with dusty pale sandy mortar seams.
    Combined with invertHeight=True so raised cobble stones get higher height-proxy
    values than mortar seams during height-based multi-biome blending."""
    rock = load_source_tile("slate_cliff_rock.jpg", (92, 92, 96), 1008)
    rock_px = rock.load()
    n_warp = periodic_value_noise(LAYER_SIZE, 8, 6001)

    rows = 8
    cols = 8
    rng = random.Random(6002)
    # Per-stone jittered centers inside a periodic Voronoi grid
    cells = []
    for gy in range(rows):
        row = []
        for gx in range(cols):
            # Running-bond row shift for directional masonry feel (allowRotation = false)
            jx = (gx + 0.5 + (0.45 if gy % 2 else 0.0) + rng.uniform(-0.18, 0.18)) / cols
            jy = (gy + 0.5 + rng.uniform(-0.16, 0.16)) / rows
            tint = rng.uniform(0.84, 1.16)
            warm = rng.uniform(-6.0, 8.0)
            row.append((jx % 1.0, jy % 1.0, tint, warm))
        cells.append(row)

    im = Image.new("RGB", (LAYER_SIZE, LAYER_SIZE))
    px = im.load()
    inv = 1.0 / LAYER_SIZE
    for y in range(LAYER_SIZE):
        v = y * inv
        for x in range(LAYER_SIZE):
            u = x * inv
            wx = (n_warp[y][x] - 0.5) * 0.018
            wy = (n_warp[(y + 37) % LAYER_SIZE][(x + 71) % LAYER_SIZE] - 0.5) * 0.018
            pu = (u + wx) % 1.0
            pv = (v + wy) % 1.0
            cx = int(pu * cols) % cols
            cy = int(pv * rows) % rows

            d1 = 999.0
            d2 = 999.0
            best_tint = 1.0
            best_warm = 0.0
            for oy in (-1, 0, 1):
                ny = (cy + oy) % rows
                for ox in (-1, 0, 1):
                    nx = (cx + ox) % cols
                    sx, sy, st, sw = cells[ny][nx]
                    dx = sx - pu
                    dy = sy - pv
                    if dx > 0.5:
                        dx -= 1.0
                    elif dx < -0.5:
                        dx += 1.0
                    if dy > 0.5:
                        dy -= 1.0
                    elif dy < -0.5:
                        dy += 1.0
                    dist = math.sqrt(dx * dx + dy * dy)
                    if dist < d1:
                        d2 = d1
                        d1 = dist
                        best_tint = st
                        best_warm = sw
                    elif dist < d2:
                        d2 = dist

            edge_gap = d2 - d1
            # Smooth recessed seam width
            stone_mask = clamp01((edge_gap - 0.008) / 0.018)
            stone_mask = stone_mask * stone_mask * (3.0 - 2.0 * stone_mask)

            rr, rg, rb = rock_px[x, y]
            # Darker stone crowns with slight specular dome highlight
            crown = 0.72 + clamp01(edge_gap / 0.08) * 0.20
            sr = (rr * 0.55 + 38.0) * best_tint * crown + best_warm
            sg = (rg * 0.55 + 39.0) * best_tint * crown + best_warm * 0.6
            sb = (rb * 0.55 + 42.0) * best_tint * crown - best_warm * 0.4

            # Dusty pale sandy mortar (brighter than dark basalt stones -> motivates invertHeight=True)
            mr = 166.0 + (rr - 128.0) * 0.18
            mg = 156.0 + (rg - 128.0) * 0.18
            mb = 136.0 + (rb - 128.0) * 0.18

            px[x, y] = (
                clamp255(mr + (sr - mr) * stone_mask),
                clamp255(mg + (sg - mg) * stone_mask),
                clamp255(mb + (sb - mb) * stone_mask),
            )
    return im


def build_courtyard_layer() -> Image.Image:
    """Periodic warm limestone ashlar flagstone texture with crisp 90-degree dark mortar seams.
    Brighter flat stones + dark mortar -> raw luma/local_contrast gives high h on stones."""
    rock = load_source_tile("talus_scree_rubble.jpg", (165, 156, 138), 1009)
    rock_px = rock.load()
    rows = 4
    cols = 4
    rng = random.Random(7001)
    tile_tint = [[rng.uniform(0.92, 1.08) for _ in range(cols)] for _ in range(rows)]
    tile_warm = [[rng.uniform(-6.0, 6.0) for _ in range(cols)] for _ in range(rows)]

    im = Image.new("RGB", (LAYER_SIZE, LAYER_SIZE))
    px = im.load()
    cell_h = LAYER_SIZE / rows
    cell_w = LAYER_SIZE / cols
    for y in range(LAYER_SIZE):
        ry = int(y / cell_h) % rows
        ly = (y % cell_h) / cell_h
        row_shift = 0.5 if (ry % 2 == 1) else 0.0
        for x in range(LAYER_SIZE):
            sx = (x / cell_w + row_shift) % cols
            rx = int(sx) % cols
            lx = sx - math.floor(sx)

            dist_edge = min(lx, 1.0 - lx, ly, 1.0 - ly)
            # Crisp 90-degree beveled stone border
            stone_mask = clamp01((dist_edge - 0.025) / 0.032)
            stone_mask = stone_mask * stone_mask * (3.0 - 2.0 * stone_mask)
            bevel = clamp01((dist_edge - 0.025) / 0.07)

            rr, rg, rb = rock_px[x, y]
            t = tile_tint[ry][rx]
            w_off = tile_warm[ry][rx]
            sr = (156.0 + (rr - 128.0) * 0.24) * t * (0.90 + 0.12 * bevel) + w_off
            sg = (149.0 + (rg - 128.0) * 0.24) * t * (0.90 + 0.12 * bevel) + w_off * 0.6
            sb = (132.0 + (rb - 128.0) * 0.24) * t * (0.90 + 0.12 * bevel) - w_off * 0.3

            # Dark recessed mortar crevices
            mr = 62.0 + (rr - 128.0) * 0.10
            mg = 58.0 + (rg - 128.0) * 0.10
            mb = 52.0 + (rb - 128.0) * 0.10

            px[x, y] = (
                clamp255(mr + (sr - mr) * stone_mask),
                clamp255(mg + (sg - mg) * stone_mask),
                clamp255(mb + (sb - mb) * stone_mask),
            )
    return im


def pack_height_proxy(rgb_img: Image.Image, invert_height: bool) -> tuple[Image.Image, dict]:
    """Packs height proxy into Alpha channel:
      h = clamp(0.65 * luma(RGB) + 0.35 * local_contrast(RGB), 0.0, 1.0)
    with optional selective inversion for dark-crevice/dark-stone materials.
    """
    w, h = rgb_img.size
    px = rgb_img.load()
    luma_img = Image.new("L", (w, h))
    lpx = luma_img.load()
    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            lpx[x, y] = clamp255(luma)

    # Periodic blur on 3x3 tiled luminance so local_contrast wraps seamlessly
    tiled = Image.new("L", (w * 3, h * 3))
    for ty in range(3):
        for tx in range(3):
            tiled.paste(luma_img, (tx * w, ty * h))
    blurred = tiled.filter(ImageFilter.GaussianBlur(radius=6)).crop((w, h, w * 2, h * 2))
    bpx = blurred.load()

    rgba = Image.new("RGBA", (w, h))
    opx = rgba.load()
    h_min = 1.0
    h_max = 0.0
    h_sum = 0.0
    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            l_val = lpx[x, y] / 255.0
            b_val = bpx[x, y] / 255.0
            local_contrast = clamp01(0.5 + (l_val - b_val) * 2.5)
            height_val = clamp01(0.65 * l_val + 0.35 * local_contrast)
            if invert_height:
                height_val = 1.0 - height_val
            if height_val < h_min:
                h_min = height_val
            if height_val > h_max:
                h_max = height_val
            h_sum += height_val
            opx[x, y] = (r, g, b, clamp255(height_val * 255.0))

    # Edge continuity metric (mean absolute RGB difference across opposite borders)
    edge_diff = 0.0
    for y in range(h):
        r0, g0, b0, a0 = opx[0, y]
        r1, g1, b1, a1 = opx[w - 1, y]
        edge_diff += abs(r0 - r1) + abs(g0 - g1) + abs(b0 - b1) + abs(a0 - a1)
    for x in range(w):
        r0, g0, b0, a0 = opx[x, 0]
        r1, g1, b1, a1 = opx[x, h - 1]
        edge_diff += abs(r0 - r1) + abs(g0 - g1) + abs(b0 - b1) + abs(a0 - a1)
    edge_delta = edge_diff / float((w + h) * 4 * 255)

    stats = {
        "min": h_min,
        "max": h_max,
        "mean": h_sum / float(w * h),
        "edgeDelta": edge_delta,
    }
    return rgba, stats


def bake_all() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    builders = {
        "void": build_void_layer,
        "water": build_water_layer,
        "mud": build_mud_layer,
        "sand": build_sand_layer,
        "dirt": build_dirt_layer,
        "grass": build_grass_layer,
        "cobble": build_cobble_layer,
        "courtyard": build_courtyard_layer,
    }

    preview = Image.new("RGB", (LAYER_SIZE * 4, LAYER_SIZE * 2))

    manifest_entries = []
    for spec in BIOME_SPECS:
        name = spec["name"]
        bid = spec["id"]
        rgb = builders[name]()
        rgba, stats = pack_height_proxy(rgb, spec["invertHeight"])

        filename = f"layer_{bid}_{name}.png"
        out_path = os.path.join(OUT_DIR, filename)
        rgba.save(out_path, optimize=True)
        rel_path = f"assets/tiles/terrain_array/{filename}"

        # Paste into contact sheet (left 3/4 RGB, right 1/4 height proxy grayscale)
        col = bid % 4
        row = bid // 4
        px0 = col * LAYER_SIZE
        py0 = row * LAYER_SIZE
        preview.paste(rgb, (px0, py0))
        alpha_l = rgba.getchannel("A").convert("RGB")
        preview.paste(alpha_l.crop((LAYER_SIZE * 3 // 4, 0, LAYER_SIZE, LAYER_SIZE)), (px0 + LAYER_SIZE * 3 // 4, py0))

        manifest_entries.append((spec, rel_path, stats))
        print(
            f"  [{bid}] {name:10s} -> {rel_path} "
            f"(inv={str(spec['invertHeight']):5s} h={stats['min']:.2f}..{stats['max']:.2f} "
            f"mean={stats['mean']:.2f} edgeDelta={stats['edgeDelta']:.4f})"
        )

    preview.save(PREVIEW_PATH, optimize=True)

    lines = [
        "-- Auto-generated by scripts/bake_terrain_array.py. Do not edit manually.",
        "return {",
        f"    layerSize = {LAYER_SIZE},",
        f"    layerCount = {len(manifest_entries)},",
        "    mipmaps = true,",
        f'    previewPath = "assets/tiles/terrain_array_preview.png",',
        "    layers = {",
    ]
    for spec, rel_path, stats in manifest_entries:
        lines.append("        {")
        lines.append(
            f"            id = {spec['id']},"
            f' name = "{spec["name"]}",'
            f" priority = {spec['priority']},"
        )
        lines.append(f'            path = "{rel_path}",')
        lines.append(
            f"            isWater = {'true' if spec['isWater'] else 'false'},"
            f" isArchitectural = {'true' if spec['isArchitectural'] else 'false'},"
            f" allowRotation = {'true' if spec['allowRotation'] else 'false'},"
        )
        lines.append(
            f"            heightInverted = {'true' if spec['invertHeight'] else 'false'},"
            f" heightMin = {stats['min']:.4f},"
            f" heightMax = {stats['max']:.4f},"
        )
        lines.append(
            f"            heightMean = {stats['mean']:.4f},"
            f" edgeDelta = {stats['edgeDelta']:.5f},"
        )
        lines.append("        },")
    lines.append("    },")
    lines.append("}")
    lines.append("")

    with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))

    print(f"Baked {len(manifest_entries)} terrain array layers -> {MANIFEST_PATH}")


if __name__ == "__main__":
    bake_all()
