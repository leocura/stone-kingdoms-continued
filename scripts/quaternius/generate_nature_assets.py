#!/usr/bin/env python3
"""Generate deterministic Phase 4 nature textures and declarative prefab blueprints.

Derived textures (stored in gitignored oc_assets/quaternius/stylized_nature/_derived/textures/
so raw CC0 packs are never mutated):
- Bark_Birch.png (pale papery birch bark with dark horizontal lenticels derived from Bark_DeadTree.png)
- Rocks_Iron_Diffuse.png, Rocks_Iron_Metallic.png, Rocks_Iron_Roughness.png
  (cool slate granite with rust-hematite & metallic iron ore veins derived from Rocks_Diffuse.png)
- Bark_CutCap.png, Bark_CutCap_Pine.png, Bark_CutCap_Birch.png, Bark_CutCap_Chestnut.png
  (concentric growth-ring end-caps for Blender-sliced stumps & felled logs)

Declarative prefab blueprints (tracked in git under assets/prefabs/):
- assets/prefabs/environment/trees/   (32 standing tree & seasonal variants)
- assets/prefabs/environment/rocks/   (17 rocks 1x1..4x4, stone outcrops, iron ore veins, desert rock)
- assets/prefabs/environment/flora/   (6 shrubs, calibrated fern/grass/flower/clover/mushroom clusters)
- assets/prefabs/environment/gardens/ (12 SmallGarden/MediumGarden/LargeGarden dioramas)
- assets/prefabs/roads/               (10 modular RockPath_* cobblestone tiles)

Usage:
    .venv/bin/python scripts/quaternius/generate_nature_assets.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import ligature_rules as lr

REPO_ROOT = lr.REPO_ROOT
NATURE_GLTF = lr.PACK_DIRS["stylized_nature"]["gltf"]
DERIVED_TEX_DIR = lr.PACK_DIRS["stylized_nature"]["derived"]
PREFABS_ROOT = REPO_ROOT / "assets" / "prefabs"


def _fbm_noise_2d(h: int, w: int, seed: int, octaves: list[tuple[int, int, float]]) -> np.ndarray:
    """Tileable smooth bilinear value noise using deterministic RNG."""
    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), dtype=np.float32)
    weight_sum = 0.0
    for gh, gw, amp in octaves:
        grid = rng.random((gh, gw), dtype=np.float32)
        im = Image.fromarray((grid * 255.0).astype(np.uint8), mode="L")
        up = np.asarray(im.resize((w, h), resample=Image.Resampling.BICUBIC), dtype=np.float32) / 255.0
        acc += up * amp
        weight_sum += amp
    return np.clip(acc / max(1e-6, weight_sum), 0.0, 1.0)


def generate_birch_bark_texture() -> Path:
    """Derive pale papery birch bark with dark horizontal lenticel markings."""
    out_path = DERIVED_TEX_DIR / "Bark_Birch.png"
    src_path = NATURE_GLTF / "Bark_DeadTree.png"
    with Image.open(src_path) as im:
        arr = np.asarray(im.convert("RGB"), dtype=np.float32) / 255.0

    h, w, _ = arr.shape
    luma = 0.299 * arr[..., 0] + 0.587 * arr[..., 1] + 0.114 * arr[..., 2]
    # Normalize bark grain around 0.5 so papery base preserves crisp creases
    lo, hi = np.percentile(luma, [5, 95])
    grain = np.clip((luma - lo) / max(1e-4, hi - lo), 0.0, 1.0)

    # Fine horizontal bark streaks (wide low-height frequency)
    streaks = _fbm_noise_2d(h, w, seed=1042, octaves=[(128, 8, 0.55), (256, 20, 0.30), (64, 4, 0.15)])
    knots = _fbm_noise_2d(h, w, seed=2048, octaves=[(16, 10, 0.5), (48, 28, 0.5)])

    # Cream-white birch paper base with subtle cool-warm variation
    base = np.zeros_like(arr)
    base[..., 0] = 0.80 + 0.16 * grain - 0.06 * knots
    base[..., 1] = 0.78 + 0.16 * grain - 0.06 * knots
    base[..., 2] = 0.73 + 0.15 * grain - 0.07 * knots

    # Dark horizontal lenticel eyes + occasional charcoal bark patches
    lenticel_mask = np.clip((streaks - 0.67) * 9.0, 0.0, 1.0) * (0.45 + 0.55 * (knots > 0.32))
    patch_mask = np.clip((knots - 0.76) * 7.0, 0.0, 1.0) * np.clip((0.55 - grain) * 2.4, 0.0, 1.0)
    dark_mask = np.clip(lenticel_mask * 0.85 + patch_mask * 0.72, 0.0, 0.92)

    dark_col = np.array([0.16, 0.14, 0.13], dtype=np.float32)
    rgb = base * (1.0 - dark_mask[..., None]) + dark_col * dark_mask[..., None]

    # Subtle lower-trunk charcoal/mossy root weathering
    v_grad = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None]
    root_dark = np.clip((v_grad - 0.82) / 0.18, 0.0, 1.0) ** 1.5
    rgb *= (1.0 - 0.38 * root_dark[..., None])

    rgba = np.concatenate([np.clip(rgb, 0.0, 1.0), np.ones((h, w, 1), dtype=np.float32)], axis=-1)
    out = Image.fromarray((rgba * 255.0 + 0.5).astype(np.uint8), mode="RGBA")
    out.save(out_path)
    return out_path


def generate_iron_ore_textures() -> tuple[Path, Path, Path]:
    """Derive iron-oxide & metallic hematite vein maps from Rocks_Diffuse.png."""
    src_path = NATURE_GLTF / "Rocks_Diffuse.png"
    with Image.open(src_path) as im:
        src = im.convert("RGB").resize((1024, 1024), resample=Image.Resampling.LANCZOS)
        arr = np.asarray(src, dtype=np.float32) / 255.0

    h, w, _ = arr.shape
    luma = 0.299 * arr[..., 0] + 0.587 * arr[..., 1] + 0.114 * arr[..., 2]
    # Cool dark granite/slate rock base so bright iron-oxide & steel veins pop clearly at 30 px
    slate = np.zeros_like(arr)
    slate[..., 0] = luma * 0.72 + 0.05
    slate[..., 1] = luma * 0.76 + 0.06
    slate[..., 2] = luma * 0.84 + 0.08

    # Ridged vein noise (1 - |2n - 1|) yields natural branching ore seams
    n1 = _fbm_noise_2d(h, w, seed=7001, octaves=[(6, 6, 0.5), (14, 14, 0.3), (32, 32, 0.2)])
    n2 = _fbm_noise_2d(h, w, seed=7002, octaves=[(10, 10, 0.5), (24, 24, 0.35), (64, 64, 0.15)])
    ridge = 1.0 - np.abs(2.0 * n1 - 1.0)
    vein = np.clip((ridge - 0.74) * 5.2, 0.0, 1.0)
    rust_halo = np.clip((ridge - 0.60) * 3.0, 0.0, 1.0) * (0.5 + 0.5 * n2)

    rust_col = np.array([0.62, 0.26, 0.11], dtype=np.float32)
    steel_col = np.array([0.66, 0.69, 0.76], dtype=np.float32)

    rgb = slate * (1.0 - 0.78 * rust_halo[..., None]) + rust_col * (0.78 * rust_halo[..., None])
    # Exposed crystalline iron ore gleams brightly inside the rust seams
    iron_core = np.clip((vein - 0.22) * 1.6, 0.0, 1.0) * (0.55 + 0.45 * n2)
    rgb = rgb * (1.0 - iron_core[..., None]) + steel_col * iron_core[..., None]

    # Roughness: matte stone (0.92), semi-matte rust (0.70), shiny iron vein (0.28)
    rough = np.full((h, w), 0.92, dtype=np.float32)
    rough = rough * (1.0 - rust_halo * 0.28) - iron_core * 0.42
    rough = np.clip(rough, 0.22, 0.96)

    # Metallic: non-metal stone (0.0), slight oxide (0.15), bright iron ore (0.88)
    metal = np.clip(rust_halo * 0.15 + iron_core * 0.85, 0.0, 0.92)

    diff_path = DERIVED_TEX_DIR / "Rocks_Iron_Diffuse.png"
    rough_path = DERIVED_TEX_DIR / "Rocks_Iron_Roughness.png"
    metal_path = DERIVED_TEX_DIR / "Rocks_Iron_Metallic.png"
    Image.fromarray((np.clip(rgb, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8), mode="RGB").save(diff_path)
    Image.fromarray((rough * 255.0 + 0.5).astype(np.uint8), mode="L").save(rough_path)
    Image.fromarray((metal * 255.0 + 0.5).astype(np.uint8), mode="L").save(metal_path)
    return diff_path, rough_path, metal_path


def generate_cut_cap_textures() -> list[Path]:
    """Generate concentric heartwood/sapwood tree-ring cross-section textures."""
    palettes = {
        "Bark_CutCap.png": ((0.44, 0.28, 0.16), (0.72, 0.54, 0.34), (0.34, 0.20, 0.12), 11),
        "Bark_CutCap_Pine.png": ((0.54, 0.35, 0.18), (0.80, 0.63, 0.38), (0.38, 0.22, 0.11), 22),
        "Bark_CutCap_Birch.png": ((0.64, 0.52, 0.36), (0.86, 0.78, 0.62), (0.28, 0.25, 0.22), 33),
        "Bark_CutCap_Chestnut.png": ((0.40, 0.22, 0.13), (0.68, 0.46, 0.28), (0.26, 0.16, 0.10), 44),
    }
    size = 512
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    nx = (xx / (size - 1)) * 2.0 - 1.0
    ny = (yy / (size - 1)) * 2.0 - 1.0
    rad = np.sqrt(nx * nx + ny * ny)
    ang = np.arctan2(ny, nx)
    paths: list[Path] = []
    for fname, (heart, sap, bark, seed) in palettes.items():
        wobble = _fbm_noise_2d(size, size, seed=seed, octaves=[(8, 8, 0.6), (20, 20, 0.4)]) - 0.5
        r_dist = rad + wobble * 0.08
        rings = 0.5 + 0.5 * np.sin(r_dist * 54.0 + np.sin(ang * 3.0) * 0.35)
        rings = rings ** 0.75
        heart_arr = np.array(heart, dtype=np.float32)
        sap_arr = np.array(sap, dtype=np.float32)
        bark_arr = np.array(bark, dtype=np.float32)
        sap_t = np.clip((r_dist - 0.25) / 0.65, 0.0, 1.0)
        wood = heart_arr * (1.0 - sap_t[..., None]) + sap_arr * sap_t[..., None]
        wood *= (0.76 + 0.28 * rings[..., None])
        # Subtle radial pith cracks
        crack = np.clip((np.abs(np.sin(ang * 4.0 + wobble * 1.4)) - 0.992) * 120.0, 0.0, 1.0) * np.clip(
            1.0 - r_dist * 1.4, 0.0, 1.0
        )
        wood *= (1.0 - 0.45 * crack[..., None])
        # Bark rim near outer edge
        bark_t = np.clip((r_dist - 0.88) / 0.08, 0.0, 1.0)
        rgb = wood * (1.0 - bark_t[..., None]) + bark_arr * bark_t[..., None]
        out_path = DERIVED_TEX_DIR / fname
        Image.fromarray((np.clip(rgb, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8), mode="RGB").save(out_path)
        paths.append(out_path)
    return paths


def _prop_render(samples: int = 24, sun_el: float = 54.0, shadow: bool = True, icon: bool = False) -> dict[str, Any]:
    return {
        "elevation_deg": 30.0,
        "yaw_deg": 45.0,
        "supersample": 4,
        "samples": samples,
        "padding_px": {"top": 4, "bottom": 4, "left": 4, "right": 4},
        "shadow_catcher": shadow,
        "auto_shadow_padding": shadow,
        "icon_size_px": 128,
        "render_icon": icon,
        "sun_azimuth_deg": 32.0,
        "sun_elevation_deg": sun_el,
        "sun_energy": 3.4,
        "color_management": "Standard",
        "exposure": -0.2,
    }


def _building_render(samples: int = 24, sun_el: float = 58.0, shadow: bool = False, icon: bool = False) -> dict[str, Any]:
    return {
        "elevation_deg": 30.0,
        "yaw_deg": 45.0,
        "supersample": 4,
        "samples": samples,
        "padding_px": {"top": 6, "bottom": 0, "left": 0, "right": 0},
        "shadow_catcher": shadow,
        "auto_shadow_padding": False,
        "icon_size_px": 128,
        "render_icon": icon,
        "sun_azimuth_deg": 32.0,
        "sun_elevation_deg": sun_el,
        "sun_energy": 3.4,
        "color_management": "Standard",
        "exposure": -0.2,
    }


def _tile_render(samples: int = 24, pad_top: int = 2) -> dict[str, Any]:
    return {
        "elevation_deg": 30.0,
        "yaw_deg": 45.0,
        "supersample": 4,
        "samples": samples,
        "padding_px": {"top": pad_top, "bottom": 0, "left": 0, "right": 0},
        "shadow_catcher": False,
        "auto_shadow_padding": False,
        "icon_size_px": 64,
        "render_icon": False,
        "sun_azimuth_deg": 32.0,
        "sun_elevation_deg": 52.0,
        "sun_energy": 3.4,
        "color_management": "Standard",
        "exposure": -0.2,
    }


def _default_pp(sat: float = 1.05, shadow_scale: float = 0.78, preserve_shadow: bool = True) -> dict[str, Any]:
    return {
        "alpha_cutout": 0.35,
        "preserve_shadow_alpha": preserve_shadow,
        "shadow_alpha_scale": shadow_scale,
        "saturation": sat,
        "contrast": 1.0,
        "brightness": 1.0,
    }


def _part(
    pid: str,
    asset: str,
    pos: list[float] | None = None,
    rot_y: float = 0.0,
    scale: float | list[float] = 1.0,
    pack: str = "stylized_nature",
    sub: str = "env",
    clip: bool | None = None,
    cast_shadow: bool = True,
    flora_scale: bool = False,
) -> dict[str, Any]:
    entry: dict[str, Any] = {
        "id": pid,
        "pack": pack,
        "asset": asset,
        "position": pos or [0.0, 0.0, 0.0],
        "rotation_deg": [0.0, float(rot_y), 0.0],
        "scale": scale,
        "layers": ["exterior"],
        "sub_assembly": sub,
        "cast_shadow": cast_shadow,
    }
    if clip is not None:
        entry["clip_below_ground"] = clip
    if flora_scale:
        entry["apply_default_flora_scale"] = True
    return entry


def _bp(
    bid: str,
    display_name: str,
    category: str,
    width: int,
    length: int,
    sprite_mode: str,
    parts: list[dict[str, Any]],
    render: dict[str, Any],
    postprocess: dict[str, Any],
    mat_overrides: dict[str, Any] | None = None,
    trim_px: int = 0,
    description: str = "",
) -> dict[str, Any]:
    data: dict[str, Any] = {
        "id": bid,
        "version": 1,
        "display_name": display_name,
        "description": description or display_name,
        "category": category,
        "footprint": {
            "width": width,
            "length": length,
            "tile_size_m": 2.0,
            "sprite_mode": sprite_mode,
            "trim_px": trim_px,
        },
        "layers": ["exterior"],
        "render": render,
        "postprocess": postprocess,
        "parts": parts,
    }
    if mat_overrides:
        data["material_overrides"] = mat_overrides
    return data


def build_tree_blueprints() -> list[tuple[Path, dict[str, Any]]]:
    out: list[tuple[Path, dict[str, Any]]] = []
    tdir = PREFABS_ROOT / "environment" / "trees"

    # Pine (Pine_1..5) — evergreen + winter frost + olive conifer seasonal masks
    pine_rots = [15.0, 72.0, -35.0, 118.0, -82.0]
    for idx in range(1, 6):
        bid = f"env_pine_{idx}"
        out.append((
            tdir / f"{bid}.json",
            _bp(
                bid, f"Pine Tree {idx}", "environment", 1, 1, "prop",
                [_part(f"pine_{idx}", f"Pine_{idx}.gltf", rot_y=pine_rots[idx - 1], scale=1.0, sub="tree", clip=True)],
                _prop_render(samples=24, sun_el=54.0, shadow=True),
                _default_pp(sat=1.05),
                {"Leaves_Pine": {"base_color_texture": "Leaf_Pine.png", "tint_rgb": [0.16, 0.36, 0.10]}},
                description=f"Stylized Nature Pine_{idx} with Z=0 root clip and neutral Leaf_Pine.png evergreen tint.",
            ),
        ))
    out.append((
        tdir / "env_pine_1_winter.json",
        _bp(
            "env_pine_1_winter", "Pine Tree 1 (Winter Frosted)", "environment", 1, 1, "prop",
            [_part("pine_1_w", "Pine_1.gltf", rot_y=15.0, scale=1.0, sub="tree", clip=True)],
            _prop_render(samples=24, sun_el=54.0, shadow=True),
            _default_pp(sat=0.92),
            {"Leaves_Pine": {"base_color_texture": "Leaf_Pine.png", "tint_rgb": [0.58, 0.72, 0.68]}},
            description="Seasonal winter-frosted pine using untinted Leaf_Pine.png mask.",
        ),
    ))
    out.append((
        tdir / "env_pine_4_olive.json",
        _bp(
            "env_pine_4_olive", "Pine Tree 4 (Warm Olive)", "environment", 1, 1, "prop",
            [_part("pine_4_o", "Pine_4.gltf", rot_y=118.0, scale=1.0, sub="tree", clip=True)],
            _prop_render(samples=24, sun_el=54.0, shadow=True),
            _default_pp(sat=1.02),
            {"Leaves_Pine": {"base_color_texture": "Leaf_Pine.png", "tint_rgb": [0.28, 0.40, 0.11]}},
            description="Warm cedar/olive pine variant using untinted Leaf_Pine.png mask.",
        ),
    ))

    # Oak (CommonTree_1..5) — lush summer greens + autumn amber/russet + spring chartreuse
    oak_tints = [
        [0.32, 0.56, 0.12],
        [0.28, 0.52, 0.10],
        [0.38, 0.58, 0.14],
        [0.30, 0.50, 0.11],
        [0.40, 0.60, 0.15],
    ]
    oak_rots = [20.0, 140.0, -50.0, 85.0, -110.0]
    for idx in range(1, 6):
        bid = f"env_oak_{idx}"
        out.append((
            tdir / f"{bid}.json",
            _bp(
                bid, f"Oak Tree {idx}", "environment", 1, 1, "prop",
                [_part(f"oak_{idx}", f"CommonTree_{idx}.gltf", rot_y=oak_rots[idx - 1], scale=1.0, sub="tree", clip=True)],
                _prop_render(samples=24, sun_el=54.0, shadow=True),
                _default_pp(sat=1.05),
                {"Leaves_NormalTree": {"base_color_texture": "Leaves_NormalTree.png", "tint_rgb": oak_tints[idx - 1]}},
                description=f"Stylized Nature CommonTree_{idx} oak variant using neutral Leaves_NormalTree.png mask.",
            ),
        ))
    seasonal_oaks = [
        ("env_oak_1_autumn", "Oak Tree 1 (Autumn Amber)", "CommonTree_1.gltf", 20.0, [0.76, 0.44, 0.09]),
        ("env_oak_2_autumn", "Oak Tree 2 (Autumn Russet)", "CommonTree_2.gltf", 140.0, [0.70, 0.25, 0.08]),
        ("env_oak_3_spring", "Oak Tree 3 (Spring Lime)", "CommonTree_3.gltf", -50.0, [0.42, 0.64, 0.12]),
    ]
    for bid, name, asset, rot_y, tint in seasonal_oaks:
        out.append((
            tdir / f"{bid}.json",
            _bp(
                bid, name, "environment", 1, 1, "prop",
                [_part(bid, asset, rot_y=rot_y, scale=1.0, sub="tree", clip=True)],
                _prop_render(samples=24, sun_el=54.0, shadow=True),
                _default_pp(sat=1.06),
                {"Leaves_NormalTree": {"base_color_texture": "Leaves_NormalTree.png", "tint_rgb": tint}},
                description=f"Seasonal {name} variant using neutral Leaves_NormalTree.png mask.",
            ),
        ))

    # Chestnut (TwistedTree_1..5 scaled 0.62x so height ~9.7-11.7m harmonizes with village)
    chestnut_tints = [
        [0.26, 0.50, 0.13],
        [0.34, 0.54, 0.12],
        [0.24, 0.46, 0.11],
        [0.68, 0.44, 0.12],
        [0.76, 0.30, 0.11],
    ]
    chestnut_rots = [12.0, -40.0, 95.0, 150.0, -125.0]
    for idx in range(1, 6):
        bid = f"env_chestnut_{idx}"
        out.append((
            tdir / f"{bid}.json",
            _bp(
                bid, f"Chestnut Tree {idx}", "environment", 1, 1, "prop",
                [_part(f"chestnut_{idx}", f"TwistedTree_{idx}.gltf", rot_y=chestnut_rots[idx - 1], scale=0.62, sub="tree", clip=True)],
                _prop_render(samples=24, sun_el=56.0, shadow=True),
                _default_pp(sat=1.06),
                {"Leaves_TwistedTree": {"base_color_texture": "Leaves_TwistedTree.png", "tint_rgb": chestnut_tints[idx - 1]}},
                description=f"Stylized Nature TwistedTree_{idx} scaled 0.62x for mature chestnut canopy scale.",
            ),
        ))
    out.append((
        tdir / "env_chestnut_1_autumn.json",
        _bp(
            "env_chestnut_1_autumn", "Chestnut Tree 1 (Autumn Crimson)", "environment", 1, 1, "prop",
            [_part("chestnut_1_a", "TwistedTree_1.gltf", rot_y=12.0, scale=0.62, sub="tree", clip=True)],
            _prop_render(samples=24, sun_el=56.0, shadow=True),
            _default_pp(sat=1.04),
            {"Leaves_TwistedTree": {"base_color_texture": "Leaves_TwistedTree_C.png"}},
            description="Native autumn crimson TwistedTree_1 variant using Leaves_TwistedTree_C.png.",
        ),
    ))

    # Birch (pale derived Bark_Birch.png on slender CommonTree_2..5)
    birch_specs = [
        ("env_birch_1", "Birch Tree 1", "CommonTree_3.gltf", 25.0, 1.0, [0.56, 0.74, 0.18]),
        ("env_birch_2", "Birch Tree 2", "CommonTree_4.gltf", -65.0, 0.98, [0.52, 0.70, 0.16]),
        ("env_birch_3", "Birch Tree 3", "CommonTree_5.gltf", 110.0, 1.05, [0.60, 0.76, 0.20]),
        ("env_birch_4", "Birch Tree 4", "CommonTree_2.gltf", -145.0, 0.94, [0.54, 0.72, 0.17]),
    ]
    for bid, name, asset, rot_y, sc, leaf_tint in birch_specs:
        out.append((
            tdir / f"{bid}.json",
            _bp(
                bid, name, "environment", 1, 1, "prop",
                [_part(bid, asset, rot_y=rot_y, scale=sc, sub="tree", clip=True)],
                _prop_render(samples=24, sun_el=54.0, shadow=True),
                _default_pp(sat=1.04),
                {
                    "Bark_NormalTree": {"base_color_texture": "Bark_Birch.png", "roughness": 0.86},
                    "Leaves_NormalTree": {"base_color_texture": "Leaves_NormalTree.png", "tint_rgb": leaf_tint},
                },
                description=f"Birch tree using slender {asset} with derived pale papery Bark_Birch.png.",
            ),
        ))
    out.append((
        tdir / "env_birch_1_autumn.json",
        _bp(
            "env_birch_1_autumn", "Birch Tree 1 (Autumn Gold)", "environment", 1, 1, "prop",
            [_part("birch_1_a", "CommonTree_3.gltf", rot_y=25.0, scale=1.0, sub="tree", clip=True)],
            _prop_render(samples=24, sun_el=54.0, shadow=True),
            _default_pp(sat=1.06),
            {
                "Bark_NormalTree": {"base_color_texture": "Bark_Birch.png", "roughness": 0.86},
                "Leaves_NormalTree": {"base_color_texture": "Leaves_NormalTree.png", "tint_rgb": [1.05, 0.76, 0.16]},
            },
            description="Seasonal golden autumn birch using Bark_Birch.png and Leaves_NormalTree.png mask.",
        ),
    ))

    # Dead trees (DeadTree_1..5 scaled to harmonize 8-11 m + pale dead birch)
    dead_scales = [0.82, 0.76, 0.70, 0.72, 0.62]
    dead_rots = [18.0, 95.0, -35.0, 145.0, -90.0]
    for idx in range(1, 6):
        bid = f"env_dead_{idx}"
        out.append((
            tdir / f"{bid}.json",
            _bp(
                bid, f"Dead Tree {idx}", "environment", 1, 1, "prop",
                [_part(bid, f"DeadTree_{idx}.gltf", rot_y=dead_rots[idx - 1], scale=dead_scales[idx - 1], sub="tree", clip=True)],
                _prop_render(samples=24, sun_el=54.0, shadow=True),
                _default_pp(sat=0.95),
                description=f"Stylized Nature DeadTree_{idx} scaled {dead_scales[idx - 1]}x with Z=0 root clip.",
            ),
        ))
    out.append((
        tdir / "env_birch_dead_1.json",
        _bp(
            "env_birch_dead_1", "Dead Birch Tree", "environment", 1, 1, "prop",
            [_part("birch_dead_1", "DeadTree_1.gltf", rot_y=32.0, scale=0.80, sub="tree", clip=True)],
            _prop_render(samples=24, sun_el=54.0, shadow=True),
            _default_pp(sat=0.95),
            {"Bark_DeadTree": {"base_color_texture": "Bark_Birch.png", "roughness": 0.88}},
            description="Dead birch tree using DeadTree_1 with derived Bark_Birch.png.",
        ),
    ))
    return out


def build_rock_and_ore_blueprints() -> list[tuple[Path, dict[str, Any]]]:
    out: list[tuple[Path, dict[str, Any]]] = []
    rdir = PREFABS_ROOT / "environment" / "rocks"

    # Rock_1x1 (3 variants)
    for idx, (asset, rot_y, sc) in enumerate(
        [("Rock_Medium_1.gltf", 20.0, 0.56), ("Rock_Medium_2.gltf", 110.0, 0.58), ("Rock_Medium_3.gltf", -45.0, 0.52)],
        start=1,
    ):
        bid = f"env_rock_1x1_{idx}"
        out.append((
            rdir / f"{bid}.json",
            _bp(
                bid, f"Rock 1x1 #{idx}", "environment", 1, 1, "prop",
                [
                    _part("boulder", asset, [0.0, 0.0, 0.0], rot_y=rot_y, scale=sc, sub="rock", clip=True),
                    _part("peb_a", f"Pebble_Round_{idx}.gltf", [0.65, 0.0, 0.52], rot_y=35.0, scale=1.0, sub="rock"),
                    _part("peb_b", f"Pebble_Square_{idx}.gltf", [-0.62, 0.0, 0.45], rot_y=-25.0, scale=0.9, sub="rock"),
                ],
                _prop_render(samples=24, sun_el=54.0, shadow=True),
                _default_pp(sat=1.0),
                description=f"1x1 boulder cluster based on {asset}.",
            ),
        ))

    # Rock_2x2 (62 px locked building width)
    out.append((
        rdir / "env_rock_2x2_1.json",
        _bp(
            "env_rock_2x2_1", "Rock Cluster 2x2 #1", "environment", 2, 2, "building",
            [
                _part("main", "Rock_Medium_1.gltf", [-0.35, 0.0, -0.35], rot_y=28.0, scale=[0.88, 1.05, 0.88], sub="rock", clip=True),
                _part("side", "Rock_Medium_2.gltf", [0.85, 0.0, 0.55], rot_y=142.0, scale=[0.66, 0.78, 0.66], sub="rock", clip=True),
                _part("low", "Rock_Medium_3.gltf", [-0.75, 0.0, 0.85], rot_y=-65.0, scale=[0.52, 0.56, 0.52], sub="rock", clip=True),
                _part("p1", "Pebble_Round_2.gltf", [0.25, 0.0, 1.35], rot_y=15.0, scale=1.25, sub="rock"),
                _part("p2", "Pebble_Square_4.gltf", [-1.35, 0.0, 0.25], rot_y=55.0, scale=1.2, sub="rock"),
            ],
            _building_render(samples=24, shadow=False),
            _default_pp(sat=1.0, preserve_shadow=False),
            trim_px=2,
        ),
    ))
    out.append((
        rdir / "env_rock_2x2_2.json",
        _bp(
            "env_rock_2x2_2", "Rock Cluster 2x2 #2", "environment", 2, 2, "building",
            [
                _part("main", "Rock_Medium_3.gltf", [0.25, 0.0, -0.25], rot_y=-30.0, scale=[0.82, 1.15, 0.82], sub="rock", clip=True),
                _part("side", "Rock_Medium_1.gltf", [-0.85, 0.0, 0.45], rot_y=85.0, scale=[0.62, 0.74, 0.62], sub="rock", clip=True),
                _part("low", "Rock_Medium_2.gltf", [0.85, 0.0, 0.88], rot_y=165.0, scale=[0.50, 0.48, 0.50], sub="rock", clip=True),
                _part("p1", "Pebble_Round_4.gltf", [-0.20, 0.0, 1.30], rot_y=-40.0, scale=1.3, sub="rock"),
                _part("p2", "Pebble_Square_2.gltf", [1.30, 0.0, 0.05], rot_y=25.0, scale=1.15, sub="rock"),
            ],
            _building_render(samples=24, shadow=False),
            _default_pp(sat=1.0, preserve_shadow=False),
            trim_px=2,
        ),
    ))

    # Rock_3x3 (94 px locked building width)
    out.append((
        rdir / "env_rock_3x3_1.json",
        _bp(
            "env_rock_3x3_1", "Rock Formation 3x3 #1", "environment", 3, 3, "building",
            [
                _part("peak", "Rock_Medium_1.gltf", [-0.45, 0.0, -0.60], rot_y=15.0, scale=[1.15, 1.65, 1.10], sub="rock", clip=True),
                _part("east", "Rock_Medium_3.gltf", [1.15, 0.0, -0.10], rot_y=102.0, scale=[0.88, 1.18, 0.88], sub="rock", clip=True),
                _part("south", "Rock_Medium_2.gltf", [-0.30, 0.0, 1.15], rot_y=-70.0, scale=[0.95, 0.92, 0.90], sub="rock", clip=True),
                _part("west", "Rock_Medium_2.gltf", [-1.65, 0.0, 0.35], rot_y=55.0, scale=[0.66, 0.80, 0.66], sub="rock", clip=True),
                _part("front", "Rock_Medium_1.gltf", [1.10, 0.0, 1.35], rot_y=155.0, scale=[0.54, 0.56, 0.54], sub="rock", clip=True),
                _part("p1", "Pebble_Round_1.gltf", [0.40, 0.0, 2.05], rot_y=10.0, scale=1.6, sub="rock"),
                _part("p2", "Pebble_Square_3.gltf", [-1.20, 0.0, 1.95], rot_y=70.0, scale=1.4, sub="rock"),
            ],
            _building_render(samples=24, shadow=False),
            _default_pp(sat=1.0, preserve_shadow=False),
            trim_px=2,
        ),
    ))
    out.append((
        rdir / "env_rock_3x3_2.json",
        _bp(
            "env_rock_3x3_2", "Rock Formation 3x3 #2", "environment", 3, 3, "building",
            [
                _part("peak", "Rock_Medium_3.gltf", [0.25, 0.0, -0.45], rot_y=-40.0, scale=[1.10, 1.72, 1.05], sub="rock", clip=True),
                _part("west", "Rock_Medium_1.gltf", [-1.25, 0.0, -0.20], rot_y=72.0, scale=[0.88, 1.12, 0.88], sub="rock", clip=True),
                _part("se", "Rock_Medium_2.gltf", [1.20, 0.0, 0.95], rot_y=128.0, scale=[0.78, 0.82, 0.78], sub="rock", clip=True),
                _part("sw", "Rock_Medium_3.gltf", [-0.85, 0.0, 1.25], rot_y=-120.0, scale=[0.66, 0.70, 0.66], sub="rock", clip=True),
                _part("p1", "Pebble_Round_3.gltf", [0.05, 0.0, 1.95], rot_y=-20.0, scale=1.55, sub="rock"),
                _part("p2", "Pebble_Square_6.gltf", [1.85, 0.0, 0.15], rot_y=45.0, scale=1.4, sub="rock"),
            ],
            _building_render(samples=24, shadow=False),
            _default_pp(sat=1.0, preserve_shadow=False),
            trim_px=2,
        ),
    ))

    # Rock_4x4 (126 px locked building width)
    out.append((
        rdir / "env_rock_4x4_1.json",
        _bp(
            "env_rock_4x4_1", "Rock Crag 4x4", "environment", 4, 4, "building",
            [
                _part("summit", "Rock_Medium_1.gltf", [-0.55, 0.0, -0.80], rot_y=22.0, scale=[1.45, 2.05, 1.35], sub="rock", clip=True),
                _part("ridge_e", "Rock_Medium_3.gltf", [1.45, 0.0, -0.55], rot_y=118.0, scale=[1.15, 1.55, 1.15], sub="rock", clip=True),
                _part("ridge_w", "Rock_Medium_2.gltf", [-2.05, 0.0, 0.20], rot_y=-48.0, scale=[1.05, 1.32, 1.05], sub="rock", clip=True),
                _part("mid_s", "Rock_Medium_1.gltf", [0.35, 0.0, 1.15], rot_y=78.0, scale=[1.02, 1.10, 0.96], sub="rock", clip=True),
                _part("toe_se", "Rock_Medium_2.gltf", [1.95, 0.0, 1.35], rot_y=160.0, scale=[0.74, 0.72, 0.74], sub="rock", clip=True),
                _part("toe_sw", "Rock_Medium_3.gltf", [-1.35, 0.0, 1.90], rot_y=-110.0, scale=[0.72, 0.68, 0.72], sub="rock", clip=True),
                _part("p1", "Pebble_Round_5.gltf", [0.25, 0.0, 2.75], rot_y=15.0, scale=1.8, sub="rock"),
                _part("p2", "Pebble_Square_1.gltf", [1.40, 0.0, 2.55], rot_y=60.0, scale=1.6, sub="rock"),
                _part("p3", "Pebble_Square_5.gltf", [-2.40, 0.0, 1.45], rot_y=-30.0, scale=1.6, sub="rock"),
            ],
            _building_render(samples=24, shadow=False),
            _default_pp(sat=1.0, preserve_shadow=False),
            trim_px=2,
        ),
    ))

    # Quarry Stone outcrops (1x1 flat fractured pale limestone)
    stone_ovr = {"Rocks": {"tint_rgb": [1.35, 1.30, 1.24], "roughness": 0.92}, "PathRocks": {"tint_rgb": [1.28, 1.24, 1.18]}}
    for idx in range(1, 5):
        bid = f"env_stone_{idx}"
        rot_a = idx * 47.0
        rot_b = idx * -33.0
        out.append((
            rdir / f"{bid}.json",
            _bp(
                bid, f"Stone Outcrop {idx}", "environment", 1, 1, "prop",
                [
                    _part("slab", f"Rock_Medium_{((idx - 1) % 3) + 1}.gltf", [0.0, 0.0, 0.0], rot_y=rot_a, scale=[0.52, 0.24, 0.52], sub="stone", clip=True),
                    _part("chip", f"Rock_Medium_{(idx % 3) + 1}.gltf", [0.42, 0.0, -0.30], rot_y=rot_b, scale=[0.30, 0.19, 0.30], sub="stone", clip=True),
                    _part("p1", f"Pebble_Square_{idx}.gltf", [-0.55, 0.0, 0.36], rot_y=rot_a, scale=1.1, sub="stone"),
                    _part("p2", f"Pebble_Round_{((idx) % 5) + 1}.gltf", [0.58, 0.0, 0.42], rot_y=rot_b, scale=1.0, sub="stone"),
                ],
                _prop_render(samples=24, sun_el=58.0, shadow=False),
                _default_pp(sat=0.92, preserve_shadow=False),
                stone_ovr,
                description=f"Quarry limestone outcrop {idx} with pale Rock_Medium + Pebble cluster.",
            ),
        ))

    # Iron ore veins (1x1 metallic hematite outcrops using derived Rocks_Iron_*.png)
    iron_ovr = {
        "Rocks": {
            "base_color_texture": "Rocks_Iron_Diffuse.png",
            "roughness_map": "Rocks_Iron_Roughness.png",
            "metallic_map": "Rocks_Iron_Metallic.png",
        },
        "PathRocks": {"tint_rgb": [0.72, 0.54, 0.46], "metallic": 0.45, "roughness": 0.55},
    }
    for idx in range(1, 5):
        bid = f"env_iron_{idx}"
        rot_a = idx * 63.0
        rot_b = idx * -41.0
        out.append((
            rdir / f"{bid}.json",
            _bp(
                bid, f"Iron Ore Vein {idx}", "environment", 1, 1, "prop",
                [
                    _part("vein_a", f"Rock_Medium_{((idx - 1) % 3) + 1}.gltf", [-0.08, 0.0, 0.05], rot_y=rot_a, scale=[0.58, 0.36, 0.56], sub="iron", clip=True),
                    _part("vein_b", f"Rock_Medium_{((idx + 1) % 3) + 1}.gltf", [0.48, 0.0, -0.22], rot_y=rot_b, scale=[0.38, 0.30, 0.36], sub="iron", clip=True),
                    _part("p1", f"Pebble_Square_{idx + 1}.gltf", [-0.56, 0.0, 0.44], rot_y=rot_a, scale=1.15, sub="iron"),
                    _part("p2", f"Pebble_Round_{idx}.gltf", [0.58, 0.0, 0.42], rot_y=rot_b, scale=1.05, sub="iron"),
                ],
                _prop_render(samples=28, sun_el=56.0, shadow=False),
                _default_pp(sat=1.08, preserve_shadow=False),
                iron_ovr,
                description=f"Iron ore outcrop {idx} with derived hematite/metallic vein PBR maps.",
            ),
        ))

    # Desert-biome rock showcase using bonus Rocks_Desert_Diffuse.png
    out.append((
        rdir / "env_rock_desert_1.json",
        _bp(
            "env_rock_desert_1", "Desert Rock Variant", "environment", 1, 1, "prop",
            [_part("desert_rock", "Rock_Medium_2.gltf", rot_y=30.0, scale=0.58, sub="rock", clip=True)],
            _prop_render(samples=24, sun_el=54.0, shadow=True),
            _default_pp(sat=1.02),
            {"Rocks": {"base_color_texture": "Rocks_Desert_Diffuse.png"}},
            description="Arid-biome rock variant using bonus Rocks_Desert_Diffuse.png texture.",
        ),
    ))
    return out


def build_flora_blueprints() -> list[tuple[Path, dict[str, Any]]]:
    out: list[tuple[Path, dict[str, Any]]] = []
    fdir = PREFABS_ROOT / "environment" / "flora"

    specs = [
        (
            "env_shrub_tall_1", "Tall Shrub 1 (Leafy Bush)",
            [
                _part("bush", "Bush_Common.gltf", [0.0, 0.0, 0.0], rot_y=15.0, scale=0.95, sub="shrub"),
                _part("grass", "Grass_Common_Short.gltf", [0.58, 0.0, 0.42], rot_y=40.0, scale=0.35, sub="shrub"),
            ],
        ),
        (
            "env_shrub_tall_2", "Tall Shrub 2 (Flowering Bush)",
            [
                _part("bush", "Bush_Common_Flowers.gltf", [0.0, 0.0, 0.0], rot_y=-35.0, scale=0.92, sub="shrub"),
                _part("clover", "Clover_1.gltf", [-0.55, 0.0, 0.40], rot_y=20.0, scale=0.35, sub="shrub"),
            ],
        ),
        (
            "env_shrub_tall_3", "Tall Shrub 3 (Woodland Fern)",
            [
                _part("fern", "Fern_1.gltf", [0.0, 0.0, 0.0], rot_y=25.0, scale=0.25, sub="shrub", clip=True),
                _part("plant", "Plant_1.gltf", [0.42, 0.0, -0.35], rot_y=85.0, scale=0.58, sub="shrub"),
                _part("shroom", "Mushroom_Common.gltf", [-0.45, 0.0, 0.48], rot_y=-15.0, scale=0.72, sub="shrub"),
            ],
        ),
        (
            "env_shrub_short_1", "Short Shrub 1 (Meadow Grass & Flowers)",
            [
                _part("g1", "Grass_Common_Tall.gltf", [-0.28, 0.0, -0.18], rot_y=18.0, scale=0.35, sub="flora"),
                _part("g2", "Grass_Wispy_Short.gltf", [0.35, 0.0, 0.22], rot_y=-55.0, scale=0.35, sub="flora"),
                _part("f1", "Flower_3_Group.gltf", [0.05, 0.0, 0.12], rot_y=32.0, scale=0.35, sub="flora"),
            ],
        ),
        (
            "env_shrub_short_2", "Short Shrub 2 (Clover & Wildflowers)",
            [
                _part("f1", "Flower_4_Group.gltf", [-0.10, 0.0, -0.08], rot_y=12.0, scale=0.35, sub="flora"),
                _part("c1", "Clover_2.gltf", [0.36, 0.0, 0.25], rot_y=70.0, scale=0.35, sub="flora"),
                # Plant_7 auto-nudges -0.079 m via ligature_rules.GROUND_NUDGE_OFFSETS_YUP!
                _part("p7", "Plant_7.gltf", [-0.38, 0.0, 0.30], rot_y=-30.0, scale=0.65, sub="flora"),
            ],
        ),
        (
            "env_shrub_short_3", "Short Shrub 3 (Broadleaf & Fungi)",
            [
                # Plant_7_Big auto-nudges -0.050 m via ligature_rules.GROUND_NUDGE_OFFSETS_YUP!
                _part("p7b", "Plant_7_Big.gltf", [0.0, 0.0, 0.0], rot_y=28.0, scale=0.72, sub="flora"),
                _part("g1", "Grass_Wispy_Tall.gltf", [-0.38, 0.0, -0.25], rot_y=45.0, scale=0.35, sub="flora"),
                _part("m1", "Mushroom_Laetiporus.gltf", [0.38, 0.0, 0.28], rot_y=-22.0, scale=0.58, sub="flora"),
            ],
        ),
    ]
    for bid, name, parts in specs:
        out.append((
            fdir / f"{bid}.json",
            _bp(
                bid, name, "environment", 1, 1, "prop", parts,
                _prop_render(samples=24, sun_el=54.0, shadow=True),
                _default_pp(sat=1.08),
                description=f"RTS-calibrated undergrowth cluster ({name}).",
            ),
        ))
    return out


def build_garden_blueprints() -> list[tuple[Path, dict[str, Any]]]:
    out: list[tuple[Path, dict[str, Any]]] = []
    gdir = PREFABS_ROOT / "environment" / "gardens"

    # SmallGarden (2x2 = 62 px, 6 variations)
    small_defs = [
        # 1: formal cross-path + flowering bush + bench
        [
            _part("path_nw", "RockPath_Square_Wide.gltf", [-1.0, 0.0, -1.0], sub="path", cast_shadow=False),
            _part("path_se", "RockPath_Square_Wide.gltf", [1.0, 0.0, 1.0], sub="path", cast_shadow=False),
            _part("bush_ne", "Bush_Common_Flowers.gltf", [0.95, 0.0, -0.95], rot_y=20.0, scale=0.72, sub="flora"),
            _part("bush_sw", "Bush_Common_Flowers.gltf", [-0.95, 0.0, 0.95], rot_y=-40.0, scale=0.72, sub="flora"),
            _part("bench", "Bench.gltf", [-0.95, 0.0, -1.15], rot_y=45.0, scale=0.52, pack="fantasy_props", sub="furniture"),
        ],
        # 2: flower bed & round stepping stones
        [
            _part("s1", "RockPath_Round_Wide.gltf", [0.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("f1", "Flower_3_Group.gltf", [-1.05, 0.0, -0.95], rot_y=12.0, scale=0.35, sub="flora"),
            _part("f2", "Flower_4_Group.gltf", [1.05, 0.0, -0.90], rot_y=60.0, scale=0.35, sub="flora"),
            _part("f3", "Flower_3_Group.gltf", [-1.00, 0.0, 1.05], rot_y=-45.0, scale=0.35, sub="flora"),
            _part("f4", "Flower_4_Group.gltf", [1.00, 0.0, 1.00], rot_y=125.0, scale=0.35, sub="flora"),
            _part("vase", "Vase_2.gltf", [0.0, 0.0, 0.0], scale=0.95, pack="fantasy_props", sub="furniture"),
        ],
        # 3: clipped hedge nook
        [
            _part("p1", "RockPath_Square_Thin.gltf", [0.0, 0.0, 0.85], rot_y=90.0, sub="path", cast_shadow=False),
            _part("h1", "Bush_Common.gltf", [-0.95, 0.0, -0.95], rot_y=0.0, scale=0.78, sub="flora"),
            _part("h2", "Bush_Common.gltf", [0.95, 0.0, -0.95], rot_y=90.0, scale=0.78, sub="flora"),
            _part("f1", "Flower_4_Group.gltf", [0.0, 0.0, -0.95], rot_y=35.0, scale=0.38, sub="flora"),
            _part("fence", "Prop_WoodenFence_Extension1.gltf", [0.0, 0.0, -1.75], rot_y=0.0, scale=0.95, pack="medieval_village", sub="border"),
        ],
        # 4: fern & boulder rockery
        [
            _part("rk", "Rock_Medium_2.gltf", [-0.55, 0.0, -0.55], rot_y=30.0, scale=0.38, sub="rock", clip=True),
            _part("fn", "Fern_1.gltf", [0.55, 0.0, -0.45], rot_y=-25.0, scale=0.18, sub="flora", clip=True),
            _part("p1", "RockPath_Round_Small_1.gltf", [0.25, 0.0, 0.85], sub="path", cast_shadow=False),
            _part("p2", "RockPath_Round_Small_2.gltf", [-0.75, 0.0, 0.90], sub="path", cast_shadow=False),
            _part("cl", "Clover_1.gltf", [1.05, 0.0, 0.70], scale=0.35, sub="flora"),
        ],
        # 5: rustic bench & grass patch
        [
            _part("p1", "RockPath_Square_Wide.gltf", [0.0, 0.0, 0.35], sub="path", cast_shadow=False),
            _part("bench", "Bench.gltf", [0.0, 0.0, -0.85], rot_y=0.0, scale=0.58, pack="fantasy_props", sub="furniture"),
            _part("b1", "Bush_Common_Flowers.gltf", [-1.20, 0.0, -0.85], rot_y=45.0, scale=0.62, sub="flora"),
            _part("g1", "Grass_Common_Short.gltf", [1.20, 0.0, -0.75], scale=0.35, sub="flora"),
            _part("f1", "Flower_3_Single.gltf", [1.15, 0.0, 0.80], scale=0.38, sub="flora"),
        ],
        # 6: pebbled clover circle
        [
            _part("rp", "RockPath_Round_Wide.gltf", [0.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("c1", "Clover_2.gltf", [-1.15, 0.0, -0.85], scale=0.35, sub="flora"),
            _part("c2", "Clover_1.gltf", [1.15, 0.0, 0.85], scale=0.35, sub="flora"),
            _part("b1", "Bush_Common.gltf", [1.05, 0.0, -1.00], scale=0.56, sub="flora"),
            _part("b2", "Bush_Common_Flowers.gltf", [-1.05, 0.0, 1.00], scale=0.56, sub="flora"),
            _part("pb", "Pebble_Round_2.gltf", [0.0, 0.0, 1.35], scale=1.2, sub="rock"),
        ],
    ]
    for idx, parts in enumerate(small_defs, start=1):
        bid = f"env_small_garden_{idx}"
        out.append((
            gdir / f"{bid}.json",
            _bp(
                bid, f"Small Garden {idx}", "environment", 2, 2, "building", parts,
                _building_render(samples=24, shadow=True, icon=(idx == 1)),
                _default_pp(sat=1.08),
                trim_px=2,
            ),
        ))

    # MediumGarden (3x3 = 94 px, 3 variations)
    med_defs = [
        # 1: cross walkway courtyard with flowering corners & central bench
        [
            _part("pw_n", "RockPath_Square_Wide.gltf", [0.0, 0.0, -2.0], sub="path", cast_shadow=False),
            _part("pw_c", "RockPath_Square_Wide.gltf", [0.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("pw_s", "RockPath_Square_Wide.gltf", [0.0, 0.0, 2.0], sub="path", cast_shadow=False),
            _part("pw_w", "RockPath_Square_Wide.gltf", [-2.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("pw_e", "RockPath_Square_Wide.gltf", [2.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("b_nw", "Bush_Common_Flowers.gltf", [-1.95, 0.0, -1.95], rot_y=15.0, scale=0.82, sub="flora"),
            _part("b_ne", "Bush_Common_Flowers.gltf", [1.95, 0.0, -1.95], rot_y=105.0, scale=0.82, sub="flora"),
            _part("b_sw", "Bush_Common.gltf", [-1.95, 0.0, 1.95], rot_y=-35.0, scale=0.76, sub="flora"),
            _part("b_se", "Bush_Common.gltf", [1.95, 0.0, 1.95], rot_y=65.0, scale=0.76, sub="flora"),
            _part("bench", "Bench.gltf", [0.0, 0.0, -0.55], rot_y=0.0, scale=0.62, pack="fantasy_props", sub="furniture"),
            _part("vase", "Vase_2.gltf", [0.0, 0.0, 0.55], scale=1.05, pack="fantasy_props", sub="furniture"),
        ],
        # 2: fenced flower meadow with accent birch tree
        [
            _part("rp", "RockPath_Round_Wide.gltf", [0.0, 0.0, 1.0], sub="path", cast_shadow=False),
            _part("rp2", "RockPath_Round_Small_1.gltf", [0.0, 0.0, -0.75], sub="path", cast_shadow=False),
            _part("tree", "CommonTree_5.gltf", [-1.45, 0.0, -1.45], rot_y=30.0, scale=0.56, sub="flora", clip=True),
            _part("f1", "Flower_3_Group.gltf", [1.45, 0.0, -1.35], scale=0.38, sub="flora"),
            _part("f2", "Flower_4_Group.gltf", [1.55, 0.0, 1.25], scale=0.38, sub="flora"),
            _part("f3", "Flower_3_Group.gltf", [-1.55, 0.0, 1.35], scale=0.38, sub="flora"),
            _part("fn", "Fern_1.gltf", [-1.85, 0.0, 0.10], scale=0.20, sub="flora", clip=True),
            _part("fw1", "Prop_WoodenFence_Extension1.gltf", [-1.0, 0.0, -2.75], rot_y=0.0, scale=1.0, pack="medieval_village", sub="border"),
            _part("fw2", "Prop_WoodenFence_Single.gltf", [1.0, 0.0, -2.75], rot_y=0.0, scale=1.0, pack="medieval_village", sub="border"),
        ],
        # 3: stone-edged sitting grove
        [
            _part("p1", "RockPath_Square_Wide.gltf", [-1.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("p2", "RockPath_Square_Wide.gltf", [1.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("rk1", "Rock_Medium_2.gltf", [-1.95, 0.0, -1.85], rot_y=25.0, scale=0.45, sub="rock", clip=True),
            _part("b1", "Bush_Common_Flowers.gltf", [0.0, 0.0, -1.85], scale=0.88, sub="flora"),
            _part("b2", "Bush_Common.gltf", [1.95, 0.0, -1.85], scale=0.82, sub="flora"),
            _part("bench1", "Bench.gltf", [-1.0, 0.0, -0.35], rot_y=0.0, scale=0.58, pack="fantasy_props", sub="furniture"),
            _part("bench2", "Bench.gltf", [1.0, 0.0, 0.35], rot_y=180.0, scale=0.58, pack="fantasy_props", sub="furniture"),
            _part("cl", "Clover_2.gltf", [0.0, 0.0, 1.85], scale=0.38, sub="flora"),
            _part("fl", "Flower_4_Group.gltf", [-1.45, 0.0, 1.75], scale=0.36, sub="flora"),
        ],
    ]
    for idx, parts in enumerate(med_defs, start=1):
        bid = f"env_medium_garden_{idx}"
        out.append((
            gdir / f"{bid}.json",
            _bp(
                bid, f"Medium Garden {idx}", "environment", 3, 3, "building", parts,
                _building_render(samples=24, shadow=True, icon=(idx == 1)),
                _default_pp(sat=1.08),
                trim_px=2,
            ),
        ))

    # LargeGarden (4x4 = 126 px, 3 variations)
    large_defs = [
        # 1: formal parterre cloister garden with ornamental fence & central vase
        [
            _part("p_c0", "RockPath_Square_Wide.gltf", [-1.0, 0.0, -1.0], sub="path", cast_shadow=False),
            _part("p_c1", "RockPath_Square_Wide.gltf", [1.0, 0.0, -1.0], sub="path", cast_shadow=False),
            _part("p_c2", "RockPath_Square_Wide.gltf", [-1.0, 0.0, 1.0], sub="path", cast_shadow=False),
            _part("p_c3", "RockPath_Square_Wide.gltf", [1.0, 0.0, 1.0], sub="path", cast_shadow=False),
            _part("p_n", "RockPath_Square_Wide.gltf", [0.0, 0.0, -3.0], sub="path", cast_shadow=False),
            _part("p_s", "RockPath_Square_Wide.gltf", [0.0, 0.0, 3.0], sub="path", cast_shadow=False),
            _part("p_w", "RockPath_Square_Wide.gltf", [-3.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("p_e", "RockPath_Square_Wide.gltf", [3.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("h_nw", "Bush_Common_Flowers.gltf", [-2.75, 0.0, -2.75], scale=0.92, sub="flora"),
            _part("h_ne", "Bush_Common_Flowers.gltf", [2.75, 0.0, -2.75], scale=0.92, sub="flora"),
            _part("h_sw", "Bush_Common_Flowers.gltf", [-2.75, 0.0, 2.75], scale=0.92, sub="flora"),
            _part("h_se", "Bush_Common_Flowers.gltf", [2.75, 0.0, 2.75], scale=0.92, sub="flora"),
            _part("vase", "Vase_2.gltf", [0.0, 0.0, 0.0], scale=1.45, pack="fantasy_props", sub="furniture"),
            _part("bench_n", "Bench.gltf", [0.0, 0.0, -1.65], rot_y=0.0, scale=0.64, pack="fantasy_props", sub="furniture"),
            _part("bench_s", "Bench.gltf", [0.0, 0.0, 1.65], rot_y=180.0, scale=0.64, pack="fantasy_props", sub="furniture"),
            _part("mf_n1", "Prop_MetalFence_Ornament.gltf", [-2.0, 0.0, -3.75], scale=[1.0, 0.48, 1.0], pack="medieval_village", sub="border"),
            _part("mf_n2", "Prop_MetalFence_Ornament.gltf", [2.0, 0.0, -3.75], scale=[1.0, 0.48, 1.0], pack="medieval_village", sub="border"),
            _part("mf_w1", "Prop_MetalFence_Ornament.gltf", [-3.75, 0.0, -2.0], rot_y=90.0, scale=[1.0, 0.48, 1.0], pack="medieval_village", sub="border"),
            _part("mf_w2", "Prop_MetalFence_Ornament.gltf", [-3.75, 0.0, 2.0], rot_y=90.0, scale=[1.0, 0.48, 1.0], pack="medieval_village", sub="border"),
        ],
        # 2: woodland park garden with specimen oak tree
        [
            _part("p1", "RockPath_Round_Wide.gltf", [0.0, 0.0, 2.0], sub="path", cast_shadow=False),
            _part("p2", "RockPath_Round_Wide.gltf", [2.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("p3", "RockPath_Round_Wide.gltf", [0.0, 0.0, -2.0], sub="path", cast_shadow=False),
            _part("p4", "RockPath_Round_Wide.gltf", [-2.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("tree", "CommonTree_1.gltf", [-0.35, 0.0, -0.35], rot_y=25.0, scale=0.62, sub="flora", clip=True),
            _part("b1", "Bush_Common_Flowers.gltf", [-2.65, 0.0, -2.45], scale=0.88, sub="flora"),
            _part("b2", "Bush_Common_Flowers.gltf", [2.65, 0.0, 2.45], scale=0.88, sub="flora"),
            _part("f1", "Flower_3_Group.gltf", [2.45, 0.0, -2.25], scale=0.40, sub="flora"),
            _part("f2", "Flower_4_Group.gltf", [-2.45, 0.0, 2.25], scale=0.40, sub="flora"),
            _part("fn", "Fern_1.gltf", [1.05, 0.0, -0.85], scale=0.20, sub="flora", clip=True),
            _part("bench", "Bench.gltf", [1.85, 0.0, 1.45], rot_y=-45.0, scale=0.62, pack="fantasy_props", sub="furniture"),
        ],
        # 3: rocky alpine botanical terrace
        [
            _part("p1", "RockPath_Square_Wide.gltf", [-2.0, 0.0, 2.0], sub="path", cast_shadow=False),
            _part("p2", "RockPath_Square_Wide.gltf", [0.0, 0.0, 2.0], sub="path", cast_shadow=False),
            _part("p3", "RockPath_Square_Wide.gltf", [2.0, 0.0, 2.0], sub="path", cast_shadow=False),
            _part("p4", "RockPath_Square_Wide.gltf", [0.0, 0.0, 0.0], sub="path", cast_shadow=False),
            _part("rk", "Rock_Medium_1.gltf", [-2.10, 0.0, -1.85], rot_y=35.0, scale=0.68, sub="rock", clip=True),
            _part("rk2", "Rock_Medium_3.gltf", [2.05, 0.0, -1.75], rot_y=-60.0, scale=0.58, sub="rock", clip=True),
            _part("pine", "Pine_3.gltf", [-0.15, 0.0, -2.25], rot_y=15.0, scale=0.58, sub="flora", clip=True),
            _part("b1", "Bush_Common.gltf", [-2.55, 0.0, 0.25], scale=0.80, sub="flora"),
            _part("b2", "Bush_Common_Flowers.gltf", [2.55, 0.0, 0.15], scale=0.82, sub="flora"),
            _part("f1", "Flower_4_Group.gltf", [-1.25, 0.0, 0.65], scale=0.38, sub="flora"),
            _part("f2", "Flower_3_Group.gltf", [1.30, 0.0, 0.65], scale=0.38, sub="flora"),
            _part("bench", "Bench.gltf", [0.0, 0.0, 1.55], rot_y=0.0, scale=0.64, pack="fantasy_props", sub="furniture"),
        ],
    ]
    for idx, parts in enumerate(large_defs, start=1):
        bid = f"env_large_garden_{idx}"
        out.append((
            gdir / f"{bid}.json",
            _bp(
                bid, f"Large Garden {idx}", "environment", 4, 4, "building", parts,
                _building_render(samples=24, shadow=True, icon=(idx == 1)),
                _default_pp(sat=1.08),
                trim_px=2,
            ),
        ))
    return out


def build_road_blueprints() -> list[tuple[Path, dict[str, Any]]]:
    out: list[tuple[Path, dict[str, Any]]] = []
    rdir = PREFABS_ROOT / "roads"
    assets = [
        "RockPath_Square_Wide",
        "RockPath_Square_Thin",
        "RockPath_Square_Small_1",
        "RockPath_Square_Small_2",
        "RockPath_Square_Small_3",
        "RockPath_Round_Wide",
        "RockPath_Round_Thin",
        "RockPath_Round_Small_1",
        "RockPath_Round_Small_2",
        "RockPath_Round_Small_3",
    ]
    for stem in assets:
        bid = f"road_{stem.lower()}"
        out.append((
            rdir / f"{bid}.json",
            _bp(
                bid, stem.replace("_", " "), "road", 1, 1, "tile",
                [_part(stem.lower(), f"{stem}.gltf", sub="road", cast_shadow=False)],
                _tile_render(samples=24, pad_top=2),
                _default_pp(sat=1.0, preserve_shadow=False),
                trim_px=2,
                description=f"Modular 2m cobblestone tile ({stem}.gltf) aligned to 32x16 diamond.",
            ),
        ))
    return out


def main() -> int:
    DERIVED_TEX_DIR.mkdir(parents=True, exist_ok=True)
    b_path = generate_birch_bark_texture()
    i_diff, i_rough, i_metal = generate_iron_ore_textures()
    caps = generate_cut_cap_textures()
    print(f"Generated derived textures: {b_path.name}, {i_diff.name}, {i_rough.name}, {i_metal.name}, {[c.name for c in caps]}")

    all_bps: list[tuple[Path, dict[str, Any]]] = []
    all_bps.extend(build_tree_blueprints())
    all_bps.extend(build_rock_and_ore_blueprints())
    all_bps.extend(build_flora_blueprints())
    all_bps.extend(build_garden_blueprints())
    all_bps.extend(build_road_blueprints())

    errors: list[str] = []
    seen_ids: set[str] = set()
    for path, data in all_bps:
        errs = lr.validate_blueprint(data, path)
        if errs:
            errors.extend(errs)
        bid = data["id"]
        if bid in seen_ids:
            errors.append(f"Duplicate blueprint id: {bid}")
        seen_ids.add(bid)

    if errors:
        print("VALIDATION FAILED:", file=sys.stderr)
        for e in errors:
            print("  -", e, file=sys.stderr)
        return 1

    for path, data in all_bps:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")

    print(f"Wrote and validated {len(all_bps)} Phase 4 declarative blueprints.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
