"""Batch-render multiple declarative prefab blueprints in a single Blender 4.2 session.

Reuses blender_render_prefab.py verbatim while avoiding repeated Blender startup overhead.

Usage:
    oc_assets/tools/blender/blender --background --python-exit-code 1 \
      --python scripts/quaternius/batch_render_prefabs.py -- \
      --blueprints-dir assets/prefabs/environment \
      --blueprints-dir assets/prefabs/roads \
      --out-root oc_assets/quaternius/renders/env \
      --skip-existing
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import bpy

import blender_render_prefab as brp
import ligature_rules as lr


def parse_args() -> argparse.Namespace:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Batch-render prefab blueprints inside one Blender session.")
    parser.add_argument("--blueprints-dir", action="append", required=True)
    parser.add_argument("--out-root", required=True)
    parser.add_argument("--skip-existing", action="store_true")
    parser.add_argument("--skip-glb", action="store_true")
    parser.add_argument("--skip-icon", action="store_true")
    parser.add_argument("--samples", type=int)
    parser.add_argument("--supersample", type=int)
    parser.add_argument("--only", help="Comma-separated substring filter on blueprint id.")
    return parser.parse_args(argv)


def render_one(
    bp_path: Path,
    out_dir: Path,
    samples_override: int | None,
    ss_override: int | None,
    skip_glb: bool,
    skip_icon: bool,
) -> dict[str, Any]:
    blueprint = lr.load_blueprint(bp_path)
    bid = blueprint["id"]
    render_cfg = blueprint.get("render") or {}
    supersample = int(ss_override or render_cfg.get("supersample", 4))
    samples = int(samples_override or render_cfg.get("samples", 24))
    layers_to_render = list(blueprint.get("layers", ["exterior"]))

    out_dir.mkdir(parents=True, exist_ok=True)
    scene = brp.reset_scene()
    part_records, materials, mat_reports = brp.assemble_blueprint(scene, blueprint)

    glb_info = None
    if not skip_glb:
        glb_path = out_dir / f"{bid}.glb"
        brp.export_glb(part_records, glb_path)
        glb_info = {"path": str(glb_path), "size_bytes": glb_path.stat().st_size}

    cam_obj, _sun_obj, world, catcher, cam_dir, cam_right, cam_up, sun_dir_to_sky = brp.build_camera_and_lighting(
        scene, render_cfg
    )
    cam_meta = brp.configure_camera_frame(
        scene, cam_obj, cam_dir, cam_right, cam_up, blueprint, part_records, set(layers_to_render), supersample,
        sun_dir_to_sky=sun_dir_to_sky,
    )

    layer_results: dict[str, Any] = {}
    for layer_name in layers_to_render:
        brp.set_layer_visibility(part_records, layer_name, icon_only=False)
        layer_results[layer_name] = brp.render_layer_passes(
            scene=scene,
            world=world,
            catcher=catcher,
            materials=materials,
            cam_dir=cam_dir,
            cam_right=cam_right,
            cam_up=cam_up,
            depth_min_m=cam_meta["depth_range_m"][0],
            depth_max_m=cam_meta["depth_range_m"][1],
            layer_out_dir=out_dir / layer_name,
            render_cfg=render_cfg,
            samples=samples,
        )

    icon_info = None
    if not skip_icon and render_cfg.get("render_icon", False):
        icon_path = out_dir / f"{bid}_ab.png"
        primary_layer = "exterior" if "exterior" in layers_to_render else layers_to_render[0]
        brp.render_ui_icon(
            scene, cam_obj, catcher, materials, part_records, cam_dir, cam_right, cam_up,
            icon_path, render_cfg, primary_layer,
        )
        icon_info = {"path": str(icon_path), "size_px": int(render_cfg.get("icon_size_px", 128))}

    meta = {
        "prefab_id": bid,
        "display_name": blueprint.get("display_name", bid),
        "category": blueprint["category"],
        "blueprint_path": str(bp_path),
        "glb": glb_info,
        "icon": icon_info,
        "camera": cam_meta,
        "layers_rendered": layers_to_render,
        "layer_outputs": layer_results,
        "parts_summary": {
            pid: {
                "layers": sorted(rec["layers"]),
                "clipped_below_ground": rec["clipped_below_ground"],
                "pose_applied": rec["pose_applied"],
                "transform": rec["transform"],
            }
            for pid, rec in part_records.items()
        },
        "materials_normalized": mat_reports,
        "postprocess": blueprint.get("postprocess") or {},
    }
    (out_dir / "render_meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    return meta


def main() -> int:
    args = parse_args()
    out_root = Path(args.out_root).resolve()
    out_root.mkdir(parents=True, exist_ok=True)
    filters = [s.strip() for s in args.only.split(",") if s.strip()] if args.only else []

    bp_paths: list[Path] = []
    for d in args.blueprints_dir:
        bp_paths.extend(sorted(Path(d).resolve().rglob("*.json")))

    rendered = 0
    skipped = 0
    t0 = time.monotonic()
    for bp_path in bp_paths:
        bp_id = bp_path.stem
        if filters and not any(f in bp_id for f in filters):
            continue
        out_dir = out_root / bp_id
        if args.skip_existing and (out_dir / "render_meta.json").is_file():
            skipped += 1
            continue
        ts = time.monotonic()
        meta = render_one(bp_path, out_dir, args.samples, args.supersample, args.skip_glb, args.skip_icon)
        dt = time.monotonic() - ts
        rendered += 1
        sz = meta["camera"]["target_size_px"]
        print(f"[{rendered}] {bp_id}: {sz[0]}x{sz[1]} ({dt:.1f}s)")

    total = time.monotonic() - t0
    print(f"BATCH_DONE: rendered={rendered} skipped={skipped} elapsed={total:.1f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
