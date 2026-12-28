#!/usr/bin/env python3
"""Generate deterministic Phase 6 building blueprints (34 prefabs -> 42 sprites).

Categories:
- assets/prefabs/buildings/workshops/   (blacksmith, armorer, armoury, fletcher, poleturner, tanner, bakery, brewery) — all ext+int
- assets/prefabs/buildings/extraction/  (woodcutter_hut, hunter_hut, quarry, mine, ox_tether, pitch_rig)
- assets/prefabs/buildings/agriculture/ (windmill_1..windmill_8, wheat_farm, hops_farm, dairy_farm, orchard)
- assets/prefabs/buildings/military/    (barracks, stone_barracks, stable, engineers_guild, tunnelers_guild, archery_target, melee_target)
- assets/prefabs/buildings/stockpile/   (stockpile base platform)

Usage:
    .venv/bin/python scripts/quaternius/generate_phase6_blueprints.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import ligature_rules as lr

PREFABS_ROOT = lr.REPO_ROOT / "assets" / "prefabs" / "buildings"

BOTH = ["exterior", "interior"]
EXT = ["exterior"]
INT = ["interior"]


def _part(
    pid: str,
    pack: str,
    asset: str,
    pos: tuple[float, float, float],
    rot_y: float = 0.0,
    rot: tuple[float, float, float] | None = None,
    scale: float | list[float] = 1.0,
    layers: list[str] | None = None,
    sub: str = "structure",
    **extra: Any,
) -> dict[str, Any]:
    r = rot if rot is not None else (0.0, rot_y, 0.0)
    d: dict[str, Any] = {
        "id": pid,
        "pack": pack,
        "asset": asset,
        "position": [round(float(pos[0]), 4), round(float(pos[1]), 4), round(float(pos[2]), 4)],
        "rotation_deg": [round(float(r[0]), 3), round(float(r[1]), 3), round(float(r[2]), 3)],
        "layers": layers if layers is not None else list(EXT),
        "sub_assembly": sub,
    }
    if scale != 1.0:
        d["scale"] = scale
    d.update(extra)
    return d


def _base_render(samples: int = 24, sun_el: float = 48.0, icon: bool = True, mode: str = "building") -> dict[str, Any]:
    is_prop = mode == "prop"
    return {
        "elevation_deg": 30.0,
        "yaw_deg": 45.0,
        "supersample": 4,
        "samples": samples,
        "padding_px": {"top": 6, "bottom": 4 if is_prop else 0, "left": 4 if is_prop else 0, "right": 4 if is_prop else 0},
        "shadow_catcher": is_prop,
        "auto_shadow_padding": is_prop,
        "icon_size_px": 128,
        "render_icon": icon,
        "sun_azimuth_deg": 32.0,
        "sun_elevation_deg": sun_el,
        "sun_energy": 3.4,
        "color_management": "Standard",
        "exposure": -0.2,
    }


def _default_pp(sat: float = 1.06, contrast: float = 1.03, brightness: float = 1.0, preserve_shadow: bool = False) -> dict[str, Any]:
    return {
        "alpha_cutout": 0.35,
        "preserve_shadow_alpha": preserve_shadow,
        "shadow_alpha_scale": 0.78,
        "saturation": sat,
        "contrast": contrast,
        "brightness": brightness,
    }


def _make_bp(
    bid: str,
    display_name: str,
    description: str,
    category: str,
    width: int,
    length: int,
    parts: list[dict[str, Any]],
    layers: list[str] | None = None,
    sprite_mode: str = "building",
    icon: bool = True,
    samples: int = 24,
    sun_el: float = 48.0,
    team_mats: list[str] | None = None,
) -> dict[str, Any]:
    return {
        "id": bid,
        "version": 1,
        "display_name": display_name,
        "description": description,
        "category": category,
        "footprint": {
            "width": width,
            "length": length,
            "tile_size_m": 2.0,
            "sprite_mode": sprite_mode,
            "trim_px": 2 if sprite_mode == "building" else 0,
        },
        "layers": layers if layers is not None else list(EXT),
        "render": _base_render(samples=samples, sun_el=sun_el, icon=icon, mode=sprite_mode),
        "postprocess": _default_pp(preserve_shadow=(sprite_mode == "prop")),
        "team_color_materials": team_mats if team_mats is not None else ["MI_Banner"],
        "parts": parts,
    }


def _add_room(
    parts: list[dict[str, Any]],
    prefix: str,
    cx: float,
    cz: float,
    nx: int,
    nz: int,
    y_base: float,
    floor_asset: str | None = "Floor_WoodDark.gltf",
    wall_straight: str = "Wall_Plaster_Straight.gltf",
    corner_asset: str = "Corner_Exterior_Wood.gltf",
    front_z_walls: list[str] | None = None,
    front_x_walls: list[str] | None = None,
    back_z_walls: list[str] | None = None,
    back_x_walls: list[str] | None = None,
    wall_layers_front: list[str] | None = None,
    wall_layers_back: list[str] | None = None,
    floor_layers: list[str] | None = None,
    scale: float = 1.0,
) -> tuple[float, float, float, float]:
    step = 2.0 * scale
    x0, x1 = cx - nx * scale, cx + nx * scale
    z0, z1 = cz - nz * scale, cz + nz * scale
    wl_f = wall_layers_front if wall_layers_front is not None else EXT
    wl_b = wall_layers_back if wall_layers_back is not None else BOTH
    fl_l = floor_layers if floor_layers is not None else BOTH

    if floor_asset:
        for ix in range(nx):
            for iz in range(nz):
                parts.append(
                    _part(
                        f"{prefix}_fl_{ix}_{iz}",
                        "medieval_village",
                        floor_asset,
                        (x0 + (ix + 0.5) * step, y_base, z0 + (iz + 0.5) * step),
                        scale=scale,
                        layers=fl_l,
                        sub="floors",
                    )
                )

    fz = front_z_walls if front_z_walls is not None else [wall_straight] * nx
    fx = front_x_walls if front_x_walls is not None else [wall_straight] * nz
    bz = back_z_walls if back_z_walls is not None else [wall_straight] * nx
    bx = back_x_walls if back_x_walls is not None else [wall_straight] * nz

    for ix, asset in enumerate(fz):
        if asset:
            parts.append(_part(f"{prefix}_wfz_{ix}", "medieval_village", asset, (x0 + (ix + 0.5) * step, y_base, z1), 0.0, scale=scale, layers=wl_f, sub="walls"))
    for iz, asset in enumerate(fx):
        if asset:
            parts.append(_part(f"{prefix}_wfx_{iz}", "medieval_village", asset, (x1, y_base, z0 + (iz + 0.5) * step), 90.0, scale=scale, layers=wl_f, sub="walls"))
    for ix, asset in enumerate(bz):
        if asset:
            parts.append(_part(f"{prefix}_wbz_{ix}", "medieval_village", asset, (x0 + (ix + 0.5) * step, y_base, z0), 180.0, scale=scale, layers=wl_b, sub="walls"))
    for iz, asset in enumerate(bx):
        if asset:
            parts.append(_part(f"{prefix}_wbx_{iz}", "medieval_village", asset, (x0, y_base, z0 + (iz + 0.5) * step), -90.0, scale=scale, layers=wl_b, sub="walls"))

    if corner_asset:
        parts.append(_part(f"{prefix}_c_nw", "medieval_village", corner_asset, (x0, y_base, z0), 0.0, scale=scale, layers=wl_b, sub="walls"))
        parts.append(_part(f"{prefix}_c_sw", "medieval_village", corner_asset, (x0, y_base, z1), 0.0, scale=scale, layers=wl_b, sub="walls"))
        parts.append(_part(f"{prefix}_c_ne", "medieval_village", corner_asset, (x1, y_base, z0), 0.0, scale=scale, layers=wl_b, sub="walls"))
        parts.append(_part(f"{prefix}_c_se", "medieval_village", corner_asset, (x1, y_base, z1), 0.0, scale=scale, layers=wl_f, sub="walls"))

    return x0, x1, z0, z1


def _add_door(
    parts: list[dict[str, Any]],
    pid: str,
    pos: tuple[float, float, float],
    rot_y: float,
    frame_asset: str = "DoorFrame_Flat_WoodDark.gltf",
    door_asset: str = "Door_1_Flat.gltf",
    scale: float = 1.0,
    layers: list[str] | None = None,
) -> None:
    l = layers if layers is not None else EXT
    parts.append(_part(f"{pid}_frame", "medieval_village", frame_asset, pos, rot_y, scale=scale, layers=l, sub="walls"))
    parts.append(_part(f"{pid}_leaf", "medieval_village", door_asset, pos, rot_y, scale=scale, layers=l, sub="walls", auto_compensate_pivot=True, door_open_deg=0.0))


def _add_window(
    parts: list[dict[str, Any]],
    pid: str,
    pos: tuple[float, float, float],
    rot_y: float,
    window_asset: str = "Window_Wide_Flat1.gltf",
    shutter_asset: str | None = "WindowShutters_Wide_Flat_Open.gltf",
    scale: float = 1.0,
    layers: list[str] | None = None,
) -> None:
    l = layers if layers is not None else EXT
    parts.append(_part(f"{pid}_win", "medieval_village", window_asset, pos, rot_y, scale=scale, layers=l, sub="walls"))
    if shutter_asset:
        parts.append(_part(f"{pid}_shut", "medieval_village", shutter_asset, pos, rot_y, scale=scale, layers=l, sub="walls"))


def _add_gable_roof(
    parts: list[dict[str, Any]],
    prefix: str,
    cx: float,
    cz: float,
    y_roof: float,
    w_m: int,
    l_m: int,
    rot_y: float = 0.0,
    scale: float = 1.0,
    layers: list[str] | None = None,
) -> None:
    l = layers if layers is not None else EXT
    parts.append(
        _part(
            f"{prefix}_roof",
            "medieval_village",
            f"Roof_RoundTiles_{w_m}x{l_m}.gltf",
            (cx, y_roof, cz),
            rot_y,
            scale=scale,
            layers=l,
            sub="roof",
            auto_compensate_pivot=True,
        )
    )
    gable_asset = f"Roof_Front_Brick{w_m}.gltf"
    half_l = (l_m * 0.5) * scale
    if abs(rot_y) < 1e-3 or abs(abs(rot_y) - 180.0) < 1e-3:
        parts.append(_part(f"{prefix}_gb_a", "medieval_village", gable_asset, (cx, y_roof, cz + half_l), 0.0, scale=scale, layers=l, sub="roof"))
        parts.append(_part(f"{prefix}_gb_b", "medieval_village", gable_asset, (cx, y_roof, cz - half_l), 180.0, scale=scale, layers=l, sub="roof"))
    else:
        parts.append(_part(f"{prefix}_gb_a", "medieval_village", gable_asset, (cx + half_l, y_roof, cz), 90.0, scale=scale, layers=l, sub="roof"))
        parts.append(_part(f"{prefix}_gb_b", "medieval_village", gable_asset, (cx - half_l, y_roof, cz), -90.0, scale=scale, layers=l, sub="roof"))


# ---------------------------------------------------------------------------
# WORKSHOPS (8 buildings, 4x4, exterior + interior cutaway)
# ---------------------------------------------------------------------------

def make_blacksmith() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "bs", -0.6, -0.6, 2, 2, 0.0,
        floor_asset="Floor_UnevenBrick.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Door_Flat.gltf", "Wall_UnevenBrick_Window_Wide_Flat.gltf"],
        front_x_walls=["Wall_Arch.gltf", "Wall_UnevenBrick_Straight.gltf"],
        back_z_walls=["Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Straight.gltf"],
        back_x_walls=["Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "bs_d", (-1.6, 0.0, 1.4), 0.0, "DoorFrame_Flat_Brick.gltf", "Door_2_Flat.gltf", layers=EXT)
    _add_window(parts, "bs_w1", (0.4, 0.0, 1.4), 0.0, "Window_Wide_Flat1.gltf", None, layers=EXT)
    _add_gable_roof(parts, "bs_r", -0.6, -0.6, 3.0, 4, 4, 0.0, layers=EXT)
    parts.append(_part("bs_ch", "medieval_village", "Prop_Chimney2.gltf", (-1.8, 3.65, -1.7), 0.0, layers=EXT, sub="roof"))
    parts.append(_part("bs_forge", "medieval_village", "Forge_Hearth.glb", (-1.1, 0.0, -1.6), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("bs_anvil", "fantasy_props", "Anvil_Log.gltf", (0.4, 0.0, -0.2), 25.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("bs_whet", "fantasy_props", "Whetstone.gltf", (0.8, 0.0, 0.8), 10.0, layers=INT, sub="interior_props"))
    parts.append(_part("bs_rack", "fantasy_props", "WeaponStand.gltf", (-1.9, 0.0, 0.1), 90.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("bs_sword", "fantasy_props", "Sword_Bronze.gltf", (0.4, 0.92, -0.2), rot=(90.0, 15.0, 20.0), layers=BOTH, sub="interior_props"))
    parts.append(_part("bs_bucket", "fantasy_props", "Bucket_Metal.gltf", (0.95, 0.0, -0.75), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("bs_crate", "fantasy_props", "Crate_Metal.gltf", (2.05, 0.0, -1.1), 12.0, layers=EXT, sub="yard"))
    parts.append(_part("bs_bar", "fantasy_props", "Barrel.gltf", (2.05, 0.0, 0.35), 0.0, layers=EXT, sub="yard"))
    parts.append(_part("bs_ban", "fantasy_props", "Banner_1.gltf", (-2.6, 1.5, 1.45), 0.0, scale=0.85, layers=EXT, sub="heraldry"))
    return _make_bp("blacksmith", "Blacksmith Workshop", "4x4 masonry smithy with glowing forge hearth, anvil, whetstone, and weapon stand.", "workshop", 4, 4, parts, layers=BOTH)


def make_armorer() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "ar", -0.6, -0.6, 2, 2, 0.0,
        floor_asset="Floor_Brick.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_Plaster_Door_Round.gltf", "Wall_Plaster_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_Plaster_Window_Wide_Flat.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "ar_d", (-1.6, 0.0, 1.4), 0.0, "DoorFrame_Round_Brick.gltf", "Door_4_Round.gltf", layers=EXT)
    _add_window(parts, "ar_w1", (0.4, 0.0, 1.4), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf", layers=EXT)
    _add_window(parts, "ar_w2", (1.4, 0.0, -1.6), 90.0, "Window_Wide_Flat1.gltf", "WindowShutters_Wide_Flat_Open.gltf", layers=EXT)
    _add_gable_roof(parts, "ar_r", -0.6, -0.6, 3.0, 4, 4, 90.0, layers=EXT)
    parts.append(_part("ar_wb", "fantasy_props", "Workbench.gltf", (-1.3, 0.0, -1.6), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("ar_wbd", "fantasy_props", "Workbench_Drawers.gltf", (-1.3, 0.0, -1.6), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("ar_anvil", "fantasy_props", "Anvil.gltf", (0.45, 0.0, -0.4), -25.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("ar_sh1", "fantasy_props", "Shield_Wooden.gltf", (-1.95, 1.0, -0.2), 90.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("ar_sh2", "fantasy_props", "Shield_Wooden.gltf", (2.0, 0.55, 0.2), 90.0, layers=EXT, sub="yard"))
    parts.append(_part("ar_cr", "fantasy_props", "Crate_Metal.gltf", (0.55, 0.0, -1.55), 8.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("ar_rack", "fantasy_props", "WeaponStand.gltf", (1.95, 0.0, -1.2), 90.0, layers=EXT, sub="yard"))
    parts.append(_part("ar_ban", "fantasy_props", "Banner_2.gltf", (1.45, 1.45, 0.8), 90.0, scale=0.85, layers=EXT, sub="heraldry"))
    return _make_bp("armorer", "Armorer Workshop", "4x4 armourer workshop with workbench, anvil, shields, and metal crates.", "workshop", 4, 4, parts, layers=BOTH)


def make_armoury() -> dict[str, Any]:
    """4x4 Armoury with open interior cutaway preserving the 4 weaponpile quadrant slots."""
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "am", 0.0, 0.0, 2, 2, 0.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Door_Round.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"],
        front_x_walls=["Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"],
        back_z_walls=["Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Straight.gltf"],
        back_x_walls=["Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Straight.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "am_d", (-1.0, 0.0, 2.0), 0.0, "DoorFrame_Round_Brick.gltf", "Door_4_Round.gltf", layers=EXT)
    _add_window(parts, "am_w1", (1.0, 0.0, 2.0), 0.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf", layers=EXT)
    _add_window(parts, "am_w2", (2.0, 0.0, 1.0), 90.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf", layers=EXT)
    _add_gable_roof(parts, "am_r", 0.0, 0.0, 3.0, 4, 4, 0.0, layers=EXT)
    # Wall-mounted shields and banners keeping the 4 quadrant pile tiles clear
    parts.append(_part("am_sh1", "fantasy_props", "Shield_Wooden.gltf", (-1.85, 1.45, -1.0), 90.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("am_sh2", "fantasy_props", "Shield_Wooden.gltf", (-1.0, 1.45, -1.85), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("am_sh3", "fantasy_props", "Shield_Wooden.gltf", (1.0, 1.45, -1.85), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("am_torch", "fantasy_props", "Torch_Metal.gltf", (-1.82, 1.5, 0.6), 90.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("am_ban1", "fantasy_props", "Banner_1.gltf", (-2.05, 1.65, 1.25), 0.0, scale=0.85, layers=EXT, sub="heraldry"))
    parts.append(_part("am_ban2", "fantasy_props", "Banner_2.gltf", (2.05, 1.65, -0.5), 90.0, scale=0.85, layers=EXT, sub="heraldry"))
    return _make_bp("armoury", "Armoury", "4x4 garrison armoury with cutaway roof exposing four weaponpile storage quadrants.", "workshop", 4, 4, parts, layers=BOTH)


def make_fletcher() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "fl", -0.6, -0.6, 2, 2, 0.0,
        floor_asset="Floor_WoodLight.gltf",
        wall_straight="Wall_Plaster_Straight.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Flat.gltf", "Wall_Plaster_Window_Wide_Flat.gltf"],
        front_x_walls=["Wall_Plaster_Window_Thin_Round.gltf", "Wall_Plaster_Straight.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "fl_d", (-1.6, 0.0, 1.4), 0.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf", layers=EXT)
    _add_window(parts, "fl_w1", (0.4, 0.0, 1.4), 0.0, "Window_Wide_Flat1.gltf", "WindowShutters_Wide_Flat_Open.gltf", layers=EXT)
    _add_window(parts, "fl_w2", (1.4, 0.0, -1.6), 90.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf", layers=EXT)
    _add_gable_roof(parts, "fl_r", -0.6, -0.6, 3.0, 4, 4, 0.0, layers=EXT)
    parts.append(_part("fl_wb", "fantasy_props", "Workbench.gltf", (-1.2, 0.0, -1.5), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("fl_wbd", "fantasy_props", "Workbench_Drawers.gltf", (-1.2, 0.0, -1.5), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("fl_tbl", "fantasy_props", "Table_Large.gltf", (0.2, 0.0, -0.5), 90.0, scale=0.82, layers=INT, sub="interior_props"))
    parts.append(_part("fl_stool", "fantasy_props", "Stool.gltf", (-0.5, 0.0, -0.5), 25.0, layers=INT, sub="interior_props"))
    parts.append(_part("fl_cr1", "fantasy_props", "Crate_Wooden.gltf", (0.65, 0.0, -1.65), 14.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("fl_bar1", "fantasy_props", "Barrel.gltf", (2.05, 0.0, -0.8), 0.0, layers=EXT, sub="yard"))
    parts.append(_part("fl_bar2", "fantasy_props", "Barrel.gltf", (2.05, 0.0, 0.1), 22.0, layers=EXT, sub="yard"))
    parts.append(_part("fl_cr2", "fantasy_props", "Crate_Wooden.gltf", (-1.6, 0.0, 2.2), -10.0, scale=0.85, layers=EXT, sub="yard"))
    parts.append(_part("fl_tgt", "medieval_village", "Archery_TargetStand.glb", (-1.9, 0.0, 2.25), 0.0, scale=0.62, layers=EXT, sub="yard"))
    return _make_bp("fletcher", "Fletcher Workshop", "4x4 bowyer & fletcher workshop with workbench, crate stacks, and test target.", "workshop", 4, 4, parts, layers=BOTH)


def make_poleturner() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "pt", -0.6, -0.6, 2, 2, 0.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Flat.gltf", "Wall_Plaster_Window_Wide_Flat.gltf"],
        front_x_walls=["Wall_Arch.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "pt_d", (-1.6, 0.0, 1.4), 0.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf", layers=EXT)
    _add_window(parts, "pt_w1", (0.4, 0.0, 1.4), 0.0, "Window_Wide_Flat1.gltf", "WindowShutters_Wide_Flat_Open.gltf", layers=EXT)
    _add_gable_roof(parts, "pt_r", -0.6, -0.6, 3.0, 4, 4, 90.0, layers=EXT)
    parts.append(_part("pt_wb", "fantasy_props", "Workbench.gltf", (-1.1, 0.0, -1.6), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("pt_rack", "fantasy_props", "WeaponStand.gltf", (0.45, 0.0, -1.55), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("pt_cr", "fantasy_props", "Crate_Wooden.gltf", (-1.85, 0.0, -0.2), 12.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("pt_stool", "fantasy_props", "Stool.gltf", (-0.1, 0.0, -0.4), 0.0, layers=INT, sub="interior_props"))
    parts.append(_part("pt_saw", "medieval_village", "Lumber_Sawbuck.glb", (2.1, 0.0, -0.6), 75.0, scale=0.82, layers=EXT, sub="yard"))
    parts.append(_part("pt_axe", "fantasy_props", "Axe_Bronze.gltf", (1.65, 0.45, 0.3), rot=(0.0, 20.0, 72.0), layers=EXT, sub="yard"))
    parts.append(_part("pt_bar", "fantasy_props", "Barrel.gltf", (-2.2, 0.0, 2.0), 0.0, layers=EXT, sub="yard"))
    return _make_bp("poleturner", "Poleturner Workshop", "4x4 spear and pike workshop with sawbuck, lathe bench, and weapon rack.", "workshop", 4, 4, parts, layers=BOTH)


def make_tanner() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "tn", -0.7, -0.7, 2, 2, 0.0,
        floor_asset="Floor_Brick.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Round.gltf", "Wall_Plaster_Window_Thin_Round.gltf"],
        front_x_walls=["Wall_Arch.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "tn_d", (-1.7, 0.0, 1.3), 0.0, "DoorFrame_Round_WoodDark.gltf", "Door_2_Round.gltf", layers=EXT)
    _add_window(parts, "tn_w1", (0.3, 0.0, 1.3), 0.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf", layers=EXT)
    _add_gable_roof(parts, "tn_r", -0.7, -0.7, 3.0, 4, 4, 0.0, layers=EXT)
    parts.append(_part("tn_rack_in", "medieval_village", "Tanner_Rack.glb", (-0.8, 0.0, -1.2), 18.0, scale=0.88, layers=INT, sub="interior_props"))
    parts.append(_part("tn_rack_out", "medieval_village", "Tanner_Rack.glb", (2.15, 0.0, -0.4), 90.0, scale=0.80, layers=EXT, sub="yard"))
    parts.append(_part("tn_wb", "fantasy_props", "Workbench.gltf", (-1.7, 0.0, -0.1), 90.0, scale=0.85, layers=BOTH, sub="interior_props"))
    parts.append(_part("tn_bag", "fantasy_props", "Bag.gltf", (0.45, 0.0, -1.55), 35.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("tn_bkt", "fantasy_props", "Bucket_Wooden_1.gltf", (2.1, 0.0, 1.1), 0.0, layers=EXT, sub="yard"))
    parts.append(_part("tn_bar", "fantasy_props", "Barrel.gltf", (0.2, 0.0, 2.2), 0.0, layers=EXT, sub="yard"))
    return _make_bp("tanner", "Tanner Workshop", "4x4 leather tannery with hide-stretching racks, tanning vat, and workbench.", "workshop", 4, 4, parts, layers=BOTH)


def make_bakery() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "bk", -0.6, -0.6, 2, 2, 0.0,
        floor_asset="Floor_WoodLight.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_Plaster_Door_Round.gltf", "Wall_Plaster_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_Plaster_Window_Wide_Flat.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "bk_d", (-1.6, 0.0, 1.4), 0.0, "DoorFrame_Round_Brick.gltf", "Door_1_Round.gltf", layers=EXT)
    _add_window(parts, "bk_w1", (0.4, 0.0, 1.4), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf", layers=EXT)
    _add_window(parts, "bk_w2", (1.4, 0.0, -1.6), 90.0, "Window_Wide_Flat1.gltf", "WindowShutters_Wide_Flat_Open.gltf", layers=EXT)
    _add_gable_roof(parts, "bk_r", -0.6, -0.6, 3.0, 4, 4, 0.0, layers=EXT)
    parts.append(_part("bk_ch", "medieval_village", "Prop_Chimney.gltf", (-1.6, 2.9, -1.6), 0.0, layers=EXT, sub="roof"))
    parts.append(_part("bk_oven", "medieval_village", "Bakery_BrickOven.glb", (-1.2, 0.0, -1.35), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("bk_tbl", "fantasy_props", "Table_Large.gltf", (0.45, 0.0, -0.25), 90.0, scale=0.82, layers=BOTH, sub="interior_props"))
    parts.append(_part("bk_bag1", "fantasy_props", "Bag.gltf", (0.55, 0.0, -1.7), 18.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("bk_bag2", "fantasy_props", "Bag.gltf", (2.0, 0.0, -0.2), -24.0, layers=EXT, sub="yard"))
    parts.append(_part("bk_pot", "fantasy_props", "Pot_1.gltf", (0.45, 0.78, -0.25), 0.0, layers=INT, sub="interior_props"))
    parts.append(_part("bk_fc", "fantasy_props", "FarmCrate_Empty.gltf", (2.05, 0.0, 0.8), 10.0, layers=EXT, sub="yard"))
    parts.append(_part("bk_bkt", "fantasy_props", "Bucket_Wooden_1.gltf", (-2.1, 0.0, 2.1), 0.0, layers=EXT, sub="yard"))
    return _make_bp("bakery", "Bakery", "4x4 village bakery with domed brick oven, flour sacks, and kneading table.", "workshop", 4, 4, parts, layers=BOTH)


def make_brewery() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "br", -0.6, -0.6, 2, 2, 0.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Round.gltf", "Wall_Plaster_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_Plaster_Window_Thin_Round.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "br_d", (-1.6, 0.0, 1.4), 0.0, "DoorFrame_Round_WoodDark.gltf", "Door_2_Round.gltf", layers=EXT)
    _add_window(parts, "br_w1", (0.4, 0.0, 1.4), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf", layers=EXT)
    _add_gable_roof(parts, "br_r", -0.6, -0.6, 3.0, 4, 4, 90.0, layers=EXT)
    parts.append(_part("br_ch", "medieval_village", "Prop_Chimney.gltf", (-1.7, 2.9, -1.6), 0.0, layers=EXT, sub="roof"))
    parts.append(_part("br_cauld", "fantasy_props", "Cauldron.gltf", (-0.95, 0.0, -1.15), 0.0, scale=1.25, layers=BOTH, sub="interior_props"))
    parts.append(_part("br_bh1", "fantasy_props", "Barrel_Holder.gltf", (0.55, 0.0, -1.4), 0.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("br_b1", "fantasy_props", "Barrel.gltf", (0.55, 0.25, -1.4), 90.0, layers=BOTH, sub="interior_props"))
    parts.append(_part("br_b2", "fantasy_props", "Barrel.gltf", (2.05, 0.0, -0.5), 0.0, layers=EXT, sub="yard"))
    parts.append(_part("br_b3", "fantasy_props", "Barrel.gltf", (2.05, 0.0, 0.35), 25.0, layers=EXT, sub="yard"))
    parts.append(_part("br_tbl", "fantasy_props", "Table_Large.gltf", (-0.35, 0.0, 0.2), 0.0, scale=0.72, layers=INT, sub="interior_props"))
    parts.append(_part("br_mug", "fantasy_props", "Mug.gltf", (-0.35, 0.72, 0.2), 0.0, layers=INT, sub="interior_props"))
    parts.append(_part("br_bag", "fantasy_props", "Bag.gltf", (-2.1, 0.0, 2.1), -18.0, layers=EXT, sub="yard"))
    parts.append(_part("br_ban", "fantasy_props", "Banner_1.gltf", (1.45, 1.5, 0.8), 90.0, scale=0.82, layers=EXT, sub="heraldry"))
    return _make_bp("brewery", "Brewery", "4x4 brewhouse with copper cauldron, barrel rack, and ale casks.", "workshop", 4, 4, parts, layers=BOTH)


# ---------------------------------------------------------------------------
# EXTRACTION & AGRICULTURE
# ---------------------------------------------------------------------------

def make_woodcutter_hut() -> dict[str, Any]:
    parts: list[dict[str, Any]] = [
        _part("wc_fl", "medieval_village", "Floor_WoodDark.gltf", (-0.65, 0.0, -0.65), 0.0, scale=1.25, sub="foundation"),
    ]
    _add_room(
        parts, "wc", -0.95, -0.95, 2, 2, 0.0,
        floor_asset=None,
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Flat.gltf", "Wall_Plaster_Straight_Base.gltf"],
        front_x_walls=["Wall_Plaster_Window_Thin_Round.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, scale=0.76,
    )
    _add_door(parts, "wc_d", (-1.71, 0.0, 0.57), 0.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf", scale=0.76)
    _add_gable_roof(parts, "wc_r", -0.95, -0.95, 2.28, 4, 4, 0.0, scale=0.76)
    parts.append(_part("wc_logs", "medieval_village", "Lumber_YardStack.glb", (1.28, 0.0, -0.05), 90.0, scale=0.66, sub="yard"))
    parts.append(_part("wc_saw", "medieval_village", "Lumber_Sawbuck.glb", (-0.05, 0.0, 1.55), 12.0, scale=0.72, sub="yard"))
    parts.append(_part("wc_axe", "fantasy_props", "Axe_Bronze.gltf", (0.72, 0.40, 1.25), rot=(0.0, 18.0, 68.0), sub="yard"))
    return _make_bp("woodcutter_hut", "Woodcutter Hut", "3x3 timber-cutting hut with stacked logs, planks, sawbuck, and felling axe.", "extraction", 3, 3, parts)


def make_hunter_hut() -> dict[str, Any]:
    parts: list[dict[str, Any]] = [
        _part("hh_fl", "medieval_village", "Floor_WoodDark.gltf", (-0.65, 0.0, -0.65), 0.0, scale=1.25, sub="foundation"),
    ]
    _add_room(
        parts, "hh", -0.95, -0.95, 2, 2, 0.0,
        floor_asset=None,
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Round.gltf", "Wall_Plaster_Window_Thin_Round.gltf"],
        front_x_walls=["Wall_Plaster_Straight_Base.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, scale=0.76,
    )
    _add_door(parts, "hh_d", (-1.71, 0.0, 0.57), 0.0, "DoorFrame_Round_WoodDark.gltf", "Door_2_Round.gltf", scale=0.76)
    _add_gable_roof(parts, "hh_r", -0.95, -0.95, 2.28, 4, 4, 90.0, scale=0.76)
    parts.append(_part("hh_rack", "medieval_village", "Tanner_Rack.glb", (1.35, 0.0, 0.15), 90.0, scale=0.58, sub="yard"))
    parts.append(_part("hh_bar", "fantasy_props", "Barrel.gltf", (-1.45, 0.0, 1.55), 0.0, scale=0.88, sub="yard"))
    parts.append(_part("hh_cr", "fantasy_props", "Crate_Wooden.gltf", (-0.35, 0.0, 1.55), 16.0, scale=0.82, sub="yard"))
    parts.append(_part("hh_bush", "stylized_nature", "Bush_Common.gltf", (-2.05, 0.0, -1.65), 0.0, scale=0.40, sub="flora"))
    return _make_bp("hunter_hut", "Hunter Hut", "3x3 gamekeeper cabin with drying pelt rack, crates, and forest shrub.", "extraction", 3, 3, parts)


def make_quarry() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    # 6x6 masonry pit floor (3x3 of 2m -> scaled 2.0 or 5x5 grid)
    for ix in range(-2, 3):
        for iz in range(-2, 3):
            parts.append(_part(f"qr_fl_{ix}_{iz}", "medieval_village", "Floor_UnevenBrick.gltf", (ix * 2.0, -0.02, iz * 2.0), 0.0, sub="foundation", cast_shadow=False))
    parts.append(_part("qr_crane", "medieval_village", "Quarry_CraneAndBlocks.glb", (0.2, 0.0, -0.3), 18.0, scale=1.08, sub="structure"))
    parts.append(_part("qr_rk1", "stylized_nature", "Rock_Medium_1.gltf", (-3.6, 0.0, -3.2), 25.0, scale=1.25, sub="rocks", clip_below_ground=True))
    parts.append(_part("qr_rk2", "stylized_nature", "Rock_Medium_2.gltf", (3.2, 0.0, -3.5), -40.0, scale=1.18, sub="rocks", clip_below_ground=True))
    parts.append(_part("qr_rk3", "stylized_nature", "Rock_Medium_3.gltf", (-3.8, 0.0, 2.8), 60.0, scale=0.95, sub="rocks", clip_below_ground=True))
    parts.append(_part("qr_br1", "medieval_village", "Prop_Brick1.gltf", (2.6, 0.0, 2.2), 14.0, scale=1.25, sub="yard"))
    parts.append(_part("qr_br2", "medieval_village", "Prop_Brick2.gltf", (3.4, 0.0, 1.4), -22.0, scale=1.25, sub="yard"))
    parts.append(_part("qr_br3", "medieval_village", "Prop_Brick3.gltf", (-1.5, 0.0, 3.3), 8.0, scale=1.2, sub="yard"))
    parts.append(_part("qr_wag", "medieval_village", "Prop_Wagon.gltf", (2.1, 0.0, 3.5), -28.0, scale=0.68, sub="yard"))
    parts.append(_part("qr_pick", "fantasy_props", "Pickaxe_Bronze.gltf", (0.8, 0.35, 2.8), rot=(0.0, 12.0, 74.0), sub="yard"))
    parts.append(_part("qr_cr", "fantasy_props", "Crate_Wooden.gltf", (-2.2, 0.0, 1.8), 10.0, sub="yard"))
    return _make_bp("quarry", "Stone Quarry", "6x6 stone quarry with timber jib crane, treadwheel, suspended block, and rock rim.", "extraction", 6, 6, parts)


def make_mine() -> dict[str, Any]:
    iron_ov = {
        "Rocks": {
            "base_color_map": "Rocks_Iron_Diffuse.png",
            "roughness_map": "Rocks_Iron_Roughness.png",
            "metallic_map": "Rocks_Iron_Metallic.png",
        }
    }
    parts: list[dict[str, Any]] = [
        _part("mn_fl1", "medieval_village", "Floor_Brick.gltf", (-1.0, -0.02, -1.0), 0.0, scale=1.8, sub="foundation", cast_shadow=False),
        _part("mn_head", "medieval_village", "Mine_ShaftHeadframe.glb", (-0.4, 0.0, -0.4), 0.0, scale=1.0, sub="structure"),
        _part("mn_ore1", "stylized_nature", "Rock_Medium_1.gltf", (-2.7, 0.0, 1.2), 18.0, scale=0.82, sub="rocks", clip_below_ground=True, material_overrides=iron_ov),
        _part("mn_ore2", "stylized_nature", "Rock_Medium_2.gltf", (2.5, 0.0, 2.1), -35.0, scale=0.68, sub="rocks", clip_below_ground=True, material_overrides=iron_ov),
        _part("mn_pick", "fantasy_props", "Pickaxe_Bronze.gltf", (-1.6, 0.4, 2.2), rot=(0.0, 25.0, 70.0), sub="yard"),
        _part("mn_cr", "fantasy_props", "Crate_Metal.gltf", (1.6, 0.0, 2.5), 14.0, sub="yard"),
        _part("mn_bkt", "fantasy_props", "Bucket_Metal.gltf", (-0.8, 0.0, 2.6), 0.0, sub="yard"),
        _part("mn_rp", "fantasy_props", "Rope_2.gltf", (0.7, 0.0, 2.2), 0.0, sub="yard"),
    ]
    return _make_bp("mine", "Iron Mine", "4x4 iron mine with timber pit headframe, glowing smelter hearth, rails, and iron ore outcrops.", "extraction", 4, 4, parts)


def make_ox_tether() -> dict[str, Any]:
    parts: list[dict[str, Any]] = [
        _part("ox_main", "medieval_village", "OxTether_PostAndTrough.glb", (0.0, 0.0, 0.0), 0.0, sub="structure"),
        _part("ox_rope", "fantasy_props", "Rope_1.gltf", (-0.45, 0.0, 0.92), 20.0, scale=0.85, sub="props"),
        _part("ox_bkt", "fantasy_props", "Bucket_Wooden_1.gltf", (0.85, 0.0, 0.95), 0.0, scale=0.9, sub="props"),
    ]
    return _make_bp("ox_tether", "Ox Tether", "2x2 stone-hauler hitching post with water trough, hay, and rope.", "extraction", 2, 2, parts)


def make_pitch_rig() -> dict[str, Any]:
    parts: list[dict[str, Any]] = [
        _part("pr_pit", "medieval_village", "PitchRig_TarPit.glb", (-0.2, 0.0, -0.2), 0.0, sub="structure"),
        _part("pr_cauld", "fantasy_props", "Cauldron.gltf", (2.0, 0.0, 1.5), 0.0, scale=1.1, sub="yard"),
        _part("pr_bar1", "fantasy_props", "Barrel.gltf", (-2.2, 0.0, 2.1), 0.0, sub="yard"),
        _part("pr_bar2", "fantasy_props", "Barrel.gltf", (-1.35, 0.0, 2.45), 18.0, sub="yard"),
        _part("pr_bkt", "fantasy_props", "Bucket_Metal.gltf", (1.25, 0.0, 2.3), 0.0, sub="yard"),
    ]
    return _make_bp("pitch_rig", "Pitch Rig", "4x4 marshland pitch rig with stone-curbed tar bog, dipper lever, cauldron, and barrels.", "extraction", 4, 4, parts)


def make_windmill_frame(frame_idx: int) -> dict[str, Any]:
    angle = (frame_idx - 1) * 11.25
    parts: list[dict[str, Any]] = [
        _part("wm_tower", "medieval_village", "Windmill_TowerBase.glb", (0.0, 0.0, 0.0), 0.0, scale=0.88, sub="structure"),
        _part("wm_sails", "medieval_village", "Windmill_SailCross.glb", (0.0, 6.82, 2.55), rot=(0.0, 0.0, angle), scale=0.82, sub="sails"),
        _part("wm_bag", "fantasy_props", "Bag.gltf", (1.15, 0.0, 2.25), 14.0, scale=0.92, sub="yard"),
        _part("wm_cr", "fantasy_props", "Crate_Wooden.gltf", (-1.25, 0.0, 2.2), -12.0, scale=0.88, sub="yard"),
    ]
    return _make_bp(
        f"windmill_{frame_idx}",
        f"Windmill (Frame {frame_idx})",
        f"3x3 stone-and-plaster windmill tower with lattice canvas sails rotated {angle:.2f} deg.",
        "agriculture",
        3,
        3,
        parts,
        icon=(frame_idx == 1),
        samples=20 if frame_idx > 1 else 24,
    )


def make_wheat_farm() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "wf", -0.8, -0.8, 2, 2, 0.0,
        floor_asset="Floor_WoodLight.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Flat.gltf", "Wall_Plaster_Window_Wide_Flat.gltf"],
        front_x_walls=["Wall_Plaster_Window_Thin_Round.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, scale=0.78,
    )
    _add_door(parts, "wf_d", (-1.58, 0.0, 0.76), 0.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf", scale=0.78)
    _add_gable_roof(parts, "wf_r", -0.8, -0.8, 2.34, 4, 4, 0.0, scale=0.78)
    parts.append(_part("wf_crop", "medieval_village", "Crop_WheatPatch.glb", (1.2, 0.0, 1.35), 0.0, scale=0.92, sub="yard"))
    parts.append(_part("wf_bag", "fantasy_props", "Bag.gltf", (-1.45, 0.0, 1.65), 18.0, sub="yard"))
    parts.append(_part("wf_fc", "fantasy_props", "FarmCrate_Empty.gltf", (1.65, 0.0, -0.6), 12.0, sub="yard"))
    return _make_bp("wheat_farm", "Wheat Farm", "3x3 wheat farmhouse cottage with golden wheat patch and grain sacks.", "agriculture", 3, 3, parts)


def make_hops_farm() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "hf", -0.8, -0.8, 2, 2, 0.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Round.gltf", "Wall_Plaster_Window_Thin_Round.gltf"],
        front_x_walls=["Wall_Plaster_Window_Thin_Round.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, scale=0.78,
    )
    _add_door(parts, "hf_d", (-1.58, 0.0, 0.76), 0.0, "DoorFrame_Round_WoodDark.gltf", "Door_2_Round.gltf", scale=0.78)
    _add_gable_roof(parts, "hf_r", -0.8, -0.8, 2.34, 4, 4, 90.0, scale=0.78)
    parts.append(_part("hf_crop", "medieval_village", "Crop_HopsTrellis.glb", (1.25, 0.0, 1.25), 0.0, scale=0.92, sub="yard"))
    parts.append(_part("hf_bar", "fantasy_props", "Barrel.gltf", (-1.4, 0.0, 1.65), 0.0, sub="yard"))
    parts.append(_part("hf_bkt", "fantasy_props", "Bucket_Wooden_1.gltf", (-0.55, 0.0, 1.8), 0.0, sub="yard"))
    return _make_bp("hops_farm", "Hops Farm", "3x3 hops farmhouse cottage with climbing vine trellis poles and casks.", "agriculture", 3, 3, parts)


def make_dairy_farm() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "df", -0.8, -0.8, 2, 2, 0.0,
        floor_asset="Floor_WoodLight.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Round.gltf", "Wall_Plaster_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_Plaster_Straight_Base.gltf", "Wall_Plaster_Window_Thin_Round.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, scale=0.78,
    )
    _add_door(parts, "df_d", (-1.58, 0.0, 0.76), 0.0, "DoorFrame_Round_WoodDark.gltf", "Door_1_Round.gltf", scale=0.78)
    _add_gable_roof(parts, "df_r", -0.8, -0.8, 2.34, 4, 4, 0.0, scale=0.78)
    parts.append(_part("df_props", "medieval_village", "Dairy_YardProps.glb", (1.35, 0.0, 1.25), -18.0, scale=0.95, sub="yard"))
    parts.append(_part("df_bkt", "fantasy_props", "Bucket_Wooden_1.gltf", (-1.4, 0.0, 1.65), 0.0, sub="yard"))
    parts.append(_part("df_bar", "fantasy_props", "Barrel.gltf", (1.65, 0.0, -0.8), 0.0, sub="yard"))
    return _make_bp("dairy_farm", "Dairy Farm", "3x3 dairy farmhouse cottage with cheese wheels, milk churns, and table.", "agriculture", 3, 3, parts)


def make_orchard() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "oc", -0.8, -0.8, 2, 2, 0.0,
        floor_asset="Floor_WoodLight.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Flat.gltf", "Wall_Plaster_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_Plaster_Window_Wide_Flat.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, scale=0.78,
    )
    _add_door(parts, "oc_d", (-1.58, 0.0, 0.76), 0.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf", scale=0.78)
    _add_gable_roof(parts, "oc_r", -0.8, -0.8, 2.34, 4, 4, 90.0, scale=0.78)
    parts.append(_part("oc_ap1", "fantasy_props", "Barrel_Apples.gltf", (1.45, 0.0, 0.85), 0.0, sub="yard"))
    parts.append(_part("oc_ap2", "fantasy_props", "FarmCrate_Apple.gltf", (0.55, 0.0, 1.65), 14.0, sub="yard"))
    parts.append(_part("oc_fc", "fantasy_props", "FarmCrate_Empty.gltf", (1.65, 0.0, -0.45), -12.0, sub="yard"))
    parts.append(_part("oc_bkt", "fantasy_props", "Bucket_Wooden_1.gltf", (-1.2, 0.0, 1.75), 0.0, sub="yard"))
    return _make_bp("orchard", "Orchard Farmhouse", "3x3 orchard cottage with apple barrel and harvest crates (apple trees surround it in-game).", "agriculture", 3, 3, parts)


# ---------------------------------------------------------------------------
# MILITARY TRAINING, GUILDS & STOCKPILE
# ---------------------------------------------------------------------------

def make_barracks() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "ba", -0.6, -0.6, 2, 2, 0.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Round.gltf", "Wall_Plaster_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_Plaster_Window_Wide_Flat.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, scale=1.0,
    )
    _add_door(parts, "ba_d", (-1.6, 0.0, 1.4), 0.0, "DoorFrame_Round_WoodDark.gltf", "Door_4_Round.gltf")
    _add_window(parts, "ba_w1", (0.4, 0.0, 1.4), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_gable_roof(parts, "ba_r", -0.6, -0.6, 3.0, 4, 4, 0.0)
    parts.append(_part("ba_rack", "fantasy_props", "WeaponStand.gltf", (2.25, 0.0, -0.9), 90.0, sub="yard"))
    parts.append(_part("ba_dum", "fantasy_props", "Dummy.gltf", (2.45, 0.0, 1.25), -20.0, sub="yard"))
    parts.append(_part("ba_sh", "fantasy_props", "Shield_Wooden.gltf", (-1.9, 1.35, 1.52), 0.0, sub="yard"))
    parts.append(_part("ba_bn1", "fantasy_props", "Banner_1.gltf", (-2.6, 1.65, 1.45), 0.0, scale=0.9, sub="heraldry"))
    parts.append(_part("ba_bn2", "fantasy_props", "Banner_2.gltf", (1.45, 1.65, -2.55), 90.0, scale=0.9, sub="heraldry"))
    parts.append(_part("ba_bar", "fantasy_props", "Barrel.gltf", (-1.9, 0.0, 2.35), 0.0, sub="yard"))
    return _make_bp("barracks", "Timber Barracks", "5x5 wooden barracks lodge with weapon stand, training dummy, and heraldic banners.", "military", 5, 5, parts)


def make_stone_barracks() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "sb", -0.5, -0.5, 2, 2, 0.0,
        floor_asset="Floor_Brick.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Door_Round.gltf", "Wall_UnevenBrick_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Straight.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, scale=1.0,
    )
    _add_door(parts, "sb_d", (-1.5, 0.0, 1.5), 0.0, "DoorFrame_Round_Brick.gltf", "Door_8_Round.gltf")
    _add_window(parts, "sb_w1", (0.5, 0.0, 1.5), 0.0, "Window_Wide_Round1.gltf", None)
    _add_room(
        parts, "sb2", -0.5, -0.5, 2, 2, 3.0,
        floor_asset=None,
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"],
        front_x_walls=["Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Straight.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, scale=1.0,
    )
    _add_gable_roof(parts, "sb_r", -0.5, -0.5, 6.0, 4, 4, 90.0)
    parts.append(_part("sb_tw", "medieval_village", "Roof_Tower_RoundTiles.gltf", (-2.1, 5.2, -2.1), 0.0, scale=0.68, sub="roof"))
    parts.append(_part("sb_rack", "fantasy_props", "WeaponStand.gltf", (2.3, 0.0, -0.5), 90.0, sub="yard"))
    parts.append(_part("sb_cr", "fantasy_props", "Crate_Metal.gltf", (2.25, 0.0, 1.3), 12.0, sub="yard"))
    parts.append(_part("sb_bn1", "fantasy_props", "Banner_1.gltf", (-2.55, 3.6, 1.55), 0.0, scale=0.92, sub="heraldry"))
    parts.append(_part("sb_bn2", "fantasy_props", "Banner_2.gltf", (1.55, 3.6, 0.5), 90.0, scale=0.92, sub="heraldry"))
    return _make_bp("stone_barracks", "Stone Barracks", "5x5 fortified stone two-story barracks with corner turret and banners.", "military", 5, 5, parts)


def make_stable() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    # 6x6 wide horse barn with open arched front stalls and fenced paddock yard
    _add_room(
        parts, "st", -0.8, -1.2, 3, 2, 0.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Arch.gltf", "Wall_Arch.gltf", "Wall_Plaster_Door_Flat.gltf"],
        front_x_walls=["Wall_Plaster_Window_Thin_Round.gltf", "Wall_Plaster_Straight_Base.gltf"],
        back_z_walls=["Wall_Plaster_Straight_Base.gltf"] * 3,
        back_x_walls=["Wall_Plaster_Straight_Base.gltf"] * 2,
        wall_layers_front=EXT, wall_layers_back=EXT, scale=0.92,
    )
    _add_door(parts, "st_d", (1.04, 0.0, 0.64), 0.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf", scale=0.92)
    parts.append(_part("st_roof", "medieval_village", "Roof_RoundTiles_4x6.gltf", (-0.8, 2.76, -1.2), 90.0, scale=0.92, sub="roof", auto_compensate_pivot=True))
    parts.append(_part("st_ga", "medieval_village", "Roof_Front_Brick4.gltf", (1.96, 2.76, -1.2), 90.0, scale=0.92, sub="roof"))
    parts.append(_part("st_gb", "medieval_village", "Roof_Front_Brick4.gltf", (-3.56, 2.76, -1.2), -90.0, scale=0.92, sub="roof"))
    # Paddock wooden fences out front
    for fx in (-2.4, -0.5, 1.4):
        parts.append(_part(f"st_f_{fx}", "medieval_village", "Prop_WoodenFence_Single.gltf", (fx, 0.0, 3.2), 0.0, scale=0.95, sub="yard"))
    parts.append(_part("st_wag", "medieval_village", "Prop_Wagon.gltf", (2.6, 0.0, 1.8), -32.0, scale=0.68, sub="yard"))
    parts.append(_part("st_bar", "fantasy_props", "Barrel.gltf", (-2.6, 0.0, 1.9), 0.0, sub="yard"))
    parts.append(_part("st_bkt", "fantasy_props", "Bucket_Wooden_1.gltf", (-1.5, 0.0, 1.75), 0.0, sub="yard"))
    parts.append(_part("st_bag", "fantasy_props", "Bag.gltf", (0.2, 0.0, 1.85), 25.0, sub="yard"))
    return _make_bp("stable", "Horse Stable", "6x6 timber horse barn with open arched stalls, fenced paddock, and supply wagon.", "military", 6, 6, parts)


def make_engineers_guild() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "eg", -0.6, -0.6, 2, 2, 0.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_Plaster_Door_Round.gltf", "Wall_Plaster_Window_Wide_Flat.gltf"],
        front_x_walls=["Wall_Plaster_Window_Wide_Round.gltf", "Wall_Plaster_Straight_Base.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT,
    )
    _add_door(parts, "eg_d", (-1.6, 0.0, 1.4), 0.0, "DoorFrame_Round_Brick.gltf", "Door_4_Round.gltf")
    _add_gable_roof(parts, "eg_r", -0.6, -0.6, 3.0, 4, 4, 0.0)
    parts.append(_part("eg_gear", "medieval_village", "Guild_EngineersGear.glb", (2.35, 0.0, 0.65), -20.0, scale=0.92, sub="yard"))
    parts.append(_part("eg_wb", "fantasy_props", "Workbench.gltf", (-1.2, 0.0, 2.3), 0.0, scale=0.88, sub="yard"))
    parts.append(_part("eg_cr", "fantasy_props", "Crate_Metal.gltf", (0.85, 0.0, 2.25), 14.0, sub="yard"))
    parts.append(_part("eg_bn", "fantasy_props", "Banner_2.gltf", (-2.6, 1.65, 1.45), 0.0, scale=0.9, sub="heraldry"))
    return _make_bp("engineers_guild", "Engineers Guild", "5x5 siege engineers guildhall with wooden gear wheel, crane boom, and workbench.", "military", 5, 5, parts)


def make_tunnelers_guild() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "tg", -0.6, -0.6, 2, 2, 0.0,
        floor_asset="Floor_UnevenBrick.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Door_Flat.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"],
        front_x_walls=["Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Straight.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT,
    )
    _add_door(parts, "tg_d", (-1.6, 0.0, 1.4), 0.0, "DoorFrame_Flat_Brick.gltf", "Door_2_Flat.gltf")
    _add_gable_roof(parts, "tg_r", -0.6, -0.6, 3.0, 4, 4, 90.0)
    parts.append(_part("tg_port", "medieval_village", "Guild_TunnelPortal.glb", (2.15, 0.0, 0.75), 90.0, scale=0.88, sub="yard"))
    parts.append(_part("tg_pick", "fantasy_props", "Pickaxe_Bronze.gltf", (-1.2, 0.42, 2.3), rot=(0.0, 18.0, 72.0), sub="yard"))
    parts.append(_part("tg_rp", "fantasy_props", "Rope_2.gltf", (0.2, 0.0, 2.4), 0.0, sub="yard"))
    parts.append(_part("tg_bkt", "fantasy_props", "Bucket_Metal.gltf", (1.2, 0.0, 2.35), 0.0, sub="yard"))
    parts.append(_part("tg_bn", "fantasy_props", "Banner_1.gltf", (-2.6, 1.65, 1.45), 0.0, scale=0.9, sub="heraldry"))
    return _make_bp("tunnelers_guild", "Tunnelers Guild", "5x5 sappers & tunnelers guildhall with shored tunnel portal, pickaxes, and rope.", "military", 5, 5, parts)


def make_archery_target() -> dict[str, Any]:
    parts = [
        _part("at_main", "medieval_village", "Archery_TargetStand.glb", (0.0, 0.0, 0.0), 0.0, scale=0.92, sub="prop"),
    ]
    return _make_bp("archery_target", "Archery Target", "1x1 straw bullseye easel target for barracks training yard.", "military", 1, 1, parts, sprite_mode="prop", icon=False)


def make_melee_target() -> dict[str, Any]:
    parts = [
        _part("mt_dum", "fantasy_props", "Dummy.gltf", (0.0, 0.0, 0.0), 0.0, scale=0.95, sub="prop"),
    ]
    return _make_bp("melee_target", "Melee Target Dummy", "1x1 wooden combat training dummy for barracks training yard.", "military", 1, 1, parts, sprite_mode="prop", icon=False)


def make_stockpile_base() -> dict[str, Any]:
    parts = [
        _part("sp_pad", "medieval_village", "Stockpile_Platform.glb", (0.0, 0.0, 0.0), 0.0, sub="foundation", cast_shadow=False),
    ]
    return _make_bp("stockpile", "Stockpile", "5x5 stone-and-timber stockpile yard holding four 2x2 resource pile pads.", "stockpile", 5, 5, parts, icon=True)


def build_all() -> list[tuple[Path, dict[str, Any]]]:
    items: list[tuple[str, dict[str, Any]]] = [
        ("workshops", make_blacksmith()),
        ("workshops", make_armorer()),
        ("workshops", make_armoury()),
        ("workshops", make_fletcher()),
        ("workshops", make_poleturner()),
        ("workshops", make_tanner()),
        ("workshops", make_bakery()),
        ("workshops", make_brewery()),
        ("extraction", make_woodcutter_hut()),
        ("extraction", make_hunter_hut()),
        ("extraction", make_quarry()),
        ("extraction", make_mine()),
        ("extraction", make_ox_tether()),
        ("extraction", make_pitch_rig()),
        ("agriculture", make_wheat_farm()),
        ("agriculture", make_hops_farm()),
        ("agriculture", make_dairy_farm()),
        ("agriculture", make_orchard()),
        ("military", make_barracks()),
        ("military", make_stone_barracks()),
        ("military", make_stable()),
        ("military", make_engineers_guild()),
        ("military", make_tunnelers_guild()),
        ("military", make_archery_target()),
        ("military", make_melee_target()),
        ("stockpile", make_stockpile_base()),
    ]
    for i in range(1, 9):
        items.append(("agriculture", make_windmill_frame(i)))

    written: list[tuple[Path, dict[str, Any]]] = []
    for subdir, bp in items:
        out_path = PREFABS_ROOT / subdir / f"{bp['id']}.json"
        errs = lr.validate_blueprint(bp, out_path)
        if errs:
            raise ValueError(f"Validation failed for {bp['id']}:\n  - " + "\n  - ".join(errs))
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(bp, indent=2) + "\n", encoding="utf-8")
        written.append((out_path, bp))
    return written


def main() -> int:
    written = build_all()
    total_sprites = sum(len(bp["layers"]) for _, bp in written)
    print(f"Generated & validated {len(written)} Phase 6 blueprints ({total_sprites} sprites) under {PREFABS_ROOT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
