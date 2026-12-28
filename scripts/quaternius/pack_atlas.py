#!/usr/bin/env python3
"""Pack post-processed Quaternius sprites into a non-destructive secondary atlas.

Reads sprite_manifest.json files emitted by scripts/quaternius/postprocess_sprite.py,
shelf-packs every sprite into a power-of-two RGBA PNG (assets/tiles/quaternius_atlas.png),
and generates objects/quaternius_quads.lua with:
- Exact love.graphics.newQuad viewports using the atlas pixel dimensions
- Per-quad atlas tag ("quaternius") and scale/footprint/offset metadata (_G.quadAtlas, _G.quadMeta)
- Non-zero anchor offsets registered into _G.quadOffset

Never touches legacy assets/tiles/stronghold_assets_packed_v12-hd.png.

Usage:
    .venv/bin/python scripts/quaternius/pack_atlas.py
    .venv/bin/python scripts/quaternius/pack_atlas.py \
      --renders-dir oc_assets/quaternius/renders \
      --atlas-out assets/tiles/quaternius_atlas.png \
      --lua-out objects/quaternius_quads.lua
"""

from __future__ import annotations

import argparse
import json
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from PIL import Image

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_RENDERS_DIR = REPO_ROOT / "oc_assets" / "quaternius" / "renders"
DEFAULT_ATLAS_OUT = REPO_ROOT / "assets" / "tiles" / "quaternius_atlas.png"
DEFAULT_LUA_OUT = REPO_ROOT / "objects" / "quaternius_quads.lua"
ATLAS_TAG = "quaternius"


@dataclass(frozen=True)
class SpriteEntry:
    key: str
    prefab_id: str
    category: str
    layer: str
    sprite_path: Path
    width: int
    height: int
    footprint_tiles: tuple[int, int]
    quad_offset: tuple[float, float]
    structure_offset: tuple[int, int]
    strip_widths: tuple[int, ...]
    has_team_pixels: bool
    restyled: bool
    scale: float = 1.0


@dataclass(frozen=True)
class PackedSprite:
    entry: SpriteEntry
    x: int
    y: int


def lua_string(value: str) -> str:
    escaped = (
        value.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
    )
    return f'"{escaped}"'


def lua_num(value: float | int) -> str:
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int) or float(value).is_integer():
        return str(int(value))
    formatted = f"{float(value):.4f}".rstrip("0").rstrip(".")
    return "0" if formatted == "-0" else formatted


def make_quad_key(prefab_id: str, layer: str) -> str:
    return prefab_id if layer == "exterior" else f"{prefab_id}_{layer}"


def discover_manifests(renders_dir: Path, explicit_manifests: list[str] | None) -> list[Path]:
    if explicit_manifests:
        paths = [Path(p).resolve() for p in explicit_manifests]
        for p in paths:
            if not p.is_file():
                raise FileNotFoundError(f"Manifest not found: {p}")
        return sorted(paths)
    if not renders_dir.is_dir():
        return []
    return sorted(renders_dir.rglob("sprite_manifest.json"))


def load_sprite_entries(manifests: list[Path]) -> list[SpriteEntry]:
    entries: list[SpriteEntry] = []
    seen_keys: dict[str, Path] = {}

    for manifest_path in manifests:
        data = json.loads(manifest_path.read_text(encoding="utf-8"))
        prefab_id = str(data["prefab_id"])
        category = str(data.get("category", "misc"))
        for sp in data.get("sprites", []):
            layer = str(sp.get("layer", "exterior"))
            key = make_quad_key(prefab_id, layer)
            if key in seen_keys:
                raise ValueError(
                    f"Duplicate quad key {key!r} from {manifest_path} and {seen_keys[key]}"
                )
            seen_keys[key] = manifest_path

            sprite_path = Path(sp["sprite_path"])
            if not sprite_path.is_absolute():
                sprite_path = (manifest_path.parent / sprite_path).resolve()
            if not sprite_path.is_file():
                raise FileNotFoundError(f"Sprite PNG missing for {key!r}: {sprite_path}")

            with Image.open(sprite_path) as im:
                w, h = im.size
            exp_w, exp_h = int(sp["size_px"][0]), int(sp["size_px"][1])
            if (w, h) != (exp_w, exp_h):
                raise ValueError(
                    f"Sprite size mismatch for {key!r}: PNG is {w}x{h}, manifest says {exp_w}x{exp_h}"
                )
            if w <= 0 or h <= 0:
                raise ValueError(f"Sprite {key!r} has non-positive dimensions: {w}x{h}")

            al = sp.get("alignment") or {}
            fp = al.get("footprint_tiles") or [1, 1]
            qo = al.get("quad_offset") or [0, 0]
            so = al.get("structure_offset") or [0, 0]
            strips = tuple(int(v) for v in (al.get("strip_widths_px") or []))
            scale = float(sp.get("scale", 1.0))

            entries.append(
                SpriteEntry(
                    key=key,
                    prefab_id=prefab_id,
                    category=category,
                    layer=layer,
                    sprite_path=sprite_path,
                    width=w,
                    height=h,
                    footprint_tiles=(int(fp[0]), int(fp[1])),
                    quad_offset=(float(qo[0]), float(qo[1])),
                    structure_offset=(int(so[0]), int(so[1])),
                    strip_widths=strips,
                    has_team_pixels=bool(sp.get("has_team_pixels", False)),
                    restyled=bool(sp.get("restyled", False)),
                    scale=scale,
                )
            )
    return entries


def try_shelf_pack(
    entries: list[SpriteEntry], atlas_w: int, atlas_h: int, padding: int
) -> list[PackedSprite] | None:
    cursor_x = padding
    cursor_y = padding
    shelf_h = 0
    packed: list[PackedSprite] = []

    for entry in entries:
        if entry.width + 2 * padding > atlas_w or entry.height + 2 * padding > atlas_h:
            return None
        if cursor_x + entry.width + padding > atlas_w:
            cursor_x = padding
            cursor_y += shelf_h + padding
            shelf_h = 0
        if cursor_y + entry.height + padding > atlas_h:
            return None
        packed.append(PackedSprite(entry=entry, x=cursor_x, y=cursor_y))
        cursor_x += entry.width + padding
        if entry.height > shelf_h:
            shelf_h = entry.height

    return packed


def pack_sprites(
    entries: list[SpriteEntry], padding: int, min_size: int, max_size: int
) -> tuple[int, int, list[PackedSprite]]:
    if not entries:
        return min_size, min_size, []

    ordered = sorted(entries, key=lambda e: (-e.height, -e.width, e.key))
    powers: list[int] = []
    size = min_size
    while size <= max_size:
        powers.append(size)
        size *= 2

    # Choose smallest area POT canvas (prefer wider-or-square on ties).
    candidates = sorted(
        ((w, h) for w in powers for h in powers),
        key=lambda wh: (wh[0] * wh[1], 0 if wh[0] >= wh[1] else 1, wh[0]),
    )
    for atlas_w, atlas_h in candidates:
        result = try_shelf_pack(ordered, atlas_w, atlas_h, padding)
        if result is not None:
            verify_packing(result, atlas_w, atlas_h, padding)
            return atlas_w, atlas_h, result

    raise RuntimeError(
        f"Failed to pack {len(entries)} sprites within max atlas size {max_size}x{max_size}"
    )


def verify_packing(packed: list[PackedSprite], atlas_w: int, atlas_h: int, padding: int) -> None:
    rects: list[tuple[int, int, int, int, str]] = []
    for p in packed:
        x0, y0 = p.x, p.y
        x1, y1 = p.x + p.entry.width, p.y + p.entry.height
        if x0 < padding or y0 < padding or x1 > atlas_w - padding or y1 > atlas_h - padding:
            raise AssertionError(
                f"Sprite {p.entry.key!r} rect {(x0, y0, x1, y1)} violates bounds/padding "
                f"({atlas_w}x{atlas_h}, pad={padding})"
            )
        for ox0, oy0, ox1, oy1, okey in rects:
            if not (x1 + padding <= ox0 or ox1 + padding <= x0 or y1 + padding <= oy0 or oy1 + padding <= y0):
                raise AssertionError(
                    f"Sprites {p.entry.key!r} and {okey!r} overlap or violate padding={padding}"
                )
        rects.append((x0, y0, x1, y1, p.entry.key))


def to_love_path(path: Path) -> str:
    try:
        return path.resolve().relative_to(REPO_ROOT).as_posix()
    except ValueError:
        return path.as_posix()


def render_atlas_png(atlas_w: int, atlas_h: int, packed: list[PackedSprite], out_path: Path) -> None:
    atlas = Image.new("RGBA", (atlas_w, atlas_h), (0, 0, 0, 0))
    for p in packed:
        with Image.open(p.entry.sprite_path) as im:
            sprite = im.convert("RGBA")
        # Direct paste preserves exact RGBA pixel values (including soft shadow alpha).
        atlas.paste(sprite, (p.x, p.y))
    out_path.parent.mkdir(parents=True, exist_ok=True)
    atlas.save(out_path, format="PNG", optimize=True)


def generate_lua_module(
    atlas_love_path: str,
    atlas_w: int,
    atlas_h: int,
    packed: list[PackedSprite],
    lua_out: Path,
) -> None:
    lines: list[str] = [
        "-- Auto-generated by scripts/quaternius/pack_atlas.py. Do not edit manually.",
        f"local ATLAS_TAG = {lua_string(ATLAS_TAG)}",
        f"local ATLAS_PATH = {lua_string(atlas_love_path)}",
        f"local ATLAS_WIDTH, ATLAS_HEIGHT = {atlas_w}, {atlas_h}",
        "",
        "local quads = {}",
        "local meta = {}",
        "local offsets = {}",
        "",
        "_G.quadAtlas = _G.quadAtlas or {}",
        "_G.quadMeta = _G.quadMeta or {}",
        "_G.quadOffset = _G.quadOffset or {}",
        "",
        "local function register(key, x, y, w, h, info)",
        "    local quad = love.graphics.newQuad(x, y, w, h, ATLAS_WIDTH, ATLAS_HEIGHT)",
        "    quads[key] = quad",
        "    info.atlas = ATLAS_TAG",
        "    info.key = key",
        "    info.x = x",
        "    info.y = y",
        "    info.width = w",
        "    info.height = h",
        "    meta[quad] = info",
        "    _G.quadAtlas[quad] = ATLAS_TAG",
        "    _G.quadMeta[quad] = info",
        "    if info.quadOffset and (info.quadOffset[1] ~= 0 or info.quadOffset[2] ~= 0) then",
        "        offsets[quad] = info.quadOffset",
        "        _G.quadOffset[quad] = info.quadOffset",
        "    end",
        "end",
        "",
    ]

    for p in sorted(packed, key=lambda item: item.entry.key):
        e = p.entry
        strips_lua = "{ " + ", ".join(str(s) for s in e.strip_widths) + " }" if e.strip_widths else "{}"
        lines.extend(
            [
                f"register({lua_string(e.key)}, {p.x}, {p.y}, {e.width}, {e.height}, {{",
                f"    prefabId = {lua_string(e.prefab_id)},",
                f"    category = {lua_string(e.category)},",
                f"    layer = {lua_string(e.layer)},",
                f"    scale = {lua_num(e.scale)},",
                f"    footprintTiles = {{ {e.footprint_tiles[0]}, {e.footprint_tiles[1]} }},",
                f"    quadOffset = {{ {lua_num(e.quad_offset[0])}, {lua_num(e.quad_offset[1])} }},",
                f"    structureOffset = {{ {e.structure_offset[0]}, {e.structure_offset[1]} }},",
                f"    stripWidths = {strips_lua},",
                f"    hasTeamPixels = {lua_num(e.has_team_pixels)},",
                f"    restyled = {lua_num(e.restyled)},",
                "})",
            ]
        )

    lines.extend(
        [
            "",
            "local registry = {",
            "    atlasTag = ATLAS_TAG,",
            "    atlasPath = ATLAS_PATH,",
            "    width = ATLAS_WIDTH,",
            "    height = ATLAS_HEIGHT,",
            "    quads = quads,",
            "    meta = meta,",
            "    offsets = offsets,",
            "}",
            "",
            "return registry",
            "",
        ]
    )

    lua_out.parent.mkdir(parents=True, exist_ok=True)
    lua_out.write_text("\n".join(lines), encoding="utf-8")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Pack Quaternius sprites into secondary LÖVE atlas.")
    parser.add_argument("--renders-dir", default=str(DEFAULT_RENDERS_DIR))
    parser.add_argument("--manifest", action="append", help="Explicit sprite_manifest.json path (repeatable).")
    parser.add_argument("--atlas-out", default=str(DEFAULT_ATLAS_OUT))
    parser.add_argument("--lua-out", default=str(DEFAULT_LUA_OUT))
    parser.add_argument("--padding", type=int, default=4)
    parser.add_argument("--min-size", type=int, default=64)
    parser.add_argument("--max-size", type=int, default=4096)
    parser.add_argument("--allow-empty", action="store_true")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if args.padding < 0:
        raise ValueError("--padding must be >= 0")

    manifests = discover_manifests(Path(args.renders_dir).resolve(), args.manifest)
    entries = load_sprite_entries(manifests)
    if not entries and not args.allow_empty:
        print(f"No sprite_manifest.json files found in {args.renders_dir}", file=sys.stderr)
        return 1

    atlas_w, atlas_h, packed = pack_sprites(entries, args.padding, args.min_size, args.max_size)
    atlas_out = Path(args.atlas_out).resolve()
    lua_out = Path(args.lua_out).resolve()

    render_atlas_png(atlas_w, atlas_h, packed, atlas_out)
    generate_lua_module(to_love_path(atlas_out), atlas_w, atlas_h, packed, lua_out)

    used_area = sum(p.entry.width * p.entry.height for p in packed)
    fill_pct = (100.0 * used_area / (atlas_w * atlas_h)) if (atlas_w * atlas_h) > 0 else 0.0
    print(
        f"Packed {len(packed)} sprites from {len(manifests)} manifests -> "
        f"{to_love_path(atlas_out)} ({atlas_w}x{atlas_h}, {atlas_out.stat().st_size} bytes, "
        f"fill={fill_pct:.1f}%) and {to_love_path(lua_out)}"
    )
    for p in packed:
        print(
            f"  - {p.entry.key}: ({p.x}, {p.y}) {p.entry.width}x{p.entry.height} "
            f"offset={list(p.entry.quad_offset)} struct_offset={list(p.entry.structure_offset)}"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
