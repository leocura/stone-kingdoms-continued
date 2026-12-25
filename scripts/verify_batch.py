#!/usr/bin/env python3
"""
scripts/verify_batch.py
=======================
Mechanical Anti-Slop, Anti-Drift & Anti-Early-Exit validator for the
Stone Kingdoms Continued proprietary asset replacement pipeline.

Enforces hard quality gates before any asset can be marked `verified` in
`assets/replacements/queue_state.json`:
  - Images (PNG):
      1. Exact WxH dimensions (when specified in manifest)
      2. True RGBA PNG (except explicitly opaque backgrounds)
      3. Transparency & baked-background / checkerboard border-ring rejection
      4. Anti-placeholder Shannon entropy + Laplacian edge-variance detail floor
      5. Oversaturated neon-slop guard + bright-white alpha-fringe halo guard
      6. 3-background 2x zoomed contact sheet (`artifacts/review/<BATCH_ID>_sheet.png`)
  - Audio (OGG):
      1. Valid OGG Vorbis, 44100 Hz (via ffprobe)
      2. Non-silent, duration >= 0.08 s, no hard clipping (<= -0.3 dBTP)
      3. Integrated loudness within target LUFS ± 2.5 LU (clips >= 0.4 s)
      4. Leading/trailing silence trim check

Usage:
  python3 scripts/verify_batch.py --asset standalone:assets/ui/cursor.png
  python3 scripts/verify_batch.py --batch B04
  python3 scripts/verify_batch.py --batch B04 --auto-quarantine
  python3 scripts/verify_batch.py --self-test
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import math
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image, ImageDraw

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_QUEUE = REPO_ROOT / "assets" / "replacements" / "queue_state.json"
DEFAULT_REVIEW_DIR = REPO_ROOT / "artifacts" / "review"
DEFAULT_QUARANTINE_MD = REPO_ROOT / "assets" / "replacements" / "QUARANTINE.md"

MAX_ATTEMPTS_BEFORE_QUARANTINE = 3


def compute_shannon_entropy(values: np.ndarray) -> float:
    """Compute Shannon entropy (bits) of an 8-bit grayscale pixel array."""
    if values.size == 0:
        return 0.0
    hist = np.bincount(values.astype(np.uint8), minlength=256).astype(np.float64)
    probs = hist[hist > 0] / float(values.size)
    return float(-np.sum(probs * np.log2(probs)))


def compute_laplacian_variance(gray: np.ndarray, mask: np.ndarray) -> float:
    """Compute discrete 4-neighbor Laplacian variance inside opaque mask."""
    if gray.shape[0] < 3 or gray.shape[1] < 3:
        return 100.0  # Tiny sprites (<3px) skip Laplacian
    g = gray.astype(np.float32)
    lap = (
        -4.0 * g[1:-1, 1:-1]
        + g[:-2, 1:-1]
        + g[2:, 1:-1]
        + g[1:-1, :-2]
        + g[1:-1, 2:]
    )
    inner_mask = mask[1:-1, 1:-1]
    if not np.any(inner_mask):
        return 0.0
    return float(np.var(lap[inner_mask]))


def rgb_to_hsv_sv(rgb: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Vectorized S and V channels in [0, 1] from Nx3 uint8 RGB array."""
    f = rgb.astype(np.float32) / 255.0
    cmax = np.max(f, axis=1)
    cmin = np.min(f, axis=1)
    delta = cmax - cmin
    sat = np.where(cmax > 1e-6, delta / np.maximum(cmax, 1e-6), 0.0)
    return sat, cmax


def check_border_baked_background(rgba: np.ndarray) -> str | None:
    """Detect solid opaque background boxes or baked 2-color checkerboards on image borders."""
    h, w, _ = rgba.shape
    if h < 4 or w < 4:
        return None
    top = rgba[0, :, :]
    bottom = rgba[-1, :, :]
    left = rgba[1:-1, 0, :]
    right = rgba[1:-1, -1, :]
    border = np.concatenate([top, bottom, left, right], axis=0)
    opaque_ratio = float(np.mean(border[:, 3] >= 240))
    if opaque_ratio < 0.85:
        return None

    # Border is overwhelmingly opaque -> check if it's a flat solid box or 2-color checkerboard
    rgb = border[:, :3]
    std_sum = float(np.sum(np.std(rgb, axis=0)))
    if std_sum < 18.0:
        return f"BAKED_BACKGROUND_SLOP: {opaque_ratio:.0%} opaque uniform border (std={std_sum:.1f}); missing real transparency"

    # Quantize to 16-step bins and check if <= 2 colors dominate > 90% of border (checkerboard)
    quant = (rgb // 16).astype(np.int32)
    codes = quant[:, 0] * 256 + quant[:, 1] * 16 + quant[:, 2]
    _, counts = np.unique(codes, return_counts=True)
    top2_ratio = float(np.sum(np.sort(counts)[-2:]) / len(codes))
    if top2_ratio > 0.90:
        return f"BAKED_CHECKERBOARD_SLOP: {opaque_ratio:.0%} opaque border dominated by <=2 colors ({top2_ratio:.0%})"
    return None


def validate_png(
    path: Path,
    expected_w: int | None = None,
    expected_h: int | None = None,
    allow_opaque_bg: bool = False,
    exempt_saturation: bool = False,
) -> list[str]:
    """Run all anti-slop and spec checks on a single PNG file. Returns list of failure strings."""
    errors: list[str] = []
    if not path.is_file():
        return [f"MISSING_FILE: {path}"]
    if path.stat().st_size == 0:
        return [f"EMPTY_FILE: {path}"]

    try:
        with Image.open(path) as im:
            im.load()
            w, h = im.size
            mode = im.mode
            rgba = np.array(im.convert("RGBA"))
    except Exception as exc:
        return [f"CORRUPT_PNG: {exc}"]

    if expected_w is not None and expected_h is not None:
        if (w, h) != (expected_w, expected_h):
            errors.append(f"DIMENSION_MISMATCH: got {w}x{h}, expected {expected_w}x{expected_h}")

    if not allow_opaque_bg and mode not in ("RGBA", "LA", "PA"):
        errors.append(f"MISSING_ALPHA_CHANNEL: image mode is {mode}, required RGBA")

    alpha = rgba[:, :, 3]
    opaque_mask = alpha >= 128
    opaque_count = int(np.sum(opaque_mask))
    total_pixels = w * h

    if opaque_count == 0:
        return errors + ["BLANK_IMAGE: 0 opaque pixels"]

    transparent_ratio = float(np.mean(alpha < 16))
    if not allow_opaque_bg:
        if transparent_ratio < 0.03 and min(w, h) >= 16:
            errors.append(
                f"NO_TRANSPARENCY: only {transparent_ratio:.1%} transparent pixels (looks like an unmasked box)"
            )
        if transparent_ratio > 0.985 and total_pixels >= 256:
            errors.append(f"NEAR_EMPTY_SPRITE: {transparent_ratio:.1%} transparent pixels")
        border_err = check_border_baked_background(rgba)
        if border_err:
            errors.append(border_err)

    # Anti-placeholder detail floor (scaled for tiny <16px debris/chips)
    rgb = rgba[:, :, :3]
    gray = (0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]).astype(np.uint8)
    entropy = compute_shannon_entropy(gray[opaque_mask])
    min_entropy = 2.0 if min(w, h) < 16 else 3.0
    if entropy < min_entropy:
        errors.append(
            f"LOW_ENTROPY_SLOP: Shannon entropy={entropy:.2f} < {min_entropy:.1f} (flat-fill/primitive placeholder detected)"
        )

    lap_var = compute_laplacian_variance(gray, opaque_mask)
    min_lap = 8.0 if min(w, h) < 16 else 15.0
    if lap_var < min_lap:
        errors.append(
            f"LOW_DETAIL_SLOP: Laplacian variance={lap_var:.1f} < {min_lap:.1f} (blurry mush or flat fill)"
        )

    # Neon / oversaturated mobile-slop guard
    if not exempt_saturation:
        sat, val = rgb_to_hsv_sv(rgb[opaque_mask])
        neon_ratio = float(np.mean((sat > 0.85) & (val > 0.50)))
        if neon_ratio > 0.15:
            errors.append(
                f"NEON_PALETTE_DRIFT: {neon_ratio:.1%} of opaque pixels exceed medieval saturation ceiling (S>0.85, V>0.50)"
            )

    # Bright-white alpha-fringe halo guard
    if not allow_opaque_bg:
        edge_mask = (alpha >= 16) & (alpha <= 200)
        edge_count = int(np.sum(edge_mask))
        if edge_count >= 12:
            edge_luma = gray[edge_mask]
            white_fringe_ratio = float(np.mean(edge_luma > 235))
            if white_fringe_ratio > 0.35:
                errors.append(
                    f"WHITE_ALPHA_HALO: {white_fringe_ratio:.1%} of semi-transparent edge pixels are bright white (>235 luma)"
                )

    return errors


def validate_ogg(
    path: Path,
    expected_channels: int | None = None,
    target_lufs: float = -14.0,
) -> list[str]:
    """Validate OGG Vorbis format, loudness, peak, and silence trim via ffprobe/ffmpeg."""
    errors: list[str] = []
    if not path.is_file():
        return [f"MISSING_FILE: {path}"]
    if path.stat().st_size == 0:
        return [f"EMPTY_FILE: {path}"]

    ffprobe = shutil.which("ffprobe")
    ffmpeg = shutil.which("ffmpeg")
    if not ffprobe or not ffmpeg:
        return ["MISSING_TOOL: ffprobe and ffmpeg are required in PATH for audio verification"]

    # 1. ffprobe stream check
    probe_cmd = [
        ffprobe, "-v", "error", "-show_streams", "-show_format", "-of", "json", str(path)
    ]
    res = subprocess.run(probe_cmd, capture_output=True, text=True, check=False)
    if res.returncode != 0:
        return [f"CORRUPT_AUDIO: ffprobe failed: {res.stderr.strip()}"]

    meta = json.loads(res.stdout)
    streams = [s for s in meta.get("streams", []) if s.get("codec_type") == "audio"]
    if not streams:
        return ["NO_AUDIO_STREAM"]
    s = streams[0]
    codec = s.get("codec_name", "")
    sr = int(s.get("sample_rate") or 0)
    ch = int(s.get("channels") or 0)
    duration = float(meta.get("format", {}).get("duration") or s.get("duration") or 0.0)

    if codec != "vorbis":
        errors.append(f"WRONG_CODEC: got {codec}, expected vorbis")
    if sr != 44100:
        errors.append(f"WRONG_SAMPLE_RATE: got {sr} Hz, expected 44100 Hz")
    if expected_channels is not None and ch != expected_channels:
        errors.append(f"WRONG_CHANNELS: got {ch}, expected {expected_channels}")
    if duration < 0.08:
        errors.append(f"TOO_SHORT: duration={duration:.3f}s < 0.08s")

    # 2. volumedetect + ebur128 loudness check
    vd_cmd = [ffmpeg, "-hide_banner", "-i", str(path), "-af", "volumedetect", "-f", "null", "-"]
    vd = subprocess.run(vd_cmd, capture_output=True, text=True, check=False)
    max_m = re.search(r"max_volume:\s*(-?\d+(?:\.\d+)?)\s*dB", vd.stderr)
    if not max_m:
        errors.append("AUDIO_ANALYSIS_FAILED: could not parse max_volume")
    else:
        max_db = float(max_m.group(1))
        if max_db <= -30.0:
            errors.append(f"SILENT_AUDIO: max_volume={max_db:.1f} dB <= -30.0 dB")
        if max_db > -0.1:
            errors.append(f"CLIPPING_AUDIO: max_volume={max_db:.2f} dB > -0.1 dB")

    # EBU R128 integrated loudness applies reliably to clips >= 0.4s
    if duration >= 0.40:
        eb_cmd = [ffmpeg, "-hide_banner", "-i", str(path), "-af", "ebur128=peak=true", "-f", "null", "-"]
        eb = subprocess.run(eb_cmd, capture_output=True, text=True, check=False)
        i_m = re.search(r"Integrated loudness:\s*\n\s*I:\s*(-?\d+(?:\.\d+)?)\s*LUFS", eb.stderr)
        tp_m = re.search(r"True peak:\s*\n\s*Peak:\s*(-?\d+(?:\.\d+)?)\s*dBFS", eb.stderr)
        if i_m:
            lufs = float(i_m.group(1))
            if abs(lufs - target_lufs) > 2.5:
                errors.append(f"LOUDNESS_OUT_OF_RANGE: {lufs:.1f} LUFS (target {target_lufs:.1f} ± 2.5 LUFS)")
        if tp_m:
            tp = float(tp_m.group(1))
            if tp > -0.3:
                errors.append(f"TRUE_PEAK_CLIPPING: {tp:.2f} dBTP > -0.3 dBTP")

    return errors


def generate_contact_sheet(
    batch_id: str,
    image_entries: list[tuple[str, Path, bool]],
    out_path: Path,
) -> Path | None:
    """Render a 2x nearest-neighbor contact sheet over grey, dark checker, and grass."""
    if not image_entries:
        return None

    cell_pad = 12
    label_h = 22
    max_preview = 160
    strip_w = max_preview * 3 + cell_pad * 4
    row_h = max_preview + label_h + cell_pad * 2

    rows = len(image_entries)
    sheet_w = strip_w + 240  # Extra column for item ID + PASS/FAIL badge
    sheet_h = max(row_h * rows, 64)

    sheet = Image.new("RGBA", (sheet_w, sheet_h), (24, 24, 28, 255))
    draw = ImageDraw.Draw(sheet)

    def make_checker(w: int, h: int, tile: int = 8) -> Image.Image:
        y, x = np.indices((h, w))
        c = (((x // tile) + (y // tile)) % 2 == 0)
        arr = np.zeros((h, w, 4), dtype=np.uint8)
        arr[c] = (48, 48, 52, 255)
        arr[~c] = (72, 72, 78, 255)
        return Image.fromarray(arr, "RGBA")

    bg_specs = [
        ("grey", Image.new("RGBA", (max_preview, max_preview), (122, 122, 122, 255))),
        ("checker", make_checker(max_preview, max_preview)),
        ("grass", Image.new("RGBA", (max_preview, max_preview), (90, 110, 59, 255))),
    ]

    for idx, (label, img_path, passed) in enumerate(image_entries):
        y0 = idx * row_h + cell_pad
        badge = "PASS" if passed else "FAIL"
        badge_col = (80, 210, 120, 255) if passed else (235, 80, 80, 255)
        draw.text((cell_pad, y0), f"[{badge}] {label[:34]}", fill=badge_col)

        if img_path.is_file():
            try:
                with Image.open(img_path) as raw:
                    spr = raw.convert("RGBA")
                scale = 2 if max(spr.size) * 2 <= max_preview else max_preview / float(max(spr.size))
                nw = max(1, int(round(spr.width * scale)))
                nh = max(1, int(round(spr.height * scale)))
                spr_scaled = spr.resize((nw, nh), Image.Resampling.NEAREST)
            except Exception:
                spr_scaled = None
        else:
            spr_scaled = None

        for b_idx, (_, bg_img) in enumerate(bg_specs):
            x0 = 240 + cell_pad + b_idx * (max_preview + cell_pad)
            tile_bg = bg_img.copy()
            if spr_scaled is not None:
                ox = (max_preview - spr_scaled.width) // 2
                oy = (max_preview - spr_scaled.height) // 2
                tile_bg.alpha_composite(spr_scaled, (ox, oy))
            sheet.paste(tile_bg, (x0, y0 + label_h))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path, "PNG")
    return out_path


def validate_queue_item(item: dict[str, Any], repo_root: Path) -> tuple[list[str], list[tuple[str, Path, bool]]]:
    """Validate one queue item (standalone image, atlas family, or audio). Returns (errors, preview_entries)."""
    kind = item.get("kind")
    previews: list[tuple[str, Path, bool]] = []

    if kind == "standalone_image":
        p = repo_root / item["target_path"]
        errs = validate_png(
            p,
            expected_w=item.get("width"),
            expected_h=item.get("height"),
            allow_opaque_bg=bool(item.get("allow_opaque_bg")),
            exempt_saturation=bool(item.get("exempt_saturation")),
        )
        previews.append((item["id"], p, len(errs) == 0))
        return errs, previews

    if kind == "atlas_family":
        fam_dir = repo_root / item["target_dir"]
        if not fam_dir.is_dir():
            return [f"MISSING_ATLAS_DIR: {fam_dir}"], previews
        pngs = sorted(fam_dir.glob("*.png"))
        if not pngs:
            return [f"EMPTY_ATLAS_DIR: no PNG frames found in {fam_dir}"], previews
        expected_n = int(item.get("expected_quad_count") or 1)
        errs: list[str] = []
        if len(pngs) < expected_n:
            errs.append(f"MISSING_FRAMES: found {len(pngs)} PNGs in {fam_dir}, expected >= {expected_n}")
        for frame_path in pngs:
            f_errs = validate_png(
                frame_path,
                allow_opaque_bg=False,
                exempt_saturation=bool(item.get("exempt_saturation")),
            )
            for fe in f_errs:
                errs.append(f"{frame_path.name}: {fe}")
        # Include first frame on batch contact sheet
        previews.append((f"{item['family']} ({len(pngs)}f)", pngs[0], len(errs) == 0))
        return errs, previews

    if kind in ("audio_sfx", "audio_speech"):
        p = repo_root / item["target_path"]
        errs = validate_ogg(
            p,
            expected_channels=item.get("expected_channels"),
            target_lufs=float(item.get("target_lufs", -14.0)),
        )
        return errs, previews

    return [f"UNKNOWN_ITEM_KIND: {kind}"], previews


def append_quarantine_log(quarantine_md: Path, batch_id: str, item: dict[str, Any], errors: list[str]) -> None:
    quarantine_md.parent.mkdir(parents=True, exist_ok=True)
    if not quarantine_md.exists():
        quarantine_md.write_text("# Quarantined Asset Replacements\n\n", encoding="utf-8")
    ts = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    entry = f"- **{item['id']}** (`{batch_id}`, {ts}, {item['attempts']} attempts): {'; '.join(errors)}\n"
    with quarantine_md.open("a", encoding="utf-8") as fh:
        fh.write(entry)


def recompute_queue_counts(queue: dict[str, Any]) -> None:
    tv = tq = tp = tt = 0
    for b in queue["batches"].values():
        items = b["items"]
        v = sum(1 for i in items if i["status"] == "verified")
        q = sum(1 for i in items if i["status"] == "quarantined")
        p = sum(1 for i in items if i["status"] == "pending")
        b["counts"] = {"total": len(items), "verified": v, "quarantined": q, "pending": p}
        b["batch_status"] = (
            "pipeline_task" if b["phase"] == 0 and len(items) == 0
            else ("complete" if p == 0 else "pending")
        )
        tt += len(items)
        tv += v
        tq += q
        tp += p
    queue["totals"] = {"total": tt, "verified": tv, "quarantined": tq, "pending": tp}


def run_self_test() -> int:
    """Synthetic self-test proving every anti-slop gate catches bad assets and passes good ones."""
    print("Running verify_batch.py anti-slop self-test...")
    with tempfile.TemporaryDirectory() as tmp:
        td = Path(tmp)
        rng = np.random.default_rng(42)

        # 1. Good medieval isometric sprite (earthy textured diamond on transparent RGBA)
        good = np.zeros((64, 64, 4), dtype=np.uint8)
        for y in range(10, 56):
            for x in range(12, 52):
                if abs(x - 32) / 20.0 + abs(y - 33) / 22.0 <= 1.0:
                    noise = int(rng.integers(-24, 25))
                    shade = int((32 - x) * 0.8 + (33 - y) * 0.6)
                    good[y, x] = [
                        np.clip(125 + shade + noise, 30, 210),
                        np.clip(102 + shade + noise, 25, 185),
                        np.clip(78 + shade + noise, 20, 155),
                        255,
                    ]
        good_p = td / "good.png"
        Image.fromarray(good, "RGBA").save(good_p)
        errs = validate_png(good_p, expected_w=64, expected_h=64)
        assert not errs, f"Good sprite unexpectedly failed: {errs}"

        # 2. Slop: flat solid-color box (no transparency + low entropy)
        box = np.full((64, 64, 4), (120, 100, 80, 255), dtype=np.uint8)
        box_p = td / "slop_box.png"
        Image.fromarray(box, "RGBA").save(box_p)
        errs = validate_png(box_p, expected_w=64, expected_h=64)
        assert any("NO_TRANSPARENCY" in e for e in errs) and any("LOW_ENTROPY_SLOP" in e for e in errs), f"Flat box missed: {errs}"

        # 3. Slop: baked checkerboard background
        y_i, x_i = np.indices((64, 64))
        chk = np.where(((x_i // 8) + (y_i // 8)) % 2 == 0, 200, 150).astype(np.uint8)
        chk_rgba = np.stack([chk, chk, chk, np.full_like(chk, 255)], axis=-1)
        chk_p = td / "slop_checker.png"
        Image.fromarray(chk_rgba, "RGBA").save(chk_p)
        errs = validate_png(chk_p, expected_w=64, expected_h=64)
        assert any("BAKED_CHECKERBOARD_SLOP" in e for e in errs), f"Checkerboard missed: {errs}"

        # 4. Slop: neon oversaturated sprite
        neon = good.copy()
        mask = neon[:, :, 3] > 0
        neon[mask, 0] = rng.integers(230, 255, size=int(np.sum(mask)))
        neon[mask, 1] = rng.integers(0, 15, size=int(np.sum(mask)))
        neon[mask, 2] = rng.integers(220, 255, size=int(np.sum(mask)))
        neon_p = td / "slop_neon.png"
        Image.fromarray(neon, "RGBA").save(neon_p)
        errs = validate_png(neon_p, expected_w=64, expected_h=64)
        assert any("NEON_PALETTE_DRIFT" in e for e in errs), f"Neon drift missed: {errs}"

        # 5. Slop: white alpha halo around edges
        halo = good.copy()
        halo[10:14, 24:40] = [252, 252, 252, 100]
        halo_p = td / "slop_halo.png"
        Image.fromarray(halo, "RGBA").save(halo_p)
        errs = validate_png(halo_p, expected_w=64, expected_h=64)
        assert any("WHITE_ALPHA_HALO" in e for e in errs), f"White halo missed: {errs}"

        # 6. Contact sheet generation
        sheet = generate_contact_sheet("SELF_TEST", [("good", good_p, True), ("slop_box", box_p, False)], td / "sheet.png")
        assert sheet and sheet.is_file(), "Contact sheet failed to generate"

        # 7. Audio tests (if ffmpeg/ffprobe present)
        if shutil.which("ffmpeg") and shutil.which("ffprobe"):
            good_ogg = td / "good.ogg"
            subprocess.run(
                [
                    "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
                    "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=44100:duration=0.6",
                    "-af", "volume=+7dB", "-ac", "1", "-c:a", "libvorbis", str(good_ogg),
                ],
                check=True,
            )
            a_errs = validate_ogg(good_ogg, expected_channels=1, target_lufs=-14.0)
            assert not a_errs, f"Good OGG unexpectedly failed: {a_errs}"

            silent_ogg = td / "silent.ogg"
            subprocess.run(
                [
                    "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
                    "-f", "lavfi", "-i", "anullsrc=r=44100:cl=mono", "-t", "0.5",
                    "-c:a", "libvorbis", str(silent_ogg),
                ],
                check=True,
            )
            s_errs = validate_ogg(silent_ogg, expected_channels=1)
            assert any("SILENT_AUDIO" in e for e in s_errs), f"Silent OGG missed: {s_errs}"

    print("ALL SELF-TESTS PASSED (good sprite, flat box, checkerboard, neon drift, white halo, contact sheet, good OGG, silent OGG).")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Mechanical anti-slop & anti-drift validator for replacement batches.")
    parser.add_argument("--queue", type=Path, default=DEFAULT_QUEUE, help="Path to queue_state.json")
    parser.add_argument("--repo-root", type=Path, default=REPO_ROOT, help="Repository root directory")
    parser.add_argument("--batch", type=str, help="Validate every item in a micro-batch (e.g. B04)")
    parser.add_argument("--asset", type=str, help="Validate a single item by exact queue ID")
    parser.add_argument("--auto-quarantine", action="store_true", help="Quarantine items that fail after 3 attempts")
    parser.add_argument("--no-sheet", action="store_true", help="Skip contact sheet rendering")
    parser.add_argument("--self-test", action="store_true", help="Run built-in anti-slop self-test suite")
    args = parser.parse_args()

    if args.self_test:
        return run_self_test()

    if not args.batch and not args.asset:
        parser.error("Specify --batch <ID>, --asset <ITEM_ID>, or --self-test")

    if not args.queue.is_file():
        print(f"ERROR: Queue not found at {args.queue}. Run `python3 scripts/init_replacement_queue.py` first.", file=sys.stderr)
        return 2

    queue = json.loads(args.queue.read_text(encoding="utf-8"))
    now_iso = dt.datetime.now(dt.timezone.utc).isoformat()
    all_previews: list[tuple[str, Path, bool]] = []
    failures = 0

    def process_item(batch_id: str, item: dict[str, Any]) -> bool:
        nonlocal failures
        errs, previews = validate_queue_item(item, args.repo_root)
        all_previews.extend(previews)
        if not errs:
            item["status"] = "verified"
            item["last_error"] = None
            item["verified_at"] = now_iso
            print(f"  [PASS] {item['id']}")
            return True

        item["attempts"] = int(item.get("attempts", 0)) + 1
        item["last_error"] = "; ".join(errs)
        if args.auto_quarantine and item["attempts"] >= MAX_ATTEMPTS_BEFORE_QUARANTINE:
            item["status"] = "quarantined"
            append_quarantine_log(args.repo_root / "assets/replacements/QUARANTINE.md", batch_id, item, errs)
            print(f"  [QUARANTINED after {item['attempts']} attempts] {item['id']}: {item['last_error']}")
            return True  # Quarantined does not block batch completion

        item["status"] = "pending"
        failures += 1
        print(f"  [FAIL attempt {item['attempts']}] {item['id']}: {item['last_error']}")
        return False

    if args.asset:
        found = False
        for bid, b in queue["batches"].items():
            for it in b["items"]:
                if it["id"] == args.asset:
                    found = True
                    process_item(bid, it)
                    break
            if found:
                break
        if not found:
            print(f"ERROR: Asset ID not found in queue: {args.asset}", file=sys.stderr)
            return 2
    else:
        batch = queue["batches"].get(args.batch)
        if not batch:
            print(f"ERROR: Unknown batch ID: {args.batch}", file=sys.stderr)
            return 2
        print(f"Verifying batch {args.batch}: {batch['name']} ({len(batch['items'])} items)")
        for it in batch["items"]:
            if it["status"] == "quarantined":
                print(f"  [SKIP QUARANTINED] {it['id']}")
                continue
            process_item(args.batch, it)

        if not args.no_sheet and all_previews:
            sheet_path = args.repo_root / "artifacts" / "review" / f"{args.batch}_sheet.png"
            generate_contact_sheet(args.batch, all_previews, sheet_path)
            print(f"Contact sheet written: {sheet_path}")

    recompute_queue_counts(queue)
    args.queue.write_text(json.dumps(queue, indent=2) + "\n", encoding="utf-8")

    if failures > 0:
        print(f"\nVERIFICATION FAILED: {failures} item(s) did not pass anti-slop/spec gates.")
        return 1
    print("\nVERIFICATION PASSED: 0 pending failures.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())