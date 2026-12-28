#!/usr/bin/env python3
"""Post-process 4x supersampled multi-pass Blender renders into Stone Kingdoms sprites.

Responsibilities:
- Premultiplied-alpha Lanczos downsampling (eliminates dark silhouette halos).
- Crisp alpha cutout over solid geometry mask while preserving optional soft contact shadow.
- Subtle palette/contrast/brightness harmonization (configurable per blueprint).
- Pluggable conditioned-restyling hook locked to the exact geometry alpha silhouette.
- Exact Stone Kingdoms quad_offset, structure_offset_x/y, and footprint diamond verification.
- Optional UI action-bar icon copy/verification (*_ab.png).

Usage:
    .venv/bin/python scripts/quaternius/postprocess_sprite.py \
      --render-dir oc_assets/quaternius/renders/house_cottage_4x4
"""

from __future__ import annotations

import argparse
import importlib
import importlib.util
import json
import sys
from pathlib import Path
from typing import Any, Callable

import numpy as np
from PIL import Image, ImageEnhance

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from ligature_rules import TILE_HEIGHT_PX, TILE_WIDTH_PX


def load_restyle_hook(hook_spec: str) -> Callable[[dict[str, Path], dict[str, Any]], Path | Image.Image]:
    """Load 'module_or_path:callable_name' hook for optional geometry-locked restyling."""
    if ":" not in hook_spec:
        raise ValueError(f"restyle_hook must be 'module:func', got {hook_spec!r}")
    mod_name, func_name = hook_spec.split(":", 1)
    if mod_name.endswith(".py"):
        spec = importlib.util.spec_from_file_location("sk_restyle_hook", mod_name)
        if not spec or not spec.loader:
            raise ImportError(f"Cannot load restyle hook file: {mod_name}")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    else:
        module = importlib.import_module(mod_name)
    fn = getattr(module, func_name)
    if not callable(fn):
        raise TypeError(f"restyle_hook target {hook_spec!r} is not callable")
    return fn


def downsample_premultiplied_rgba(img: Image.Image, target_size: tuple[int, int]) -> np.ndarray:
    """Downsample RGBA image in premultiplied float32 space to avoid black alpha fringes."""
    arr = np.asarray(img.convert("RGBA"), dtype=np.float32) / 255.0
    rgb = arr[..., :3]
    alpha = arr[..., 3:4]
    premult = np.concatenate([rgb * alpha, alpha], axis=-1)

    channels = []
    for c in range(4):
        ch_img = Image.fromarray(premult[..., c], mode="F")
        ch_resized = ch_img.resize(target_size, resample=Image.Resampling.LANCZOS)
        channels.append(np.asarray(ch_resized, dtype=np.float32))
    out = np.stack(channels, axis=-1)
    out = np.clip(out, 0.0, 1.0)

    out_a = out[..., 3:4]
    out_rgb = np.zeros_like(out[..., :3])
    nz = out_a[..., 0] > 1e-4
    out_rgb[nz] = np.clip(out[..., :3][nz] / out_a[nz], 0.0, 1.0)
    return np.concatenate([out_rgb, out_a], axis=-1)


def downsample_grayscale(img: Image.Image, target_size: tuple[int, int]) -> np.ndarray:
    arr = np.asarray(img.convert("L"), dtype=np.float32) / 255.0
    resized = Image.fromarray(arr, mode="F").resize(target_size, resample=Image.Resampling.LANCZOS)
    return np.clip(np.asarray(resized, dtype=np.float32), 0.0, 1.0)


def apply_color_harmony(rgba: np.ndarray, pp_cfg: dict[str, Any]) -> np.ndarray:
    sat = float(pp_cfg.get("saturation", 1.0))
    con = float(pp_cfg.get("contrast", 1.0))
    bri = float(pp_cfg.get("brightness", 1.0))
    if abs(sat - 1.0) < 1e-4 and abs(con - 1.0) < 1e-4 and abs(bri - 1.0) < 1e-4:
        return rgba
    rgb_u8 = np.clip(rgba[..., :3] * 255.0 + 0.5, 0, 255).astype(np.uint8)
    rgb_img = Image.fromarray(rgb_u8, mode="RGB")
    if abs(sat - 1.0) >= 1e-4:
        rgb_img = ImageEnhance.Color(rgb_img).enhance(sat)
    if abs(con - 1.0) >= 1e-4:
        rgb_img = ImageEnhance.Contrast(rgb_img).enhance(con)
    if abs(bri - 1.0) >= 1e-4:
        rgb_img = ImageEnhance.Brightness(rgb_img).enhance(bri)
    out = rgba.copy()
    out[..., :3] = np.asarray(rgb_img, dtype=np.float32) / 255.0
    return out


def compute_offsets_and_alignment(cam_meta: dict[str, Any]) -> dict[str, Any]:
    nx, ny = cam_meta["footprint_tiles"]
    target_w, target_h = cam_meta["target_size_px"]
    sprite_mode = cam_meta["sprite_mode"]
    trim_px = int(cam_meta.get("trim_px", 0))
    proj = cam_meta["projected_footprint_1x_px"]

    n_pt, e_pt, s_pt, w_pt, c_pt = proj["north"], proj["east"], proj["south"], proj["west"], proj["center"]
    diamond_w = e_pt[0] - w_pt[0]
    diamond_h = s_pt[1] - n_pt[1]
    expected_w = 16.0 * (nx + ny)
    expected_h = 8.0 * (nx + ny)

    err_w = abs(diamond_w - expected_w)
    err_h = abs(diamond_h - expected_h)
    aspect_ratio = diamond_w / diamond_h if diamond_h > 0 else 0.0

    # Anchor math for Stone Kingdoms Object:render() & House:initialize()
    # A 1x1 tile at (gx, gy) has diamond top-left (x, y) and center (x + 16, y + 8).
    quad_offset = [
        round(TILE_WIDTH_PX * 0.5 - c_pt[0], 2),
        round(TILE_HEIGHT_PX * 0.5 - c_pt[1], 2),
    ]
    structure_offset = [0, 0]
    strip_widths: list[int] = []
    if sprite_mode == "building" and nx == ny:
        # Matches House:initialize(): offsetY = 16*N - sprite_h aligns south vertex at (gx+N, gy+N)
        structure_offset = [0, int(round(16 * nx - s_pt[1]))]
        # Left (N-1) x 16px, center 32px, right (N-2) x 16px, final trimmed (16 - trim_px)
        for _ in range(nx - 1):
            strip_widths.append(16)
        strip_widths.append(32)
        for i in range(nx - 1):
            strip_widths.append(16 - trim_px if i == nx - 2 else 16)
        quad_offset = [0, 0]
    elif sprite_mode == "tile":
        # Tile quad centered on 32x16 diamond bottom-aligned
        quad_offset = [int(round(16 - c_pt[0])), int(round(16 - s_pt[1]))]

    return {
        "footprint_tiles": [nx, ny],
        "expected_diamond_px": [expected_w, expected_h],
        "measured_diamond_px": [round(diamond_w, 4), round(diamond_h, 4)],
        "diamond_error_px": [round(err_w, 4), round(err_h, 4)],
        "diamond_ratio": round(aspect_ratio, 6),
        "alignment_ok": err_w < 0.05 and err_h < 0.05 and abs(aspect_ratio - 2.0) < 0.005,
        "diamond_center_1x_px": c_pt,
        "diamond_south_1x_px": s_pt,
        "quad_offset": quad_offset,
        "structure_offset": structure_offset,
        "strip_widths_px": strip_widths,
        "target_size_px": [target_w, target_h],
    }


def make_alignment_overlay(sprite_img: Image.Image, alignment: dict[str, Any], proj: dict[str, Any]) -> Image.Image:
    """Create a 4x upscaled debug preview with exact magenta 2:1 footprint diamond overlay."""
    from PIL import ImageDraw

    scale = 4
    w, h = sprite_img.size
    canvas = Image.new("RGBA", (w * scale, h * scale), (46, 54, 42, 255))
    scaled = sprite_img.resize((w * scale, h * scale), resample=Image.Resampling.NEAREST)
    canvas.alpha_composite(scaled)

    draw = ImageDraw.Draw(canvas)
    pts = [
        (proj["north"][0] * scale, proj["north"][1] * scale),
        (proj["east"][0] * scale, proj["east"][1] * scale),
        (proj["south"][0] * scale, proj["south"][1] * scale),
        (proj["west"][0] * scale, proj["west"][1] * scale),
    ]
    draw.polygon(pts, outline=(255, 64, 220, 255), width=2)
    cx, cy = alignment["diamond_center_1x_px"]
    draw.ellipse((cx * scale - 4, cy * scale - 4, cx * scale + 4, cy * scale + 4), fill=(255, 220, 0, 255))
    return canvas


def postprocess_layer(
    render_dir: Path,
    layer_name: str,
    meta: dict[str, Any],
    out_dir: Path,
    pp_override: dict[str, Any],
) -> dict[str, Any]:
    layer_in = render_dir / layer_name
    pp_cfg = dict(meta.get("postprocess") or {})
    pp_cfg.update(pp_override)

    target_w, target_h = meta["camera"]["target_size_px"]
    target_size = (int(target_w), int(target_h))
    alpha_cutout = float(pp_cfg.get("alpha_cutout", 0.35))
    preserve_shadow = bool(pp_cfg.get("preserve_shadow_alpha", True))
    shadow_scale = float(pp_cfg.get("shadow_alpha_scale", 0.85))
    restyle_spec = pp_cfg.get("restyle_hook")

    pass_paths = {
        "beauty": layer_in / "beauty.png",
        "alpha": layer_in / "alpha.png",
        "depth": layer_in / "depth.png",
        "normal": layer_in / "normal.png",
        "mat_id": layer_in / "mat_id.png",
        "team_mask": layer_in / "team_mask.png",
    }

    with Image.open(pass_paths["beauty"]) as beauty_im:
        rgba = downsample_premultiplied_rgba(beauty_im, target_size)

    with Image.open(pass_paths["alpha"]) as alpha_im:
        geom_alpha = downsample_grayscale(alpha_im, target_size)

    # Optional pluggable conditioned-restyling hook locked to geometry passes
    restyled = False
    if restyle_spec:
        hook_fn = load_restyle_hook(restyle_spec)
        hook_res = hook_fn(pass_paths, meta)
        if isinstance(hook_res, (str, Path)):
            with Image.open(hook_res) as rim:
                restyled_rgba = np.asarray(rim.convert("RGBA"), dtype=np.float32) / 255.0
        else:
            restyled_rgba = np.asarray(hook_res.convert("RGBA"), dtype=np.float32) / 255.0
        if restyled_rgba.shape[:2] != (target_h, target_w):
            raise ValueError(
                f"Restyled image shape {restyled_rgba.shape[:2]} != expected {(target_h, target_w)}"
            )
        # Lock RGB to restyled image while strictly preserving original silhouette alpha!
        rgba[..., :3] = restyled_rgba[..., :3]
        restyled = True

    rgba = apply_color_harmony(rgba, pp_cfg)

    # Apply crisp cutout on geometry pixels + optional soft ground-contact shadow outside geometry
    solid_mask = geom_alpha >= alpha_cutout
    final_alpha = np.zeros_like(geom_alpha)
    final_alpha[solid_mask] = 1.0
    if preserve_shadow:
        outside = ~solid_mask
        shadow_a = np.clip(rgba[..., 3] * shadow_scale, 0.0, 0.72)
        shadow_a[shadow_a < 0.04] = 0.0
        final_alpha[outside] = shadow_a[outside]

    # Zero RGB on completely transparent pixels for clean PNG compression
    rgba[..., 3] = final_alpha
    rgba[final_alpha <= 0.0, :3] = 0.0

    out_u8 = np.clip(rgba * 255.0 + 0.5, 0, 255).astype(np.uint8)
    sprite_img = Image.fromarray(out_u8, mode="RGBA")

    out_dir.mkdir(parents=True, exist_ok=True)
    prefab_id = meta["prefab_id"]
    sprite_name = f"{prefab_id}.png" if layer_name == "exterior" else f"{prefab_id}_{layer_name}.png"
    sprite_path = out_dir / sprite_name
    sprite_img.save(sprite_path)

    # Also emit downsampled 1x team_mask for optional runtime faction tinting
    team_path = layer_in / "team_mask.png"
    team_out_path = None
    has_team_pixels = False
    if team_path.is_file():
        with Image.open(team_path) as tim:
            tm = downsample_grayscale(tim, target_size)
        tm_u8 = np.where(solid_mask & (tm >= 0.45), 255, 0).astype(np.uint8)
        has_team_pixels = bool(np.any(tm_u8 > 0))
        team_out_path = out_dir / f"{prefab_id}_{layer_name}_team_mask.png"
        Image.fromarray(tm_u8, mode="L").save(team_out_path)

    alignment = compute_offsets_and_alignment(meta["camera"])
    debug_overlay = make_alignment_overlay(sprite_img, alignment, meta["camera"]["projected_footprint_1x_px"])
    overlay_path = out_dir / f"{prefab_id}_{layer_name}_alignment_4x.png"
    debug_overlay.save(overlay_path)

    # Silhouette bounding box stats
    ys, xs = np.nonzero(np.asarray(sprite_img)[..., 3] > 0)
    bbox = [int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1] if len(xs) else [0, 0, 0, 0]

    return {
        "layer": layer_name,
        "sprite_path": str(sprite_path),
        "team_mask_path": str(team_out_path) if team_out_path else None,
        "alignment_overlay_path": str(overlay_path),
        "size_px": [target_w, target_h],
        "nonzero_bbox_px": bbox,
        "solid_pixels": int(solid_mask.sum()),
        "team_mask_pixels": int(np.count_nonzero(tm_u8)) if team_out_path else 0,
        "has_team_pixels": has_team_pixels,
        "restyled": restyled,
        "alignment": alignment,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Post-process Blender multi-pass renders into game sprites.")
    parser.add_argument("--render-dir", required=True, help="Directory containing render_meta.json and layer subdirs.")
    parser.add_argument("--out-dir", help="Output directory for 1x sprites (default: <render-dir>/sprites).")
    parser.add_argument("--restyle-hook", help="Optional 'module:callable' hook overriding blueprint config.")
    parser.add_argument("--alpha-cutout", type=float)
    parser.add_argument("--saturation", type=float)
    parser.add_argument("--contrast", type=float)
    parser.add_argument("--brightness", type=float)
    parser.add_argument("--strict-alignment", action="store_true", help="Exit nonzero if diamond error >= 0.05 px.")
    args = parser.parse_args()

    render_dir = Path(args.render_dir).resolve()
    meta = json.loads((render_dir / "render_meta.json").read_text(encoding="utf-8"))
    out_dir = Path(args.out_dir).resolve() if args.out_dir else (render_dir / "sprites")

    pp_override: dict[str, Any] = {}
    if args.restyle_hook is not None:
        pp_override["restyle_hook"] = args.restyle_hook
    if args.alpha_cutout is not None:
        pp_override["alpha_cutout"] = args.alpha_cutout
    if args.saturation is not None:
        pp_override["saturation"] = args.saturation
    if args.contrast is not None:
        pp_override["contrast"] = args.contrast
    if args.brightness is not None:
        pp_override["brightness"] = args.brightness

    results = []
    alignment_failed = False
    for layer_name in meta["layers_rendered"]:
        res = postprocess_layer(render_dir, layer_name, meta, out_dir, pp_override)
        results.append(res)
        al = res["alignment"]
        print(
            f"[{meta['prefab_id']}:{layer_name}] sprite={res['size_px'][0]}x{res['size_px'][1]} "
            f"diamond={al['measured_diamond_px']} (err={al['diamond_error_px']}, ratio={al['diamond_ratio']}) "
            f"quad_offset={al['quad_offset']} struct_offset={al['structure_offset']} "
            f"solid_px={res['solid_pixels']} team_px={res['team_mask_pixels']} ok={al['alignment_ok']}"
        )
        if not al["alignment_ok"]:
            alignment_failed = True

    manifest = {
        "prefab_id": meta["prefab_id"],
        "category": meta["category"],
        "glb": meta.get("glb"),
        "icon": meta.get("icon"),
        "sprites": results,
    }
    manifest_path = out_dir / "sprite_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    if args.strict_alignment and alignment_failed:
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
