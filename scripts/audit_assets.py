#!/usr/bin/env python3
"""
Deterministic Asset Library & Art Gap Audit script for Stone Kingdoms.

Scans:
  - objects/object_quads.lua (all Love2D atlas quads, grouped into sprite families)
  - objects/quad_offset.lua (offset coverage)
  - objects/Animations/*.lua (unit animation tables & quad validation)
  - assets/** (standalone images, UI assets, projectiles, tilesets, fonts)
  - sounds/** + sounds/{fx,music,speech}.lua (audio registration & disk inventory)
  - objects/**, states/**, libraries/**, terrain/**, root *.lua (code cross-references)

Generates:
  - docs/asset_manifest.json
  - docs/ASSET_LIBRARY.md

Uses Python 3 standard library only (pure-Python PNG/JPEG dimension reader).
"""

from __future__ import annotations

import json
import os
import re
import struct
import sys
from collections import defaultdict
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent

COMPASS_8 = ["n", "ne", "e", "se", "s", "sw", "w", "nw"]
CARDINAL_4 = ["north", "east", "south", "west"]
ALL_DIR_ORDER = COMPASS_8 + CARDINAL_4
DIR_SUFFIX_RE = re.compile(r"_(n|ne|e|se|s|sw|w|nw|north|south|east|west)$")
FRAME_SUFFIX_RE = re.compile(r"\s*\((\d+)\)$")

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".gif", ".bmp", ".webp"}
FONT_EXTS = {".ttf", ".otf", ".fnt", ".woff", ".woff2"}
AUDIO_EXTS = {".ogg", ".mp3", ".wav", ".flac"}


def read_image_dimensions(path: Path) -> tuple[int, int] | None:
    """Read (width, height) from PNG or JPEG headers using stdlib only."""
    try:
        with path.open("rb") as f:
            head = f.read(32)
            # PNG signature
            if len(head) >= 24 and head[:8] == b"\x89PNG\r\n\x1a\n":
                w, h = struct.unpack(">II", head[16:24])
                return int(w), int(h)
            # JPEG signature
            if len(head) >= 2 and head[:2] == b"\xff\xd8":
                f.seek(2)
                while True:
                    byte = f.read(1)
                    if not byte:
                        return None
                    while byte != b"\xff":
                        byte = f.read(1)
                        if not byte:
                            return None
                    while byte == b"\xff":
                        byte = f.read(1)
                        if not byte:
                            return None
                    marker = byte[0]
                    if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                        f.read(3)  # length + precision
                        h, w = struct.unpack(">HH", f.read(4))
                        return int(w), int(h)
                    elif marker in (0xD8, 0xD9, 0x01) or (0xD0 <= marker <= 0xD7):
                        continue
                    else:
                        length_bytes = f.read(2)
                        if len(length_bytes) < 2:
                            return None
                        seg_len = struct.unpack(">H", length_bytes)[0]
                        f.seek(seg_len - 2, os.SEEK_CUR)
    except OSError:
        return None
    return None


def strip_lua_comments(text: str) -> str:
    """Remove Lua single-line and block comments while preserving line count."""
    text = re.sub(r"--\[\[.*?\]\]", lambda m: "\n" * m.group(0).count("\n"), text, flags=re.DOTALL)
    out_lines = []
    for line in text.splitlines():
        in_sq = False
        in_dq = False
        escaped = False
        cut = len(line)
        for idx, ch in enumerate(line):
            if escaped:
                escaped = False
                continue
            if ch == "\\":
                escaped = True
                continue
            if ch == "'" and not in_dq:
                in_sq = not in_sq
            elif ch == '"' and not in_sq:
                in_dq = not in_dq
            elif ch == "-" and not in_sq and not in_dq and idx + 1 < len(line) and line[idx + 1] == "-":
                cut = idx
                break
        out_lines.append(line[:cut])
    return "\n".join(out_lines)


def categorize_quad_family(family: str) -> str:
    """Categorize a sprite family into one of the 7 standard categories."""
    fl = family.lower()

    # 1. VFX & Projectiles
    if any(
        fl.startswith(p)
        for p in (
            "body_missile",
            "body_splash",
            "smoke_",
            "oil_drop_",
            "rock_chips",
            "wood_chips",
            "float_",
            "sleep_float",
            "bloody_battlefield",
            "mini_",
            "anim_boiled_oil_fire",
            "anim_iron_miner_smoke",
            "anim_iron_miner_glow",
            "anim_iron_miner_chimney_glow",
            "anim_inn_fire",
            "tile_lake_unused_splash",
            "tile_lake_wave_clash",
            "tile_lake_waterfall_anim",
            "anim_whitecaps",
        )
    ):
        return "VFX & Projectiles"

    # 2. Siege & Military Props
    if any(
        fl.startswith(p)
        for p in (
            "body_catapult",
            "body_trebuchet",
            "body_ballista",
            "body_mangonel",
            "body_ram",
            "body_tower",
            "body_tent",
            "body_brazier",
            "body_shield",
            "siege_building",
            "anim_boiled_oil_",
            "anim_killing_pits",
            "anim_shields",
            "archery_target",
            "melee_target",
            "barracks_pole_actual",
            "barracks_target_actual",
            "barracks_trainer_actual",
            "wolf_cage",
            "burning_stake",
            "pitch_tank",
            "anim_tunnels_",
        )
    ):
        return "Siege & Military Props"

    # 3. Fortifications (Walls, Gates, Towers, Stairs, Battlements, Castles/Keeps, Drawbridges)
    if (
        any(
            fl.startswith(p)
            for p in (
                "body_gate",
                "wood_door",
                "doors_bits",
                "drawbridge",
                "crenulated_wall",
                "diagonal_crenulated_wall",
                "diagonal_walls",
                "wall_crenelations",
                "tile_walls_",
                "tile_buildings_stone_wall",
                "tile_buildings_wood_wall",
                "tile_land3_crenelation",
                "tile_land3_destroyed_wall",
                "tile_land3_stair_stone",
                "tile_land3_wood_stairs",
                "tile_land3_wood_wall_tips",
                "tile_destroyed_stone",
                "wood_stairs",
                "wood_wall_",
                "wood_tower",
                "wood_and_stone_lookout",
                "wooden_gate",
                "small_gate",
                "large_gate",
                "small_stone_gate",
                "large_stone_gate",
                "large_wooden_gate",
                "stone_east_gate",
                "stone_south_gate",
                "stone_small_gate",
                "gate ",
                "gate1",
                "gate2",
                "gate3",
                "gate4",
                "gate_crowns",
                "small_tower",
                "medium_tower",
                "large_tower",
                "round_tower",
                "stone_lookout_tower",
                "large_wooden_tower",
                "medium_wooden_tower",
                "halftower",
                "tower_crowns",
                "castle_",
                "small_stone_castle",
                "medium_stone_castle",
                "large_stone_castle",
                "small_wooden_castle",
                "medium_wooden_castle",
                "flatties_stone_shaded",
                "stone_flatties",
                "stone_rubble",
                "ruins_",
                "arc",
                "big_arc",
            )
        )
        or fl in ("wood_platform", "wood_pole_large")
    ):
        return "Fortifications"

    # 4. Environment & Terrain (Trees, Rocks, Water, Animals, Flora, Ground)
    if any(
        fl.startswith(p)
        for p in (
            "abundant_grass",
            "scarce_grass",
            "yellow_grass",
            "orange_grass",
            "pitch_grass",
            "dirt_",
            "beach_",
            "hill_",
            "mountain_",
            "sea",
            "tree_",
            "shrub_",
            "rocks_",
            "rock_cliff",
            "land_stones_",
            "tile_lake_",
            "tile_swamp_",
            "tile_mountain",
            "tile_land3_iron",
            "tile_land3_small_rocks",
            "waterfall",
            "slope_data",
            "building_slopes",
            "cobble_road",
            "body_animal",
            "body_bear",
            "body_chicken",
            "body_cow",
            "body_deer",
            "body_dog",
            "body_horse",
            "body_ox",
            "body_rabbit",
            "body_seagull",
            "body_wolf",
            "crow_fly",
            "baddies",
        )
    ):
        return "Environment & Terrain"

    # 5. Units & Characters
    if any(
        fl.startswith(p)
        for p in (
            "body_",
            "spearman_",
            "pikemen_",
        )
    ):
        return "Units & Characters"

    # 6. Buildings & Economy
    if any(
        fl.startswith(p)
        for p in (
            "anim_",
            "apothecary",
            "armory",
            "armourer_",
            "bakery_",
            "barracks",
            "beer_",
            "blacksmith_",
            "campfire",
            "chopping_block",
            "church_",
            "dairy_farm_",
            "dungeon_",
            "dunking_stool",
            "empty_rack",
            "empty_stockpile",
            "farm",
            "flag_",
            "fletcher_",
            "gallows",
            "gibbit",
            "goods_cart",
            "granary",
            "graveyard",
            "head_on_stick",
            "house_",
            "housing",
            "hunter_hut",
            "inn",
            "iron_mine",
            "manor",
            "market",
            "mine",
            "pitch",
            "poleturner_",
            "shrines",
            "small_town_home",
            "stable",
            "stack_of_goods",
            "stacks_of_goods",
            "statue",
            "stockpile",
            "stocks",
            "stone_oax_base",
            "stone_quarry",
            "stretching_rack",
            "tanner_",
            "tile_buildings_",
            "tile_farmland_",
            "town_home",
            "weapon_stockpile",
            "well",
            "windmill_",
            "wood_logs",
            "wood_planks",
            "woodcutter_hut",
            "single_stone_piece_tile",
            "small_stone_pieces",
            "small_stone_stack",
        )
    ) or fl.endswith(("_goods", "_stockpile")):
        return "Buildings & Economy"

    return "Misc / Uncategorized"


def categorize_audio(key_or_name: str, source_group: str) -> str:
    """Categorize an audio asset by name and source group."""
    if source_group == "music":
        return "Music"
    if source_group == "speech":
        return "Scribe & Advisor Speech"
    low = key_or_name.lower()
    if re.match(
        r"^(archer|crossbowman|maceman|pikeman|spearman|swordsman|knight|monk|engineer|ladderman|digger|tunnelor)_",
        low,
    ):
        return "Unit Voice Lines"
    if any(
        k in low
        for k in (
            "arrow",
            "arrbounce",
            "arrwdth",
            "sword",
            "mace",
            "pike",
            "spear",
            "armourhit",
            "armycharge",
            "battle",
            "hit",
            "stab",
            "slash",
            "death",
            "die",
            "scream",
            "pain",
            "groan",
            "catapult",
            "treb",
            "ballista",
            "ram",
            "oil",
            "fire",
            "burn",
            "siege",
            "crossbow",
            "bow",
            "shield",
            "clash",
            "clang",
            "metal",
            "blood",
            "whip",
            "choke",
            "fall",
        )
    ):
        if "click" in low or "push" in low or "button" in low:
            return "UI"
        return "Combat"
    if any(k in low for k in ("gate", "portcullis", "drawbridge", "wall", "tower", "moat")):
        return "Gates & Fortifications"
    if any(
        k in low
        for k in (
            "build",
            "construct",
            "destroy",
            "collapse",
            "crumble",
            "rubble",
            "hammer",
            "saw",
            "chop",
            "axe",
            "quarry",
            "pickaxe",
            "mine",
            "wood",
            "stone",
            "smash",
            "crash",
            "break",
            "demolish",
        )
    ):
        return "Construction & Destruction"
    if any(
        k in low
        for k in (
            "click",
            "push",
            "metpush",
            "action_bar",
            "button",
            "menu",
            "scroll",
            "page",
            "select",
            "coin",
            "gold",
            "horn",
            "bell",
            "fanfare",
            "drum",
            "trumpet",
            "tick",
            "pop",
        )
    ):
        return "UI"
    if any(
        k in low
        for k in (
            "stream",
            "wind",
            "bird",
            "crow",
            "wolf",
            "bear",
            "deer",
            "cow",
            "chicken",
            "dog",
            "horse",
            "ox",
            "seagull",
            "water",
            "splash",
            "rain",
            "thunder",
            "forest",
            "amb",
            "loop",
            "lp_",
            "church",
            "chant",
            "tavern",
            "crowd",
            "cheer",
            "boo",
            "laugh",
            "snore",
            "cough",
        )
    ):
        return "Ambience & Environment"
    return "Other / Economy"


def parse_object_quads() -> tuple[dict[str, dict[str, int]], dict[str, dict[str, Any]], dict[str, int]]:
    """Parse objects/object_quads.lua into raw quads, grouped sprite families, and parse stats."""
    quads_path = REPO_ROOT / "objects" / "object_quads.lua"
    text = quads_path.read_text(encoding="utf-8")

    quad_re = re.compile(
        r'tile_quads\["([^"]+)"\]\s*=\s*love\.graphics\.newQuad\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)'
    )

    raw_quads: dict[str, dict[str, int]] = {}
    total_assignments = 0
    duplicate_keys: set[str] = set()
    for m in quad_re.finditer(text):
        total_assignments += 1
        name, x, y, w, h = m.group(1), int(m.group(2)), int(m.group(3)), int(m.group(4)), int(m.group(5))
        if name in raw_quads:
            duplicate_keys.add(name)
        raw_quads[name] = {"x": x, "y": y, "w": w, "h": h}

    offset_quads: set[str] = set()
    offset_path = REPO_ROOT / "objects" / "quad_offset.lua"
    if offset_path.exists():
        off_text = offset_path.read_text(encoding="utf-8", errors="ignore")
        for m in re.finditer(r'tile_quads\["([^"]+)"\]', off_text):
            offset_quads.add(m.group(1))

    family_acc: dict[str, dict[str, Any]] = {}
    for qname, dims in raw_quads.items():
        frame_m = FRAME_SUFFIX_RE.search(qname)
        frame_num = int(frame_m.group(1)) if frame_m else None
        base_name = FRAME_SUFFIX_RE.sub("", qname)

        dir_m = DIR_SUFFIX_RE.search(base_name)
        direction = dir_m.group(1) if dir_m else None
        family_name = DIR_SUFFIX_RE.sub("", base_name)

        if family_name not in family_acc:
            family_acc[family_name] = {
                "family": family_name,
                "category": categorize_quad_family(family_name),
                "quad_count": 0,
                "base_names": set(),
                "directions": set(),
                "frames_by_base": defaultdict(list),
                "min_w": dims["w"],
                "max_w": dims["w"],
                "min_h": dims["h"],
                "max_h": dims["h"],
                "has_quad_offsets": False,
                "offset_quad_count": 0,
            }
        acc = family_acc[family_name]
        acc["quad_count"] += 1
        acc["base_names"].add(base_name)
        if direction:
            acc["directions"].add(direction)
        acc["frames_by_base"][base_name].append(frame_num if frame_num is not None else 1)
        acc["min_w"] = min(acc["min_w"], dims["w"])
        acc["max_w"] = max(acc["max_w"], dims["w"])
        acc["min_h"] = min(acc["min_h"], dims["h"])
        acc["max_h"] = max(acc["max_h"], dims["h"])
        if qname in offset_quads:
            acc["has_quad_offsets"] = True
            acc["offset_quad_count"] += 1

    families: dict[str, dict[str, Any]] = {}
    for fname in sorted(family_acc):
        acc = family_acc[fname]
        dir_list = sorted(
            acc["directions"],
            key=lambda d: (ALL_DIR_ORDER.index(d) if d in ALL_DIR_ORDER else 99, d),
        )
        per_dir_counts = [len(v) for v in acc["frames_by_base"].values()]
        families[fname] = {
            "family": fname,
            "category": acc["category"],
            "quad_count": acc["quad_count"],
            "frame_count_min": min(per_dir_counts) if per_dir_counts else 0,
            "frame_count_max": max(per_dir_counts) if per_dir_counts else 0,
            "directions": dir_list,
            "direction_count": len(dir_list),
            "dimensions": {
                "min_w": acc["min_w"],
                "max_w": acc["max_w"],
                "min_h": acc["min_h"],
                "max_h": acc["max_h"],
            },
            "base_names": sorted(acc["base_names"]),
            "has_quad_offsets": acc["has_quad_offsets"],
            "offset_quad_count": acc["offset_quad_count"],
            "status": "unused",
            "used_in": [],
            "referenced_base_names": [],
        }

    parse_stats = {
        "total_quad_assignments": total_assignments,
        "unique_quad_entries": len(raw_quads),
        "duplicate_quad_keys": len(duplicate_keys),
    }
    return raw_quads, families, parse_stats


def parse_animations(raw_quads: dict[str, dict[str, int]]) -> list[dict[str, Any]]:
    """Parse objects/Animations/*.lua and validate every referenced quad against object_quads.lua."""
    anim_dir = REPO_ROOT / "objects" / "Animations"
    results = []

    for lua_path in sorted(anim_dir.glob("*.lua")):
        rel = lua_path.relative_to(REPO_ROOT).as_posix()
        unit_name = lua_path.stem
        text = strip_lua_comments(lua_path.read_text(encoding="utf-8", errors="ignore"))

        states_list = []
        broken_refs = []

        if unit_name == "Peasant":
            exported_keys = re.findall(r"^\s*(fr_[a-zA-Z0-9_]+)\s*=\s*(.+)$", text, re.MULTILINE)
            action_dirs: dict[str, set[str]] = defaultdict(set)
            action_quads: dict[str, set[str]] = defaultdict(set)
            dir_word_map = {
                "north": "n",
                "northeast": "ne",
                "east": "e",
                "southeast": "se",
                "south": "s",
                "southwest": "sw",
                "west": "w",
                "northwest": "nw",
            }
            for key, rhs in exported_keys:
                m_idx = re.search(r'indexQuads\(\s*["\']([^"\']+)["\']\s*,\s*(\d+)(?:\s*,\s*(\d+|nil))?', rhs)
                matched_dir = None
                for dw, dc in dir_word_map.items():
                    if f"_{dw}" in key:
                        matched_dir = dc
                        break
                action = re.sub(r"_(northeast|northwest|southeast|southwest|north|south|east|west)", "", key)
                if matched_dir:
                    action_dirs[action].add(matched_dir)
                if m_idx:
                    qbase = m_idx.group(1)
                    end_i = int(m_idx.group(2))
                    start_i = int(m_idx.group(3)) if (m_idx.group(3) and m_idx.group(3).isdigit()) else 1
                    action_quads[action].add(DIR_SUFFIX_RE.sub("", qbase))
                    missing = [i for i in range(start_i, end_i + 1) if f"{qbase} ({i})" not in raw_quads]
                    if missing:
                        broken_refs.append(
                            {
                                "file": rel,
                                "state": key,
                                "quad_source": qbase,
                                "missing_quad_count": len(missing),
                                "affected_directions": [matched_dir or "unknown"],
                            }
                        )
            # Group direct tq["..."] misses by family
            missing_direct_by_fam: dict[str, set[str]] = defaultdict(set)
            missing_direct_count: dict[str, int] = defaultdict(int)
            for m_tq in re.finditer(r'tq\[\s*["\']([^"\']+)["\']\s*\]', text):
                qn = m_tq.group(1)
                if qn not in raw_quads:
                    base = FRAME_SUFFIX_RE.sub("", qn)
                    dm = DIR_SUFFIX_RE.search(base)
                    fam = DIR_SUFFIX_RE.sub("", base)
                    missing_direct_count[fam] += 1
                    if dm:
                        missing_direct_by_fam[fam].add(dm.group(1))
            for fam, cnt in sorted(missing_direct_count.items()):
                dirs_aff = sorted(missing_direct_by_fam[fam], key=lambda d: COMPASS_8.index(d) if d in COMPASS_8 else 99)
                broken_refs.append(
                    {
                        "file": rel,
                        "state": fam,
                        "quad_source": fam,
                        "missing_quad_count": cnt,
                        "affected_directions": dirs_aff,
                    }
                )
            for action in sorted(action_dirs):
                dirs_sorted = sorted(action_dirs[action], key=lambda d: COMPASS_8.index(d))
                qsrc = sorted(action_quads[action])[0] if action_quads[action] else "body_peasant_idle"
                states_list.append(
                    {
                        "state": action,
                        "quad_source": qsrc,
                        "directional": True,
                        "directions_defined": dirs_sorted,
                        "directions_present_in_atlas": dirs_sorted,
                        "all_8_directions_present": len(dirs_sorted) == 8,
                        "missing_quads": 0,
                    }
                )
        else:
            dir_block_m = re.search(r"local\s+directionalAnimations\s*=\s*\{(.*?)\n\}", text, re.DOTALL)
            dirs_m = re.search(r"local\s+directions\s*=\s*\{([^}]+)\}", text)
            directions = re.findall(r'["\']([^"\']+)["\']', dirs_m.group(1)) if dirs_m else list(COMPASS_8)

            if dir_block_m:
                block = dir_block_m.group(1)
                for line in block.splitlines():
                    entry_m = re.match(r'\s*\[\s*["\']([^"\']+)["\']\s*\]\s*=\s*\{([^}]+)\}', line)
                    if not entry_m:
                        continue
                    state_key = entry_m.group(1)
                    body = entry_m.group(2)
                    end_m = re.search(r'\["end"\]\s*=\s*(\d+)', body)
                    start_m = re.search(r'\["start"\]\s*=\s*(\d+)', body)
                    override_m = re.search(r'\["indexQuadsName"\]\s*=\s*["\']([^"\']+)["\']', body)
                    end_i = int(end_m.group(1)) if end_m else 1
                    start_i = int(start_m.group(1)) if start_m else 1
                    qsrc = override_m.group(1) if override_m else state_key

                    present_dirs = []
                    missing_count = 0
                    missing_dirs = []
                    for d in directions:
                        qbase = f"{qsrc}_{d}"
                        missing_frames = [i for i in range(start_i, end_i + 1) if f"{qbase} ({i})" not in raw_quads]
                        if not missing_frames:
                            present_dirs.append(d)
                        else:
                            if len(missing_frames) < (end_i - start_i + 1):
                                present_dirs.append(d)
                            missing_count += len(missing_frames)
                            missing_dirs.append(d)
                    if missing_count > 0:
                        broken_refs.append(
                            {
                                "file": rel,
                                "state": state_key,
                                "quad_source": qsrc,
                                "expected_range": f"{start_i}..{end_i}",
                                "missing_quad_count": missing_count,
                                "affected_directions": missing_dirs,
                            }
                        )
                    states_list.append(
                        {
                            "state": state_key,
                            "quad_source": qsrc,
                            "start": start_i,
                            "end": end_i,
                            "directional": True,
                            "directions_defined": directions,
                            "directions_present_in_atlas": present_dirs,
                            "all_8_directions_present": len(present_dirs) == 8 and missing_count == 0,
                            "missing_quads": missing_count,
                        }
                    )

            for extra_m in re.finditer(
                r'animations\[\s*["\']([^"\']+)["\']\s*\]\s*=\s*(?:_G\.)?indexQuads\(\s*["\']([^"\']+)["\']\s*,\s*(\d+)(?:\s*,\s*(\d+))?',
                text,
            ):
                state_key = extra_m.group(1)
                qsrc = extra_m.group(2)
                end_i = int(extra_m.group(3))
                start_i = int(extra_m.group(4)) if extra_m.group(4) else 1
                missing_frames = [i for i in range(start_i, end_i + 1) if f"{qsrc} ({i})" not in raw_quads]
                if missing_frames:
                    broken_refs.append(
                        {
                            "file": rel,
                            "state": state_key,
                            "quad_source": qsrc,
                            "expected_range": f"{start_i}..{end_i}",
                            "missing_quad_count": len(missing_frames),
                            "affected_directions": ["non-directional"],
                        }
                    )
                states_list.append(
                    {
                        "state": state_key,
                        "quad_source": qsrc,
                        "start": start_i,
                        "end": end_i,
                        "directional": False,
                        "directions_defined": [],
                        "directions_present_in_atlas": [],
                        "all_8_directions_present": False,
                        "missing_quads": len(missing_frames),
                    }
                )

        results.append(
            {
                "unit": unit_name,
                "file": rel,
                "state_count": len(states_list),
                "states": states_list,
                "broken_quad_refs": broken_refs,
                "all_states_valid": len(broken_refs) == 0,
            }
        )

    return results



FORK_GENERATED_PREFIXES = (
    "assets/tiles/generated/",
    "assets/tiles/terrain_array/",
    "assets/tiles/terrain_v2_",
    "assets/tiles/sdf_atlas_",
    "assets/other/generated_missing_sprites_sheet.png",
    "assets/other/sk_logo_",
    "assets/ui/lords/",
    "assets/ui/banners/",
    "oc_assets/",
    "assets/replacements/",
)

CC_OPEN_PREFIXES = (
    "sounds/music/extended_soundtrack/",
    "assets/fonts/",
)


def classify_provenance(rel_path: str) -> str:
    """Classify an asset path by legal provenance for 1-by-1 replacement tracking."""
    norm = rel_path.replace("\\", "/")
    for prefix in FORK_GENERATED_PREFIXES:
        if norm.startswith(prefix):
            return "fork_generated"
    for prefix in CC_OPEN_PREFIXES:
        if norm.startswith(prefix):
            return "cc_open"
    if norm.startswith("saves/") and norm.endswith("_preview.png"):
        return "fork_generated"
    return "proprietary_firefly"


def resolve_replacement(rel_path: str, provenance: str) -> tuple[str, str | None]:
    """Check whether a proprietary asset already has a replacement in oc_assets/ or assets/replacements/."""
    if provenance != "proprietary_firefly":
        return "not_needed", None
    for base in ("assets/replacements", "oc_assets"):
        candidate = REPO_ROOT / base / rel_path
        if candidate.is_file():
            return "replaced", candidate.relative_to(REPO_ROOT).as_posix()
    return "pending", None


def scan_standalone_assets() -> list[dict[str, Any]]:
    """Catalog files under assets/, colortables/, and saves/*_preview.png with provenance."""
    assets_dir = REPO_ROOT / "assets"
    colortables_dir = REPO_ROOT / "colortables"
    saves_dir = REPO_ROOT / "saves"
    items = []

    def add_file(path: Path, root_base: Path, domain_prefix: str = "") -> None:
        rel = path.relative_to(REPO_ROOT).as_posix()
        ext = path.suffix.lower()
        if ext in IMAGE_EXTS:
            asset_type = "image"
            dims = read_image_dimensions(path)
        elif ext in FONT_EXTS:
            asset_type = "font"
            dims = None
        else:
            asset_type = "other"
            dims = None

        sub_rel = path.parent.relative_to(root_base).as_posix()
        sub_dir = f"{domain_prefix}/{sub_rel}".strip("/") if domain_prefix else sub_rel
        provenance = classify_provenance(rel)
        replacement_status, replacement_path = resolve_replacement(rel, provenance)
        items.append(
            {
                "path": rel,
                "subdir": sub_dir,
                "filename": path.name,
                "type": asset_type,
                "ext": ext,
                "width": dims[0] if dims else None,
                "height": dims[1] if dims else None,
                "size_bytes": path.stat().st_size,
                "status": "unused",
                "used_in": [],
                "provenance": provenance,
                "replacement_status": replacement_status,
                "replacement_path": replacement_path,
            }
        )

    if assets_dir.exists():
        for path in sorted(assets_dir.rglob("*")):
            if path.is_file():
                add_file(path, assets_dir)

    if colortables_dir.exists():
        for path in sorted(colortables_dir.rglob("*")):
            if path.is_file() and path.suffix.lower() in IMAGE_EXTS:
                add_file(path, colortables_dir, "colortables")

    if saves_dir.exists():
        for path in sorted(saves_dir.glob("*_preview.png")):
            if path.is_file():
                add_file(path, saves_dir, "saves")

    return items


def scan_audio() -> dict[str, Any]:
    """Inventory sounds/fx.lua, sounds/speech.lua, sounds/music.lua vs files on disk."""
    sounds_dir = REPO_ROOT / "sounds"

    fx_dir = sounds_dir / "fx"
    fx_disk = sorted(
        p.relative_to(REPO_ROOT).as_posix()
        for p in (fx_dir.rglob("*") if fx_dir.exists() else [])
        if p.is_file() and p.suffix.lower() in AUDIO_EXTS
    )
    music_dir = sounds_dir / "music"
    music_disk = sorted(
        p.relative_to(REPO_ROOT).as_posix()
        for p in (music_dir.rglob("*") if music_dir.exists() else [])
        if p.is_file() and p.suffix.lower() in AUDIO_EXTS
    )
    speech_dir = sounds_dir / "speech"
    speech_locales = sorted(d.name for d in speech_dir.iterdir() if d.is_dir()) if speech_dir.exists() else []
    speech_files_by_name: dict[str, list[str]] = defaultdict(list)
    total_speech_files_on_disk = 0
    for loc in speech_locales:
        for p in sorted((sounds_dir / "speech" / loc).glob("*")):
            if p.is_file() and p.suffix.lower() in AUDIO_EXTS:
                speech_files_by_name[p.name].append(loc)
                total_speech_files_on_disk += 1

    fx_lua_text = strip_lua_comments((sounds_dir / "fx.lua").read_text(encoding="utf-8", errors="ignore"))
    fx_entries: dict[str, dict[str, Any]] = {}
    for m in re.finditer(
        r'\[\s*["\']([^"\']+)["\']\s*\]\s*=\s*(love\.audio\.newSource\(\s*["\']([^"\']+)["\']|getSoundSource\(\s*["\']([^"\']+)["\'])',
        fx_lua_text,
    ):
        key = m.group(1)
        direct_path = m.group(3)
        speech_fn = m.group(4)
        if direct_path:
            file_path = direct_path
            exists = (REPO_ROOT / direct_path).exists()
            origin = "fx"
        else:
            file_path = f"sounds/speech/eng/{speech_fn}"
            exists = speech_fn in speech_files_by_name
            origin = "speech_via_fx"
        fx_entries[key] = {
            "key": key,
            "registry": "sounds/fx.lua",
            "origin": origin,
            "file": file_path,
            "exists_on_disk": exists,
            "category": categorize_audio(key, "fx"),
            "status": "registered_unused",
            "used_in": [],
        }

    speech_lua_text = strip_lua_comments((sounds_dir / "speech.lua").read_text(encoding="utf-8", errors="ignore"))
    speech_entries: dict[str, dict[str, Any]] = {}
    for m in re.finditer(
        r'\[\s*["\']([^"\']+)["\']\s*\]\s*=\s*getSoundSource\(\s*["\']([^"\']+)["\']',
        speech_lua_text,
    ):
        key = m.group(1)
        fn = m.group(2)
        speech_entries[key] = {
            "key": key,
            "registry": "sounds/speech.lua",
            "origin": "speech",
            "file": f"sounds/speech/eng/{fn}",
            "locales": speech_files_by_name.get(fn, []),
            "exists_on_disk": fn in speech_files_by_name,
            "category": "Scribe & Advisor Speech",
            "status": "registered_unused",
            "used_in": [],
        }

    music_lua_text = strip_lua_comments((sounds_dir / "music.lua").read_text(encoding="utf-8", errors="ignore"))
    music_entries: list[dict[str, Any]] = []
    for m in re.finditer(
        r'table\.insert\(\s*music\[\s*["\']([^"\']+)["\']\s*\]\s*,\s*love\.audio\.newSource\(\s*["\']([^"\']+)["\']',
        music_lua_text,
    ):
        mood = m.group(1)
        file_path = m.group(2)
        music_entries.append(
            {
                "mood": mood,
                "registry": "sounds/music.lua",
                "file": file_path,
                "exists_on_disk": (REPO_ROOT / file_path).exists(),
                "category": "Music",
                "status": "wired",
                "used_in": ["sounds/music_playlist.lua"],
            }
        )

    registered_fx_files = {e["file"] for e in fx_entries.values() if e["origin"] == "fx"}
    unregistered_fx = [p for p in fx_disk if p not in registered_fx_files]

    registered_music_files = {e["file"] for e in music_entries}
    unregistered_music = [p for p in music_disk if p not in registered_music_files]

    registered_speech_fns = {
        Path(e["file"]).name for e in list(speech_entries.values()) + list(fx_entries.values()) if "speech/" in e["file"]
    }
    unregistered_speech = sorted(fn for fn in speech_files_by_name if fn not in registered_speech_fns)

    return {
        "fx_disk_count": len(fx_disk),
        "music_disk_count": len(music_disk),
        "speech_unique_clips_on_disk": len(speech_files_by_name),
        "speech_total_files_on_disk": total_speech_files_on_disk,
        "speech_locales": speech_locales,
        "fx_entries": fx_entries,
        "speech_entries": speech_entries,
        "music_entries": music_entries,
        "unregistered_fx": unregistered_fx,
        "unregistered_music": unregistered_music,
        "unregistered_speech": unregistered_speech,
    }


def collect_lua_source_files() -> list[Path]:
    """Return all active Lua source files (excluding tests, busted, .git, quad definitions)."""
    lua_files = []
    skip_dirs = {".git", "busted", "spec", "saves", "colortables", "locale", "appstream"}
    for root, dirs, files in os.walk(REPO_ROOT):
        dirs[:] = sorted(d for d in dirs if d not in skip_dirs)
        for fn in sorted(files):
            if not fn.endswith(".lua"):
                continue
            p = Path(root) / fn
            rel = p.relative_to(REPO_ROOT).as_posix()
            if rel in ("objects/object_quads.lua", "objects/quad_offset.lua"):
                continue
            lua_files.append(p)
    return lua_files


def cross_reference_codebase(
    raw_quads: dict[str, dict[str, int]],
    families: dict[str, dict[str, Any]],
    standalone_assets: list[dict[str, Any]],
    audio_data: dict[str, Any],
    animations: list[dict[str, Any]],
) -> dict[str, Any]:
    """Scan all Lua source files to determine Wired vs Unused assets and Broken/Placeholder refs."""
    lua_files = collect_lua_source_files()

    base_to_family: dict[str, str] = {}
    for fname, fdata in families.items():
        for b in fdata["base_names"]:
            base_to_family[b] = fname

    asset_by_path: dict[str, dict[str, Any]] = {a["path"]: a for a in standalone_assets}

    family_used_in: dict[str, set[str]] = defaultdict(set)
    family_ref_bases: dict[str, set[str]] = defaultdict(set)
    asset_used_in: dict[str, set[str]] = defaultdict(set)
    fx_used_in: dict[str, set[str]] = defaultdict(set)
    speech_used_in: dict[str, set[str]] = defaultdict(set)

    broken_quad_refs: list[dict[str, Any]] = []
    broken_image_refs: list[dict[str, Any]] = []
    broken_audio_refs: list[dict[str, Any]] = []
    placeholder_fallbacks: list[dict[str, Any]] = []
    icon_usage_by_button: dict[str, list[dict[str, Any]]] = defaultdict(list)

    for anim in animations:
        anim_file = anim["file"]
        for st in anim["states"]:
            qsrc = st.get("quad_source", "")
            if st.get("directional"):
                for d in st.get("directions_present_in_atlas", []):
                    b = f"{qsrc}_{d}"
                    fam = base_to_family.get(b) or (qsrc if qsrc in families else None)
                    if fam:
                        family_used_in[fam].add(anim_file)
                        family_ref_bases[fam].add(b)
                if qsrc in families:
                    family_used_in[qsrc].add(anim_file)
            else:
                fam = base_to_family.get(qsrc) or (qsrc if qsrc in families else None)
                if fam:
                    family_used_in[fam].add(anim_file)
                    family_ref_bases[fam].add(qsrc)

    direct_quad_re = re.compile(r'(?:tileQuads|tile_quads|tq)\[\s*["\']([^"\']+)["\']\s*\]')
    dyn_quad_prefix_re = re.compile(r'(?:tileQuads|tile_quads|tq)\[\s*["\']([^"\']+)\s*\(["\']\s*\.\.')
    index_quads_re = re.compile(r'indexQuads\(\s*["\']([^"\']+)["\']\s*,\s*(\d+)(?:\s*,\s*(\d+|nil))?')
    # Literal indexBuildingQuads("name") — negative lookahead avoids matching dynamic string concatenation ("prefix (" .. var)
    index_bldg_re = re.compile(r'indexBuildingQuads\(\s*["\']([^"\']+)["\']\s*[,)]')
    dyn_index_bldg_re = re.compile(r'indexBuildingQuads\(\s*["\']([^"\']+)\s*\(["\']\s*\.\.')
    create_quad_icon_re = re.compile(
        r'createQuadIcon\(\s*["\']([^"\']+)["\'](?:\s*,\s*["\']([^"\']+)["\'])?'
    )
    new_image_re = re.compile(r'love\.graphics\.newImage\(\s*["\']([^"\']+)["\']')
    new_font_re = re.compile(r'love\.graphics\.new(?:Image)?Font\(\s*["\']([^"\']+)["\']')
    asset_str_re = re.compile(r'["\'](assets/[^"\']+\.(?:png|jpg|jpeg|ttf|otf))["\']')
    fx_bracket_re = re.compile(r'(?:_G\.)?fx\[\s*["\']([^"\']+)["\']\s*\]')
    fx_dot_re = re.compile(r'(?:_G\.)?fx\.([A-Za-z_][A-Za-z0-9_]*)')
    play_speech_re = re.compile(r'playSpeech\(\s*["\']([^"\']+)["\']\s*\)')

    terrain_dynamic_prefixes = (
        "abundant_grass",
        "scarce_grass",
        "yellow_grass",
        "orange_grass",
        "pitch_grass",
        "mountain_grass_a",
        "mountain_grass_b",
        "beach",
        "dirt",
        "sea_beach",
        "sea_deep",
        "sea_walkable",
        "hill_",
        "land_stones_1_white_rock",
        "rock_cliff",
    )

    sound_meta_files = {"sounds/fx.lua", "sounds/fx_volume.lua", "sounds/speech.lua", "sounds/music.lua"}

    for lua_path in lua_files:
        rel = lua_path.relative_to(REPO_ROOT).as_posix()
        raw_text = lua_path.read_text(encoding="utf-8", errors="ignore")
        text = strip_lua_comments(raw_text)

        is_sound_meta = rel in sound_meta_files

        for m in direct_quad_re.finditer(text):
            qname = m.group(1)
            base = FRAME_SUFFIX_RE.sub("", qname)
            fam = base_to_family.get(base)
            if fam:
                family_used_in[fam].add(rel)
                family_ref_bases[fam].add(base)
            elif qname not in raw_quads:
                broken_quad_refs.append({"file": rel, "ref": qname, "kind": "tileQuads"})

        for m in dyn_quad_prefix_re.finditer(text):
            prefix = m.group(1).strip()
            fam = base_to_family.get(prefix) or (prefix if prefix in families else None)
            if fam:
                family_used_in[fam].add(rel)
                family_ref_bases[fam].add(prefix)

        for m in index_quads_re.finditer(text):
            qbase = m.group(1)
            end_i = int(m.group(2))
            start_i = int(m.group(3)) if (m.group(3) and m.group(3).isdigit()) else 1
            fam = base_to_family.get(qbase) or (qbase if qbase in families else None)
            if fam:
                family_used_in[fam].add(rel)
                family_ref_bases[fam].add(qbase)
            missing = [i for i in range(start_i, end_i + 1) if f"{qbase} ({i})" not in raw_quads]
            if missing and not rel.startswith("objects/Animations/"):
                broken_quad_refs.append(
                    {"file": rel, "ref": f"{qbase} ({start_i}..{end_i})", "kind": "indexQuads", "missing": missing[:5]}
                )

        for m in index_bldg_re.finditer(text):
            qname = m.group(1)
            base = FRAME_SUFFIX_RE.sub("", qname)
            fam = base_to_family.get(base)
            if fam:
                family_used_in[fam].add(rel)
                family_ref_bases[fam].add(base)
            elif qname not in raw_quads:
                broken_quad_refs.append({"file": rel, "ref": qname, "kind": "indexBuildingQuads"})

        for m in dyn_index_bldg_re.finditer(text):
            prefix = m.group(1).strip()
            fam = base_to_family.get(prefix) or (prefix if prefix in families else None)
            if fam:
                family_used_in[fam].add(rel)
                family_ref_bases[fam].add(prefix)

        for m in create_quad_icon_re.finditer(text):
            qname = m.group(1)
            fb_path = m.group(2)
            base = FRAME_SUFFIX_RE.sub("", qname)
            fam = base_to_family.get(base)
            if fam:
                family_used_in[fam].add(rel)
                family_ref_bases[fam].add(base)
            if fb_path and fb_path in asset_by_path:
                asset_used_in[fb_path].add(rel)
            if fb_path:
                placeholder_fallbacks.append(
                    {
                        "file": rel,
                        "kind": "createQuadIcon_fallback",
                        "quad": qname,
                        "fallback_asset": fb_path,
                        "detail": f"Renders atlas quad '{qname}' onto a canvas with '{fb_path}' fallback instead of a dedicated UI icon.",
                    }
                )

        if rel == "terrain/terrain.lua":
            for fname in families:
                if any(fname.startswith(p) for p in terrain_dynamic_prefixes):
                    family_used_in[fname].add(rel)
                    family_ref_bases[fname].update(families[fname]["base_names"])

        if "assets/projectiles/arrows/arrows_%d (%d).png" in text:
            for a in standalone_assets:
                if a["path"].startswith("assets/projectiles/arrows/arrows_"):
                    asset_used_in[a["path"]].add(rel)

        for m in new_image_re.finditer(text):
            img_path = m.group(1)
            if img_path in asset_by_path:
                asset_used_in[img_path].add(rel)
            elif img_path.startswith("assets/"):
                broken_image_refs.append({"file": rel, "ref": img_path, "kind": "newImage"})

        for m in new_font_re.finditer(text):
            f_path = m.group(1)
            if f_path in asset_by_path:
                asset_used_in[f_path].add(rel)

        for m in asset_str_re.finditer(text):
            apath = m.group(1)
            if apath in asset_by_path:
                asset_used_in[apath].add(rel)

        if rel.startswith("states/ui/construction/"):
            for m in re.finditer(
                r'local\s+(\w+Button)\s*=\s*ActionBarButton:new\(\s*love\.graphics\.newImage\(\s*["\']([^"\']+)["\']',
                text,
            ):
                btn_var, icon_p = m.group(1), m.group(2)
                icon_usage_by_button[icon_p].append({"file": rel, "button": btn_var})

        if "CLOSED_SHADOW" in text and "Gate" in rel:
            placeholder_fallbacks.append(
                {
                    "file": rel,
                    "kind": "closed_gate_shadow_tint",
                    "detail": "Uses shadowValue darkening (CLOSED_SHADOW) instead of portcullis/wooden door overlay sprites.",
                }
            )

        if not is_sound_meta:
            for m in fx_bracket_re.finditer(text):
                k = m.group(1)
                if k in audio_data["fx_entries"]:
                    fx_used_in[k].add(rel)
                else:
                    broken_audio_refs.append({"file": rel, "ref": k, "kind": "fx"})

            for m in fx_dot_re.finditer(text):
                k = m.group(1)
                if k in audio_data["fx_entries"]:
                    fx_used_in[k].add(rel)

            for m in play_speech_re.finditer(text):
                k = m.group(1)
                if k in audio_data["speech_entries"]:
                    speech_used_in[k].add(rel)
                else:
                    broken_audio_refs.append({"file": rel, "ref": k, "kind": "speech"})

            if 'playSpeech(soldierType .. "_Ready")' in text:
                for k in audio_data["speech_entries"]:
                    if k.endswith("_Ready"):
                        speech_used_in[k].add(rel)
            if 'playSpeech("Food_" ..' in text:
                for k in ("Food_None", "Food_Half", "Food_Normal", "Food_Extra", "Food_Double"):
                    if k in audio_data["speech_entries"]:
                        speech_used_in[k].add(rel)
            if 'playSpeech("Taxes_Rate" ..' in text:
                for k in audio_data["speech_entries"]:
                    if k.startswith("Taxes_Rate"):
                        speech_used_in[k].add(rel)
            for m in re.finditer(r'playAdvisorSpeech\s*\(\s*["\']([^"\']+)["\']', text):
                k = m.group(1)
                if k in audio_data["speech_entries"]:
                    speech_used_in[k].add(rel)
            for m in re.finditer(r'playAdvisorSfx\s*\(\s*["\']([^"\']+)["\']', text):
                k = m.group(1)
                if k in audio_data["fx_entries"]:
                    fx_used_in[k].add(rel)
            for m in re.finditer(r'fullSpeech\s*=\s*["\']([^"\']+)["\']', text):
                k = m.group(1)
                if k in audio_data["speech_entries"]:
                    speech_used_in[k].add(rel)
            if "FOOD_WARNINGS" in text and "onFoodLow" in text:
                for k in audio_data["speech_entries"]:
                    if k.startswith("Food_Warning"):
                        speech_used_in[k].add(rel)
            if "RESOURCE_SPEECH_KEYS" in text and "onResourceNeeded" in text:
                for k in audio_data["speech_entries"]:
                    if k.startswith("Resource_Need_"):
                        speech_used_in[k].add(rel)
            if "onStorageFull" in text:
                for k in ("granary_full", "stockpile_full", "armory_full"):
                    if k in audio_data["speech_entries"] and f'"{k}"' in text:
                        speech_used_in[k].add(rel)

    for icon_p, uses in sorted(icon_usage_by_button.items()):
        if len(uses) > 1:
            btn_names = [u["button"] for u in uses]
            if "woodenStairsButton" in btn_names:
                placeholder_fallbacks.append(
                    {
                        "file": "states/ui/construction/level_3_castleWood.lua",
                        "kind": "reused_ui_icon",
                        "asset": icon_p,
                        "detail": f"WoodenStairs reuses '{icon_p}' (StoneStairs icon) because no wooden_stairs_ab.png exists.",
                    }
                )

    for fname, fdata in families.items():
        used_files = sorted(family_used_in.get(fname, set()))
        ref_bases = sorted(family_ref_bases.get(fname, set()))
        fdata["used_in"] = used_files
        fdata["referenced_base_names"] = ref_bases
        if not used_files:
            fdata["status"] = "unused"
        elif len(ref_bases) < len(fdata["base_names"]) and len(fdata["base_names"]) > 1:
            fdata["status"] = "partial"
        else:
            fdata["status"] = "wired"

    for a in standalone_assets:
        used_files = sorted(asset_used_in.get(a["path"], set()))
        a["used_in"] = used_files
        a["status"] = "wired" if used_files else "unused"

    for k, entry in audio_data["fx_entries"].items():
        used_files = sorted(fx_used_in.get(k, set()))
        entry["used_in"] = used_files
        entry["status"] = "wired" if used_files else "registered_unused"

    for k, entry in audio_data["speech_entries"].items():
        used_files = sorted(speech_used_in.get(k, set()))
        entry["used_in"] = used_files
        entry["status"] = "wired" if used_files else "registered_unused"

    return {
        "broken_quad_refs": broken_quad_refs,
        "broken_image_refs": broken_image_refs,
        "broken_audio_refs": broken_audio_refs,
        "placeholder_fallbacks": placeholder_fallbacks,
    }


def compute_summary(
    parse_stats: dict[str, int],
    families: dict[str, dict[str, Any]],
    animations: list[dict[str, Any]],
    standalone_assets: list[dict[str, Any]],
    audio_data: dict[str, Any],
    issues: dict[str, Any],
) -> dict[str, Any]:
    """Compute high-level deterministic summary metrics."""
    fam_list = list(families.values())
    wired_fams = sum(1 for f in fam_list if f["status"] == "wired")
    partial_fams = sum(1 for f in fam_list if f["status"] == "partial")
    unused_fams = sum(1 for f in fam_list if f["status"] == "unused")

    wired_quads = sum(f["quad_count"] for f in fam_list if f["status"] in ("wired", "partial"))
    unused_quads = sum(f["quad_count"] for f in fam_list if f["status"] == "unused")

    by_cat: dict[str, dict[str, int]] = {}
    for f in fam_list:
        c = f["category"]
        if c not in by_cat:
            by_cat[c] = {"families": 0, "quads": 0, "wired": 0, "partial": 0, "unused": 0}
        by_cat[c]["families"] += 1
        by_cat[c]["quads"] += f["quad_count"]
        by_cat[c][f["status"]] += 1

    images = [a for a in standalone_assets if a["type"] == "image"]
    fonts = [a for a in standalone_assets if a["type"] == "font"]
    ui_images = [a for a in images if a["path"].startswith("assets/ui/")]

    fx_vals = list(audio_data["fx_entries"].values())
    sp_vals = list(audio_data["speech_entries"].values())
    mu_vals = audio_data["music_entries"]

    return {
        "quads": {
            "total_quad_assignments": parse_stats["total_quad_assignments"],
            "total_quad_entries": parse_stats["unique_quad_entries"],
            "duplicate_quad_keys": parse_stats["duplicate_quad_keys"],
            "total_families": len(fam_list),
            "wired_families": wired_fams,
            "partial_families": partial_fams,
            "unused_families": unused_fams,
            "wired_or_partial_pct": round(100.0 * (wired_fams + partial_fams) / max(1, len(fam_list)), 1),
            "unused_pct": round(100.0 * unused_fams / max(1, len(fam_list)), 1),
            "wired_quads": wired_quads,
            "unused_quads": unused_quads,
            "by_category": dict(sorted(by_cat.items())),
        },
        "animations": {
            "total_unit_tables": len(animations),
            "valid_tables": sum(1 for a in animations if a["all_states_valid"]),
            "tables_with_broken_refs": sum(1 for a in animations if not a["all_states_valid"]),
        },
        "standalone_assets": {
            "total_files": len(standalone_assets),
            "total_images": len(images),
            "wired_images": sum(1 for a in images if a["status"] == "wired"),
            "unused_images": sum(1 for a in images if a["status"] == "unused"),
            "ui_images_total": len(ui_images),
            "ui_images_wired": sum(1 for a in ui_images if a["status"] == "wired"),
            "ui_images_unused": sum(1 for a in ui_images if a["status"] == "unused"),
            "fonts_total": len(fonts),
            "fonts_wired": sum(1 for a in fonts if a["status"] == "wired"),
        },
        "audio": {
            "fx_disk_files": audio_data["fx_disk_count"],
            "fx_registered_keys": len(fx_vals),
            "fx_wired_keys": sum(1 for e in fx_vals if e["status"] == "wired"),
            "fx_registered_unused_keys": sum(1 for e in fx_vals if e["status"] == "registered_unused"),
            "fx_unregistered_disk_files": len(audio_data["unregistered_fx"]),
            "speech_unique_clips_disk": audio_data["speech_unique_clips_on_disk"],
            "speech_total_localized_files_disk": audio_data["speech_total_files_on_disk"],
            "speech_locales": audio_data["speech_locales"],
            "speech_registered_keys": len(sp_vals),
            "speech_wired_keys": sum(1 for e in sp_vals if e["status"] == "wired"),
            "speech_registered_unused_keys": sum(1 for e in sp_vals if e["status"] == "registered_unused"),
            "speech_unregistered_clips_disk": len(audio_data["unregistered_speech"]),
            "music_disk_files": audio_data["music_disk_count"],
            "music_registered_tracks": len(mu_vals),
            "music_unregistered_disk_files": len(audio_data["unregistered_music"]),
        },
        "issues": {
            "broken_animation_tables": sum(1 for a in animations if not a["all_states_valid"]),
            "broken_quad_refs": len(issues["broken_quad_refs"]),
            "broken_image_refs": len(issues["broken_image_refs"]),
            "broken_audio_refs": len(issues["broken_audio_refs"]),
            "placeholder_fallbacks": len(issues["placeholder_fallbacks"]),
        },
    }


def fmt_dims(d: dict[str, int]) -> str:
    w = f"{d['min_w']}" if d["min_w"] == d["max_w"] else f"{d['min_w']}–{d['max_w']}"
    h = f"{d['min_h']}" if d["min_h"] == d["max_h"] else f"{d['min_h']}–{d['max_h']}"
    return f"{w}×{h}"


def fmt_frames(f: dict[str, Any]) -> str:
    if f["direction_count"] > 0:
        if f["frame_count_min"] == f["frame_count_max"]:
            return f"{f['frame_count_min']}/dir × {f['direction_count']}d ({f['quad_count']})"
        return f"{f['frame_count_min']}–{f['frame_count_max']}/dir × {f['direction_count']}d ({f['quad_count']})"
    return f"{f['quad_count']}"


def status_badge(status: str) -> str:
    return {
        "wired": "Wired",
        "partial": "Partial",
        "unused": "Unused",
        "registered_unused": "Registered (Unused)",
    }.get(status, status)


def generate_markdown(manifest: dict[str, Any]) -> str:
    """Generate concise, scannable docs/ASSET_LIBRARY.md directly from the manifest."""
    s = manifest["summary"]
    qs = s["quads"]
    sa = s["standalone_assets"]
    au = s["audio"]
    families = manifest["quad_families"]
    animations = manifest["animations"]
    standalone = manifest["standalone_assets"]
    audio = manifest["audio"]
    issues = manifest["issues"]

    lines: list[str] = []
    lines.append("# Stone Kingdoms — Asset Library & Art Gap Audit")
    lines.append("")
    lines.append(
        "> Generated deterministically by `python3 scripts/audit_assets.py`. "
        "Exhaustive machine-readable inventory with per-file `used_in` references lives in `docs/asset_manifest.json`."
    )
    lines.append("")

    # 1. Executive Summary
    lines.append("## 1. Executive Summary")
    lines.append("")
    lines.append("| Asset Domain | Total | Wired / Active | Partial | Unused / Unwired | Notes |")
    lines.append("|---|---:|---:|---:|---:|---|")
    lines.append(
        f"| **Atlas Quads (Unique)** | {qs['total_quad_entries']:,} | {qs['wired_quads']:,} | — | {qs['unused_quads']:,} | "
        f"{qs['total_quad_assignments']:,} assignments in `objects/object_quads.lua` ({qs['duplicate_quad_keys']} duplicate keys); "
        f"{round(100.0 * qs['wired_quads'] / max(1, qs['total_quad_entries']), 1)}% wired |"
    )
    lines.append(
        f"| **Sprite Families (Grouped)** | {qs['total_families']:,} | {qs['wired_families']:,} | {qs['partial_families']:,} | {qs['unused_families']:,} | "
        f"{qs['wired_or_partial_pct']}% wired/partial, {qs['unused_pct']}% unused |"
    )
    lines.append(
        f"| **Unit Animation Tables** | {s['animations']['total_unit_tables']} | {s['animations']['valid_tables']} valid | {s['animations']['tables_with_broken_refs']} w/ broken refs | 0 | "
        f"`objects/Animations/*.lua` |"
    )
    lines.append(
        f"| **UI Images (`assets/ui/`)** | {sa['ui_images_total']} | {sa['ui_images_wired']} | — | {sa['ui_images_unused']} | "
        f"{round(100.0 * sa['ui_images_wired'] / max(1, sa['ui_images_total']), 1)}% wired |"
    )
    lines.append(
        f"| **All Standalone Images** | {sa['total_images']} | {sa['wired_images']} | — | {sa['unused_images']} | "
        f"UI ({sa['ui_images_total']}) + arrows (144) + tiles (3) + other (8) + bitmap fonts (8) |"
    )
    lines.append(
        f"| **Fonts (`assets/fonts/*.ttf`)** | {sa['fonts_total']} | {sa['fonts_wired']} | — | {sa['fonts_total'] - sa['fonts_wired']} | "
        f"TrueType fonts |"
    )
    lines.append(
        f"| **SFX (`sounds/fx.lua`)** | {au['fx_registered_keys']} keys ({au['fx_disk_files']} disk) | {au['fx_wired_keys']} | — | {au['fx_registered_unused_keys']} reg + {au['fx_unregistered_disk_files']} disk | "
        f"{round(100.0 * au['fx_wired_keys'] / max(1, au['fx_registered_keys']), 1)}% wired in gameplay (`fx_volume.lua` excluded); includes 60 unit voice keys |"
    )
    lines.append(
        f"| **Speech (`sounds/speech.lua`)** | {au['speech_registered_keys']} keys ({au['speech_unique_clips_disk']} clips × {len(au['speech_locales'])} langs) | {au['speech_wired_keys']} | — | {au['speech_registered_unused_keys']} reg + {au['speech_unregistered_clips_disk']} disk | "
        f"{au['speech_total_localized_files_disk']} total `.ogg` files across `{', '.join(au['speech_locales'])}` |"
    )
    lines.append(
        f"| **Music (`sounds/music.lua`)** | {au['music_registered_tracks']} tracks ({au['music_disk_files']} disk) | {au['music_registered_tracks']} | — | {au['music_unregistered_disk_files']} disk | "
        f"Played via `sounds/music_playlist.lua` |"
    )
    lines.append("")

    lines.append("### Atlas Sprite Families by Category")
    lines.append("")
    lines.append("| Category | Families | Total Quads | Wired | Partial | Unused |")
    lines.append("|---|---:|---:|---:|---:|---:|")
    cat_order = [
        "Units & Characters",
        "Buildings & Economy",
        "Fortifications",
        "Siege & Military Props",
        "Environment & Terrain",
        "VFX & Projectiles",
        "Misc / Uncategorized",
    ]
    for cat in cat_order:
        c = qs["by_category"].get(cat, {"families": 0, "quads": 0, "wired": 0, "partial": 0, "unused": 0})
        lines.append(f"| **{cat}** | {c['families']} | {c['quads']:,} | {c['wired']} | {c['partial']} | {c['unused']} |")
    lines.append("")

    # 2. Unit Animation Tables
    lines.append("## 2. Unit Animation Definitions (`objects/Animations/*.lua`)")
    lines.append("")
    lines.append("| Unit Table | States | 8-Dir Coverage | Atlas Validation | Notes / Broken Quad Refs |")
    lines.append("|---|---:|---|---|---|")
    for anim in animations:
        dir_states = [st for st in anim["states"] if st.get("directional")]
        full_8 = sum(1 for st in dir_states if st.get("all_8_directions_present"))
        if anim["all_states_valid"]:
            valid_str = "Valid"
            note = "All referenced quads exist in `object_quads.lua`"
        else:
            valid_str = f"Broken ({len(anim['broken_quad_refs'])} states)"
            bad_names = ", ".join(f"`{b['state']}`" for b in anim["broken_quad_refs"][:4])
            if len(anim["broken_quad_refs"]) > 4:
                bad_names += f" (+{len(anim['broken_quad_refs']) - 4} more)"
            note = f"Missing quads in: {bad_names}"
        lines.append(
            f"| `{anim['unit']}` | {anim['state_count']} | {full_8}/{len(dir_states)} dir states complete | {valid_str} | {note} |"
        )
    lines.append("")

    # 3. Atlas Sprite Inventory by Category
    lines.append("## 3. Atlas Sprite Inventory by Category")
    lines.append("")

    lines.append("### 3.1 Units & Characters")
    lines.append("")
    unit_groups: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for f in families.values():
        if f["category"] != "Units & Characters":
            continue
        name = f["family"]
        if name.startswith("body_siege_engineer"):
            grp = "body_siege_engineer"
        elif name.startswith("body_ladder_bearer"):
            grp = "body_ladder_bearer"
        elif name.startswith("body_fighting_monk"):
            grp = "body_fighting_monk"
        elif name.startswith("body_iron_miner"):
            grp = "body_iron_miner"
        elif name.startswith("body_pitch_"):
            grp = "body_pitch_worker"
        elif name.startswith("body_"):
            parts = name.split("_")
            grp = f"body_{parts[1]}" if len(parts) > 1 else name
        elif name.startswith("spearman_"):
            grp = "spearman"
        elif name.startswith("pikemen_"):
            grp = "pikemen"
        else:
            grp = name
        unit_groups[grp].append(f)

    lines.append("| Unit / Character Group | Families | Quads | Status | Wired Families | Sample Unused Families |")
    lines.append("|---|---:|---:|---|---|---|")
    for grp in sorted(unit_groups):
        flist = unit_groups[grp]
        qtot = sum(x["quad_count"] for x in flist)
        w_list = [x["family"] for x in flist if x["status"] in ("wired", "partial")]
        u_list = [x["family"] for x in flist if x["status"] == "unused"]
        st = "Wired" if not u_list else ("Unused" if not w_list else "Partial")
        u_sample = (
            ", ".join(f"`{x}`" for x in u_list[:3]) + (f" (+{len(u_list)-3})" if len(u_list) > 3 else "")
            if u_list
            else "—"
        )
        lines.append(f"| `{grp}` | {len(flist)} | {qtot:,} | {st} | {len(w_list)}/{len(flist)} | {u_sample} |")
    lines.append("")

    lines.append("### 3.2 Fortifications (Walls, Gates, Towers, Stairs, Battlements, Castles)")
    lines.append("")
    lines.append("| Sprite Family | Frames / Dirs | Dimensions (px) | Offsets | Status |")
    lines.append("|---|---|---|---|---|")
    for f in sorted(
        (x for x in families.values() if x["category"] == "Fortifications"),
        key=lambda x: (x["status"] != "wired", x["family"]),
    ):
        off = "Yes" if f["has_quad_offsets"] else "No"
        lines.append(f"| `{f['family']}` | {fmt_frames(f)} | {fmt_dims(f['dimensions'])} | {off} | {status_badge(f['status'])} |")
    lines.append("")

    lines.append("### 3.3 Siege & Military Props")
    lines.append("")
    lines.append("| Sprite Family | Frames / Dirs | Dimensions (px) | Offsets | Status |")
    lines.append("|---|---|---|---|---|")
    for f in sorted(
        (x for x in families.values() if x["category"] == "Siege & Military Props"),
        key=lambda x: (x["status"] != "wired", x["family"]),
    ):
        off = "Yes" if f["has_quad_offsets"] else "No"
        lines.append(f"| `{f['family']}` | {fmt_frames(f)} | {fmt_dims(f['dimensions'])} | {off} | {status_badge(f['status'])} |")
    lines.append("")

    lines.append("### 3.4 Buildings & Economy")
    lines.append("")
    bldg_fams = [x for x in families.values() if x["category"] == "Buildings & Economy"]
    bldg_wired = [x for x in bldg_fams if x["status"] in ("wired", "partial")]
    bldg_unused = [x for x in bldg_fams if x["status"] == "unused"]
    lines.append(f"Total: **{len(bldg_fams)} families** ({len(bldg_wired)} wired/partial, {len(bldg_unused)} unused).")
    lines.append("")
    lines.append("#### Unused Buildings & Economy Families")
    lines.append("")
    lines.append("| Sprite Family | Frames / Dirs | Dimensions (px) | Offsets | Status |")
    lines.append("|---|---|---|---|---|")
    for f in sorted(bldg_unused, key=lambda x: x["family"]):
        off = "Yes" if f["has_quad_offsets"] else "No"
        lines.append(f"| `{f['family']}` | {fmt_frames(f)} | {fmt_dims(f['dimensions'])} | {off} | Unused |")
    lines.append("")
    lines.append(
        f"<details><summary>Wired / Partial Buildings & Economy Families ({len(bldg_wired)} families)</summary>\n\n"
        "| Sprite Family | Frames / Dirs | Dimensions (px) | Status |\n|---|---|---|---|"
    )
    for f in sorted(bldg_wired, key=lambda x: x["family"]):
        lines.append(f"| `{f['family']}` | {fmt_frames(f)} | {fmt_dims(f['dimensions'])} | {status_badge(f['status'])} |")
    lines.append("\n</details>")
    lines.append("")

    lines.append("### 3.5 Environment & Terrain (Terrain, Trees, Rocks, Water, Animals)")
    lines.append("")
    env_fams = [x for x in families.values() if x["category"] == "Environment & Terrain"]
    env_groups: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for f in env_fams:
        fl = f["family"].lower()
        if fl.startswith(("body_", "crow_fly", "baddies")):
            sub = "Animals & Wildlife"
        elif fl.startswith(("tree_", "shrub_")):
            sub = "Trees & Flora"
        elif fl.startswith(("tile_lake_", "tile_swamp_", "sea", "waterfall")):
            sub = "Water, Lakes & Swamps"
        elif fl.startswith(("rocks_", "rock_cliff", "land_stones_", "tile_land3_iron", "tile_land3_small_rocks")):
            sub = "Rocks, Cliffs & Ore"
        elif fl.startswith(("hill_", "mountain_", "tile_mountain", "slope_", "building_slopes")):
            sub = "Hills, Mountains & Slopes"
        else:
            sub = "Ground & Grass Tiles"
        env_groups[sub].append(f)

    lines.append("| Sub-Group | Families | Quads | Wired/Partial | Unused | Notable Unused Families |")
    lines.append("|---|---:|---:|---:|---:|---|")
    for sub in sorted(env_groups):
        flist = env_groups[sub]
        qtot = sum(x["quad_count"] for x in flist)
        wcnt = sum(1 for x in flist if x["status"] in ("wired", "partial"))
        ulist = [x["family"] for x in flist if x["status"] == "unused"]
        usample = (
            ", ".join(f"`{x}`" for x in ulist[:5]) + (f" (+{len(ulist)-5})" if len(ulist) > 5 else "")
            if ulist
            else "—"
        )
        lines.append(f"| **{sub}** | {len(flist)} | {qtot:,} | {wcnt} | {len(ulist)} | {usample} |")
    lines.append("")

    lines.append("### 3.6 VFX & Projectiles")
    lines.append("")
    vfx_fams = [x for x in families.values() if x["category"] == "VFX & Projectiles"]
    lines.append(
        f"Total: **{len(vfx_fams)} atlas families** (+ 144 standalone arrow PNGs in `assets/projectiles/arrows/`)."
    )
    lines.append("")
    lines.append("| Sprite Family | Frames / Dirs | Dimensions (px) | Status |")
    lines.append("|---|---|---|---|")
    for f in sorted(vfx_fams, key=lambda x: (x["status"] != "wired", x["family"])):
        lines.append(f"| `{f['family']}` | {fmt_frames(f)} | {fmt_dims(f['dimensions'])} | {status_badge(f['status'])} |")
    lines.append("")

    misc_fams = [x for x in families.values() if x["category"] == "Misc / Uncategorized"]
    lines.append("### 3.7 Misc / Uncategorized")
    lines.append("")
    lines.append(
        f"Total: **{len(misc_fams)} families** ({sum(1 for x in misc_fams if x['status'] != 'unused')} wired/partial, "
        f"{sum(1 for x in misc_fams if x['status'] == 'unused')} unused)."
    )
    lines.append("")
    if misc_fams:
        lines.append("| Sprite Family | Frames / Dirs | Dimensions (px) | Status |")
        lines.append("|---|---|---|---|")
        for f in sorted(misc_fams, key=lambda x: x["family"]):
            lines.append(f"| `{f['family']}` | {fmt_frames(f)} | {fmt_dims(f['dimensions'])} | {status_badge(f['status'])} |")
        lines.append("")

    # 4. Standalone Images & UI Assets
    lines.append("## 4. Standalone Images, UI & Fonts (`assets/**`)")
    lines.append("")
    subdir_stats: dict[str, dict[str, Any]] = defaultdict(lambda: {"total": 0, "wired": 0, "unused_names": []})
    for a in standalone:
        st = subdir_stats[a["subdir"]]
        st["total"] += 1
        if a["status"] == "wired":
            st["wired"] += 1
        else:
            st["unused_names"].append(a["filename"])

    lines.append("| Directory (`assets/...`) | Files | Wired | Unused | Notable Unused Files |")
    lines.append("|---|---:|---:|---:|---|")
    for sd in sorted(subdir_stats):
        st = subdir_stats[sd]
        ucnt = st["total"] - st["wired"]
        usample = (
            ", ".join(f"`{n}`" for n in st["unused_names"][:4]) + (f" (+{ucnt - 4})" if ucnt > 4 else "")
            if ucnt > 0
            else "—"
        )
        lines.append(f"| `{sd}` | {st['total']} | {st['wired']} | {ucnt} | {usample} |")
    lines.append("")

    # 5. Audio Inventory
    lines.append("## 5. Audio Inventory (`sounds/**`)")
    lines.append("")
    audio_cat_stats: dict[str, dict[str, int]] = defaultdict(lambda: {"registered": 0, "wired": 0, "unused": 0})
    for e in list(audio["fx_entries"].values()) + list(audio["speech_entries"].values()):
        c = audio_cat_stats[e["category"]]
        c["registered"] += 1
        if e["status"] == "wired":
            c["wired"] += 1
        else:
            c["unused"] += 1
    for e in audio["music_entries"]:
        c = audio_cat_stats["Music"]
        c["registered"] += 1
        c["wired"] += 1

    lines.append("| Audio Category | Registered Keys / Tracks | Wired in Gameplay | Registered but Unused |")
    lines.append("|---|---:|---:|---:|")
    for cat in sorted(audio_cat_stats):
        c = audio_cat_stats[cat]
        lines.append(f"| **{cat}** | {c['registered']} | {c['wired']} | {c['unused']} |")
    lines.append("")
    lines.append(
        f"- **Unregistered files on disk**: `{len(audio['unregistered_fx'])}` in `sounds/fx/`, "
        f"`{len(audio['unregistered_speech'])}` unique speech clips in `sounds/speech/<lang>/`, "
        f"`{len(audio['unregistered_music'])}` in `sounds/music/`."
    )
    lines.append("")

    # 6. High-Value Unused Assets ("Free Wins")
    lines.append('## 6. High-Value Unused Assets ("Free Wins" — Ready to Wire)')
    lines.append("")
    lines.append(
        "These assets **already exist in the atlas or on disk** (often with full 8-direction animations and `quad_offset.lua` entries) "
        "and require **zero new art** to wire into gameplay:"
    )
    lines.append("")

    def fam_stat(prefix: str) -> str:
        matched = [f for k, f in families.items() if k.startswith(prefix) and f["status"] == "unused"]
        qtot = sum(f["quad_count"] for f in matched)
        return f"{len(matched)} unused families, {qtot:,} quads"

    lines.append(
        f"1. **Knights & Stables (`body_knight_*`, `body_horse`, `anim_stables_*`)**: {fam_stat('body_knight')} + `body_horse` + `anim_stables_horse` (37 frames). `Stable` and `Knight` are currently gated as \"Coming soon\" only because Lua unit/animation files aren't written yet—the sprites and UI buttons (`stable_ab.png`, `barracks/knight_*.png`) are already present."
    )
    lines.append(
        "2. **Gate Portcullis & Wooden Doors (`body_gate`, `wood_door`, `doors_bits`, `*_gate_fancy`)**: `body_gate` (6 frames × 2 dirs, 23×71 px, offsets pre-defined in `quad_offset.lua`) and `wood_door` (`east`/`south`) are unused while `StoneGate.lua`, `StoneGateBig.lua`, `WoodenGate.lua`, and `WoodenGateBig.lua` rely on `CLOSED_SHADOW = 0.65` darkening."
    )
    lines.append(
        f"3. **Full Siege Arsenal (`body_catapult_*`, `body_trebuchet_*`, `body_ballista_*`, `body_mangonel_*`, `body_ram_*`, `body_tower_*`, `body_shield_*`, `body_brazier`, `body_tent`)**: Catapult ({fam_stat('body_catapult')}), Trebuchet ({fam_stat('body_trebuchet')}), Ballista ({fam_stat('body_ballista')}), Mangonel ({fam_stat('body_mangonel')}), Battering Ram ({fam_stat('body_ram')}), Siege Tower ({fam_stat('body_tower')}), Portable Shield ({fam_stat('body_shield')}), plus `body_missile_*` ({fam_stat('body_missile')})."
    )
    lines.append(
        f"4. **Castle Traps, Boiling Oil & Drawbridges**: `anim_boiled_oil_*` ({fam_stat('anim_boiled_oil')}), `oil_drop_type_1/2` (32 quads), `anim_killing_pits` (32 frames), `drawbridge` (32 frames) + `drawbridge_chain` + `drawbridge_moats`, `wolf_cage` (22 frames)."
    )
    lines.append(
        "5. **Destruction, Rubble & Smoke VFX**: `smoke_30_loop` (16), `smoke_30_puff` (16), `rock_chips` (16), `wood_chips` (16), `stone_rubble_*` (41 quads), `ruins_1x1/2x2/3x3` (37 quads), `tile_destroyed_stone` (32), `tile_land3_destroyed_wall` (9), `diagonal_walls_damaged` (28), and 5 destroyed tower sprites (`large_wooden_tower_destroyed`, `medium_wooden_tower_destroyed`, `stone_lookout_tower_destroyed`, `wood_tower_destroyed`, `wood_and_stone_lookout_destroyed`)."
    )
    lines.append(
        "6. **Fear Factor & Good/Bad Buildings**: `anim_dungeon`, `anim_rack`, `anim_stake`, `anim_stocks`, `anim_ducking_stool`, `chopping_block_anim`, `dungeon_closed`/`dungeon_open`, `graveyard`, `head_on_stick`, `stretching_rack`, `statue_nordic`, `statues`, `shrines`, `well`."
    )
    lines.append(
        f"7. **Tanner Production Chain**: `body_tanner_*` ({fam_stat('body_tanner')}), `tanner_workshop` (18), `anim_tanner_1/2/3` (76 frames)—ready for leather armor production."
    )
    lines.append(
        f"8. **Wildlife & Ambient Civilians**: `body_wolf_*` ({fam_stat('body_wolf')}), `body_dog_*` ({fam_stat('body_dog')}), `body_seagull_*` ({fam_stat('body_seagull')}), `crow_fly_*` ({fam_stat('crow_fly')}), plus ambient townsfolk (`body_boy`, `body_girl`, `body_lady`, `body_man`, `body_mother`, `body_trader`)."
    )
    lines.append(
        f"9. **Massive Unused Audio Library**: {au['fx_registered_unused_keys']} registered SFX keys (out of {au['fx_registered_keys']}) and {au['speech_registered_unused_keys']} registered scribe/advisor speech clips (out of {au['speech_registered_keys']}, localized in all 7 languages) are ready to trigger with zero new recording."
    )
    lines.append("")

    # 7. Broken / Placeholder References Found in Code
    lines.append("## 7. Broken References & Placeholder Workarounds Detected")
    lines.append("")
    lines.append(
        f"- **Animation tables with missing atlas quads**: `{s['animations']['tables_with_broken_refs']}` of `{s['animations']['total_unit_tables']}` tables (`objects/Animations/*.lua`):"
    )
    for anim in animations:
        if not anim["all_states_valid"]:
            b_summary = "; ".join(
                f"`{b['state']}` → `{b['quad_source']}` ({b['missing_quad_count']} missing)"
                for b in anim["broken_quad_refs"]
            )
            lines.append(f"  - **`{anim['unit']}`** (`{anim['file']}`): {b_summary}")
    lines.append(f"- **Placeholder / Fallback Workarounds ({len(issues['placeholder_fallbacks'])})**:")
    for fb in issues["placeholder_fallbacks"]:
        lines.append(f"  - `{fb['file']}` (`{fb['kind']}`): {fb['detail']}")
    if issues["broken_quad_refs"]:
        lines.append(f"- **Other Broken Quad References ({len(issues['broken_quad_refs'])})**:")
        for bq in issues["broken_quad_refs"]:
            lines.append(f"  - `{bq['file']}`: `{bq['ref']}` ({bq['kind']})")
    if issues["broken_image_refs"]:
        lines.append(f"- **Broken Image References ({len(issues['broken_image_refs'])})**:")
        for bi in issues["broken_image_refs"]:
            lines.append(f"  - `{bi['file']}`: `{bi['ref']}`")
    if issues["broken_audio_refs"]:
        lines.append(f"- **Broken Audio References ({len(issues['broken_audio_refs'])})**:")
        for ba in issues["broken_audio_refs"]:
            lines.append(f"  - `{ba['file']}`: `{ba['ref']}` ({ba['kind']})")
    lines.append("")

    # 8. Art & Audio Gap Audit ("What We Lack")
    lines.append('## 8. Art & Audio Gap Audit ("What We Lack" vs. Complete Stronghold 1)')
    lines.append("")
    lines.append("### P0 — Current Gameplay Gaps (Immediate Visual & UX Polish)")
    lines.append("")
    lines.append(
        "- [ ] **Fix broken unit animation quad mappings**: 11 of 12 `objects/Animations/*.lua` tables reference non-existent atlas quad names or out-of-range frame indices (e.g., `Pikeman.lua` references `pikemen_attack_1`/`pikemen_die` while the atlas has `pikemen_attack_high/medium/low` and `pikemen_die_arrow/spear/sword`; `Spearman.lua` has the same mismatch; `Engineer.lua` references `body_archer_walk_pitch` and frame 16 of 8-frame `body_siege_engineer_idle_1`; `Peasant.lua` references frames 6–14 of 5-frame `body_peasant_idle_3_*`)."
    )
    has_ws_fb = any(fb.get("kind") == "reused_ui_icon" for fb in issues["placeholder_fallbacks"])
    has_gg_fb = any(fb.get("kind") == "createQuadIcon_fallback" for fb in issues["placeholder_fallbacks"])
    if not has_ws_fb and not has_gg_fb:
        lines.append("- [x] **Dedicated UI Action Bar Icons for Placeholder/Fallback Buttons**: `wooden_stairs_ab.png`, `gallows_ab.png`, and `gibbet_ab.png` are generated and wired.")
    else:
        lines.append("- [ ] **Dedicated UI Action Bar Icons for Placeholder/Fallback Buttons**:")
        if has_ws_fb:
            lines.append(
                "  - `WoodenStairs`: currently reuses `assets/ui/fortifications/stone/stone_stairs_ab.png` (needs `assets/ui/fortifications/wooden/wooden_stairs_ab.png`)."
            )
        if has_gg_fb:
            lines.append(
                "  - `Gallows` & `Gibbet`: currently render atlas quads via `createQuadIcon` with `assets/ui/maypole_ab.png` fallback (need dedicated `gallows_ab.png` and `gibbet_ab.png`)."
            )
    lines.append(
        "- [ ] **Closed-Gate Visual States**: Wire existing `body_gate_west`/`body_gate_north` (stone portcullis) and `wood_door_east`/`wood_door_south` (wooden gate doors) to replace `CLOSED_SHADOW = 0.65` tinting; **big gatehouses** (`large_stone_gate`, `large_wooden_gate`) may need custom wide portcullis/door overlays if single-door quads don't span the wider archway."
    )
    lines.append(
        "- [ ] **Building Damage, Burning & Rubble States**: Wire existing `stone_rubble_*`, `ruins_*`, `smoke_30_*`, and `*_destroyed` tower sprites; **missing art**: general multi-tile building fire/flame loops (only `anim_inn_fire` and `anim_boiled_oil_fire` exist) and damaged economic building overlays."
    )
    lines.append(
        "- [ ] **Knights & Stables Wiring**: Atlas sprites (`body_knight_*`, `body_horse`, `anim_stables_horse`) and UI assets (`stable_ab.png`, `barracks/knight_*.png`) already exist—only `objects/Animations/Knight.lua`, `objects/Units/Knight.lua`, and Knight voice lines are missing."
    )
    lines.append(
        "- [ ] **Fix broken audio & environment quad references**: `Blacksmith.lua` calls missing `_G.fx[\"bs_pour4\"]` (only `bs_pour3` exists); `BirchTree.lua`, `DairyFarmer.lua`, and `Pitcher.lua` reference out-of-range/missing quad indices."
    )
    lines.append("")
    lines.append("### P1 — Next Milestone (Siege, AI Lords & Deeper Military)")
    lines.append("")
    lines.append(
        "- [ ] **Siege Equipment Wiring & Missing UI Icons**: Atlas sprites exist for Catapult, Trebuchet, Ballista, Mangonel, Battering Ram, Siege Tower, Portable Shield, and Brazier, **but dedicated siege-construction action-bar icons** (`assets/ui/` has no siege camp / catapult / trebuchet / ram / siege tower buttons) are missing."
    )
    lines.append(
        "- [ ] **Boiling Oil, Moat & Pitch Ditch**: `anim_boiled_oil_*`, `oil_drop_type_*`, `pitch_tank`, and `drawbridge*` exist in the atlas, **but missing art**: dug moat water-trench tiles, ignitable pitch-ditch ground strips, and burning pitch flame loops."
    )
    lines.append(
        "- [ ] **AI Lord Portraits, Banners & Diplomacy UI**: Zero AI Lord portraits (Rat, Snake, Pig, Wolf equivalents), taunt/diplomacy message frames, or faction coat-of-arms crests exist in `assets/ui/`."
    )
    lines.append(
        "- [ ] **Enemy Faction Color Palettes / Team-Color Shaders**: Military sprites share a single packed atlas color; `colortables/` exists at repo root, but full team-color palette remapping for enemy units, banners (`flag_type_1..4`), and keeps needs art-pipeline/shader integration."
    )
    lines.append(
        "- [ ] **Non-Arrow Projectiles**: `assets/projectiles/arrows/` covers 144 arrow frames and `body_missile_*` has 55 unused atlas families—audit and wire crossbow bolts, flaming arrows, catapult boulders, diseased cows, and ballista bolts into `ArrowController`."
    )
    lines.append("")
    lines.append("### P2 — Polish & Immersion")
    lines.append("")
    lines.append(
        "- [ ] **Missing Unit Voice Sets**: `sounds/fx.lua` registers Move/Selected/Inaccessible voice lines for 6 units (`Archer`, `Crossbowman`, `Maceman`, `Pikeman`, `Spearman`, `Swordsman`), but **no voice sets exist** for `Knight`, `Engineer`, `Ladderman`, `Digger`/Tunneler, `Monk`, or `Lord`."
    )
    lines.append(
        "- [ ] **Victory / Defeat & Campaign Screens**: No dedicated victory/defeat banners, heraldic summary screens, or campaign map artwork exist in `assets/ui/` or `assets/other/`."
    )
    lines.append(
        "- [ ] **Weather & Biome Ambience**: No rain/snow particle overlays or day/night lighting LUTs; wire the unused ambient SFX loops already in `sounds/fx/`."
    )
    lines.append(
        "- [ ] **Extra Decorations & Fear/Good UI Icons**: Atlas includes `anim_dungeon`, `anim_rack`, `anim_stake`, `anim_stocks`, `anim_ducking_stool`, `chopping_block_anim`, `graveyard`, `statues`, `shrines`, and `well`, all of which need dedicated `assets/ui/*_ab.png` construction icons."
    )
    lines.append("")

    return "\n".join(lines)


def main() -> int:
    raw_quads, families, parse_stats = parse_object_quads()
    animations = parse_animations(raw_quads)
    standalone_assets = scan_standalone_assets()
    audio_data = scan_audio()
    issues = cross_reference_codebase(raw_quads, families, standalone_assets, audio_data, animations)
    for fam_name, fam in families.items():
        fam_prov = "proprietary_firefly"
        rep_status, rep_path = resolve_replacement(f"atlas/{fam_name}", fam_prov)
        fam["provenance"] = fam_prov
        fam["replacement_status"] = rep_status
        fam["replacement_path"] = rep_path

    for entry in audio_data["fx_entries"].values():
        rel = entry.get("file") or ""
        prov = classify_provenance(rel)
        rep_status, rep_path = resolve_replacement(rel, prov)
        entry["provenance"] = prov
        entry["replacement_status"] = rep_status
        entry["replacement_path"] = rep_path

    for entry in audio_data["speech_entries"].values():
        rel = entry.get("file") or ""
        prov = classify_provenance(rel)
        rep_status, rep_path = resolve_replacement(rel, prov)
        entry["provenance"] = prov
        entry["replacement_status"] = rep_status
        entry["replacement_path"] = rep_path

    for entry in audio_data["music_entries"]:
        rel = entry.get("file") or ""
        prov = classify_provenance(rel)
        rep_status, rep_path = resolve_replacement(rel, prov)
        entry["provenance"] = prov
        entry["replacement_status"] = rep_status
        entry["replacement_path"] = rep_path

    summary = compute_summary(parse_stats, families, animations, standalone_assets, audio_data, issues)
    summary["replacement_progress"] = {
        "atlas_families_wired_proprietary": sum(
            1 for f in families.values()
            if f["provenance"] == "proprietary_firefly" and f["status"] in ("wired", "partial")
        ),
        "atlas_families_replaced": sum(
            1 for f in families.values() if f["replacement_status"] == "replaced"
        ),
        "standalone_proprietary_total": sum(
            1 for a in standalone_assets if a["provenance"] == "proprietary_firefly"
        ),
        "standalone_proprietary_wired": sum(
            1 for a in standalone_assets
            if a["provenance"] == "proprietary_firefly" and a["status"] == "wired"
        ),
        "standalone_replaced": sum(
            1 for a in standalone_assets if a["replacement_status"] == "replaced"
        ),
        "standalone_fork_generated": sum(
            1 for a in standalone_assets if a["provenance"] == "fork_generated"
        ),
        "colortables_total": sum(
            1 for a in standalone_assets if a["path"].startswith("colortables/")
        ),
        "audio_fx_proprietary_wired": sum(
            1 for e in audio_data["fx_entries"].values()
            if e["provenance"] == "proprietary_firefly" and e["status"] == "wired"
        ),
        "audio_speech_proprietary_wired": sum(
            1 for e in audio_data["speech_entries"].values()
            if e["provenance"] == "proprietary_firefly" and e["status"] == "wired"
        ),
        "audio_music_proprietary": sum(
            1 for e in audio_data["music_entries"] if e["provenance"] == "proprietary_firefly"
        ),
        "audio_music_cc_open": sum(
            1 for e in audio_data["music_entries"] if e["provenance"] == "cc_open"
        ),
    }

    manifest = {
        "schema_version": 2,
        "repository": "stone-kingdoms-continued",
        "summary": summary,
        "quad_families": families,
        "animations": animations,
        "standalone_assets": standalone_assets,
        "audio": {
            "fx_entries": audio_data["fx_entries"],
            "speech_entries": audio_data["speech_entries"],
            "music_entries": audio_data["music_entries"],
            "unregistered_fx": audio_data["unregistered_fx"],
            "unregistered_speech": audio_data["unregistered_speech"],
            "unregistered_music": audio_data["unregistered_music"],
        },
        "issues": issues,
    }

    docs_dir = REPO_ROOT / "docs"
    docs_dir.mkdir(parents=True, exist_ok=True)

    manifest_path = docs_dir / "asset_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, sort_keys=False) + "\n", encoding="utf-8")

    md_path = docs_dir / "ASSET_LIBRARY.md"
    md_path.write_text(generate_markdown(manifest), encoding="utf-8")

    qs = summary["quads"]
    sa = summary["standalone_assets"]
    au = summary["audio"]
    print("Asset Audit Complete:")
    print(
        f"  Atlas Quads: {qs['total_quad_entries']:,} unique ({qs['total_quad_assignments']:,} raw, {qs['duplicate_quad_keys']} dupes) "
        f"-> {qs['total_families']:,} families ({qs['wired_families']} wired, {qs['partial_families']} partial, {qs['unused_families']} unused)"
    )
    print(
        f"  Animations:  {summary['animations']['total_unit_tables']} tables "
        f"({summary['animations']['valid_tables']} valid, {summary['animations']['tables_with_broken_refs']} with broken quad refs)"
    )
    print(
        f"  Images:      {sa['total_images']} total ({sa['wired_images']} wired, {sa['unused_images']} unused) | "
        f"UI: {sa['ui_images_total']} ({sa['ui_images_wired']} wired, {sa['ui_images_unused']} unused)"
    )
    print(
        f"  Audio:       FX {au['fx_wired_keys']}/{au['fx_registered_keys']} wired ({au['fx_unregistered_disk_files']} unreg disk) | "
        f"Speech {au['speech_wired_keys']}/{au['speech_registered_keys']} wired ({au['speech_unregistered_clips_disk']} unreg clips) | "
        f"Music {au['music_registered_tracks']} tracks"
    )
    print(
        f"  Issues:      {summary['issues']['broken_animation_tables']} broken anim tables, "
        f"{summary['issues']['broken_quad_refs']} broken quad refs, "
        f"{summary['issues']['broken_image_refs']} broken image refs, "
        f"{summary['issues']['broken_audio_refs']} broken audio refs, "
        f"{summary['issues']['placeholder_fallbacks']} placeholder fallbacks"
    )
    print(f"  Wrote:       {manifest_path.relative_to(REPO_ROOT)} and {md_path.relative_to(REPO_ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
