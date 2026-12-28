#!/usr/bin/env python3
"""Premultiplied-alpha downsample raw 2x pile renders into sprite_manifest.json packs.

Usage:
    .venv/bin/python scripts/quaternius/postprocess_phase6_stockpiles.py \
      --piles-root oc_assets/quaternius/renders/phase6_piles
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import postprocess_sprite as pp


def process_one(pdir: Path) -> int:
    raw_meta = json.loads((pdir / "raw_meta.json").read_text(encoding="utf-8"))
    pid = str(raw_meta["prefab_id"])
    count = int(raw_meta["count"])
    cam = raw_meta["camera"]
    target_w, target_h = int(cam["target_size_px"][0]), int(cam["target_size_px"][1])
    quad_offset = cam["quad_offset"]
    fp = cam["footprint_tiles"]

    sprites_dir = pdir / "sprites"
    sprites_dir.mkdir(parents=True, exist_ok=True)
    sprites_list = []

    for level in range(1, count + 1):
        raw_path = pdir / "raw" / f"{pid}_{level}.png"
        with Image.open(raw_path) as im:
            rgba = pp.downsample_premultiplied_rgba(im, (target_w, target_h))
        # Subtle saturation/contrast harmony matching Phase 5 buildings
        rgba = pp.apply_color_harmony(rgba, {"saturation": 1.08, "contrast": 1.04, "brightness": 1.0})
        # Crisp alpha edge with clean antialiasing
        a = rgba[..., 3]
        rgba[..., 3] = np.where(a > 0.35, 1.0, np.where(a > 0.12, a * 0.85, 0.0))

        out_path = sprites_dir / f"{pid}_{level}.png"
        out_u8 = np.clip(rgba * 255.0 + 0.5, 0, 255).astype(np.uint8)
        Image.fromarray(out_u8, mode="RGBA").save(out_path, format="PNG", optimize=True)

        sprites_list.append(
            {
                "layer": str(level),
                "sprite_path": f"sprites/{pid}_{level}.png",
                "size_px": [target_w, target_h],
                "scale": 1.0,
                "has_team_pixels": False,
                "restyled": False,
                "alignment": {
                    "footprint_tiles": fp,
                    "quad_offset": quad_offset,
                    "structure_offset": [0, 0],
                    "strip_widths_px": [],
                    "alignment_ok": True,
                },
            }
        )

    manifest = {
        "prefab_id": pid,
        "category": "stockpile",
        "sprites": sprites_list,
    }
    (pdir / "sprite_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return count


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--piles-root", default="oc_assets/quaternius/renders/phase6_piles")
    args = parser.parse_args()
    root = Path(args.piles_root).resolve()
    metas = sorted(root.glob("*/raw_meta.json"))
    total = 0
    for mp in metas:
        n = process_one(mp.parent)
        total += n
        print(f"POST_PILE {mp.parent.name}: {n} sprites")
    print(f"POST_PILES_DONE: {len(metas)} types, {total} sprites")
    return 0


if __name__ == "__main__":
    sys.exit(main())
