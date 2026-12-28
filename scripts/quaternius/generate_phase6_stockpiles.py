"""Generate deterministic multi-level fill visuals (1..N parity) for Stockpile, Granary & Armoury.

Runs inside headless Blender 4.2 using ONE persistent Cycles scene per resource type so all
456 level sprites render in seconds with pixel-exact monotonic growth (existing items never shift).

- Stockpile (2x2 footprint, 62px nominal):
  wood_stockpile (48), stone_stockpile (48), iron_stockpile (48),
  wheat_stockpile (32), flour_stockpile (32), hops_stockpile (16),
  kegs_stockpile (16), pitch_stockpile (16)
- Granary food (1x1 footprint, 30px nominal):
  apple_goods (8), bread_goods (32), cheese_goods (16), meat_goods (16)
- Armoury weapons (2x2 footprint, 62px nominal):
  bow_goods (16), crossbow_goods (16), spear_goods (16), pike_goods (16),
  mace_goods (16), sword_goods (16), leather_goods (16), shield_goods (16)

Exports 1 canonical full-count .glb per type, 1 declarative JSON spec in assets/prefabs/stockpile/,
and 2x supersampled RGBA PNGs + raw_meta.json in oc_assets/quaternius/renders/phase6_piles/<id>/
for premultiplied Lanczos downsampling via postprocess_phase6_stockpiles.py.

Usage:
    oc_assets/tools/blender/blender --background --python-exit-code 1 \
      --python scripts/quaternius/generate_phase6_stockpiles.py -- \
      --out-root oc_assets/quaternius/renders/phase6_piles
"""

from __future__ import annotations

import argparse
import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Callable

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import bmesh
import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix, Vector

import blender_render_prefab as brp
import ligature_rules as lr
import material_normalizer as mn

BLUEPRINT_DIR = lr.REPO_ROOT / "assets" / "prefabs" / "stockpile"


def reset_pile_scene(samples: int = 10) -> bpy.types.Scene:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.use_denoising = False
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.adaptive_threshold = 0.04
    scene.cycles.samples = samples
    scene.cycles.max_bounces = 2
    scene.cycles.diffuse_bounces = 1
    scene.cycles.glossy_bounces = 1
    scene.cycles.transparent_max_bounces = 4
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    scene.render.image_settings.compression = 15
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = -0.2
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    return scene


def _mv_mat(name: str, spec_name: str) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.use_backface_culling = False
    mn._build_normalized_material(
        mat=mat,
        pack_id="medieval_village",
        spec=mn.MEDIEVAL_VILLAGE_SPECS[spec_name],
        override={},
        has_vertex_color=False,
        ao_mix_for_cycles=0.0,
    )
    return mat


def _mat(
    name: str,
    color: tuple[float, float, float, float],
    roughness: float = 0.82,
    metallic: float = 0.0,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.use_backface_culling = False
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    mat["sk_base_name"] = name
    return mat


def _box_uv(bm: bmesh.types.BMesh, scale: float = 0.8) -> None:
    uv_layer = bm.loops.layers.uv.verify()
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * scale, co.y * scale
            elif ax >= ay:
                u, v = co.y * scale, co.z * scale
            else:
                u, v = co.x * scale, co.z * scale
            loop[uv_layer].uv = (u, v)


def _new_obj_from_bm(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material, uv_scale: float = 0.8) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _box_uv(bm, scale=uv_scale)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def _new_multi_obj(name: str, parts: list[tuple[bmesh.types.BMesh, bpy.types.Material]], uv_scale: float = 0.9) -> bpy.types.Object:
    """Merge multiple material-tagged bmeshes into one Blender object representing 1 counted item."""
    merged = bmesh.new()
    uv_dst = merged.loops.layers.uv.verify()
    mats: list[bpy.types.Material] = []
    mat_idx_map: dict[str, int] = {}

    for bm, mat in parts:
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        _box_uv(bm, scale=uv_scale)
        uv_src = bm.loops.layers.uv.verify()
        if mat.name not in mat_idx_map:
            mat_idx_map[mat.name] = len(mats)
            mats.append(mat)
        midx = mat_idx_map[mat.name]
        vert_map = {v: merged.verts.new(v.co) for v in bm.verts}
        for f in bm.faces:
            nf = merged.faces.new([vert_map[v] for v in f.verts])
            nf.material_index = midx
            for nl, ol in zip(nf.loops, f.loops):
                nl[uv_dst].uv = ol[uv_src].uv
        bm.free()

    mesh = bpy.data.meshes.new(name)
    merged.to_mesh(mesh)
    merged.free()
    for m in mats:
        mesh.materials.append(m)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def _add_box(bm: bmesh.types.BMesh, center: tuple[float, float, float], size: tuple[float, float, float], rot: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> None:
    m = Matrix.Translation(center) @ Matrix.Rotation(rot[2], 4, "Z") @ Matrix.Rotation(rot[1], 4, "Y") @ Matrix.Rotation(rot[0], 4, "X") @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)


def _add_cyl(bm: bmesh.types.BMesh, center: tuple[float, float, float], r1: float, r2: float, depth: float, segs: int = 10, rot: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> None:
    m = Matrix.Translation(center) @ Matrix.Rotation(rot[2], 4, "Z") @ Matrix.Rotation(rot[1], 4, "Y") @ Matrix.Rotation(rot[0], 4, "X")
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2, depth=depth, matrix=m)


def _add_sphere(bm: bmesh.types.BMesh, center: tuple[float, float, float], scale: tuple[float, float, float], segs: int = 10) -> None:
    m = Matrix.Translation(center) @ Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0))
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=6, radius=1.0, matrix=m)


# ---------------------------------------------------------------------------
# Resource Pile Builders (return static_objs, item_objs[0..count-1])
# ---------------------------------------------------------------------------

def build_wood_stockpile() -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    bark = _mat("SK_PileBark", (0.34, 0.21, 0.12, 1.0), 0.92)
    cut = _mat("SK_PileCut", (0.72, 0.55, 0.34, 1.0), 0.85)
    items: list[bpy.types.Object] = []
    # 8 logs wide x 6 layers high = 48 logs (crossed alternately for neat lumber pile)
    for idx in range(48):
        layer = idx // 8
        slot = idx % 8
        z = 0.20 + layer * 0.35
        offset = -1.40 + slot * 0.40
        bm_b, bm_c = bmesh.new(), bmesh.new()
        if layer % 2 == 0:
            _add_cyl(bm_b, (0.0, offset, z), 0.18, 0.18, 3.15, 9, (0.0, math.pi / 2.0, 0.0))
            _add_cyl(bm_c, (-1.59, offset, z), 0.165, 0.165, 0.04, 9, (0.0, math.pi / 2.0, 0.0))
            _add_cyl(bm_c, (1.59, offset, z), 0.165, 0.165, 0.04, 9, (0.0, math.pi / 2.0, 0.0))
        else:
            _add_cyl(bm_b, (offset, 0.0, z), 0.18, 0.18, 3.15, 9, (math.pi / 2.0, 0.0, 0.0))
            _add_cyl(bm_c, (offset, -1.59, z), 0.165, 0.165, 0.04, 9, (math.pi / 2.0, 0.0, 0.0))
            _add_cyl(bm_c, (offset, 1.59, z), 0.165, 0.165, 0.04, 9, (math.pi / 2.0, 0.0, 0.0))
        items.append(_new_multi_obj(f"WoodLog_{idx + 1}", [(bm_b, bark), (bm_c, cut)]))
    return [], items


def build_stone_stockpile() -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    rock = _mv_mat("MI_RockTrim", "MI_RockTrim")
    items: list[bpy.types.Object] = []
    # 3x3 blocks per layer x 6 layers (top trimmed cleanly) -> 48 ashlar blocks
    coords = []
    for layer in range(6):
        for iy in range(3):
            for ix in range(3):
                coords.append((layer, ix, iy))
    for idx, (layer, ix, iy) in enumerate(coords[:48]):
        x = (ix - 1) * 1.04
        y = (iy - 1) * 1.04
        z = 0.34 + layer * 0.66
        bm = bmesh.new()
        _add_box(bm, (x, y, z), (0.96, 0.96, 0.62))
        items.append(_new_obj_from_bm(f"StoneBlock_{idx + 1}", bm, rock, 0.65))
    return [], items


def build_iron_stockpile() -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    iron = _mat("SK_IronIngot", (0.28, 0.31, 0.35, 1.0), 0.36, metallic=0.88)
    edge = _mat("SK_IronSheen", (0.45, 0.49, 0.54, 1.0), 0.25, metallic=0.95)
    items: list[bpy.types.Object] = []
    # 12 ingots per layer (4x3) x 4 layers = 48 ingots
    for idx in range(48):
        layer = idx // 12
        sub = idx % 12
        ix = sub % 4
        iy = sub // 4
        x = (ix - 1.5) * 0.78
        y = (iy - 1.0) * 1.02
        z = 0.16 + layer * 0.30
        bm1, bm2 = bmesh.new(), bmesh.new()
        _add_box(bm1, (x, y, z), (0.64, 0.84, 0.26))
        _add_box(bm2, (x, y, z + 0.13), (0.50, 0.68, 0.05))
        items.append(_new_multi_obj(f"IronIngot_{idx + 1}", [(bm1, iron), (bm2, edge)]))
    return [], items


def build_wheat_stockpile() -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    straw = _mat("SK_WheatSheaf", (0.86, 0.68, 0.22, 1.0), 0.92)
    twine = _mat("SK_Twine", (0.48, 0.31, 0.15, 1.0), 0.95)
    items: list[bpy.types.Object] = []
    # 8 sheaves per layer (4x2) x 4 layers = 32 sheaves
    for idx in range(32):
        layer = idx // 8
        sub = idx % 8
        ix = sub % 4
        iy = sub // 4
        x = (ix - 1.5) * 0.74
        y = (iy - 0.5) * 1.25
        z = 0.32 + layer * 0.56
        rot = (0.0, math.pi / 2.0, 0.08 * (layer % 2) - 0.04) if layer % 2 == 0 else (math.pi / 2.0, 0.0, 0.06)
        bm_s, bm_t = bmesh.new(), bmesh.new()
        _add_cyl(bm_s, (x, y, z), 0.28, 0.28, 1.08, 8, rot)
        _add_cyl(bm_t, (x, y, z), 0.30, 0.30, 0.12, 8, rot)
        items.append(_new_multi_obj(f"WheatSheaf_{idx + 1}", [(bm_s, straw), (bm_t, twine)]))
    return [], items


def build_flour_stockpile() -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    sack = _mat("SK_FlourSack", (0.74, 0.67, 0.53, 1.0), 0.94)
    tie = _mat("SK_SackTie", (0.52, 0.36, 0.20, 1.0), 0.95)
    items: list[bpy.types.Object] = []
    # 8 sacks per layer (4x2) x 4 layers = 32 sacks
    for idx in range(32):
        layer = idx // 8
        sub = idx % 8
        ix = sub % 4
        iy = sub // 4
        x = (ix - 1.5) * 0.76
        y = (iy - 0.5) * 1.18
        z = 0.28 + layer * 0.50
        bm_b, bm_t = bmesh.new(), bmesh.new()
        _add_sphere(bm_b, (x, y, z), (0.36, 0.48, 0.28), segs=9)
        _add_box(bm_t, (x, y, z + 0.24), (0.18, 0.18, 0.08))
        items.append(_new_multi_obj(f"FlourSack_{idx + 1}", [(bm_b, sack), (bm_t, tie)]))
    return [], items


def build_hops_stockpile() -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    bale = _mat("SK_HopsBale", (0.24, 0.40, 0.15, 1.0), 0.93)
    rope = _mat("SK_HopsRope", (0.55, 0.41, 0.24, 1.0), 0.94)
    items: list[bpy.types.Object] = []
    # 4 bales per layer (2x2) x 4 layers = 16 bales
    for idx in range(16):
        layer = idx // 4
        sub = idx % 4
        ix = sub % 2
        iy = sub // 2
        x = (ix - 0.5) * 1.48
        y = (iy - 0.5) * 1.28
        z = 0.36 + layer * 0.68
        bm_b, bm_r = bmesh.new(), bmesh.new()
        _add_box(bm_b, (x, y, z), (1.32, 1.08, 0.64))
        _add_box(bm_r, (x - 0.34, y, z), (0.08, 1.12, 0.68))
        _add_box(bm_r, (x + 0.34, y, z), (0.08, 1.12, 0.68))
        items.append(_new_multi_obj(f"HopsBale_{idx + 1}", [(bm_b, bale), (bm_r, rope)]))
    return [], items


def _build_barrel_pile(is_pitch: bool) -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    wood = _mat("SK_PitchWood" if is_pitch else "SK_AleOak", (0.20, 0.16, 0.14, 1.0) if is_pitch else (0.50, 0.32, 0.16, 1.0), 0.78)
    hoop = _mat("SK_BarrelHoop", (0.14, 0.14, 0.16, 1.0), 0.45, metallic=0.8)
    top_mat = _mat("SK_PitchTop", (0.03, 0.03, 0.04, 1.0), 0.08, metallic=0.1) if is_pitch else wood
    items: list[bpy.types.Object] = []
    # 8 standing barrels per layer (4x2) x 2 layers = 16 barrels
    for idx in range(16):
        layer = idx // 8
        sub = idx % 8
        ix = sub % 4
        iy = sub // 4
        x = (ix - 1.5) * 0.78
        y = (iy - 0.5) * 0.92
        z = 0.46 + layer * 0.92
        bm_w, bm_h, bm_t = bmesh.new(), bmesh.new(), bmesh.new()
        _add_cyl(bm_w, (x, y, z), 0.34, 0.34, 0.88, 11)
        _add_cyl(bm_h, (x, y, z - 0.28), 0.36, 0.36, 0.08, 11)
        _add_cyl(bm_h, (x, y, z + 0.28), 0.36, 0.36, 0.08, 11)
        _add_cyl(bm_t, (x, y, z + 0.45), 0.30, 0.30, 0.04, 11)
        items.append(_new_multi_obj(f"{'PitchCask' if is_pitch else 'AleKeg'}_{idx + 1}", [(bm_w, wood), (bm_h, hoop), (bm_t, top_mat)]))
    return [], items


def build_apple_goods() -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    crate = _mat("SK_AppleCrate", (0.56, 0.38, 0.20, 1.0), 0.86)
    apple_r = _mat("SK_AppleRed", (0.82, 0.14, 0.12, 1.0), 0.48)
    apple_g = _mat("SK_AppleGreen", (0.34, 0.68, 0.18, 1.0), 0.52)
    items: list[bpy.types.Object] = []
    # 8 apple baskets (2x2 base x 2 tiers)
    for idx in range(8):
        layer = idx // 4
        sub = idx % 4
        x = ((sub % 2) - 0.5) * 0.78
        y = ((sub // 2) - 0.5) * 0.78
        z = 0.28 + layer * 0.54
        bm_c, bm_a = bmesh.new(), bmesh.new()
        _add_box(bm_c, (x, y, z), (0.68, 0.68, 0.50))
        for ax, ay in ((-0.16, -0.14), (0.16, -0.14), (0.0, 0.14)):
            _add_sphere(bm_a, (x + ax, y + ay, z + 0.26), (0.15, 0.15, 0.14), segs=7)
        items.append(_new_multi_obj(f"AppleCrate_{idx + 1}", [(bm_c, crate), (bm_a, apple_r if idx % 3 != 0 else apple_g)]))
    return [], items


def build_bread_goods() -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    crust = _mat("SK_BreadCrust", (0.76, 0.48, 0.20, 1.0), 0.86)
    items: list[bpy.types.Object] = []
    # 8 loaves per layer (4x2) x 4 layers = 32 loaves
    for idx in range(32):
        layer = idx // 8
        sub = idx % 8
        x = ((sub % 4) - 1.5) * 0.40
        y = ((sub // 4) - 0.5) * 0.68
        z = 0.14 + layer * 0.26
        bm = bmesh.new()
        _add_sphere(bm, (x, y, z), (0.18, 0.28, 0.14), segs=8)
        items.append(_new_obj_from_bm(f"BreadLoaf_{idx + 1}", bm, crust))
    return [], items


def build_cheese_goods() -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    wax = _mat("SK_CheeseWheel", (0.91, 0.72, 0.20, 1.0), 0.60)
    rind = _mat("SK_CheeseRind", (0.74, 0.52, 0.12, 1.0), 0.76)
    items: list[bpy.types.Object] = []
    # 4 wheels per layer (2x2) x 4 layers = 16 wheels
    for idx in range(16):
        layer = idx // 4
        sub = idx % 4
        x = ((sub % 2) - 0.5) * 0.74
        y = ((sub // 2) - 0.5) * 0.74
        z = 0.18 + layer * 0.34
        bm1, bm2 = bmesh.new(), bmesh.new()
        _add_cyl(bm1, (x, y, z), 0.32, 0.32, 0.28, 11)
        _add_cyl(bm2, (x, y, z), 0.335, 0.335, 0.08, 11)
        items.append(_new_multi_obj(f"CheeseWheel_{idx + 1}", [(bm1, wax), (bm2, rind)]))
    return [], items


def build_meat_goods() -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    wood = _mv_mat("MI_WoodTrim", "MI_WoodTrim")
    meat = _mat("SK_SmokedMeat", (0.62, 0.18, 0.14, 1.0), 0.72)
    bone = _mat("SK_MeatBone", (0.88, 0.84, 0.74, 1.0), 0.75)
    bm_frame = bmesh.new()
    _add_box(bm_frame, (-0.75, 0.0, 1.15), (0.12, 0.12, 2.30))
    _add_box(bm_frame, (0.75, 0.0, 1.15), (0.12, 0.12, 2.30))
    _add_box(bm_frame, (0.0, 0.0, 2.22), (1.72, 0.12, 0.12))
    _add_box(bm_frame, (0.0, 0.0, 1.42), (1.60, 0.10, 0.10))
    rack_obj = _new_obj_from_bm("MeatRackFrame", bm_frame, wood, 0.8)

    items: list[bpy.types.Object] = []
    # 2 hanging rows x 8 haunches = 16
    for idx in range(16):
        row = idx // 8
        col = idx % 8
        x = -0.60 + col * 0.17
        y = -0.10 if row == 0 else 0.10
        z = 1.92 if row == 0 else 1.12
        bm_m, bm_b = bmesh.new(), bmesh.new()
        _add_sphere(bm_m, (x, y, z), (0.09, 0.08, 0.24), segs=7)
        _add_cyl(bm_b, (x, y, z + 0.22), 0.03, 0.03, 0.16, 6)
        items.append(_new_multi_obj(f"MeatHaunch_{idx + 1}", [(bm_m, meat), (bm_b, bone)]))
    return [rack_obj], items


def _make_weapon_rack_frame(height: float = 1.85) -> bpy.types.Object:
    wood = _mv_mat("MI_WoodTrim", "MI_WoodTrim")
    bm = bmesh.new()
    _add_box(bm, (0.0, 0.0, 0.10), (3.10, 0.85, 0.18))
    _add_box(bm, (-1.42, 0.0, height * 0.5), (0.16, 0.20, height))
    _add_box(bm, (1.42, 0.0, height * 0.5), (0.16, 0.20, height))
    _add_box(bm, (0.0, 0.0, height * 0.58), (3.00, 0.18, 0.12))
    _add_box(bm, (0.0, 0.0, height * 0.90), (3.00, 0.18, 0.12))
    return _new_obj_from_bm("WeaponRackFrame", bm, wood, 0.65)


def build_weapon_pile(kind: str) -> tuple[list[bpy.types.Object], list[bpy.types.Object]]:
    steel = _mat("SK_WpnSteel", (0.70, 0.74, 0.79, 1.0), 0.24, metallic=0.92)
    brass = _mat("SK_WpnBrass", (0.82, 0.66, 0.24, 1.0), 0.32, metallic=0.88)
    wood_d = _mat("SK_WpnWood", (0.45, 0.27, 0.13, 1.0), 0.80)
    leather = _mat("SK_WpnLeather", (0.52, 0.30, 0.14, 1.0), 0.86)
    red = _mat("SK_ShieldRed", (0.72, 0.16, 0.14, 1.0), 0.75)

    rack_h = 2.6 if kind in ("spear", "pike") else 1.75
    statics = [] if kind == "shield" else [_make_weapon_rack_frame(rack_h)]
    items: list[bpy.types.Object] = []

    for idx in range(16):
        row = idx // 8
        col = idx % 8
        x = -1.16 + col * 0.33
        y = -0.22 if row == 0 else 0.22
        parts: list[tuple[bmesh.types.BMesh, bpy.types.Material]] = []

        if kind == "sword":
            bm_b, bm_h = bmesh.new(), bmesh.new()
            _add_box(bm_b, (x, y, 1.05), (0.09, 0.04, 1.55))
            _add_box(bm_h, (x, y, 1.78), (0.34, 0.07, 0.08))
            _add_cyl(bm_h, (x, y, 2.02), 0.04, 0.04, 0.42, 6)
            parts = [(bm_b, steel), (bm_h, brass)]
        elif kind == "mace":
            bm_s, bm_h = bmesh.new(), bmesh.new()
            _add_cyl(bm_s, (x, y, 1.15), 0.04, 0.035, 1.85, 7)
            _add_sphere(bm_h, (x, y, 2.06), (0.14, 0.14, 0.18), segs=7)
            parts = [(bm_s, wood_d), (bm_h, steel)]
        elif kind in ("spear", "pike"):
            h = 3.25 if kind == "spear" else 4.25
            bm_s, bm_t = bmesh.new(), bmesh.new()
            _add_cyl(bm_s, (x, y, h * 0.5), 0.038, 0.034, h, 6)
            _add_cyl(bm_t, (x, y, h + 0.18), 0.08, 0.008, 0.42, 4)
            parts = [(bm_s, wood_d), (bm_t, steel)]
        elif kind == "bow":
            bm_b, bm_s = bmesh.new(), bmesh.new()
            _add_cyl(bm_b, (x, y - 0.08, 1.18), 0.045, 0.038, 1.95, 6, (0.12, 0.0, 0.0))
            _add_cyl(bm_s, (x, y + 0.12, 1.18), 0.012, 0.012, 1.88, 4)
            parts = [(bm_b, wood_d), (bm_s, brass)]
        elif kind == "crossbow":
            bm_w, bm_m = bmesh.new(), bmesh.new()
            _add_box(bm_w, (x, y, 1.12), (0.10, 0.18, 1.18))
            _add_box(bm_m, (x, y, 1.62), (0.58, 0.08, 0.09))
            parts = [(bm_w, wood_d), (bm_m, steel)]
        elif kind == "leather":
            bm_l, bm_t = bmesh.new(), bmesh.new()
            _add_box(bm_l, (x, y, 1.18), (0.28, 0.22, 0.88))
            _add_box(bm_t, (x, y, 1.56), (0.34, 0.16, 0.18))
            parts = [(bm_l, leather), (bm_t, brass)]
        elif kind == "shield":
            layer = idx // 4
            sub = idx % 4
            sx = ((sub % 2) - 0.5) * 1.45
            sy = ((sub // 2) - 0.5) * 1.45
            sz = 0.20 + layer * 0.34
            bm_f, bm_b = bmesh.new(), bmesh.new()
            _add_cyl(bm_f, (sx, sy, sz), 0.62, 0.62, 0.14, 12, (0.18, 0.0, 0.0))
            _add_sphere(bm_b, (sx, sy - 0.04, sz + 0.08), (0.16, 0.16, 0.10), segs=7)
            parts = [(bm_f, red if sub % 2 == 0 else wood_d), (bm_b, steel)]

        items.append(_new_multi_obj(f"{kind}_{idx + 1}", parts))
    return statics, items


# ---------------------------------------------------------------------------
# Spec Table
# ---------------------------------------------------------------------------

PILE_SPECS: list[tuple[str, int, int, int, Callable[[], tuple[list[bpy.types.Object], list[bpy.types.Object]]]]] = [
    # (id, footprint_n, max_count, samples, builder)
    ("wood_stockpile", 2, 48, 8, build_wood_stockpile),
    ("stone_stockpile", 2, 48, 8, build_stone_stockpile),
    ("iron_stockpile", 2, 48, 8, build_iron_stockpile),
    ("wheat_stockpile", 2, 32, 8, build_wheat_stockpile),
    ("flour_stockpile", 2, 32, 8, build_flour_stockpile),
    ("hops_stockpile", 2, 16, 8, build_hops_stockpile),
    ("kegs_stockpile", 2, 16, 8, lambda: _build_barrel_pile(False)),
    ("pitch_stockpile", 2, 16, 8, lambda: _build_barrel_pile(True)),
    ("apple_goods", 1, 8, 8, build_apple_goods),
    ("bread_goods", 1, 32, 8, build_bread_goods),
    ("cheese_goods", 1, 16, 8, build_cheese_goods),
    ("meat_goods", 1, 16, 8, build_meat_goods),
    ("bow_goods", 2, 16, 8, lambda: build_weapon_pile("bow")),
    ("crossbow_goods", 2, 16, 8, lambda: build_weapon_pile("crossbow")),
    ("spear_goods", 2, 16, 8, lambda: build_weapon_pile("spear")),
    ("pike_goods", 2, 16, 8, lambda: build_weapon_pile("pike")),
    ("mace_goods", 2, 16, 8, lambda: build_weapon_pile("mace")),
    ("sword_goods", 2, 16, 8, lambda: build_weapon_pile("sword")),
    ("leather_goods", 2, 16, 8, lambda: build_weapon_pile("leather")),
    ("shield_goods", 2, 16, 8, lambda: build_weapon_pile("shield")),
]


def configure_pile_camera(
    scene: bpy.types.Scene,
    all_objs: list[bpy.types.Object],
    n_tiles: int,
    supersample: int,
) -> dict[str, Any]:
    cam_obj, _sun, _world, _catcher, cam_dir, cam_right, cam_up, _sun_dir = brp.build_camera_and_lighting(
        scene,
        {"elevation_deg": 30.0, "yaw_deg": 45.0, "shadow_catcher": False, "sun_energy": 3.5, "sun_elevation_deg": 50.0, "sun_azimuth_deg": 32.0},
    )
    tile_size_m = 2.0
    px_per_m = lr.compute_px_per_meter(tile_size_m)
    w_m = n_tiles * tile_size_m
    fp_corners = {
        "north": Vector(lr.yup_to_blender_vec((-w_m * 0.5, 0.0, -w_m * 0.5))),
        "east": Vector(lr.yup_to_blender_vec((w_m * 0.5, 0.0, -w_m * 0.5))),
        "south": Vector(lr.yup_to_blender_vec((w_m * 0.5, 0.0, w_m * 0.5))),
        "west": Vector(lr.yup_to_blender_vec((-w_m * 0.5, 0.0, w_m * 0.5))),
        "center": Vector((0.0, 0.0, 0.0)),
    }
    deps = bpy.context.evaluated_depsgraph_get()
    pts: list[Vector] = []
    for obj in all_objs:
        ev = obj.evaluated_get(deps)
        mw = ev.matrix_world
        for v in ev.data.vertices:
            pts.append(mw @ v.co)
    pts.extend(fp_corners.values())

    us = [p.dot(cam_right) for p in pts]
    vs = [p.dot(cam_up) for p in pts]
    ds = [p.dot(cam_dir) for p in pts]
    min_u, max_u = min(us), max(us)
    min_v, max_v = min(vs), max(vs)

    pad = 2.0
    target_w = max(16, int(math.ceil((max_u - min_u) * px_per_m + pad * 2)))
    target_h = max(16, int(math.ceil((max_v - min_v) * px_per_m + pad * 2)))
    # Make even dimensions
    if target_w % 2 == 1:
        target_w += 1
    if target_h % 2 == 1:
        target_h += 1

    u_center = 0.5 * (min_u + max_u)
    v_center = 0.5 * (min_v + max_v)
    d_dist = max(ds) + 30.0
    cam_pos = cam_right * u_center + cam_up * v_center + cam_dir * d_dist
    cam_obj.location = cam_pos
    cam_obj.data.ortho_scale = target_w / px_per_m

    scene.render.resolution_x = target_w * supersample
    scene.render.resolution_y = target_h * supersample
    scene.render.resolution_percentage = 100
    bpy.context.view_layer.update()

    # Exact projected (0,0,0) center in 1x pixel coords (top-left origin)
    proj_c = world_to_camera_view(scene, cam_obj, Vector((0.0, 0.0, 0.0)))
    c_px = [float(proj_c.x) * target_w, (1.0 - float(proj_c.y)) * target_h]
    quad_offset = [round(16.0 - c_px[0], 2), round(8.0 - c_px[1], 2)]

    return {
        "footprint_tiles": [n_tiles, n_tiles],
        "target_size_px": [target_w, target_h],
        "supersample": supersample,
        "diamond_center_1x_px": [round(c_px[0], 4), round(c_px[1], 4)],
        "quad_offset": quad_offset,
    }


def main() -> int:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Render multi-level stockpile, food & weapon pile sprites.")
    parser.add_argument("--out-root", required=True)
    parser.add_argument("--supersample", type=int, default=2)
    parser.add_argument("--only", help="Comma-separated substring filter on pile id.")
    args = parser.parse_args(argv)

    out_root = Path(args.out_root).resolve()
    out_root.mkdir(parents=True, exist_ok=True)
    BLUEPRINT_DIR.mkdir(parents=True, exist_ok=True)
    filters = [s.strip() for s in args.only.split(",") if s.strip()] if args.only else []

    t0 = time.monotonic()
    total_frames = 0
    for pid, n_tiles, count, samples, builder in PILE_SPECS:
        if filters and not any(f in pid for f in filters):
            continue
        ts = time.monotonic()
        scene = reset_pile_scene(samples=samples)
        statics, items = builder()
        assert len(items) == count, f"{pid}: built {len(items)} items, expected {count}"
        all_objs = statics + items

        pdir = out_root / pid
        raw_dir = pdir / "raw"
        raw_dir.mkdir(parents=True, exist_ok=True)

        # Export canonical full-count .glb
        glb_path = pdir / f"{pid}.glb"
        bpy.ops.object.select_all(action="DESELECT")
        for o in all_objs:
            o.hide_viewport = False
            o.hide_render = False
            o.select_set(True)
        bpy.ops.export_scene.gltf(
            filepath=str(glb_path),
            export_format="GLB",
            use_selection=True,
            export_yup=True,
            export_materials="EXPORT",
            export_normals=True,
            export_texcoords=True,
        )

        # Lock camera to full N-item stack once so existing pieces never jitter across 1..N
        cam_meta = configure_pile_camera(scene, all_objs, n_tiles, args.supersample)

        # Render 1..count by toggling visibility only
        for level in range(1, count + 1):
            for idx, obj in enumerate(items):
                obj.hide_render = (idx >= level)
            scene.render.filepath = str(raw_dir / f"{pid}_{level}.png")
            bpy.ops.render.render(write_still=True)
            total_frames += 1

        raw_meta = {
            "prefab_id": pid,
            "category": "stockpile",
            "count": count,
            "glb": str(glb_path),
            "camera": cam_meta,
        }
        (pdir / "raw_meta.json").write_text(json.dumps(raw_meta, indent=2) + "\n", encoding="utf-8")

        # Write compact declarative blueprint summary
        bp_summary = {
            "id": pid,
            "version": 1,
            "display_name": pid.replace("_", " ").title(),
            "category": "stockpile",
            "generator": "scripts/quaternius/generate_phase6_stockpiles.py",
            "footprint": {"width": n_tiles, "length": n_tiles, "tile_size_m": 2.0, "sprite_mode": "prop", "trim_px": 0},
            "fill_levels": count,
            "layers": [str(i) for i in range(1, count + 1)],
            "glb_relative_path": f"oc_assets/quaternius/renders/phase6_piles/{pid}/{pid}.glb",
        }
        (BLUEPRINT_DIR / f"{pid}.json").write_text(json.dumps(bp_summary, indent=2) + "\n", encoding="utf-8")

        print(f"PILE_DONE {pid}: {count} levels @ {cam_meta['target_size_px'][0]}x{cam_meta['target_size_px'][1]} ({time.monotonic() - ts:.1f}s)")

    print(f"ALL_PILES_DONE: total_frames={total_frames} elapsed={time.monotonic() - t0:.1f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
