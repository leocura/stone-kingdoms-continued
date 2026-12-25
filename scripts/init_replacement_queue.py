#!/usr/bin/env python3
"""
scripts/init_replacement_queue.py
=================================
Compiles `docs/asset_manifest.json` (schema v2) into a deterministic, resumable
micro-batch execution ledger at `assets/replacements/queue_state.json`.

Design goals:
- Anti-drift: Every target path, dimension, frame count, and batch assignment is
  derived programmatically from `docs/asset_manifest.json` (never hand-typed).
- Anti-early-exit: Partitions the net proprietary scope into discrete micro-batches
  (B00-B35) with per-item status (`pending`, `verified`, `quarantined`).
- Idempotent & resumable: `--merge` preserves existing `verified` / `quarantined`
  states and attempt counters when `docs/asset_manifest.json` is refreshed.

Usage:
  python3 scripts/init_replacement_queue.py
  python3 scripts/init_replacement_queue.py --merge
  python3 scripts/init_replacement_queue.py --status
  python3 scripts/init_replacement_queue.py --next-batch
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_MANIFEST = REPO_ROOT / "docs" / "asset_manifest.json"
DEFAULT_QUEUE = REPO_ROOT / "assets" / "replacements" / "queue_state.json"

# Legacy terrain families superseded by DualGridRenderer + terrain_array/
LEGACY_TERRAIN_PATTERNS = (
    re.compile(r"^tile_(?:land|grass|dirt|sand|mud|snow|water|river|sea|hill|slope|cliff|marsh|swamp|beach|ford|road|scrub|stones|elevation)", re.I),
    re.compile(r"^(?:ground|grass|hill|slope|water|river|ocean|cliff|terrain)_", re.I),
    re.compile(r"^tile_land\d+_(?!stair|destroyed)", re.I),
)

# Exact family-to-batch mapping rules for deterministic Phase 2-5 routing
B11_CORE_SLICE = {
    "small_wooden_castle", "medium_wooden_castle", "small_stone_castle",
    "medium_stone_castle", "large_stone_castle", "campfire", "stockpile",
    "granary", "woodcutter_hut", "housing", "house_big", "market",
}
B12_FOOD_CIVIC = {
    "farm", "wheat_stockpile", "flour_stockpile", "windmill_whole",
    "bakery_workshop", "hunter_hut", "inn", "inn_inside", "beer_workshop",
    "hops_stockpile", "kegs_stockpile", "apothecary", "apothecary_inside",
    "church_small", "church_medium", "church_large", "well",
}
B14_INDUSTRY_MILITARY = {
    "stone_quarry", "iron_mine", "pitch", "stone_oax_base", "barracks",
    "armory", "stable", "blacksmith_workshop", "armourer_workshop",
    "fletcher_workshop", "poleturner_workshop", "tanner_workshop",
}
B15_WALLS_GATES = (
    "wood_wall", "stone_wall", "diagonal_walls", "gate", "door", "drawbridge",
)
B16_TOWERS_RUBBLE = (
    "tower", "stair", "ruins_", "rubble", "destroyed_stone", "destroyed_wall",
)
B17_WORKSHOPS_1 = (
    "anim_baker", "anim_brewer", "anim_quarry", "anim_iron_miner",
    "anim_windmill", "blacksmith_workshop_anim",
)
B18_WORKSHOPS_2 = (
    "dairy_farm_anim", "anim_tanner", "anim_poleturner", "fletcher_",
    "anim_woodcutter",
)
B19_DECOR = (
    "maypole", "gallows", "gibbet", "dungeon", "anim_rack", "anim_stake",
    "anim_stocks", "ducking_stool", "chopping_block", "graveyard",
    "statue", "shrine", "gardens", "ponds", "flag_type", "anim_flag",
)
B20_FLORA = ("tree", "oak", "pine", "birch", "chestnut", "apple", "shrub", "bush", "flora")
B21_ROCKS = ("rock", "boulder", "iron_ore", "stone_outcrop", "ore")
B22_WILDLIFE = (
    "deer", "rabbit", "wolf", "bear", "chicken", "cow", "dog", "ox",
    "crow", "seagull", "bird", "animal",
)
B25_LIGHT_MIL = ("archer", "crossbow", "spearman", "maceman")
B26_HEAVY_MIL = ("pikeman", "swordsman", "knight", "lord")
B27_SPECIALISTS = ("engineer", "ladderman", "tunneler", "digger", "monk")
B28_SIEGE_1 = ("catapult", "trebuchet", "ballista", "mangonel")
B29_SIEGE_2 = (
    "battering_ram", "ram", "siege_tower", "portable_shield", "boiled_oil",
    "killing_pit", "brazier", "tent", "pitch_tank", "siege_building",
)
B30_PROJECTILES = ("missile", "arrow", "bolt", "stone_small", "stone_medium", "stone_big", "flying_cow")

BATCH_METADATA: dict[str, dict[str, Any]] = {
    "B00": {"phase": 0, "name": "Fix scan_audio() in scripts/audit_assets.py", "anchor": None},
    "B01": {"phase": 0, "name": "Queue compiler & anti-slop batch validator", "anchor": None},
    "B02": {"phase": 0, "name": "Runtime asset_resolver.lua & pack_atlas.py", "anchor": None},
    "B03": {"phase": 0, "name": "Zero-art wins & 5 Golden Style Anchors", "anchor": "assets/replacements/STYLE_ANCHORS/"},
    "B04": {"phase": 1, "name": "UI: Menu backgrounds, cursors, loading & pause", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_ui_icon.png"},
    "B05": {"phase": 1, "name": "UI: Window frames, HUD chrome & 9-slice buttons", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_ui_icon.png"},
    "B06": {"phase": 1, "name": "UI: Action-bar category & economy buttons", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_ui_icon.png"},
    "B07": {"phase": 1, "name": "UI: Fortification, defense, decor & siege buttons", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_ui_icon.png"},
    "B08": {"phase": 1, "name": "UI: Goods, Armoury, Barracks, Workshops & House sketches", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_ui_icon.png"},
    "B09": {"phase": 1, "name": "UI: Keep tax/mood widgets, Scribe & Healthbars", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_ui_icon.png"},
    "B10": {"phase": 1, "name": "UI: Unit command shields & formation icons", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_ui_icon.png"},
    "B11": {"phase": 2, "name": "Buildings: Core playable starter loop", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_building.png"},
    "B12": {"phase": 2, "name": "Buildings: Food & civic structures", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_building.png"},
    "B13": {"phase": 2, "name": "Buildings: Farmland & resource/goods stockpiles", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_building.png"},
    "B14": {"phase": 2, "name": "Buildings: Industry & military workshops", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_building.png"},
    "B15": {"phase": 2, "name": "Fortifications: Walls, gates, doors & drawbridges", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_fortification.png"},
    "B16": {"phase": 2, "name": "Fortifications: Towers, stairs & rubble/destruction", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_fortification.png"},
    "B17": {"phase": 2, "name": "Buildings: Workshop work animation loops (Part 1)", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_building.png"},
    "B18": {"phase": 2, "name": "Buildings: Workshop work animation loops (Part 2)", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_building.png"},
    "B19": {"phase": 2, "name": "Buildings: Fear/Good decor, gardens, statues & banners", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_building.png"},
    "B20": {"phase": 3, "name": "Environment: Trees, orchards & shrubs", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_environment.png"},
    "B21": {"phase": 3, "name": "Environment: Rocks, boulders & iron ore deposits", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_environment.png"},
    "B22": {"phase": 3, "name": "Environment: Wildlife (Blender 8-dir pre-render)", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_unit.blend"},
    "B23": {"phase": 4, "name": "Units: Blender 8-dir rig & render_isometric_sprites.py", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_unit.blend"},
    "B24": {"phase": 4, "name": "Units: Civilians, gatherers & workshop workers", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_unit.blend"},
    "B25": {"phase": 4, "name": "Units: Light & ranged military", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_unit.blend"},
    "B26": {"phase": 4, "name": "Units: Heavy infantry, knights & Lord", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_unit.blend"},
    "B27": {"phase": 4, "name": "Units: Specialists & siege crew", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_unit.blend"},
    "B28": {"phase": 4, "name": "Siege: Catapult, Trebuchet, Ballista & Mangonel", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_unit.blend"},
    "B29": {"phase": 4, "name": "Siege: Ram, Siege Tower, Shield & military props", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_unit.blend"},
    "B30": {"phase": 5, "name": "VFX: Procedural 16x9 arrows, bolts & boulders", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_unit.blend"},
    "B31": {"phase": 5, "name": "VFX: Smoke, fire, boiling oil, chips & map markers", "anchor": "assets/replacements/STYLE_ANCHORS/anchor_building.png"},
    "B32": {"phase": 6, "name": "Audio SFX (Part 1): UI, combat, siege & destruction", "anchor": None},
    "B33": {"phase": 6, "name": "Audio SFX (Part 2): Economy, workshops, ambient & animals", "anchor": None},
    "B34": {"phase": 6, "name": "Audio Speech: Primary locales (eng, por)", "anchor": None},
    "B35": {"phase": 6, "name": "Audio Speech: Remaining locales (deu, fra, ita, pol, rus)", "anchor": None},
}


def is_legacy_terrain_family(fam_name: str, category: str) -> bool:
    """Return True if a terrain atlas family is superseded by DualGridRenderer."""
    cat_l = category.lower()
    if "environment" not in cat_l and "terrain" not in cat_l:
        return False
    low = fam_name.lower()
    if any(tok in low for tok in B20_FLORA + B21_ROCKS + B22_WILDLIFE):
        return False
    return any(p.search(low) for p in LEGACY_TERRAIN_PATTERNS)


def route_standalone_batch(rel_path: str) -> str | None:
    """Assign a standalone image path to its deterministic micro-batch, or None if skipped."""
    p = rel_path.replace("\\", "/").lower()
    if p.startswith("colortables/"):
        return None  # Eliminated by team-color shader (B03)
    if p.startswith("assets/projectiles/"):
        return "B30"
    if any(tok in p for tok in ("background", "cursor", "loading", "pause")):
        return "B04"
    if any(tok in p for tok in ("action_bar", "window", "button", "tooltip", "panel", "frame", "border", "slider", "scroll")):
        return "B05"
    if "ui/unit_ui/" in p:
        return "B10"
    if any(tok in p for tok in ("scribe", "healthbar", "health_bar", "tax", "mood", "popularity", "ration", "keep_")):
        return "B09"
    if any(tok in p for tok in ("fortifications/", "decor/", "defenses/", "siege/")):
        return "B07"
    if any(tok in p for tok in ("goods/", "armoury", "armory", "barracks", "workshop", "guild", "house", "sketch", "icon")):
        return "B08"
    if p.endswith("_ab.png") or "/ab/" in p:
        return "B06"
    if p.startswith("assets/ui/"):
        return "B06"
    return "B04"


def route_atlas_family_batch(fam_name: str, category: str) -> str | None:
    """Assign a wired/partial atlas family to its deterministic micro-batch."""
    low = fam_name.lower()
    cat_l = category.lower()

    if low == "empty":
        return None
    if is_legacy_terrain_family(fam_name, category):
        return None

    # Explicit Phase 2 Buildings & Fortifications
    if low in B11_CORE_SLICE:
        return "B11"
    if low in B12_FOOD_CIVIC:
        return "B12"
    if low.startswith("tile_farmland") or low.endswith("_stockpile") or low.endswith("_goods"):
        return "B13"
    if low in B14_INDUSTRY_MILITARY:
        return "B14"
    if any(tok in low for tok in B15_WALLS_GATES):
        return "B15"
    if any(tok in low for tok in B16_TOWERS_RUBBLE):
        return "B16"
    if any(tok in low for tok in B17_WORKSHOPS_1):
        return "B17"
    if any(tok in low for tok in B18_WORKSHOPS_2):
        return "B18"
    if any(tok in low for tok in B19_DECOR):
        return "B19"

    # Phase 5 VFX & Projectiles
    if "vfx" in cat_l or "projectile" in cat_l or any(tok in low for tok in ("smoke_", "oil_drop", "float_", "chips", "sleep_float", "_fire")):
        if any(tok in low for tok in B30_PROJECTILES):
            return "B30"
        return "B31"

    # Phase 3 Environment
    if any(tok in low for tok in B20_FLORA):
        return "B20"
    if any(tok in low for tok in B21_ROCKS):
        return "B21"
    if any(tok in low for tok in B22_WILDLIFE):
        return "B22"

    # Phase 4 Siege & Units
    if any(tok in low for tok in B28_SIEGE_1):
        return "B28"
    if any(tok in low for tok in B29_SIEGE_2) or "siege" in cat_l:
        return "B29"
    if any(tok in low for tok in B25_LIGHT_MIL):
        return "B25"
    if any(tok in low for tok in B26_HEAVY_MIL):
        return "B26"
    if any(tok in low for tok in B27_SPECIALISTS):
        return "B27"
    if "unit" in cat_l or "character" in cat_l:
        return "B24"

    # Fallbacks by category
    if "fortification" in cat_l:
        return "B16"
    if "building" in cat_l or "economy" in cat_l:
        return "B14"
    if "environment" in cat_l or "terrain" in cat_l:
        return "B20"
    return "B19"


def route_sfx_batch(key: str, rel_path: str) -> str:
    """Assign a wired SFX entry to B32 (UI/combat/destruction) or B33 (economy/ambient)."""
    low = f"{key} {rel_path}".lower()
    b32_tokens = (
        "woodpush", "rollover", "metpush", "menusl", "click", "button", "shield",
        "building_place", "bow", "arrow", "cbow", "sword", "swclang", "swhit",
        "mace", "spear", "pike", "hit_", "ca_", "tr_", "ma_", "ballista", "balis",
        "ram", "siege", "battle", "army", "tower", "wall", "wreck", "portlift",
        "portdrop", "drawbridge", "ignite", "fireout", "pit_", "moat", "ladder",
        "tunnel",
    )
    return "B32" if any(t in low for t in b32_tokens) else "B33"


def load_existing_statuses(queue_path: Path) -> dict[str, dict[str, Any]]:
    """Index prior item statuses by item_id for lossless --merge."""
    if not queue_path.is_file():
        return {}
    try:
        data = json.loads(queue_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    prior: dict[str, dict[str, Any]] = {}
    for batch in data.get("batches", {}).values():
        for item in batch.get("items", []):
            iid = item.get("id")
            if iid:
                prior[iid] = {
                    "status": item.get("status", "pending"),
                    "attempts": item.get("attempts", 0),
                    "last_error": item.get("last_error"),
                    "verified_at": item.get("verified_at"),
                }
    return prior


def build_queue(manifest: dict[str, Any], prior_statuses: dict[str, dict[str, Any]]) -> dict[str, Any]:
    """Compile schema v2 asset_manifest.json into queue_state.json."""
    batches: dict[str, dict[str, Any]] = {}
    for bid, meta in BATCH_METADATA.items():
        batches[bid] = {
            "id": bid,
            "phase": meta["phase"],
            "name": meta["name"],
            "style_anchor": meta["anchor"],
            "items": [],
        }

    skipped_counts = {
        "unused": 0,
        "non_proprietary": 0,
        "colortables_eliminated": 0,
        "legacy_terrain_retired": 0,
        "stronghold_ost_dropped": 0,
    }

    def add_item(batch_id: str, item: dict[str, Any]) -> None:
        iid = item["id"]
        if iid in prior_statuses:
            item.update(prior_statuses[iid])
        else:
            item.setdefault("status", "pending")
            item.setdefault("attempts", 0)
            item.setdefault("last_error", None)
            item.setdefault("verified_at", None)
        batches[batch_id]["items"].append(item)

    # 1. Standalone assets (UI, backgrounds, projectiles, etc.)
    for asset in manifest.get("standalone_assets", []):
        rel = asset.get("path", "")
        prov = asset.get("provenance", "proprietary_firefly")
        status = asset.get("status", "unused")
        if prov != "proprietary_firefly":
            skipped_counts["non_proprietary"] += 1
            continue
        if rel.startswith("colortables/"):
            skipped_counts["colortables_eliminated"] += 1
            continue
        if status not in ("wired", "partial"):
            skipped_counts["unused"] += 1
            continue

        batch_id = route_standalone_batch(rel)
        if not batch_id:
            continue

        is_opaque_bg = any(tok in rel.lower() for tok in ("_background", "pause_pattern"))
        rep_status = asset.get("replacement_status", "pending")
        item = {
            "id": f"standalone:{rel}",
            "kind": "standalone_image",
            "source_path": rel,
            "target_path": f"assets/replacements/{rel}",
            "width": asset.get("width"),
            "height": asset.get("height"),
            "allow_opaque_bg": is_opaque_bg,
            "exempt_saturation": rel.startswith("assets/projectiles/"),
            "used_in": asset.get("used_in", []),
            "status": "verified" if rep_status == "replaced" else "pending",
        }
        add_item(batch_id, item)

    # 2. Atlas quad families
    for fam_name, fam in sorted(manifest.get("quad_families", {}).items()):
        prov = fam.get("provenance", "proprietary_firefly")
        status = fam.get("status", "unused")
        category = fam.get("category", "")
        if prov != "proprietary_firefly":
            skipped_counts["non_proprietary"] += 1
            continue
        if status not in ("wired", "partial"):
            skipped_counts["unused"] += 1
            continue
        if is_legacy_terrain_family(fam_name, category):
            skipped_counts["legacy_terrain_retired"] += 1
            continue

        batch_id = route_atlas_family_batch(fam_name, category)
        if not batch_id:
            continue

        rep_status = fam.get("replacement_status", "pending")
        quad_count = fam.get("quad_count") or len(fam.get("quads", [])) or 1
        item = {
            "id": f"atlas:{fam_name}",
            "kind": "atlas_family",
            "family": fam_name,
            "category": category,
            "target_dir": f"assets/replacements/atlas/{fam_name}",
            "expected_quad_count": quad_count,
            "directions": fam.get("directions", []),
            "sample_dimensions": fam.get("dimensions") or fam.get("size_range"),
            "exempt_saturation": batch_id in ("B30", "B31"),
            "used_in": fam.get("used_in", []),
            "status": "verified" if rep_status == "replaced" else "pending",
        }
        add_item(batch_id, item)

    # 3. Audio (SFX & Speech; Music stronghold_ost is dropped in B03)
    audio = manifest.get("audio", {})
    fx_entries = audio.get("fx_entries", {})
    for key, entry in sorted(fx_entries.items()):
        prov = entry.get("provenance", "proprietary_firefly")
        status = entry.get("status", "unused")
        rel = entry.get("file") or f"sounds/fx/{key}.ogg"
        if prov != "proprietary_firefly":
            skipped_counts["non_proprietary"] += 1
            continue
        if status not in ("wired", "partial"):
            skipped_counts["unused"] += 1
            continue
        batch_id = route_sfx_batch(key, rel)
        rep_status = entry.get("replacement_status", "pending")
        is_ui = batch_id == "B32" and any(t in key.lower() for t in ("push", "rollover", "click", "button", "menusl", "shield"))
        add_item(
            batch_id,
            {
                "id": f"sfx:{key}",
                "kind": "audio_sfx",
                "key": key,
                "source_path": rel,
                "target_path": f"assets/replacements/{rel}",
                "expected_channels": 2 if is_ui else 1,
                "target_lufs": -14.0,
                "used_in": entry.get("used_in", []),
                "status": "verified" if rep_status == "replaced" else "pending",
            },
        )

    speech_entries = audio.get("speech_entries", {})
    for key, entry in sorted(speech_entries.items()):
        prov = entry.get("provenance", "proprietary_firefly")
        status = entry.get("status", "unused")
        if prov != "proprietary_firefly":
            skipped_counts["non_proprietary"] += 1
            continue
        if status not in ("wired", "partial"):
            skipped_counts["unused"] += 1
            continue
        rep_status = entry.get("replacement_status", "pending")
        for loc in ("eng", "por"):
            rel = f"sounds/speech/{loc}/{key}.ogg"
            add_item(
                "B34",
                {
                    "id": f"speech:{loc}:{key}",
                    "kind": "audio_speech",
                    "key": key,
                    "locale": loc,
                    "source_path": rel,
                    "target_path": f"assets/replacements/{rel}",
                    "expected_channels": 1,
                    "target_lufs": -14.0,
                    "status": "verified" if rep_status == "replaced" else "pending",
                },
            )
        for loc in ("deu", "fra", "ita", "pol", "rus"):
            rel = f"sounds/speech/{loc}/{key}.ogg"
            add_item(
                "B35",
                {
                    "id": f"speech:{loc}:{key}",
                    "kind": "audio_speech",
                    "key": key,
                    "locale": loc,
                    "source_path": rel,
                    "target_path": f"assets/replacements/{rel}",
                    "expected_channels": 1,
                    "target_lufs": -14.0,
                    "status": "verified" if rep_status == "replaced" else "pending",
                },
            )

    for entry in audio.get("music_entries", []):
        if entry.get("provenance") == "proprietary_firefly":
            skipped_counts["stronghold_ost_dropped"] += 1

    # Compute deterministic batch & global summaries
    total_items = 0
    total_verified = 0
    total_quarantined = 0
    total_pending = 0
    for bid, batch in batches.items():
        items = batch["items"]
        v = sum(1 for i in items if i["status"] == "verified")
        q = sum(1 for i in items if i["status"] == "quarantined")
        p = sum(1 for i in items if i["status"] == "pending")
        batch["counts"] = {"total": len(items), "verified": v, "quarantined": q, "pending": p}
        batch["batch_status"] = (
            "pipeline_task" if batch["phase"] == 0 and len(items) == 0
            else ("complete" if p == 0 else "pending")
        )
        total_items += len(items)
        total_verified += v
        total_quarantined += q
        total_pending += p

    warnings = []
    if len(fx_entries) == 0:
        warnings.append(
            "WARNING: audio.fx_entries is empty in docs/asset_manifest.json. "
            "Complete Batch B00 (fix scan_audio() in scripts/audit_assets.py) and re-run with --merge."
        )

    return {
        "schema_version": 1,
        "generated_at": dt.datetime.now(dt.timezone.utc).isoformat(),
        "manifest_schema_version": manifest.get("schema_version"),
        "warnings": warnings,
        "skipped_summary": skipped_counts,
        "totals": {
            "total": total_items,
            "verified": total_verified,
            "quarantined": total_quarantined,
            "pending": total_pending,
        },
        "batches": batches,
    }


def print_status(queue: dict[str, Any]) -> None:
    totals = queue["totals"]
    print(
        f"Replacement Queue: {totals['verified']}/{totals['total']} verified | "
        f"{totals['quarantined']} quarantined | {totals['pending']} pending"
    )
    for w in queue.get("warnings", []):
        print(f"  [!] {w}")
    print("\nActive Batches:")
    for bid, b in queue["batches"].items():
        c = b["counts"]
        if c["total"] == 0 and b["phase"] > 0:
            continue
        print(f"  {bid} [P{b['phase']}] {b['batch_status']:13s} {c['verified']:4d}/{c['total']:<4d} (Q:{c['quarantined']:2d} P:{c['pending']:4d})  {b['name']}")


def get_next_pending_batch(queue: dict[str, Any]) -> dict[str, Any] | None:
    for bid in sorted(queue["batches"].keys()):
        b = queue["batches"][bid]
        if b["counts"]["pending"] > 0:
            return b
    return None


def main() -> int:
    parser = argparse.ArgumentParser(description="Compile asset_manifest.json into deterministic replacement micro-batches.")
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST, help="Path to docs/asset_manifest.json")
    parser.add_argument("--queue", type=Path, default=DEFAULT_QUEUE, help="Path to assets/replacements/queue_state.json")
    parser.add_argument("--merge", action="store_true", help="Preserve existing verified/quarantined statuses")
    parser.add_argument("--status", action="store_true", help="Print status of existing queue_state.json without rebuilding")
    parser.add_argument("--next-batch", action="store_true", help="Print JSON for the next pending batch and exit")
    args = parser.parse_args()

    if args.status or args.next_batch:
        if not args.queue.is_file():
            print(f"ERROR: Queue file not found: {args.queue}. Run without --status first.", file=sys.stderr)
            return 2
        queue = json.loads(args.queue.read_text(encoding="utf-8"))
        if args.next_batch:
            nxt = get_next_pending_batch(queue)
            print(json.dumps(nxt, indent=2) if nxt else json.dumps({"next_batch": None}))
            return 0
        print_status(queue)
        return 0

    if not args.manifest.is_file():
        print(f"ERROR: Manifest not found: {args.manifest}. Run `python3 scripts/audit_assets.py` first.", file=sys.stderr)
        return 2

    manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
    prior = load_existing_statuses(args.queue) if args.merge else {}
    queue = build_queue(manifest, prior)

    args.queue.parent.mkdir(parents=True, exist_ok=True)
    args.queue.write_text(json.dumps(queue, indent=2) + "\n", encoding="utf-8")
    print_status(queue)
    print(f"\nWrote: {args.queue}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
