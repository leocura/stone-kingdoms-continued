#!/usr/bin/env python3
"""Verify extracted Quaternius CC0 MegaKit sources and headless Blender runtime.

Checks:
1. Exact .gltf and .bin model counts (176 + 94 + 68 = 338).
2. Valid glTF 2.0 JSON and existence of every referenced buffer and image URI.
3. PNG texture readability, dimensions, modes, and expected pack texture counts.
4. Headless Blender 4.x CLI execution and glTF import smoke test on 1 sample
   asset per pack (including animated Chest_Wood.gltf from Fantasy Props).

Usage:
    .venv/bin/python scripts/quaternius/verify_sources.py
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import urllib.parse
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[2]
QUATERNIUS_ROOT = REPO_ROOT / "oc_assets" / "quaternius"
DEFAULT_BLENDER_BIN = REPO_ROOT / "oc_assets" / "tools" / "blender" / "blender"

PACK_SPECS: list[dict[str, Any]] = [
    {
        "id": "medieval_village",
        "label": "Medieval Village MegaKit (Standard)",
        "root": QUATERNIUS_ROOT / "medieval_village" / "Medieval Village MegaKit[Standard]",
        "gltf_dir": "glTF",
        "textures_dir": "Textures",
        "expected_models": 176,
        "expected_gltf_pngs": 22,
        "smoke_asset": "Wall_Plaster_Straight.gltf",
        "license_file": "License_Standard.txt",
        "normal_variant_dir": "Normals Godot-Unity",
    },
    {
        "id": "fantasy_props",
        "label": "Fantasy Props MegaKit (Standard)",
        "root": QUATERNIUS_ROOT / "fantasy_props",
        "gltf_dir": "Exports/glTF",
        "textures_dir": "Textures",
        "expected_models": 94,
        "expected_gltf_pngs": 13,
        "smoke_asset": "Chest_Wood.gltf",
        "license_file": "License_Standard.txt",
        "normal_variant_dir": "Normals-UnrealEngine",
    },
    {
        "id": "stylized_nature",
        "label": "Stylized Nature MegaKit (Standard)",
        "root": QUATERNIUS_ROOT / "stylized_nature",
        "gltf_dir": "glTF",
        "textures_dir": "Textures",
        "expected_models": 68,
        "expected_gltf_pngs": 20,
        "smoke_asset": "Pine_1.gltf",
        "license_file": "License_Standard.txt",
        "normal_variant_dir": None,
    },
]

BLENDER_SMOKE_SCRIPT = r"""
import json
import sys
import bpy
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1 :]
samples = json.loads(args[0])
results = []

for sample in samples:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=sample["path"])
    meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    armatures = [obj for obj in bpy.context.scene.objects if obj.type == "ARMATURE"]
    total_verts = sum(len(obj.data.vertices) for obj in meshes)
    total_polys = sum(len(obj.data.polygons) for obj in meshes)
    materials = sorted({m.name for obj in meshes for m in obj.data.materials if m})
    images = sorted(img.name for img in bpy.data.images if img.source == "FILE")
    actions = sorted(act.name for act in bpy.data.actions)

    world_pts = []
    depsgraph = bpy.context.evaluated_depsgraph_get()
    for obj in meshes:
        ev = obj.evaluated_get(depsgraph)
        world_pts.extend(ev.matrix_world @ Vector(corner) for corner in ev.bound_box)

    bbox_min = [round(min(p[i] for p in world_pts), 4) for i in range(3)] if world_pts else None
    bbox_max = [round(max(p[i] for p in world_pts), 4) for i in range(3)] if world_pts else None

    results.append({
        "pack": sample["pack"],
        "asset": sample["asset"],
        "meshes": len(meshes),
        "armatures": len(armatures),
        "vertices": total_verts,
        "polygons": total_polys,
        "materials": materials,
        "images": images,
        "actions": actions,
        "bbox_min_blender_zup": bbox_min,
        "bbox_max_blender_zup": bbox_max,
    })

print("SMOKE_JSON:" + json.dumps(results))
"""


def read_png_info(path: Path) -> tuple[int, int, str]:
    """Read PNG dimensions and color mode (uses Pillow when installed, else PNG header)."""
    try:
        from PIL import Image

        with Image.open(path) as img:
            return img.width, img.height, img.mode
    except ImportError:
        with path.open("rb") as fh:
            header = fh.read(26)
        if len(header) < 26 or header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
            raise ValueError(f"Invalid PNG header: {path}")
        width, height, _bit_depth, color_type = struct.unpack(">IIBB", header[16:26])
        mode_map = {0: "L", 2: "RGB", 3: "P", 4: "LA", 6: "RGBA"}
        return width, height, mode_map.get(color_type, f"type{color_type}")


def sha256_prefix(path: Path, length: int = 12) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()[:length]


def is_pot(value: int) -> bool:
    return value > 0 and (value & (value - 1)) == 0


def find_blender_binary(explicit: str | None) -> Path:
    candidates: list[Path] = []
    if explicit:
        candidates.append(Path(explicit))
    candidates.append(DEFAULT_BLENDER_BIN)
    env_bin = shutil.which("blender")
    if env_bin:
        candidates.append(Path(env_bin))
    for cand in candidates:
        if cand.is_file() and os.access(cand, os.X_OK):
            return cand
    raise FileNotFoundError(
        f"No executable Blender binary found. Checked: {[str(c) for c in candidates]}"
    )


def verify_pack(spec: dict[str, Any]) -> tuple[dict[str, Any], list[str]]:
    errors: list[str] = []
    pack_root: Path = spec["root"]
    gltf_dir = pack_root / spec["gltf_dir"]
    textures_dir = pack_root / spec["textures_dir"]
    license_path = pack_root / spec["license_file"]

    report: dict[str, Any] = {
        "id": spec["id"],
        "label": spec["label"],
        "root": str(pack_root.relative_to(REPO_ROOT)),
        "expected_models": spec["expected_models"],
        "gltf_count": 0,
        "bin_count": 0,
        "gltf_png_count": 0,
        "textures_png_count": 0,
        "referenced_images": [],
        "textures_info": {},
        "normal_variant_differs": None,
        "non_pot_textures": [],
        "oversized_textures": [],
        "bonus_textures": [],
        "missing_uris": [],
        "license_cc0": False,
    }

    if not gltf_dir.is_dir():
        errors.append(f"[{spec['id']}] Missing glTF directory: {gltf_dir}")
        return report, errors
    if not textures_dir.is_dir():
        errors.append(f"[{spec['id']}] Missing Textures directory: {textures_dir}")
        return report, errors

    if license_path.is_file():
        lic_text = license_path.read_text(encoding="utf-8", errors="ignore")
        report["license_cc0"] = "CC0 1.0" in lic_text
        if not report["license_cc0"]:
            errors.append(f"[{spec['id']}] CC0 1.0 marker not found in {license_path}")
    else:
        errors.append(f"[{spec['id']}] Missing license file: {license_path}")

    gltf_files = sorted(gltf_dir.glob("*.gltf"))
    bin_files = sorted(gltf_dir.glob("*.bin"))
    gltf_pngs = sorted(gltf_dir.glob("*.png"))
    textures_pngs = sorted(textures_dir.rglob("*.png"))

    report["gltf_count"] = len(gltf_files)
    report["bin_count"] = len(bin_files)
    report["gltf_png_count"] = len(gltf_pngs)
    report["textures_png_count"] = len(textures_pngs)

    if len(gltf_files) != spec["expected_models"]:
        errors.append(
            f"[{spec['id']}] Expected {spec['expected_models']} .gltf files, found {len(gltf_files)}"
        )
    if len(bin_files) != spec["expected_models"]:
        errors.append(
            f"[{spec['id']}] Expected {spec['expected_models']} .bin files, found {len(bin_files)}"
        )
    if len(gltf_pngs) != spec["expected_gltf_pngs"]:
        errors.append(
            f"[{spec['id']}] Expected {spec['expected_gltf_pngs']} PNGs in glTF/, found {len(gltf_pngs)}"
        )

    referenced_images: set[str] = set()
    gltf_stems = {p.stem for p in gltf_files}
    bin_stems = {p.stem for p in bin_files}
    unmatched = sorted(gltf_stems ^ bin_stems)
    if unmatched:
        errors.append(f"[{spec['id']}] Mismatched .gltf/.bin stems: {unmatched[:10]}")

    for gltf_path in gltf_files:
        try:
            data = json.loads(gltf_path.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"[{spec['id']}] Invalid JSON in {gltf_path.name}: {exc}")
            continue

        version = data.get("asset", {}).get("version")
        if version != "2.0":
            errors.append(f"[{spec['id']}] Unexpected glTF version {version!r} in {gltf_path.name}")

        for buf in data.get("buffers", []):
            uri = buf.get("uri")
            if not uri or uri.startswith("data:"):
                continue
            target = gltf_dir / urllib.parse.unquote(uri)
            if not target.is_file() or target.stat().st_size == 0:
                msg = f"{gltf_path.name} -> buffer:{uri}"
                report["missing_uris"].append(msg)
                errors.append(f"[{spec['id']}] Missing/empty buffer URI: {msg}")

        for img in data.get("images", []):
            uri = img.get("uri")
            if not uri or uri.startswith("data:"):
                continue
            decoded = urllib.parse.unquote(uri)
            referenced_images.add(decoded)
            target = gltf_dir / decoded
            if not target.is_file() or target.stat().st_size == 0:
                msg = f"{gltf_path.name} -> image:{uri}"
                report["missing_uris"].append(msg)
                errors.append(f"[{spec['id']}] Missing/empty image URI: {msg}")

    report["referenced_images"] = sorted(referenced_images)

    for png in gltf_pngs:
        try:
            w, h, mode = read_png_info(png)
        except Exception as exc:
            errors.append(f"[{spec['id']}] Unreadable PNG {png.name}: {exc}")
            continue
        size_mb = round(png.stat().st_size / (1024 * 1024), 2)
        report["textures_info"][png.name] = {
            "width": w,
            "height": h,
            "mode": mode,
            "size_mb": size_mb,
            "referenced": png.name in referenced_images,
        }
        if not (is_pot(w) and is_pot(h)):
            report["non_pot_textures"].append(f"{png.name} ({w}x{h})")
        if max(w, h) >= 4096:
            report["oversized_textures"].append(f"{png.name} ({w}x{h}, {size_mb} MB)")
        if png.name not in referenced_images:
            report["bonus_textures"].append(png.name)

    for png in textures_pngs:
        try:
            read_png_info(png)
        except Exception as exc:
            errors.append(f"[{spec['id']}] Unreadable Textures/ PNG {png.name}: {exc}")

    normal_subdir = spec.get("normal_variant_dir")
    if normal_subdir:
        variant_dir = textures_dir / normal_subdir
        if variant_dir.is_dir():
            diffs: dict[str, bool] = {}
            for variant_png in sorted(variant_dir.glob("*.png")):
                gltf_match = gltf_dir / variant_png.name
                if gltf_match.is_file():
                    diffs[variant_png.name] = sha256_prefix(gltf_match) != sha256_prefix(variant_png)
            report["normal_variant_differs"] = diffs
        else:
            errors.append(f"[{spec['id']}] Expected normal variant dir missing: {variant_dir}")

    smoke_path = gltf_dir / spec["smoke_asset"]
    if not smoke_path.is_file():
        errors.append(f"[{spec['id']}] Missing smoke-test asset: {smoke_path}")

    return report, errors


def run_blender_smoke(blender_bin: Path) -> tuple[str, list[dict[str, Any]], list[str]]:
    errors: list[str] = []
    ver_proc = subprocess.run(
        [str(blender_bin), "--background", "--factory-startup", "--version"],
        capture_output=True,
        text=True,
        check=False,
        timeout=60,
    )
    if ver_proc.returncode != 0:
        return "", [], [f"Blender --version failed (rc={ver_proc.returncode}): {ver_proc.stderr[:400]}"]
    version_line = (ver_proc.stdout.splitlines() or ["unknown"])[0].strip()

    samples = [
        {
            "pack": spec["id"],
            "asset": spec["smoke_asset"],
            "path": str(spec["root"] / spec["gltf_dir"] / spec["smoke_asset"]),
        }
        for spec in PACK_SPECS
    ]

    with tempfile.NamedTemporaryFile("w", suffix=".py", delete=False, encoding="utf-8") as tmp:
        tmp.write(BLENDER_SMOKE_SCRIPT)
        script_path = Path(tmp.name)

    try:
        proc = subprocess.run(
            [
                str(blender_bin),
                "--background",
                "--factory-startup",
                "--python-exit-code",
                "1",
                "--python",
                str(script_path),
                "--",
                json.dumps(samples),
            ],
            capture_output=True,
            text=True,
            check=False,
            timeout=120,
        )
    finally:
        script_path.unlink(missing_ok=True)

    if proc.returncode != 0:
        tail = (proc.stdout + "\n" + proc.stderr)[-1200:]
        return version_line, [], [f"Blender smoke test failed (rc={proc.returncode}): {tail}"]

    smoke_line = next(
        (line for line in proc.stdout.splitlines() if line.startswith("SMOKE_JSON:")),
        None,
    )
    if not smoke_line:
        return version_line, [], ["Blender smoke test completed without SMOKE_JSON output"]

    results: list[dict[str, Any]] = json.loads(smoke_line[len("SMOKE_JSON:") :])
    for item in results:
        if item["meshes"] < 1 or item["vertices"] < 1 or item["polygons"] < 1:
            errors.append(f"[{item['pack']}] Smoke asset {item['asset']} imported empty geometry")
        if item["pack"] == "fantasy_props" and item["asset"] == "Chest_Wood.gltf":
            if item["armatures"] < 1 or len(item["actions"]) < 4:
                errors.append(
                    f"[fantasy_props] Chest_Wood.gltf expected armature + 4 clips, got "
                    f"armatures={item['armatures']} actions={item['actions']}"
                )
    return version_line, results, errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify Quaternius MegaKit sources and Blender CLI.")
    parser.add_argument("--blender", help="Explicit path to Blender binary.")
    parser.add_argument("--skip-blender", action="store_true", help="Skip headless Blender smoke test.")
    parser.add_argument("--json-report", help="Optional path to write full JSON report.")
    args = parser.parse_args()

    all_errors: list[str] = []
    pack_reports: list[dict[str, Any]] = []
    total_gltf = 0
    total_bin = 0

    for spec in PACK_SPECS:
        rep, errs = verify_pack(spec)
        pack_reports.append(rep)
        all_errors.extend(errs)
        total_gltf += rep["gltf_count"]
        total_bin += rep["bin_count"]

    if total_gltf != 338 or total_bin != 338:
        all_errors.append(f"Expected 338 total .gltf/.bin pairs, got gltf={total_gltf}, bin={total_bin}")

    blender_report: dict[str, Any] = {"skipped": args.skip_blender}
    if not args.skip_blender:
        try:
            blender_bin = find_blender_binary(args.blender)
            ver, smoke_results, b_errs = run_blender_smoke(blender_bin)
            blender_report = {
                "skipped": False,
                "binary": str(blender_bin.relative_to(REPO_ROOT))
                if blender_bin.is_relative_to(REPO_ROOT)
                else str(blender_bin),
                "version": ver,
                "smoke_tests": smoke_results,
            }
            all_errors.extend(b_errs)
        except Exception as exc:
            blender_report = {"skipped": False, "error": str(exc)}
            all_errors.append(str(exc))

    summary = {
        "status": "PASS" if not all_errors else "FAIL",
        "total_gltf": total_gltf,
        "total_bin": total_bin,
        "packs": pack_reports,
        "blender": blender_report,
        "errors": all_errors,
    }

    if args.json_report:
        out_path = Path(args.json_report)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    print(f"Quaternius source verification: {summary['status']}")
    print(f"Total models: {total_gltf} .gltf, {total_bin} .bin (expected 338)")
    for rep in pack_reports:
        print(
            f"  - {rep['id']}: {rep['gltf_count']}/{rep['expected_models']} .gltf, "
            f"{rep['bin_count']} .bin, {rep['gltf_png_count']} glTF PNGs, "
            f"{rep['textures_png_count']} Textures/ PNGs, CC0={rep['license_cc0']}"
        )
        if rep["non_pot_textures"]:
            print(f"    non-POT: {', '.join(rep['non_pot_textures'])}")
        if rep["oversized_textures"]:
            print(f"    oversized: {', '.join(rep['oversized_textures'])}")
        if rep["bonus_textures"]:
            print(f"    unreferenced/bonus in glTF/: {', '.join(rep['bonus_textures'])}")
        if rep["normal_variant_differs"]:
            diff_count = sum(1 for v in rep["normal_variant_differs"].values() if v)
            print(
                f"    normal variant dir differs from glTF/: {diff_count}/{len(rep['normal_variant_differs'])}"
            )

    if not args.skip_blender and "smoke_tests" in blender_report:
        print(f"Blender: {blender_report['version']} ({blender_report['binary']})")
        for item in blender_report["smoke_tests"]:
            extra = f", armatures={item['armatures']}, actions={item['actions']}" if item["actions"] else ""
            print(
                f"  - smoke {item['pack']}/{item['asset']}: "
                f"{item['meshes']} mesh(es), {item['vertices']} verts, {item['polygons']} polys, "
                f"mats={item['materials']}, imgs={len(item['images'])}{extra}"
            )
            print(
                f"    bbox Z-up (m): {item['bbox_min_blender_zup']} -> {item['bbox_max_blender_zup']}"
            )

    if all_errors:
        print("\nErrors:")
        for err in all_errors:
            print(f"  ! {err}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
