#!/usr/bin/env python3
"""Generate deterministic Phase 5 village building blueprints (21 prefabs -> 26 sprites).

Categories:
- assets/prefabs/buildings/housing/    (house_1, house_2, flat, residence, big_residence, saxon_hall)
- assets/prefabs/buildings/civic/      (inn, apothecary, market, granary) — all with exterior + interior cutaway
- assets/prefabs/buildings/religion/   (chapel [ext+int], church [ext], cathedral [ext])
- assets/prefabs/buildings/amenities/  (well, campfire, campfire_lit, maypole, shrine_1, shrine_2, banner_1, banner_2)

All blueprints validate strictly against ligature_rules.validate_blueprint() and verify
projected horizontal bounds so building-mode strips (32*N - 2 px) never clip roofs or eaves.

Usage:
    .venv/bin/python scripts/quaternius/generate_phase5_blueprints.py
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
    scale: float | list[float] = 1.0,
    layers: list[str] | None = None,
    sub: str = "structure",
    **extra: Any,
) -> dict[str, Any]:
    d: dict[str, Any] = {
        "id": pid,
        "pack": pack,
        "asset": asset,
        "position": [round(float(pos[0]), 4), round(float(pos[1]), 4), round(float(pos[2]), 4)],
        "rotation_deg": [0.0, round(float(rot_y), 3), 0.0],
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
    sub_floor: str = "floors",
    sub_walls: str = "walls",
    include_back_corner_only_in_int: bool = False,
) -> tuple[float, float, float, float]:
    """Assemble a grid-locked rectangular room (2.0 m cells). Returns (x0, x1, z0, z1)."""
    x0, x1 = cx - nx, cx + nx
    z0, z1 = cz - nz, cz + nz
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
                        (x0 + 1.0 + 2.0 * ix, y_base, z0 + 1.0 + 2.0 * iz),
                        layers=fl_l,
                        sub=sub_floor,
                    )
                )

    fz = front_z_walls if front_z_walls is not None else [wall_straight] * nx
    fx = front_x_walls if front_x_walls is not None else [wall_straight] * nz
    bz = back_z_walls if back_z_walls is not None else [wall_straight] * nx
    bx = back_x_walls if back_x_walls is not None else [wall_straight] * nz

    # +Z front-left (rot_y=0)
    for ix, asset in enumerate(fz):
        if asset:
            parts.append(_part(f"{prefix}_wfz_{ix}", "medieval_village", asset, (x0 + 1.0 + 2.0 * ix, y_base, z1), 0.0, layers=wl_f, sub=sub_walls))
    # +X front-right (rot_y=90)
    for iz, asset in enumerate(fx):
        if asset:
            parts.append(_part(f"{prefix}_wfx_{iz}", "medieval_village", asset, (x1, y_base, z0 + 1.0 + 2.0 * iz), 90.0, layers=wl_f, sub=sub_walls))
    # -Z back-right (rot_y=180)
    for ix, asset in enumerate(bz):
        if asset:
            parts.append(_part(f"{prefix}_wbz_{ix}", "medieval_village", asset, (x0 + 1.0 + 2.0 * ix, y_base, z0), 180.0, layers=wl_b, sub=sub_walls))
    # -X back-left (rot_y=-90)
    for iz, asset in enumerate(bx):
        if asset:
            parts.append(_part(f"{prefix}_wbx_{iz}", "medieval_village", asset, (x0, y_base, z0 + 1.0 + 2.0 * iz), -90.0, layers=wl_b, sub=sub_walls))

    if corner_asset:
        c_nw = wl_b
        c_front = wl_f
        c_side = wl_f if include_back_corner_only_in_int else wl_b
        parts.append(_part(f"{prefix}_c_nw", "medieval_village", corner_asset, (x0, y_base, z0), 0.0, layers=c_nw, sub=sub_walls))
        parts.append(_part(f"{prefix}_c_sw", "medieval_village", corner_asset, (x0, y_base, z1), 0.0, layers=c_side, sub=sub_walls))
        parts.append(_part(f"{prefix}_c_ne", "medieval_village", corner_asset, (x1, y_base, z0), 0.0, layers=c_side, sub=sub_walls))
        parts.append(_part(f"{prefix}_c_se", "medieval_village", corner_asset, (x1, y_base, z1), 0.0, layers=c_front, sub=sub_walls))

    return x0, x1, z0, z1


def _add_door(
    parts: list[dict[str, Any]],
    pid: str,
    pos: tuple[float, float, float],
    rot_y: float,
    frame_asset: str = "DoorFrame_Flat_WoodDark.gltf",
    door_asset: str = "Door_1_Flat.gltf",
    layers: list[str] | None = None,
    sub: str = "walls",
) -> None:
    l = layers if layers is not None else EXT
    parts.append(_part(f"{pid}_frame", "medieval_village", frame_asset, pos, rot_y, layers=l, sub=sub))
    parts.append(
        _part(
            f"{pid}_leaf",
            "medieval_village",
            door_asset,
            pos,
            rot_y,
            layers=l,
            sub=sub,
            auto_compensate_pivot=True,
            door_open_deg=0.0,
        )
    )


def _add_window(
    parts: list[dict[str, Any]],
    pid: str,
    pos: tuple[float, float, float],
    rot_y: float,
    window_asset: str = "Window_Wide_Flat1.gltf",
    shutter_asset: str | None = "WindowShutters_Wide_Flat_Open.gltf",
    layers: list[str] | None = None,
    sub: str = "walls",
) -> None:
    l = layers if layers is not None else EXT
    parts.append(_part(f"{pid}_win", "medieval_village", window_asset, pos, rot_y, layers=l, sub=sub))
    if shutter_asset:
        parts.append(_part(f"{pid}_shut", "medieval_village", shutter_asset, pos, rot_y, layers=l, sub=sub))


def _add_gable_roof(
    parts: list[dict[str, Any]],
    prefix: str,
    cx: float,
    cz: float,
    y_roof: float,
    w_m: int,
    l_m: int,
    rot_y: float = 0.0,
    layers: list[str] | None = None,
    sub: str = "roof",
    scale: float = 1.0,
) -> None:
    """Place Roof_RoundTiles_{w}x{l} + matching Roof_Front_Brick{w} gables on both ends."""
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
            sub=sub,
            auto_compensate_pivot=True,
        )
    )
    gable_asset = f"Roof_Front_Brick{w_m}.gltf"
    half_l = (l_m * 0.5) * scale
    if abs(rot_y) < 1e-3 or abs(abs(rot_y) - 180.0) < 1e-3:
        parts.append(_part(f"{prefix}_gb_a", "medieval_village", gable_asset, (cx, y_roof, cz + half_l), 0.0, scale=scale, layers=l, sub=sub))
        parts.append(_part(f"{prefix}_gb_b", "medieval_village", gable_asset, (cx, y_roof, cz - half_l), 180.0, scale=scale, layers=l, sub=sub))
    else:
        parts.append(_part(f"{prefix}_gb_a", "medieval_village", gable_asset, (cx + half_l, y_roof, cz), 90.0, scale=scale, layers=l, sub=sub))
        parts.append(_part(f"{prefix}_gb_b", "medieval_village", gable_asset, (cx - half_l, y_roof, cz), -90.0, scale=scale, layers=l, sub=sub))


def _make_blueprint(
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
    pp_overrides: dict[str, Any] | None = None,
) -> dict[str, Any]:
    pp = _default_pp(preserve_shadow=(sprite_mode == "prop"))
    if pp_overrides:
        pp.update(pp_overrides)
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
        "postprocess": pp,
        "team_color_materials": team_mats if team_mats is not None else ["MI_Banner"],
        "parts": parts,
    }


# ---------------------------------------------------------------------------
# HOUSING (4x4 residential progression + 7x7 SaxonHall)
# ---------------------------------------------------------------------------

def make_house_1() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "h1", -0.8, -0.8, 2, 2, 0.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_Straight.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Flat.gltf", "Wall_Plaster_Window_Wide_Flat.gltf"],
        front_x_walls=["Wall_Plaster_Straight.gltf", "Wall_Plaster_Window_Wide_Flat.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    _add_door(parts, "h1_door", (-1.8, 0.0, 1.2), 0.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf")
    _add_window(parts, "h1_wfz", (0.2, 0.0, 1.2), 0.0)
    _add_window(parts, "h1_wfx", (1.2, 0.0, 0.2), 90.0)
    _add_gable_roof(parts, "h1_g", -0.8, -0.8, 3.0, 4, 4, 0.0)
    parts.append(_part("h1_chimney", "medieval_village", "Prop_Chimney.gltf", (-2.05, 2.85, -1.65), sub="roof"))
    # Cozy fenced yard
    parts.append(_part("h1_step1", "stylized_nature", "RockPath_Square_Wide.gltf", (-1.8, 0.0, 2.15), scale=0.85, sub="yard", cast_shadow=False))
    parts.append(_part("h1_step2", "stylized_nature", "RockPath_Square_Small_1.gltf", (-1.7, 0.0, 3.15), scale=0.82, sub="yard", cast_shadow=False))
    parts.append(_part("h1_fence_e1", "medieval_village", "Prop_WoodenFence_Single.gltf", (2.65, 0.0, 0.1), 90.0, scale=0.92, sub="yard"))
    parts.append(_part("h1_fence_e2", "medieval_village", "Prop_WoodenFence_Single.gltf", (2.65, 0.0, 1.9), 90.0, scale=0.92, sub="yard"))
    parts.append(_part("h1_fence_s1", "medieval_village", "Prop_WoodenFence_Single.gltf", (1.7, 0.0, 2.8), 0.0, scale=0.92, sub="yard"))
    parts.append(_part("h1_fence_s2", "medieval_village", "Prop_WoodenFence_Single.gltf", (-0.1, 0.0, 2.8), 0.0, scale=0.92, sub="yard"))
    parts.append(_part("h1_barrel", "fantasy_props", "Barrel_Apples.gltf", (1.85, 0.0, 0.6), sub="yard"))
    parts.append(_part("h1_crate", "medieval_village", "Prop_Crate.gltf", (1.95, 0.0, -0.55), 14.0, scale=0.72, sub="yard"))
    return _make_blueprint("house_1", "Village Hovel (Plaster)", "4x4 half-timbered plaster hovel with fenced yard.", "housing", 4, 4, parts)


def make_house_2() -> dict[str, Any]:
    parts: list[dict[str, Any]] = []
    _add_room(
        parts, "h2", -0.6, -0.6, 2, 2, 0.0,
        floor_asset="Floor_UnevenBrick.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_Exterior_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Window_Wide_Round.gltf", "Wall_UnevenBrick_Door_Round.gltf"],
        front_x_walls=["Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    _add_door(parts, "h2_door", (0.4, 0.0, 1.4), 0.0, "DoorFrame_Round_Brick.gltf", "Door_2_Round.gltf")
    _add_window(parts, "h2_wfz", (-1.6, 0.0, 1.4), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_window(parts, "h2_wfx", (1.4, 0.0, 0.4), 90.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf")
    _add_gable_roof(parts, "h2_g", -0.6, -0.6, 3.0, 4, 4, 90.0)
    parts.append(_part("h2_chimney", "medieval_village", "Prop_Chimney2.gltf", (-1.85, 2.8, -1.6), sub="roof"))
    parts.append(_part("h2_vine", "medieval_village", "Prop_Vine4.gltf", (1.52, 1.7, -1.5), 90.0, sub="yard"))
    parts.append(_part("h2_step", "stylized_nature", "RockPath_Round_Wide.gltf", (0.4, 0.0, 2.25), scale=0.85, sub="yard", cast_shadow=False))
    parts.append(_part("h2_wood_barrel", "fantasy_props", "Barrel.gltf", (-2.0, 0.0, 2.15), sub="yard"))
    parts.append(_part("h2_farm_crate", "fantasy_props", "FarmCrate_Carrot.gltf", (-1.1, 0.0, 2.2), 12.0, scale=1.0, sub="yard"))
    parts.append(_part("h2_fence1", "medieval_village", "Prop_WoodenFence_Extension1.gltf", (2.4, 0.0, 0.4), 90.0, scale=0.92, sub="yard"))
    parts.append(_part("h2_fence2", "medieval_village", "Prop_WoodenFence_Single.gltf", (1.5, 0.0, 2.9), 0.0, scale=0.9, sub="yard"))
    return _make_blueprint("house_2", "Village Hovel (Brick)", "4x4 stone-and-brick peasant cottage variation.", "housing", 4, 4, parts)


def make_flat() -> dict[str, Any]:
    """Tier 2 residential rowhouse/duplex (4x4 footprint, 2 stories brick+plaster)."""
    parts: list[dict[str, Any]] = []
    # Ground floor (2x2 brick base)
    _add_room(
        parts, "fl_g", -0.35, -0.35, 2, 2, 0.0,
        floor_asset="Floor_Brick.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_Exterior_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Door_Flat.gltf", "Wall_UnevenBrick_Window_Wide_Flat.gltf"],
        front_x_walls=["Wall_UnevenBrick_Door_Flat.gltf", "Wall_UnevenBrick_Window_Wide_Flat.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    _add_door(parts, "fl_d1", (-1.35, 0.0, 1.65), 0.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf")
    _add_window(parts, "fl_w1", (0.65, 0.0, 1.65), 0.0)
    _add_door(parts, "fl_d2", (1.65, 0.0, -1.35), 90.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf")
    _add_window(parts, "fl_w2", (1.65, 0.0, 0.65), 90.0)
    # Second story (plaster timber-framed)
    _add_room(
        parts, "fl_u", -0.35, -0.35, 2, 2, 3.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_WoodGrid.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Window_Wide_Flat.gltf", "Wall_Plaster_Window_Wide_Flat2.gltf"],
        front_x_walls=["Wall_Plaster_WoodGrid.gltf", "Wall_Plaster_Window_Wide_Flat.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    _add_window(parts, "fl_uw1", (-1.35, 3.0, 1.65), 0.0)
    _add_window(parts, "fl_uw2", (0.65, 3.0, 1.65), 0.0, "Window_Wide_Flat1.gltf", "WindowShutters_Wide_Flat_Closed.gltf")
    _add_window(parts, "fl_uw3", (1.65, 3.0, 0.65), 90.0)
    # Slight trim overhang between stories
    parts.append(_part("fl_trim_z1", "medieval_village", "Prop_ExteriorBorder_Straight1.gltf", (-1.35, 2.94, 1.62), 0.0, scale=[1.0, 1.0, 0.36]))
    parts.append(_part("fl_trim_z2", "medieval_village", "Prop_ExteriorBorder_Straight1.gltf", (0.65, 2.94, 1.62), 0.0, scale=[1.0, 1.0, 0.36]))
    parts.append(_part("fl_trim_x1", "medieval_village", "Prop_ExteriorBorder_Straight1.gltf", (1.62, 2.94, -1.35), 90.0, scale=[1.0, 1.0, 0.36]))
    parts.append(_part("fl_trim_x2", "medieval_village", "Prop_ExteriorBorder_Straight1.gltf", (1.62, 2.94, 0.65), 90.0, scale=[1.0, 1.0, 0.36]))

    _add_gable_roof(parts, "fl_g", -0.35, -0.35, 6.0, 4, 4, 0.0)
    parts.append(_part("fl_ch", "medieval_village", "Prop_Chimney.gltf", (-1.65, 5.75, -1.15), sub="roof"))
    parts.append(_part("fl_step", "stylized_nature", "RockPath_Square_Wide.gltf", (-1.35, 0.0, 2.45), scale=0.85, sub="yard", cast_shadow=False))
    parts.append(_part("fl_barrel", "fantasy_props", "Barrel.gltf", (2.15, 0.0, -0.35), sub="yard"))
    parts.append(_part("fl_crate", "medieval_village", "Prop_Crate.gltf", (2.15, 0.0, 1.45), 10.0, scale=0.72, sub="yard"))
    return _make_blueprint("flat", "Medieval Flat (Duplex)", "4x4 two-story brick-and-timber townhouse.", "housing", 4, 4, parts)


def make_residence() -> dict[str, Any]:
    """Tier 3 residential townhouse (4x4 footprint, 2 stories + balcony + dormer)."""
    parts: list[dict[str, Any]] = []
    # Ground floor 2x2 brick base
    _add_room(
        parts, "res_g", -0.3, -0.3, 2, 2, 0.0,
        floor_asset="Floor_Brick.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Door_Round.gltf", "Wall_UnevenBrick_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_UnevenBrick_Window_Wide_Round.gltf", "Wall_UnevenBrick_Straight.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    _add_door(parts, "res_d", (-1.3, 0.0, 1.7), 0.0, "DoorFrame_Round_WoodDark.gltf", "Door_2_Round.gltf")
    _add_window(parts, "res_w1", (0.7, 0.0, 1.7), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_window(parts, "res_w2", (1.7, 0.0, -1.3), 90.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    # Upper story 2x2 plaster + half-timbered wood grid with balcony
    _add_room(
        parts, "res_u", -0.3, -0.3, 2, 2, 3.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_WoodGrid.gltf",
        corner_asset="Corner_ExteriorWide_Wood.gltf",
        front_z_walls=["Wall_Plaster_Door_Flat.gltf", "Wall_Plaster_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_Plaster_Window_Wide_Round.gltf", "Wall_Plaster_Window_Thin_Round.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    _add_door(parts, "res_ud", (-1.3, 3.0, 1.7), 0.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf")
    _add_window(parts, "res_uw1", (0.7, 3.0, 1.7), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_window(parts, "res_uw2", (1.7, 3.0, -1.3), 90.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_window(parts, "res_uw3", (1.7, 3.0, 0.7), 90.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf")
    # Balcony along front-left wall
    parts.append(_part("res_bal1", "medieval_village", "Balcony_Simple_Straight.gltf", (-1.3, 2.95, 1.7), 0.0, sub="walls"))
    parts.append(_part("res_bal2", "medieval_village", "Balcony_Simple_Straight.gltf", (0.7, 2.95, 1.7), 0.0, sub="walls"))
    parts.append(_part("res_bal_fl1", "medieval_village", "Floor_WoodDark_Half1.gltf", (-1.3, 2.96, 2.2), 0.0, scale=[1.0, 1.0, 0.55], sub="walls"))
    parts.append(_part("res_bal_fl2", "medieval_village", "Floor_WoodDark_Half1.gltf", (0.7, 2.96, 2.2), 0.0, scale=[1.0, 1.0, 0.55], sub="walls"))

    _add_gable_roof(parts, "res_g", -0.3, -0.3, 6.0, 4, 4, 0.0)
    parts.append(_part("res_dormer", "medieval_village", "Roof_Dormer_RoundTile.gltf", (0.65, 6.65, -0.3), 0.0, scale=0.82, sub="roof"))
    parts.append(_part("res_ch", "medieval_village", "Prop_Chimney2.gltf", (-1.6, 5.75, -1.35), sub="roof"))
    parts.append(_part("res_lan", "fantasy_props", "Lantern_Wall.gltf", (-0.1, 1.45, 1.85), 0.0, scale=0.75, sub="walls"))
    parts.append(_part("res_step", "stylized_nature", "RockPath_Square_Wide.gltf", (-1.3, 0.0, 2.55), scale=0.85, sub="yard", cast_shadow=False))
    parts.append(_part("res_fence", "medieval_village", "Prop_WoodenFence_Single.gltf", (2.6, 0.0, 0.7), 90.0, scale=0.95, sub="yard"))
    return _make_blueprint("residence", "Town Residence", "4x4 two-story residence with balcony and dormer.", "housing", 4, 4, parts)


def make_big_residence() -> dict[str, Any]:
    """Tier 4 grand townhouse (4x4 footprint, 3 stories + tall turret spire)."""
    parts: list[dict[str, Any]] = []
    # Ground floor (2x2 brick base shifted slightly left/back for corner turret balance)
    _add_room(
        parts, "br_g", -0.35, -0.35, 2, 2, 0.0,
        floor_asset="Floor_Brick.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Door_Round.gltf", "Wall_UnevenBrick_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_UnevenBrick_Window_Wide_Round.gltf", "Wall_UnevenBrick_Window_Wide_Flat.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    _add_door(parts, "br_d", (-1.35, 0.0, 1.65), 0.0, "DoorFrame_Round_Brick.gltf", "Door_4_Round.gltf")
    _add_window(parts, "br_gw1", (0.65, 0.0, 1.65), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_window(parts, "br_gw2", (1.65, 0.0, -1.35), 90.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_window(parts, "br_gw3", (1.65, 0.0, 0.65), 90.0)
    # 2nd story
    _add_room(
        parts, "br_u1", -0.35, -0.35, 2, 2, 3.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_WoodGrid.gltf",
        corner_asset="Corner_ExteriorWide_Wood.gltf",
        front_z_walls=["Wall_Plaster_Window_Wide_Round.gltf", "Wall_Plaster_Door_Flat.gltf"],
        front_x_walls=["Wall_Plaster_Window_Wide_Round.gltf", "Wall_Plaster_Window_Wide_Round.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    _add_window(parts, "br_u1w1", (-1.35, 3.0, 1.65), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_door(parts, "br_u1d", (0.65, 3.0, 1.65), 0.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf")
    _add_window(parts, "br_u1w2", (1.65, 3.0, -1.35), 90.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_window(parts, "br_u1w3", (1.65, 3.0, 0.65), 90.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    parts.append(_part("br_bal", "medieval_village", "Balcony_Cross_Straight.gltf", (0.65, 2.95, 1.65), 0.0, sub="walls"))
    parts.append(_part("br_bal_fl", "medieval_village", "Floor_WoodDark_Half1.gltf", (0.65, 2.96, 2.15), 0.0, scale=[1.0, 1.0, 0.55], sub="walls"))
    # 3rd story
    _add_room(
        parts, "br_u2", -0.35, -0.35, 2, 2, 6.0,
        floor_asset="Floor_WoodLight.gltf",
        wall_straight="Wall_Plaster_WoodGrid.gltf",
        corner_asset="Corner_ExteriorWide_Wood.gltf",
        front_z_walls=["Wall_Plaster_Window_Wide_Flat.gltf", "Wall_Plaster_Window_Wide_Flat2.gltf"],
        front_x_walls=["Wall_Plaster_Window_Thin_Round.gltf", "Wall_Plaster_Window_Wide_Flat.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    _add_window(parts, "br_u2w1", (-1.35, 6.0, 1.65), 0.0)
    _add_window(parts, "br_u2w2", (0.65, 6.0, 1.65), 0.0)
    _add_window(parts, "br_u2w3", (1.65, 6.0, -1.35), 90.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf")
    _add_window(parts, "br_u2w4", (1.65, 6.0, 0.65), 90.0)
    # Main roof + slender ridge spirelet & twin chimneys
    _add_gable_roof(parts, "br_g", -0.35, -0.35, 9.0, 4, 4, 0.0)
    parts.append(_part("br_spire", "medieval_village", "Roof_Tower_RoundTiles.gltf", (-1.15, 9.85, -1.15), 0.0, scale=0.46, sub="roof"))
    parts.append(_part("br_ch1", "medieval_village", "Prop_Chimney.gltf", (0.95, 8.75, -1.35), sub="roof"))
    parts.append(_part("br_ch2", "medieval_village", "Prop_Chimney2.gltf", (-1.65, 8.75, 0.75), scale=0.9, sub="roof"))
    parts.append(_part("br_banner", "fantasy_props", "Banner_1.gltf", (1.72, 4.9, -0.35), 0.0, scale=0.82, sub="walls"))
    parts.append(_part("br_fence1", "medieval_village", "Prop_MetalFence_Simple.gltf", (2.55, 0.0, 1.55), 90.0, scale=[0.85, 0.55, 1.0], sub="yard"))
    parts.append(_part("br_fence2", "medieval_village", "Prop_MetalFence_Simple.gltf", (1.55, 0.0, 2.55), 0.0, scale=[0.85, 0.55, 1.0], sub="yard"))
    return _make_blueprint("big_residence", "Grand Townhouse", "4x4 three-story burgher residence with spirelet and balcony.", "housing", 4, 4, parts)


def make_saxon_hall() -> dict[str, Any]:
    """7x7 (14x14 m) Saxon great hall with flanking timber wings, banners, and palisade yard."""
    parts: list[dict[str, Any]] = []
    # Cobblestone courtyard base
    for ix in range(-2, 3):
        for iz in range(-2, 3):
            parts.append(_part(f"sh_yard_{ix}_{iz}", "medieval_village", "Floor_UnevenBrick.gltf", (ix * 2.0, -0.02, iz * 2.0), layers=EXT, sub="courtyard", cast_shadow=False))

    # Main great hall core: 4x3 cells (8x6 m) centered at (-0.6, -1.2)
    _add_room(
        parts, "sh_g", -0.6, -1.2, 4, 3, 0.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Window_Wide_Round.gltf", "Wall_UnevenBrick_Door_Round.gltf", "Wall_UnevenBrick_Door_Round.gltf", "Wall_UnevenBrick_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Window_Wide_Round.gltf", "Wall_UnevenBrick_Straight.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    # Grand double arched timber doors facing front-left (+Z)
    _add_door(parts, "sh_d1", (-1.6, 0.0, 1.8), 0.0, "DoorFrame_Round_WoodDark.gltf", "Door_4_Round.gltf")
    _add_door(parts, "sh_d2", (0.4, 0.0, 1.8), 0.0, "DoorFrame_Round_WoodDark.gltf", "Door_4_Round.gltf")
    _add_window(parts, "sh_gw1", (-3.6, 0.0, 1.8), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_window(parts, "sh_gw2", (2.4, 0.0, 1.8), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_window(parts, "sh_gw3", (3.4, 0.0, -1.2), 90.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    # Upper timber hall story
    _add_room(
        parts, "sh_u", -0.6, -1.2, 4, 3, 3.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_WoodGrid.gltf",
        corner_asset="Corner_ExteriorWide_Wood.gltf",
        front_z_walls=["Wall_Plaster_Window_Thin_Round.gltf", "Wall_Plaster_Window_Wide_Round.gltf", "Wall_Plaster_Window_Wide_Round.gltf", "Wall_Plaster_Window_Thin_Round.gltf"],
        front_x_walls=["Wall_Plaster_WoodGrid.gltf", "Wall_Plaster_Window_Wide_Round.gltf", "Wall_Plaster_WoodGrid.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    _add_window(parts, "sh_uw1", (-3.6, 3.0, 1.8), 0.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf")
    _add_window(parts, "sh_uw2", (-1.6, 3.0, 1.8), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_window(parts, "sh_uw3", (0.4, 3.0, 1.8), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    _add_window(parts, "sh_uw4", (2.4, 3.0, 1.8), 0.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf")
    _add_window(parts, "sh_uw5", (3.4, 3.0, -1.2), 90.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf")
    # Main roof (Roof_RoundTiles_8x6 does not exist -> use 8x8 scaled cleanly on Z, OR rotate 6x8 by 90 deg!)
    _add_gable_roof(parts, "sh_main", -0.6, -1.2, 6.0, 6, 8, 90.0)
    # Center crossing gable turret ridge
    parts.append(_part("sh_turret_roof", "medieval_village", "Roof_Tower_RoundTiles.gltf", (-0.6, 6.6, -1.2), 0.0, scale=0.68, sub="roof"))
    parts.append(_part("sh_ch1", "medieval_village", "Prop_Chimney2.gltf", (-3.8, 5.7, -2.5), scale=1.1, sub="roof"))
    parts.append(_part("sh_ch2", "medieval_village", "Prop_Chimney.gltf", (2.6, 5.7, -2.5), scale=1.05, sub="roof"))
    # Exterior stairs + flanked heraldry banners (MI_Banner team mask!)
    parts.append(_part("sh_step1", "medieval_village", "Stairs_Exterior_Straight_Center.gltf", (-1.6, 0.0, 2.8), 0.0, scale=[1.0, 0.42, 0.85], sub="yard"))
    parts.append(_part("sh_step2", "medieval_village", "Stairs_Exterior_Straight_Center.gltf", (0.4, 0.0, 2.8), 0.0, scale=[1.0, 0.42, 0.85], sub="yard"))
    parts.append(_part("sh_b1", "fantasy_props", "Banner_1.gltf", (-2.6, 2.8, 2.0), -90.0, scale=1.05, sub="heraldry"))
    parts.append(_part("sh_b2", "fantasy_props", "Banner_1.gltf", (1.4, 2.8, 2.0), -90.0, scale=1.05, sub="heraldry"))
    parts.append(_part("sh_lan1", "fantasy_props", "Lantern_Wall.gltf", (-2.6, 1.5, 1.9), 0.0, scale=0.9, sub="yard"))
    parts.append(_part("sh_lan2", "fantasy_props", "Lantern_Wall.gltf", (1.4, 1.5, 1.9), 0.0, scale=0.9, sub="yard"))
    # Low timber palisade fence enclosing courtyard corners
    for i, px in enumerate((-4.6, -2.6, 2.8)):
        parts.append(_part(f"sh_fs_{i}", "medieval_village", "Prop_WoodenFence_Single.gltf", (px, 0.0, 5.4), 0.0, scale=0.96, sub="yard"))
    for i, pz in enumerate((-3.2, -1.2, 0.8, 2.8, 4.4)):
        parts.append(_part(f"sh_fe_{i}", "medieval_village", "Prop_WoodenFence_Single.gltf", (5.2, 0.0, pz), 90.0, scale=0.95, sub="yard"))
    # Supply barrels & cart in right yard
    parts.append(_part("sh_wagon", "medieval_village", "Prop_Wagon.gltf", (4.35, 0.0, 2.2), 180.0, scale=0.72, sub="yard"))
    parts.append(_part("sh_bar1", "fantasy_props", "Barrel.gltf", (-3.8, 0.0, 3.3), sub="yard"))
    parts.append(_part("sh_bar2", "fantasy_props", "Barrel_Apples.gltf", (-3.0, 0.0, 3.65), sub="yard"))
    parts.append(_part("sh_crate", "medieval_village", "Prop_Crate.gltf", (-3.9, 0.0, 4.35), 14.0, scale=0.82, sub="yard"))
    return _make_blueprint("saxon_hall", "Saxon Great Hall", "7x7 lord's hall with brick lower story, timber hall, banners, and fenced courtyard.", "housing", 7, 7, parts, sun_el=46.0)


# ---------------------------------------------------------------------------
# CIVIC / TAVERN / MARKET / GRANARY (ALL with exterior + interior cutaways)
# ---------------------------------------------------------------------------

def make_inn() -> dict[str, Any]:
    """5x5 tavern with furnished interior cutaway (tables, benches, barrels, mugs, candles)."""
    parts: list[dict[str, Any]] = []
    # Ground floor 3x3 cells (6x6 m) centered at (-0.6, -0.6)
    _add_room(
        parts, "inn_g", -0.6, -0.6, 3, 3, 0.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Window_Wide_Round.gltf", "Wall_UnevenBrick_Door_Round.gltf", "Wall_UnevenBrick_Window_Wide_Round.gltf"],
        front_x_walls=["Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Window_Wide_Round.gltf", "Wall_UnevenBrick_Window_Wide_Flat.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "inn_d", (-0.6, 0.0, 2.4), 0.0, "DoorFrame_Round_WoodDark.gltf", "Door_2_Round.gltf", layers=EXT)
    _add_window(parts, "inn_gw1", (-2.6, 0.0, 2.4), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf", layers=EXT)
    _add_window(parts, "inn_gw2", (1.4, 0.0, 2.4), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf", layers=EXT)
    _add_window(parts, "inn_gw3", (2.4, 0.0, -0.6), 90.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf", layers=EXT)
    _add_window(parts, "inn_gw4", (2.4, 0.0, 1.4), 90.0, layers=EXT)
    # Upper floor 3x3 plaster (EXT only so interior cuts away cleanly)
    _add_room(
        parts, "inn_u", -0.6, -0.6, 3, 3, 3.0,
        floor_asset="Floor_WoodDark.gltf",
        wall_straight="Wall_Plaster_WoodGrid.gltf",
        corner_asset="Corner_ExteriorWide_Wood.gltf",
        front_z_walls=["Wall_Plaster_Window_Wide_Flat.gltf", "Wall_Plaster_Window_Wide_Round.gltf", "Wall_Plaster_Window_Wide_Flat.gltf"],
        front_x_walls=["Wall_Plaster_WoodGrid.gltf", "Wall_Plaster_Window_Wide_Round.gltf", "Wall_Plaster_Window_Wide_Flat.gltf"],
        wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
    )
    _add_window(parts, "inn_uw1", (-2.6, 3.0, 2.4), 0.0, layers=EXT)
    _add_window(parts, "inn_uw2", (-0.6, 3.0, 2.4), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf", layers=EXT)
    _add_window(parts, "inn_uw3", (1.4, 3.0, 2.4), 0.0, layers=EXT)
    _add_window(parts, "inn_uw4", (2.4, 3.0, -0.6), 90.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf", layers=EXT)
    _add_gable_roof(parts, "inn_r", -0.6, -0.6, 6.0, 6, 6, 0.0, layers=EXT)
    parts.append(_part("inn_dorm", "medieval_village", "Roof_Dormer_RoundTile.gltf", (0.75, 6.9, -0.6), 0.0, scale=0.88, layers=EXT, sub="roof"))
    parts.append(_part("inn_chim", "medieval_village", "Prop_Chimney2.gltf", (-2.55, 5.75, -2.55), scale=1.05, layers=EXT, sub="roof"))
    parts.append(_part("inn_sign", "fantasy_props", "Banner_2.gltf", (2.48, 2.55, 1.35), 0.0, scale=0.9, layers=EXT, sub="signage"))
    parts.append(_part("inn_lan", "fantasy_props", "Lantern_Wall.gltf", (0.45, 1.5, 2.5), 0.0, scale=0.85, layers=EXT, sub="signage"))

    # Exterior beer garden
    parts.append(_part("inn_ext_bar1", "fantasy_props", "Barrel_Holder.gltf", (3.25, 0.0, -1.6), 90.0, scale=0.9, layers=BOTH, sub="yard"))
    parts.append(_part("inn_ext_bar2", "fantasy_props", "Barrel_Apples.gltf", (3.25, 0.0, 0.25), layers=BOTH, sub="yard"))
    parts.append(_part("inn_ext_tbl", "fantasy_props", "Table_Large.gltf", (-1.8, 0.0, 3.35), 0.0, scale=0.58, layers=BOTH, sub="yard"))
    parts.append(_part("inn_ext_bch", "fantasy_props", "Bench.gltf", (-1.8, 0.0, 3.85), 0.0, scale=0.56, layers=BOTH, sub="yard"))
    parts.append(_part("inn_ext_fence", "medieval_village", "Prop_WoodenFence_Single.gltf", (1.8, 0.0, 3.7), 0.0, scale=0.95, layers=BOTH, sub="yard"))

    # Interior cutaway furnishings (tavern common room)
    parts.append(_part("inn_i_tbl1", "fantasy_props", "Table_Large.gltf", (-1.35, 0.01, -0.35), 0.0, scale=0.72, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_b1a", "fantasy_props", "Bench.gltf", (-1.35, 0.01, -0.95), 0.0, scale=0.68, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_b1b", "fantasy_props", "Bench.gltf", (-1.35, 0.01, 0.25), 0.0, scale=0.68, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_tbl2", "fantasy_props", "Table_Large.gltf", (0.95, 0.01, 0.35), 90.0, scale=0.68, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_b2a", "fantasy_props", "Bench.gltf", (0.35, 0.01, 0.35), 90.0, scale=0.64, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_b2b", "fantasy_props", "Bench.gltf", (1.55, 0.01, 0.35), 90.0, scale=0.64, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_bar1", "fantasy_props", "Barrel_Holder.gltf", (-2.6, 0.01, -2.55), 0.0, scale=0.95, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_bar2", "fantasy_props", "Barrel.gltf", (-1.4, 0.01, -2.65), layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_bar3", "fantasy_props", "Barrel.gltf", (-0.65, 0.01, -2.65), layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_cauld", "fantasy_props", "Cauldron.gltf", (1.35, 0.01, -2.35), scale=0.92, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_cstand", "fantasy_props", "CandleStick_Stand.gltf", (0.35, 0.01, -2.55), layers=INT, sub="furnishings", include_in_icon=False))
    # Tableware mugs & candlesticks on table 1 (Table_Large height = 0.815 * 0.72 = 0.587 m)
    parts.append(_part("inn_i_mug1", "fantasy_props", "Mug.gltf", (-1.75, 0.587, -0.35), 25.0, scale=1.3, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_mug2", "fantasy_props", "Mug.gltf", (-1.15, 0.587, -0.45), 110.0, scale=1.3, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_c1", "fantasy_props", "CandleStick_Triple.gltf", (-1.42, 0.587, -0.32), 0.0, scale=1.0, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_mug3", "fantasy_props", "Mug.gltf", (0.95, 0.554, 0.10), 40.0, scale=1.3, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("inn_i_c2", "fantasy_props", "CandleStick.gltf", (0.95, 0.554, 0.58), 0.0, scale=1.25, layers=INT, sub="furnishings", include_in_icon=False))
    return _make_blueprint("inn", "Village Inn (Tavern)", "5x5 two-story medieval tavern with beer garden and furnished cutaway interior.", "civic", 5, 5, parts, layers=BOTH)


def make_apothecary() -> dict[str, Any]:
    """6x6 apothecary cottage & herb wing with furnished potion-lab cutaway interior."""
    parts: list[dict[str, Any]] = []
    # Main 3x3 apothecary hall (6x6 m) centered at (-1.2, -1.0)
    _add_room(
        parts, "ap_g", -1.2, -1.0, 3, 3, 0.0,
        floor_asset="Floor_WoodLight.gltf",
        wall_straight="Wall_Plaster_Straight.gltf",
        corner_asset="Corner_Exterior_Wood.gltf",
        front_z_walls=["Wall_Plaster_Window_Wide_Round.gltf", "Wall_Plaster_Door_Round.gltf", "Wall_Plaster_Straight.gltf"],
        front_x_walls=["Wall_Plaster_Window_Wide_Flat.gltf", "Wall_Plaster_Straight.gltf", "Wall_Plaster_Window_Thin_Round.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "ap_d", (-1.2, 0.0, 2.0), 0.0, "DoorFrame_Round_WoodDark.gltf", "Door_2_Round.gltf", layers=EXT)
    _add_window(parts, "ap_w1", (-3.2, 0.0, 2.0), 0.0, "Window_Wide_Round1.gltf", "WindowShutters_Wide_Round_Open.gltf", layers=EXT)
    _add_window(parts, "ap_w2", (1.8, 0.0, -2.0), 90.0, layers=EXT)
    _add_window(parts, "ap_w3", (1.8, 0.0, 0.0), 90.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf", layers=EXT)
    _add_gable_roof(parts, "ap_r", -1.2, -1.0, 3.0, 6, 6, 0.0, layers=EXT)
    parts.append(_part("ap_chim", "medieval_village", "Prop_Chimney.gltf", (-3.15, 2.9, -2.85), scale=1.08, layers=EXT, sub="roof"))
    parts.append(_part("ap_vine1", "medieval_village", "Prop_Vine1.gltf", (-4.32, 2.0, -0.5), -90.0, layers=EXT, sub="yard"))
    parts.append(_part("ap_vine2", "medieval_village", "Prop_Vine4.gltf", (1.92, 1.8, -0.9), 90.0, layers=EXT, sub="yard"))

    # Attached 2x2 herb drying shed wing (4x4 m) at (+1.8+1.2 = +2.6? Keep inside 6x6 = [-6,6]: center at (2.8, 1.0) -> x in [0.8..4.8]? No, share wall at x=1.8 -> wing 1x2? Let's place 2x2 centered at (2.8, -1.8) -> x in [0.8..4.8], z in [-3.8..0.2] — let's check max |x-z| = 4.8+3.8 = 8.6 -> 69px, well inside 95px half-width!)
    _add_room(
        parts, "ap_wing", 2.8, -1.8, 1, 2, 0.0,
        floor_asset="Floor_Brick.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_Exterior_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Window_Thin_Round.gltf"],
        front_x_walls=["Wall_UnevenBrick_Window_Wide_Flat.gltf", "Wall_UnevenBrick_Door_Flat.gltf"],
        back_x_walls=[None, None],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_window(parts, "ap_ww1", (2.8, 0.0, 0.2), 0.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf", layers=EXT)
    _add_window(parts, "ap_ww2", (3.8, 0.0, -2.8), 90.0, layers=EXT)
    _add_door(parts, "ap_wd", (3.8, 0.0, -0.8), 90.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf", layers=EXT)
    parts.append(_part("ap_wing_roof", "medieval_village", "Roof_2x4_RoundTile.gltf", (2.8, 2.95, -1.8), 0.0, scale=0.95, layers=EXT, sub="roof"))

    # Fenced outdoor herb garden
    parts.append(_part("ap_path1", "stylized_nature", "RockPath_Square_Wide.gltf", (-1.2, 0.0, 3.05), scale=0.88, layers=BOTH, sub="yard", cast_shadow=False))
    parts.append(_part("ap_path2", "stylized_nature", "RockPath_Round_Wide.gltf", (1.2, 0.0, 2.3), scale=0.86, layers=BOTH, sub="yard", cast_shadow=False))
    parts.append(_part("ap_bush1", "stylized_nature", "Bush_Common.gltf", (2.4, 0.0, 2.7), scale=0.68, layers=BOTH, sub="yard"))
    parts.append(_part("ap_flw1", "stylized_nature", "Flower_3_Group.gltf", (0.85, 0.0, 3.15), scale=0.45, layers=BOTH, sub="yard", cast_shadow=False))
    parts.append(_part("ap_flw2", "stylized_nature", "Flower_4_Group.gltf", (3.1, 0.0, 1.55), scale=0.45, layers=BOTH, sub="yard", cast_shadow=False))
    parts.append(_part("ap_bar_out", "fantasy_props", "Barrel.gltf", (0.55, 0.0, 2.5), layers=BOTH, sub="yard"))
    parts.append(_part("ap_fence1", "medieval_village", "Prop_WoodenFence_Single.gltf", (2.6, 0.0, 3.65), 0.0, scale=0.95, layers=BOTH, sub="yard"))
    parts.append(_part("ap_fence2", "medieval_village", "Prop_WoodenFence_Single.gltf", (3.9, 0.0, 2.6), 90.0, scale=0.95, layers=BOTH, sub="yard"))

    # Interior potion lab furnishings
    parts.append(_part("ap_i_bc1", "fantasy_props", "Bookcase_2.gltf", (-3.15, 0.01, -3.55), 0.0, scale=0.92, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_bc2", "fantasy_props", "Bookcase_2.gltf", (-1.65, 0.01, -3.55), 0.0, scale=0.92, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_sh1", "fantasy_props", "Shelf_Small_Bottles.gltf", (-3.85, 1.25, -2.0), 90.0, scale=1.05, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_sh2", "fantasy_props", "Shelf_Small_Bottles.gltf", (-3.85, 1.25, -0.5), 90.0, scale=1.05, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_cauld", "fantasy_props", "Cauldron.gltf", (-0.8, 0.01, -0.8), scale=1.18, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_tbl", "fantasy_props", "Table_Large.gltf", (-2.2, 0.01, 0.25), 0.0, scale=0.68, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_p1", "fantasy_props", "Potion_1.gltf", (-2.55, 0.554, 0.25), scale=1.8, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_p2", "fantasy_props", "Potion_2.gltf", (-2.22, 0.554, 0.15), scale=1.7, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_p4", "fantasy_props", "Potion_4.gltf", (-1.92, 0.554, 0.30), scale=1.8, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_bs", "fantasy_props", "BookStand.gltf", (0.55, 0.01, -2.75), 145.0, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_stool", "fantasy_props", "Stool.gltf", (-2.2, 0.01, 0.95), layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_bag1", "fantasy_props", "Bag.gltf", (2.6, 0.01, -2.6), layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_bag2", "fantasy_props", "Bag.gltf", (3.15, 0.01, -2.2), 35.0, scale=0.92, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("ap_i_vase", "fantasy_props", "Vase_4.gltf", (2.4, 0.01, -1.2), scale=1.15, layers=INT, sub="furnishings", include_in_icon=False))
    return _make_blueprint("apothecary", "Apothecary", "6x6 healer's cottage with herb garden and potion-lab cutaway interior.", "civic", 6, 6, parts, layers=BOTH)


def make_market() -> dict[str, Any]:
    """5x5 open-air medieval market square with stalls, cart, produce crates, coins, and chest."""
    parts: list[dict[str, Any]] = []
    # Cobblestone market square (4x4 cell = 8x8 m base)
    for ix in range(-2, 2):
        for iz in range(-2, 2):
            parts.append(_part(f"mk_fl_{ix}_{iz}", "medieval_village", "Floor_UnevenBrick.gltf", (ix * 2.0 + 1.0, -0.02, iz * 2.0 + 1.0), layers=BOTH, sub="plaza", cast_shadow=False))

    # Perimeter stalls (MI_Banner awnings emit team_mask!)
    parts.append(_part("mk_stall1", "fantasy_props", "Stall_Empty.gltf", (-2.1, 0.0, -2.3), 0.0, scale=1.08, layers=EXT, sub="stalls"))
    parts.append(_part("mk_stall2", "fantasy_props", "Stall_Empty.gltf", (1.25, 0.0, -2.3), 0.0, scale=1.08, layers=EXT, sub="stalls"))
    parts.append(_part("mk_cart", "fantasy_props", "Stall_Cart_Empty.gltf", (-2.45, 0.0, 1.35), 90.0, scale=0.92, layers=EXT, sub="stalls"))

    # Interior cutaway replaces tall canopies with open merchant counters & exposed open chest
    parts.append(_part("mk_i_tbl1", "fantasy_props", "Table_Large.gltf", (-2.1, 0.0, -2.3), 0.0, scale=0.72, layers=INT, sub="counters", include_in_icon=False))
    parts.append(_part("mk_i_tbl2", "fantasy_props", "Table_Large.gltf", (1.25, 0.0, -2.3), 0.0, scale=0.72, layers=INT, sub="counters", include_in_icon=False))
    parts.append(_part("mk_i_tbl3", "fantasy_props", "Table_Large.gltf", (-2.45, 0.0, 1.1), 90.0, scale=0.65, layers=INT, sub="counters", include_in_icon=False))

    # Produce crates, bags, barrels, coin piles & chest visible in both layers
    parts.append(_part("mk_apple1", "fantasy_props", "FarmCrate_Apple.gltf", (-2.55, 0.0, -1.2), 12.0, scale=1.18, layers=BOTH, sub="goods"))
    parts.append(_part("mk_carrot1", "fantasy_props", "FarmCrate_Carrot.gltf", (-1.65, 0.0, -1.2), -8.0, scale=1.18, layers=BOTH, sub="goods"))
    parts.append(_part("mk_apple2", "fantasy_props", "FarmCrate_Apple.gltf", (0.85, 0.0, -1.15), 5.0, scale=1.15, layers=BOTH, sub="goods"))
    parts.append(_part("mk_carrot2", "fantasy_props", "FarmCrate_Carrot.gltf", (1.75, 0.0, -1.18), -10.0, scale=1.15, layers=BOTH, sub="goods"))
    parts.append(_part("mk_bar_ap", "fantasy_props", "Barrel_Apples.gltf", (2.65, 0.0, -0.55), scale=1.05, layers=BOTH, sub="goods"))
    parts.append(_part("mk_bar", "fantasy_props", "Barrel.gltf", (2.75, 0.0, 0.35), scale=1.0, layers=BOTH, sub="goods"))
    parts.append(_part("mk_crate_w", "fantasy_props", "Crate_Wooden.gltf", (2.6, 0.0, 1.45), 18.0, scale=0.88, layers=BOTH, sub="goods"))
    parts.append(_part("mk_bag1", "fantasy_props", "Bag.gltf", (-0.35, 0.0, -1.7), 22.0, scale=1.05, layers=BOTH, sub="goods"))
    parts.append(_part("mk_bag2", "fantasy_props", "Bag.gltf", (0.15, 0.0, -2.25), -14.0, scale=0.95, layers=BOTH, sub="goods"))
    parts.append(_part("mk_bag3", "fantasy_props", "Bag.gltf", (-1.45, 0.0, 1.2), 45.0, scale=0.98, layers=BOTH, sub="goods"))
    parts.append(_part("mk_bucket", "fantasy_props", "Bucket_Wooden_1.gltf", (0.95, 0.0, 1.85), scale=1.18, layers=BOTH, sub="goods"))
    # Central trading desk + ledger + coin piles + animated chest (closed ext / opened int!)
    parts.append(_part("mk_desk", "fantasy_props", "Table_Large.gltf", (0.2, 0.0, 0.35), 0.0, scale=0.68, layers=BOTH, sub="desk"))
    parts.append(_part("mk_stool", "fantasy_props", "Stool.gltf", (0.2, 0.0, -0.32), layers=BOTH, sub="desk"))
    parts.append(_part("mk_coin1", "fantasy_props", "Coin_Pile.gltf", (-0.35, 0.554, 0.35), scale=1.8, layers=BOTH, sub="desk"))
    parts.append(_part("mk_coin2", "fantasy_props", "Coin_Pile_2.gltf", (0.12, 0.554, 0.42), scale=1.7, layers=BOTH, sub="desk"))
    parts.append(_part("mk_pouch", "fantasy_props", "Pouch_Large.gltf", (0.58, 0.554, 0.32), 18.0, scale=1.45, layers=BOTH, sub="desk"))
    parts.append(_part("mk_scroll", "fantasy_props", "Scroll_1.gltf", (0.35, 0.554, 0.22), 32.0, scale=1.4, layers=INT, sub="desk", include_in_icon=False))
    parts.append(_part("mk_chest_ext", "fantasy_props", "Chest_Wood.gltf", (1.28, 0.0, 0.55), -35.0, scale=0.95, layers=EXT, sub="desk", armature_pose={"action": "Chest_Closed", "frame": 1}))
    parts.append(_part("mk_chest_int", "fantasy_props", "Chest_Wood.gltf", (1.28, 0.0, 0.55), -35.0, scale=0.95, layers=INT, sub="desk", include_in_icon=False, armature_pose={"action": "Chest_Opened", "frame": 1}))
    # Low stone corner border accents
    parts.append(_part("mk_bd1", "medieval_village", "Prop_ExteriorBorder_Straight1.gltf", (-2.6, 0.0, 3.6), 0.0, scale=0.95, layers=BOTH, sub="plaza"))
    parts.append(_part("mk_bd2", "medieval_village", "Prop_ExteriorBorder_Straight1.gltf", (2.6, 0.0, 3.6), 0.0, scale=0.95, layers=BOTH, sub="plaza"))
    return _make_blueprint("market", "Village Market", "5x5 open-air medieval market square with stalls, cart, produce, coins, and treasury chest.", "civic", 5, 5, parts, layers=BOTH, sun_el=52.0)


def make_granary() -> dict[str, Any]:
    """4x4 medieval granary (exterior + open plank interior for 3x3 foodpile grid)."""
    parts: list[dict[str, Any]] = []
    # Stone plinth slab raising the timber granary floor cleanly above damp ground
    for ix in range(2):
        for iz in range(2):
            parts.append(_part(f"gr_base_{ix}_{iz}", "medieval_village", "Floor_Brick.gltf", (-1.0 + ix * 2.0, -0.02, -1.0 + iz * 2.0), layers=BOTH, sub="foundation", cast_shadow=False))

    _add_room(
        parts, "gr_g", 0.0, 0.0, 2, 2, 0.0,
        floor_asset="Floor_WoodLight.gltf",
        wall_straight="Wall_Plaster_Straight_Base.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Door_Flat.gltf", "Wall_Plaster_Window_Thin_Round.gltf"],
        front_x_walls=["Wall_Plaster_Straight_Base.gltf", "Wall_Plaster_Window_Thin_Round.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "gr_d", (-1.0, 0.0, 2.0), 0.0, "DoorFrame_Flat_WoodDark.gltf", "Door_1_Flat.gltf", layers=EXT)
    _add_window(parts, "gr_w1", (1.0, 0.0, 2.0), 0.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf", layers=EXT)
    _add_window(parts, "gr_w2", (2.0, 0.0, 1.0), 90.0, "Window_Thin_Round1.gltf", "WindowShutters_Thin_Round_Open.gltf", layers=EXT)
    _add_gable_roof(parts, "gr_r", 0.0, 0.0, 3.0, 4, 4, 0.0, layers=EXT)
    # Loading canopy overhang above front door
    parts.append(_part("gr_canopy", "medieval_village", "Roof_Wooden_2x1.gltf", (-1.0, 2.38, 1.95), 0.0, scale=0.92, layers=EXT, sub="roof"))
    # Outdoor sacks & crates (visible in exterior)
    parts.append(_part("gr_bag1", "fantasy_props", "Bag.gltf", (0.75, 0.0, 2.65), 14.0, layers=EXT, sub="yard"))
    parts.append(_part("gr_bag2", "fantasy_props", "Bag.gltf", (1.35, 0.0, 2.45), -18.0, scale=0.9, layers=EXT, sub="yard"))
    parts.append(_part("gr_ap", "fantasy_props", "FarmCrate_Apple.gltf", (-2.45, 0.0, 1.45), 90.0, layers=EXT, sub="yard"))
    parts.append(_part("gr_bar", "fantasy_props", "Barrel_Apples.gltf", (2.6, 0.0, -0.55), layers=EXT, sub="yard"))
    # Subtle corner accents in interior so the central 3x3 foodpile grid stays completely clear
    parts.append(_part("gr_i_bag", "fantasy_props", "Bag.gltf", (-1.52, 0.01, -1.52), 20.0, scale=0.78, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("gr_i_cr", "fantasy_props", "FarmCrate_Empty.gltf", (1.42, 0.01, -1.55), 0.0, scale=0.88, layers=INT, sub="furnishings", include_in_icon=False))
    return _make_blueprint("granary", "Granary", "4x4 raised timber-and-brick granary with open cutaway floor for food storage.", "civic", 4, 4, parts, layers=BOTH)


# ---------------------------------------------------------------------------
# RELIGION (Chapel 6x6 ext+int, Church 9x9 ext, Cathedral 13x13 ext)
# ---------------------------------------------------------------------------

def make_chapel() -> dict[str, Any]:
    """6x6 stone parish chapel with arch portico, belfry spire, and pew cutaway interior."""
    parts: list[dict[str, Any]] = []
    # Stone courtyard base
    for ix in range(-2, 2):
        for iz in range(-2, 2):
            parts.append(_part(f"cp_fl_{ix}_{iz}", "medieval_village", "Floor_Brick.gltf", (ix * 2.0 + 1.0, -0.02, iz * 2.0 + 1.0), layers=BOTH, sub="courtyard", cast_shadow=False))

    # Nave: 2x3 cells (4x6 m) centered at (0.0, -0.4)
    _add_room(
        parts, "cp_g", 0.0, -0.4, 2, 3, 0.0,
        floor_asset="Floor_Brick.gltf",
        wall_straight="Wall_UnevenBrick_Straight.gltf",
        corner_asset="Corner_ExteriorWide_Brick.gltf",
        front_z_walls=["Wall_UnevenBrick_Door_Round.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"],
        front_x_walls=["Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"],
        wall_layers_front=EXT, wall_layers_back=BOTH, floor_layers=BOTH,
    )
    _add_door(parts, "cp_d", (-1.0, 0.0, 2.6), 0.0, "DoorFrame_Round_Brick.gltf", "Door_2_Round.gltf", layers=EXT)
    _add_window(parts, "cp_w1", (1.0, 0.0, 2.6), 0.0, "Window_Thin_Round1.gltf", None, layers=EXT)
    _add_window(parts, "cp_w2", (2.0, 0.0, -2.4), 90.0, "Window_Thin_Round1.gltf", None, layers=EXT)
    _add_window(parts, "cp_w3", (2.0, 0.0, 1.6), 90.0, "Window_Thin_Round1.gltf", None, layers=EXT)
    # Entrance stone portico arch
    parts.append(_part("cp_arch", "medieval_village", "Wall_Arch.gltf", (-1.0, 0.0, 3.65), 0.0, layers=EXT, sub="portico"))
    parts.append(_part("cp_porch_r", "medieval_village", "Roof_Wooden_2x1.gltf", (-1.0, 2.85, 2.75), 0.0, scale=1.0, layers=EXT, sub="portico"))
    # Main roof + rear belfry spire
    _add_gable_roof(parts, "cp_r", 0.0, -0.4, 3.0, 4, 6, 0.0, layers=EXT)
    parts.append(_part("cp_bell_base", "medieval_village", "Wall_UnevenBrick_Straight.gltf", (0.0, 3.85, -1.75), 0.0, scale=[0.85, 0.85, 0.85], layers=EXT, sub="belfry"))
    parts.append(_part("cp_bell_back", "medieval_village", "Wall_UnevenBrick_Straight.gltf", (0.0, 3.85, -3.35), 180.0, scale=[0.85, 0.85, 0.85], layers=EXT, sub="belfry"))
    parts.append(_part("cp_bell_r", "medieval_village", "Wall_UnevenBrick_Straight.gltf", (0.8, 3.85, -2.55), 90.0, scale=[0.85, 0.85, 0.85], layers=EXT, sub="belfry"))
    parts.append(_part("cp_bell_l", "medieval_village", "Wall_UnevenBrick_Straight.gltf", (-0.8, 3.85, -2.55), -90.0, scale=[0.85, 0.85, 0.85], layers=EXT, sub="belfry"))
    parts.append(_part("cp_spire", "medieval_village", "Roof_Tower_RoundTiles.gltf", (0.0, 6.35, -2.55), 0.0, scale=0.50, layers=EXT, sub="belfry"))
    parts.append(_part("cp_fence1", "medieval_village", "Prop_MetalFence_Simple.gltf", (3.2, 0.0, 0.8), 90.0, scale=[0.9, 0.55, 1.0], layers=EXT, sub="courtyard"))
    parts.append(_part("cp_fence2", "medieval_village", "Prop_MetalFence_Simple.gltf", (2.1, 0.0, 3.4), 0.0, scale=[0.9, 0.55, 1.0], layers=EXT, sub="courtyard"))

    # Interior pews, altar lectern, candelabra & chandelier
    for idx, pz in enumerate((-0.7, 0.25, 1.2)):
        parts.append(_part(f"cp_i_pL_{idx}", "fantasy_props", "Bench.gltf", (-0.95, 0.01, pz), 0.0, scale=0.48, layers=INT, sub="furnishings", include_in_icon=False))
        parts.append(_part(f"cp_i_pR_{idx}", "fantasy_props", "Bench.gltf", (0.95, 0.01, pz), 0.0, scale=0.48, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("cp_i_altar", "fantasy_props", "Table_Large.gltf", (0.0, 0.01, -2.35), 0.0, scale=0.62, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("cp_i_chal", "fantasy_props", "Chalice.gltf", (0.0, 0.505, -2.35), scale=1.4, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("cp_i_bs", "fantasy_props", "BookStand.gltf", (0.0, 0.01, -1.65), 180.0, layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("cp_i_cs1", "fantasy_props", "CandleStick_Stand.gltf", (-1.15, 0.01, -2.35), layers=INT, sub="furnishings", include_in_icon=False))
    parts.append(_part("cp_i_cs2", "fantasy_props", "CandleStick_Stand.gltf", (1.15, 0.01, -2.35), layers=INT, sub="furnishings", include_in_icon=False))
    return _make_blueprint("chapel", "Parish Chapel", "6x6 stone chapel with arched porch, belfry spire, pews, and cutaway interior.", "religion", 6, 6, parts, layers=BOTH)


def make_church() -> dict[str, Any]:
    """9x9 (18x18 m) parish church with two-story nave, transept, and tall bell tower."""
    parts: list[dict[str, Any]] = []
    # Brick churchyard plaza (6x6 cell = 12x12 m)
    for ix in range(-3, 3):
        for iz in range(-3, 3):
            parts.append(_part(f"ch_pl_{ix}_{iz}", "medieval_village", "Floor_Brick.gltf", (ix * 2.0 + 1.0, -0.02, iz * 2.0 + 1.0), layers=EXT, sub="plaza", cast_shadow=False))

    # Main nave: 3x5 cells (6x10 m) centered at (0.0, 0.0), 2 stories tall
    for st, yb in (("g", 0.0), ("u", 3.0)):
        _add_room(
            parts, f"ch_n_{st}", 0.0, 0.0, 3, 5, yb,
            floor_asset="Floor_Brick.gltf" if st == "g" else None,
            wall_straight="Wall_UnevenBrick_Straight.gltf",
            corner_asset="Corner_ExteriorWide_Brick.gltf",
            front_z_walls=["Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Door_Round.gltf" if st == "g" else "Wall_UnevenBrick_Window_Wide_Round.gltf", "Wall_UnevenBrick_Straight.gltf"],
            front_x_walls=["Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"],
            wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
        )
    _add_door(parts, "ch_d", (0.0, 0.0, 5.0), 0.0, "DoorFrame_Round_Brick.gltf", "Door_8_Round.gltf")
    _add_window(parts, "ch_rw", (0.0, 3.0, 5.0), 0.0, "Window_Wide_Round1.gltf", None)
    for iz, pz in enumerate((-4.0, 0.0, 4.0)):
        _add_window(parts, f"ch_gl_{iz}", (3.0, 0.0, pz), 90.0, "Window_Thin_Round1.gltf", None)
        _add_window(parts, f"ch_ul_{iz}", (3.0, 3.0, pz), 90.0, "Window_Thin_Round1.gltf", None)
    _add_gable_roof(parts, "ch_nr", 0.0, 0.0, 6.0, 6, 10, 0.0)

    # Side transept wings protruding slightly left & right (east-west)
    for side, cx in (("l", -4.0), ("r", 4.0)):
        for st, yb in (("g", 0.0), ("u", 3.0)):
            _add_room(
                parts, f"ch_tr_{side}_{st}", cx, -1.0, 1, 2, yb,
                floor_asset="Floor_Brick.gltf" if st == "g" else None,
                wall_straight="Wall_UnevenBrick_Straight.gltf",
                corner_asset="Corner_ExteriorWide_Brick.gltf",
                wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
            )
        parts.append(
            _part(f"ch_tr_{side}_roof", "medieval_village", "Roof_2x4_RoundTile.gltf", (cx, 5.95, -1.0), 90.0, scale=[0.96, 1.0, 0.96], sub="roof")
        )

    # Tall rear bell tower (2x2 cells = 4x4 m, 3 stories + spire -> total ~15.8 m)
    for st, yb in (("t1", 0.0), ("t2", 3.0), ("t3", 6.0)):
        _add_room(
            parts, f"ch_tw_{st}", 0.0, -4.0, 2, 2, yb,
            floor_asset=None,
            wall_straight="Wall_UnevenBrick_Straight.gltf",
            corner_asset="Corner_ExteriorWide_Brick.gltf",
            front_z_walls=["Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"] if st == "t3" else None,
            front_x_walls=["Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"] if st == "t3" else None,
            wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
        )
    _add_window(parts, "ch_tw_w1", (-1.0, 6.0, -2.0), 0.0, "Window_Thin_Round1.gltf", None)
    _add_window(parts, "ch_tw_w2", (1.0, 6.0, -2.0), 0.0, "Window_Thin_Round1.gltf", None)
    _add_window(parts, "ch_tw_w3", (2.0, 6.0, -5.0), 90.0, "Window_Thin_Round1.gltf", None)
    _add_window(parts, "ch_tw_w4", (2.0, 6.0, -3.0), 90.0, "Window_Thin_Round1.gltf", None)
    parts.append(_part("ch_spire", "medieval_village", "Roof_Tower_RoundTiles.gltf", (0.0, 9.05, -4.0), 0.0, scale=1.02, sub="tower"))

    # West portico arch + churchyard ornamental railing + banners
    parts.append(_part("ch_arch", "medieval_village", "Wall_Arch.gltf", (0.0, 0.0, 5.95), 0.0, sub="portico"))
    parts.append(_part("ch_ban1", "fantasy_props", "Banner_2.gltf", (-1.8, 3.0, 5.15), -90.0, scale=0.95, sub="heraldry"))
    parts.append(_part("ch_ban2", "fantasy_props", "Banner_2.gltf", (1.8, 3.0, 5.15), -90.0, scale=0.95, sub="heraldry"))
    for i, px in enumerate((-4.8, -2.8, 2.8, 4.8)):
        parts.append(_part(f"ch_mf_{i}", "medieval_village", "Prop_MetalFence_Ornament.gltf", (px, 0.0, 6.4), 0.0, scale=[0.95, 0.56, 1.0], sub="plaza"))
    for i, pz in enumerate((-4.6, -2.6, 2.6, 4.6)):
        parts.append(_part(f"ch_me_{i}", "medieval_village", "Prop_MetalFence_Ornament.gltf", (6.1, 0.0, pz), 90.0, scale=[0.95, 0.56, 1.0], sub="plaza"))
    return _make_blueprint("church", "Parish Church", "9x9 two-story masonry church with side transepts, arched portal, and tall bell tower.", "religion", 9, 9, parts, sun_el=46.0)


def make_cathedral() -> dict[str, Any]:
    """13x13 (26x26 m) monumental cruciform medieval cathedral with twin west towers and crossing spire."""
    parts: list[dict[str, Any]] = []
    # Grand stone plaza (8x8 cell = 16x16 m)
    for ix in range(-4, 4):
        for iz in range(-4, 4):
            parts.append(_part(f"ct_pl_{ix}_{iz}", "medieval_village", "Floor_Brick.gltf", (ix * 2.0 + 1.0, -0.02, iz * 2.0 + 1.0), layers=EXT, sub="plaza", cast_shadow=False))

    # Main nave: 4x7 cells (8x14 m), 2 full stories (6 m)
    for st, yb in (("g", 0.0), ("u", 3.0)):
        _add_room(
            parts, f"ct_n_{st}", 0.0, 0.0, 4, 7, yb,
            floor_asset="Floor_Brick.gltf" if st == "g" else None,
            wall_straight="Wall_UnevenBrick_Straight.gltf",
            corner_asset="Corner_ExteriorWide_Brick.gltf",
            front_z_walls=(
                ["Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Door_Round.gltf", "Wall_UnevenBrick_Door_Round.gltf", "Wall_UnevenBrick_Straight.gltf"]
                if st == "g"
                else ["Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Window_Wide_Round.gltf", "Wall_UnevenBrick_Window_Wide_Round.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"]
            ),
            front_x_walls=["Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf", "Wall_UnevenBrick_Straight.gltf", "Wall_UnevenBrick_Window_Thin_Round.gltf"],
            wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
        )
    _add_door(parts, "ct_d1", (-1.0, 0.0, 7.0), 0.0, "DoorFrame_Round_Brick.gltf", "Door_8_Round.gltf")
    _add_door(parts, "ct_d2", (1.0, 0.0, 7.0), 0.0, "DoorFrame_Round_Brick.gltf", "Door_8_Round.gltf")
    _add_window(parts, "ct_rw1", (-1.0, 3.0, 7.0), 0.0, "Window_Wide_Round1.gltf", None)
    _add_window(parts, "ct_rw2", (1.0, 3.0, 7.0), 0.0, "Window_Wide_Round1.gltf", None)
    for iz, pz in enumerate((-6.0, -2.0, 2.0, 6.0)):
        _add_window(parts, f"ct_wl_{iz}", (4.0, 0.0, pz), 90.0, "Window_Thin_Round1.gltf", None)
        _add_window(parts, f"ct_wu_{iz}", (4.0, 3.0, pz), 90.0, "Window_Thin_Round1.gltf", None)
    _add_gable_roof(parts, "ct_nr", 0.0, -1.0, 6.0, 8, 12, 0.0)

    # Intersecting transept: 8x4 cells -> build left and right arms cleanly (2x3 cells each side!)
    for side, cx in (("l", -6.0), ("r", 6.0)):
        for st, yb in (("g", 0.0), ("u", 3.0)):
            _add_room(
                parts, f"ct_tr_{side}_{st}", cx, -1.0, 2, 3, yb,
                floor_asset="Floor_Brick.gltf" if st == "g" else None,
                wall_straight="Wall_UnevenBrick_Straight.gltf",
                corner_asset="Corner_ExteriorWide_Brick.gltf",
                wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
            )
        _add_gable_roof(parts, f"ct_tr_{side}_r", cx, -1.0, 6.0, 6, 4, 90.0)

    # Twin west-front bell towers flanking the grand arched entrance (3 stories so crossing spire towers above)
    for side, tx in (("l", -3.2), ("r", 3.2)):
        for st, yb in (("t1", 0.0), ("t2", 3.0), ("t3", 6.0)):
            _add_room(
                parts, f"ct_tw_{side}_{st}", tx, 6.0, 2, 2, yb,
                floor_asset=None,
                wall_straight="Wall_UnevenBrick_Straight.gltf",
                corner_asset="Corner_ExteriorWide_Brick.gltf",
                wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
            )
        _add_window(parts, f"ct_tw_{side}_w1", (tx, 6.0, 8.0), 0.0, "Window_Thin_Round1.gltf", None)
        parts.append(_part(f"ct_tw_{side}_sp", "medieval_village", "Roof_Tower_RoundTiles.gltf", (tx, 9.0, 6.0), 0.0, scale=0.88, sub="towers"))

    # Monumental central crossing lantern spire rising majestically above west towers
    for st, yb in (("c1", 9.0), ("c2", 12.0)):
        _add_room(
            parts, f"ct_cross_{st}", 0.0, -1.0, 2, 2, yb,
            floor_asset=None,
            wall_straight="Wall_UnevenBrick_Straight.gltf",
            corner_asset="Corner_ExteriorWide_Brick.gltf",
            wall_layers_front=EXT, wall_layers_back=EXT, floor_layers=EXT,
        )
    parts.append(_part("ct_cross_sp", "medieval_village", "Roof_Tower_RoundTiles.gltf", (0.0, 15.0, -1.0), 0.0, scale=1.18, sub="towers"))

    # Grand triple-arched entrance portico + heraldic banners
    for i, ax in enumerate((-2.0, 0.0, 2.0)):
        parts.append(_part(f"ct_arch_{i}", "medieval_village", "Wall_Arch.gltf", (ax, 0.0, 8.4), 0.0, sub="portico"))
    parts.append(_part("ct_ban1", "fantasy_props", "Banner_1.gltf", (-4.8, 4.0, 8.15), -90.0, scale=1.15, sub="heraldry"))
    parts.append(_part("ct_ban2", "fantasy_props", "Banner_1.gltf", (4.8, 4.0, 8.15), -90.0, scale=1.15, sub="heraldry"))
    # Ornamental perimeter railing accents
    for i, px in enumerate((-6.8, 6.8)):
        parts.append(_part(f"ct_mf_s_{i}", "medieval_village", "Prop_MetalFence_Ornament.gltf", (px, 0.0, 8.8), 0.0, scale=[1.0, 0.58, 1.0], sub="plaza"))
    return _make_blueprint("cathedral", "Grand Cathedral", "13x13 cruciform stone cathedral with twin west bell towers and monumental crossing spire.", "religion", 13, 13, parts, sun_el=46.0)


# ---------------------------------------------------------------------------
# AMENITIES & HERALDRY (Kitbash GLBs + native Quaternius props)
# ---------------------------------------------------------------------------

def make_well() -> dict[str, Any]:
    parts = [
        _part("well_cobble", "stylized_nature", "RockPath_Round_Wide.gltf", (0.0, -0.01, 0.0), 0.0, scale=1.45, sub="base", cast_shadow=False),
        _part("well_core", "medieval_village", "Well_StoneCurbAndFrame.glb", (0.0, 0.0, 0.0), 0.0, sub="well"),
        # Pitched wooden shingle roof over ridge beam (z = 2.74 m)
        _part("well_rf_a", "medieval_village", "Roof_Wooden_2x1.gltf", (-0.58, 2.72, -0.08), 0.0, scale=[0.85, 0.85, 0.82], sub="roof"),
        _part("well_rf_b", "medieval_village", "Roof_Wooden_2x1.gltf", (0.58, 2.72, -0.08), 0.0, scale=[0.85, 0.85, 0.82], sub="roof"),
        _part("well_rf_c", "medieval_village", "Roof_Wooden_2x1.gltf", (-0.58, 2.72, 0.08), 180.0, scale=[0.85, 0.85, 0.82], sub="roof"),
        _part("well_rf_d", "medieval_village", "Roof_Wooden_2x1.gltf", (0.58, 2.72, 0.08), 180.0, scale=[0.85, 0.85, 0.82], sub="roof"),
        _part("well_bucket", "fantasy_props", "Bucket_Wooden_1.gltf", (0.0, 0.94, 0.0), 25.0, scale=1.22, sub="props"),
        _part("well_bucket2", "fantasy_props", "Bucket_Wooden_1.gltf", (1.28, 0.0, 0.65), -18.0, scale=1.18, sub="props"),
        _part("well_rope", "fantasy_props", "Rope_1.gltf", (-1.18, 0.0, 0.82), 14.0, scale=1.0, sub="props"),
    ]
    return _make_blueprint("well", "Village Well", "2x2 stone-curb village well kitbashed from MI_RockTrim, MI_WoodTrim, Roof_Wooden_2x1, bucket, and rope.", "civic", 2, 2, parts, sprite_mode="prop", sun_el=50.0)


def make_campfire(lit: bool) -> dict[str, Any]:
    parts = [
        _part("cf_base", "medieval_village", "Campfire_Unlit.glb", (0.0, 0.0, 0.0), 0.0, sub="pit"),
        _part("cf_pot", "fantasy_props", "Pot_1.gltf", (0.0, 0.72, 0.0), 15.0, scale=1.35, sub="cookware"),
        _part("cf_torch", "fantasy_props", "Torch_Metal.gltf", (0.98, 0.35, -0.45), -35.0, scale=0.85, sub="props"),
        _part("cf_log_seat1", "fantasy_props", "Bench.gltf", (-0.82, 0.0, 1.05), -24.0, scale=0.45, sub="props"),
        _part("cf_log_seat2", "fantasy_props", "Stool.gltf", (1.02, 0.0, 0.42), 10.0, scale=0.9, sub="props"),
    ]
    if lit:
        parts.append(_part("cf_flames", "medieval_village", "Campfire_Flames.glb", (0.0, 0.0, 0.0), 0.0, sub="fire"))
    bid = "campfire_lit" if lit else "campfire"
    name = "Village Campfire (Lit)" if lit else "Village Campfire (Unlit)"
    return _make_blueprint(bid, name, "2x2 stone fire ring, tripod cooking pot, bench, and firewood.", "prop", 2, 2, parts, sprite_mode="prop", sun_el=48.0)


def make_maypole() -> dict[str, Any]:
    parts = [
        _part("mp_cobble", "stylized_nature", "RockPath_Round_Wide.gltf", (0.0, -0.01, 0.0), 0.0, scale=1.75, sub="base", cast_shadow=False),
        _part("mp_core", "medieval_village", "Maypole_Assembly.glb", (0.0, 0.0, 0.0), 0.0, sub="maypole"),
        _part("mp_flw1", "stylized_nature", "Flower_3_Group.gltf", (1.15, 0.0, 0.85), 12.0, scale=0.52, sub="flora", cast_shadow=False),
        _part("mp_flw2", "stylized_nature", "Flower_4_Group.gltf", (-1.05, 0.0, 0.95), -18.0, scale=0.52, sub="flora", cast_shadow=False),
        _part("mp_flw3", "stylized_nature", "Flower_3_Group.gltf", (0.85, 0.0, -1.15), 44.0, scale=0.48, sub="flora", cast_shadow=False),
    ]
    return _make_blueprint("maypole", "Village Maypole", "3x3 tall festive timber maypole with garland wreath and MI_Banner festoon ribbons.", "civic", 3, 3, parts, sprite_mode="prop", sun_el=48.0, team_mats=["MI_Banner"])


def make_shrine(variant: int) -> dict[str, Any]:
    if variant == 1:
        parts = [
            _part("sh1_path", "stylized_nature", "RockPath_Square_Wide.gltf", (0.0, -0.01, 0.0), 0.0, scale=1.35, sub="base", cast_shadow=False),
            _part("sh1_core", "medieval_village", "Shrine_Tabernacle.glb", (0.0, 0.0, 0.0), 180.0, sub="monument"),
            _part("sh1_chal", "fantasy_props", "Chalice.gltf", (0.0, 1.62, 0.16), 0.0, scale=1.35, sub="props"),
            _part("sh1_cnd", "fantasy_props", "CandleStick_Triple.gltf", (-0.28, 1.62, 0.22), 18.0, scale=1.0, sub="props"),
            _part("sh1_cs1", "fantasy_props", "CandleStick_Stand.gltf", (1.28, 0.0, 0.55), 0.0, scale=0.9, sub="props"),
            _part("sh1_vase", "fantasy_props", "Vase_4.gltf", (-1.18, 0.0, 0.72), 0.0, scale=1.05, sub="props"),
            _part("sh1_flw", "stylized_nature", "Flower_3_Group.gltf", (0.85, 0.0, 1.25), 0.0, scale=0.44, sub="flora", cast_shadow=False),
        ]
        return _make_blueprint("shrine_1", "Wayside Shrine (Tabernacle)", "2x2 arched stone wayside shrine with gable cap, chalice, and candles.", "religion", 2, 2, parts, sprite_mode="prop", sun_el=48.0)
    else:
        parts = [
            _part("sh2_path", "stylized_nature", "RockPath_Round_Wide.gltf", (0.0, -0.01, 0.0), 0.0, scale=1.35, sub="base", cast_shadow=False),
            _part("sh2_core", "medieval_village", "Shrine_CrossPedestal.glb", (0.0, 0.0, 0.0), 0.0, sub="monument"),
            _part("sh2_cs1", "fantasy_props", "CandleStick_Stand.gltf", (-1.15, 0.0, 0.85), 0.0, scale=0.95, sub="props"),
            _part("sh2_cs2", "fantasy_props", "CandleStick_Stand.gltf", (1.15, 0.0, 0.85), 0.0, scale=0.95, sub="props"),
            _part("sh2_bs", "fantasy_props", "BookStand.gltf", (0.0, 0.0, 1.28), 0.0, scale=0.9, sub="props"),
            _part("sh2_flw", "stylized_nature", "Flower_4_Group.gltf", (0.72, 0.0, 0.62), 25.0, scale=0.45, sub="flora", cast_shadow=False),
        ]
        return _make_blueprint("shrine_2", "Wayside Shrine (Cross)", "2x2 stepped octagonal stone cross monument with candelabras and lectern.", "religion", 2, 2, parts, sprite_mode="prop", sun_el=48.0)


def make_banner(variant: int) -> dict[str, Any]:
    asset = f"Banner_{variant}.gltf"
    parts = [
        _part(f"bn{variant}_stand", "medieval_village", "Banner_PoleStand.glb", (0.0, 0.0, 0.0), 0.0, sub="pole"),
        _part(f"bn{variant}_cloth", "fantasy_props", asset, (0.0, 2.55, 0.0), 0.0, scale=1.05, sub="heraldry"),
    ]
    return _make_blueprint(f"banner_{variant}", f"Heraldic Banner {variant}", f"1x1 freestanding royal standard using {asset} with MI_Banner team-color mask.", "prop", 1, 1, parts, sprite_mode="prop", sun_el=48.0, team_mats=["MI_Banner"])


def write_blueprint(folder: str, bp: dict[str, Any]) -> Path:
    errors = lr.validate_blueprint(bp)
    if errors:
        raise ValueError(f"Blueprint {bp['id']} failed validation:\n  " + "\n  ".join(errors))
    out_dir = PREFABS_ROOT / folder
    out_dir.mkdir(parents=True, exist_ok=True)
    out_path = out_dir / f"{bp['id']}.json"
    out_path.write_text(json.dumps(bp, indent=2) + "\n", encoding="utf-8")
    return out_path


def main() -> int:
    groups = [
        ("housing", [make_house_1(), make_house_2(), make_flat(), make_residence(), make_big_residence(), make_saxon_hall()]),
        ("civic", [make_inn(), make_apothecary(), make_market(), make_granary()]),
        ("religion", [make_chapel(), make_church(), make_cathedral()]),
        ("amenities", [make_well(), make_campfire(False), make_campfire(True), make_maypole(), make_shrine(1), make_shrine(2), make_banner(1), make_banner(2)]),
    ]
    total_bp = 0
    total_sprites = 0
    for folder, bps in groups:
        for bp in bps:
            p = write_blueprint(folder, bp)
            n_layers = len(bp.get("layers", ["exterior"]))
            total_bp += 1
            total_sprites += n_layers
            print(f"WROTE {p.relative_to(lr.REPO_ROOT)} ({len(bp['parts'])} parts, {n_layers} layer(s))")
    print(f"PHASE5_BLUEPRINTS_DONE: blueprints={total_bp} sprites={total_sprites}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
