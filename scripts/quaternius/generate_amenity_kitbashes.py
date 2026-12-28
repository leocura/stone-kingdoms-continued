"""Generate 100%-pack-compatible 3D kitbash .glb sub-assemblies for Phase 5 amenities.

Reuses Quaternius Medieval Village PBR textures (MI_RockTrim, MI_WoodTrim, MI_MetalOrnaments)
and Fantasy Props cloth sheet (MI_Banner) with proper metric scale and Y-up glTF export.
Outputs into gitignored oc_assets/quaternius/medieval_village/_derived/kitbashes/.

Usage:
    oc_assets/tools/blender/blender --background --python-exit-code 1 \
      --python scripts/quaternius/generate_amenity_kitbashes.py
"""

from __future__ import annotations

import math
import sys
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import bmesh
import bpy
from mathutils import Matrix, Vector

import ligature_rules as lr
import material_normalizer as mn

OUT_DIR = lr.PACK_DIRS["medieval_village"]["derived_models"]


def reset_scene() -> bpy.types.Scene:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    return scene


def _make_textured_mv_mat(mat_name: str, spec_name: str) -> bpy.types.Material:
    mat = bpy.data.materials.new(mat_name)
    mat.use_nodes = True
    mat.use_backface_culling = False
    spec = mn.MEDIEVAL_VILLAGE_SPECS[spec_name]
    mn._build_normalized_material(
        mat=mat,
        pack_id="medieval_village",
        spec=spec,
        override={},
        has_vertex_color=False,
        ao_mix_for_cycles=0.0,
    )
    return mat


def _make_simple_mat(
    name: str,
    color: tuple[float, float, float, float],
    roughness: float = 0.8,
    metallic: float = 0.0,
    emission: tuple[float, float, float, float] | None = None,
    emission_strength: float = 0.0,
    team_color: bool = False,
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
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = emission
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    mat["sk_base_name"] = name
    mat["sk_pack"] = "medieval_village"
    mat["sk_team_color"] = team_color
    return mat


def _make_banner_mat() -> bpy.types.Material:
    mat = bpy.data.materials.new("MI_Banner")
    mat.use_nodes = True
    mat.use_backface_culling = False
    spec = mn.FANTASY_PROPS_SPECS["MI_Banner"]
    mn._build_normalized_material(
        mat=mat,
        pack_id="fantasy_props",
        spec=spec,
        override={"team_color": True},
        has_vertex_color=False,
        ao_mix_for_cycles=0.0,
    )
    mat["sk_team_color"] = True
    return mat


def _box_uv(bm: bmesh.types.BMesh, scale: float = 0.5) -> None:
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


def _create_mesh_obj(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material, uv_scale: float = 0.55) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _box_uv(bm, scale=uv_scale)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def _add_box(bm: bmesh.types.BMesh, center: tuple[float, float, float], size: tuple[float, float, float], rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> None:
    mat = Matrix.Translation(center) @ Matrix.Rotation(rot_euler[2], 4, "Z") @ Matrix.Rotation(rot_euler[1], 4, "Y") @ Matrix.Rotation(rot_euler[0], 4, "X") @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def _add_cyl(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    radius1: float,
    radius2: float,
    depth: float,
    segments: int = 12,
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
    cap_ends: bool = True,
) -> None:
    mat = Matrix.Translation(center) @ Matrix.Rotation(rot_euler[2], 4, "Z") @ Matrix.Rotation(rot_euler[1], 4, "Y") @ Matrix.Rotation(rot_euler[0], 4, "X")
    bmesh.ops.create_cone(
        bm,
        cap_ends=cap_ends,
        cap_tris=False,
        segments=segments,
        radius1=radius1,
        radius2=radius2,
        depth=depth,
        matrix=mat,
    )


def _export_glb(objs: list[bpy.types.Object], out_path: Path) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objs:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=str(out_path),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_materials="EXPORT",
        export_normals=True,
        export_texcoords=True,
        export_extras=True,
    )
    print(f"EXPORTED {out_path.name} ({out_path.stat().st_size / 1024:.1f} KB)")


def build_well() -> None:
    reset_scene()
    rock = _make_textured_mv_mat("MI_RockTrim", "MI_RockTrim")
    wood = _make_textured_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    metal = _make_textured_mv_mat("MI_MetalOrnaments", "MI_MetalOrnaments")
    water = _make_simple_mat("SK_WellWater", (0.05, 0.14, 0.22, 1.0), roughness=0.08, metallic=0.1)
    rope_mat = _make_simple_mat("SK_RopeCord", (0.46, 0.35, 0.20, 1.0), roughness=0.92)

    objs: list[bpy.types.Object] = []

    # 1. Stepped stone base & hollowed stone well curb (Blender Z-up)
    bm_stone = bmesh.new()
    _add_cyl(bm_stone, (0.0, 0.0, 0.07), 1.38, 1.34, 0.14, segments=12)
    # 12 masonry curb blocks arranged in a thick ring (leaves open dark shaft inside!)
    for i in range(12):
        ang = (2.0 * math.pi * i) / 12.0
        r_mid = 0.88
        cx, cy = math.cos(ang) * r_mid, math.sin(ang) * r_mid
        _add_box(bm_stone, (cx, cy, 0.48), (0.34, 0.50, 0.72), (0.0, 0.0, ang))
        # Beveled coping cap stone slightly wider
        _add_box(bm_stone, (cx, cy, 0.90), (0.42, 0.56, 0.14), (0.0, 0.0, ang))
    # Stone pillar pads supporting timber posts
    _add_box(bm_stone, (-1.02, 0.0, 0.52), (0.34, 0.34, 0.96))
    _add_box(bm_stone, (1.02, 0.0, 0.52), (0.34, 0.34, 0.96))
    objs.append(_create_mesh_obj("Well_StoneCurb", bm_stone, rock, uv_scale=0.65))

    # 2. Dark water disk recessed inside the curb
    bm_water = bmesh.new()
    _add_cyl(bm_water, (0.0, 0.0, 0.54), 0.72, 0.72, 0.06, segments=16)
    objs.append(_create_mesh_obj("Well_Water", bm_water, water, uv_scale=0.5))

    # 3. Timber posts, diagonal knee braces, ridge beam, windlass drum
    bm_wood = bmesh.new()
    _add_box(bm_wood, (-1.02, 0.0, 1.88), (0.20, 0.20, 1.85))
    _add_box(bm_wood, (1.02, 0.0, 1.88), (0.20, 0.20, 1.85))
    # Crossbeam tie & gable header
    _add_box(bm_wood, (0.0, 0.0, 2.74), (2.40, 0.20, 0.20))
    _add_box(bm_wood, (-1.02, 0.0, 2.66), (0.20, 1.38, 0.18))
    _add_box(bm_wood, (1.02, 0.0, 2.66), (0.20, 1.38, 0.18))
    # Knee braces
    _add_box(bm_wood, (-0.82, 0.0, 2.48), (0.50, 0.13, 0.13), (0.0, math.radians(-42), 0.0))
    _add_box(bm_wood, (0.82, 0.0, 2.48), (0.50, 0.13, 0.13), (0.0, math.radians(42), 0.0))
    # Windlass axle roller across X
    _add_cyl(bm_wood, (0.0, 0.0, 1.56), 0.13, 0.13, 1.88, segments=10, rot_euler=(0.0, math.pi / 2.0, 0.0))
    objs.append(_create_mesh_obj("Well_TimberFrame", bm_wood, wood, uv_scale=0.6))

    # 4. Iron axle bearings + crank handle
    bm_metal = bmesh.new()
    _add_cyl(bm_metal, (1.16, 0.0, 1.56), 0.04, 0.04, 0.30, segments=8, rot_euler=(0.0, math.pi / 2.0, 0.0))
    _add_box(bm_metal, (1.30, -0.14, 1.56), (0.05, 0.32, 0.06))
    _add_cyl(bm_metal, (1.42, -0.28, 1.56), 0.035, 0.035, 0.24, segments=8, rot_euler=(0.0, math.pi / 2.0, 0.0))
    _add_cyl(bm_metal, (-1.02, 0.0, 1.56), 0.05, 0.05, 0.28, segments=8, rot_euler=(0.0, math.pi / 2.0, 0.0))
    objs.append(_create_mesh_obj("Well_IronHardware", bm_metal, metal, uv_scale=1.0))

    # 5. Wrapped rope coil & vertical line down to bucket position
    bm_rope = bmesh.new()
    for rx in (-0.18, -0.11, -0.04, 0.03, 0.10, 0.17):
        _add_cyl(bm_rope, (rx, 0.0, 1.56), 0.155, 0.155, 0.05, segments=12, rot_euler=(0.0, math.pi / 2.0, 0.0))
    _add_cyl(bm_rope, (0.0, 0.0, 1.08), 0.025, 0.025, 0.88, segments=8)
    objs.append(_create_mesh_obj("Well_Rope", bm_rope, rope_mat, uv_scale=1.5))

    _export_glb(objs, OUT_DIR / "Well_StoneCurbAndFrame.glb")


def build_campfire() -> None:
    # Unlit stone ring + ash bed + firewood logs + cooking tripod poles
    reset_scene()
    rock = _make_textured_mv_mat("MI_RockTrim", "MI_RockTrim")
    wood = _make_textured_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    ash = _make_simple_mat("SK_AshBed", (0.16, 0.14, 0.13, 1.0), roughness=0.98)

    objs: list[bpy.types.Object] = []
    bm_stone = bmesh.new()
    for i in range(10):
        ang = (2.0 * math.pi * i) / 10.0 + (i % 2) * 0.06
        r = 0.72 + (i % 3) * 0.03
        sx = 0.28 + (i % 2) * 0.06
        sy = 0.26 + ((i + 1) % 3) * 0.04
        sz = 0.22 + (i % 2) * 0.05
        _add_box(bm_stone, (math.cos(ang) * r, math.sin(ang) * r, sz * 0.45), (sx, sy, sz), (0.08 * (i % 2), 0.06, ang))
    objs.append(_create_mesh_obj("Campfire_StoneRing", bm_stone, rock, uv_scale=0.9))

    bm_ash = bmesh.new()
    _add_cyl(bm_ash, (0.0, 0.0, 0.045), 0.62, 0.46, 0.09, segments=10)
    objs.append(_create_mesh_obj("Campfire_AshBed", bm_ash, ash, uv_scale=1.0))

    bm_wood = bmesh.new()
    # Crossed campfire logs
    for ang_deg in (12, 68, 128, 195, 255, 318):
        ang = math.radians(ang_deg)
        cx, cy = math.cos(ang) * 0.22, math.sin(ang) * 0.22
        _add_cyl(bm_wood, (cx, cy, 0.16), 0.085, 0.065, 0.88, segments=8, rot_euler=(0.0, math.radians(66), ang))
    # Tripod cooking poles rising around ring to apex at z = 1.65 m
    for ang_deg in (30, 150, 270):
        ang = math.radians(ang_deg)
        bx, by = math.cos(ang) * 0.92, math.sin(ang) * 0.92
        tx, ty = 0.0, 0.0
        p0 = Vector((bx, by, 0.0))
        p1 = Vector((tx, ty, 1.72))
        mid = (p0 + p1) * 0.5
        vec = p1 - p0
        quat = vec.normalized().to_track_quat("Z", "Y")
        mat = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
        bmesh.ops.create_cone(bm_wood, cap_ends=True, cap_tris=False, segments=8, radius1=0.055, radius2=0.042, depth=vec.length + 0.18, matrix=mat)
    # Chain/iron-rod hanger from tripod apex down to pot level
    _add_cyl(bm_wood, (0.0, 0.0, 1.24), 0.02, 0.02, 0.92, segments=6)
    objs.append(_create_mesh_obj("Campfire_LogsAndTripod", bm_wood, wood, uv_scale=0.8))

    _export_glb(objs, OUT_DIR / "Campfire_Unlit.glb")

    # Separate flames + glowing embers mesh for campfire_lit
    reset_scene()
    ember = _make_simple_mat(
        "SK_CampfireEmber",
        (0.85, 0.22, 0.04, 1.0),
        roughness=0.85,
        emission=(1.0, 0.30, 0.04, 1.0),
        emission_strength=3.6,
    )
    flame_outer = _make_simple_mat(
        "SK_CampfireFlameOuter",
        (0.98, 0.42, 0.06, 1.0),
        roughness=0.4,
        emission=(1.0, 0.44, 0.05, 1.0),
        emission_strength=4.8,
    )
    flame_inner = _make_simple_mat(
        "SK_CampfireFlameInner",
        (1.0, 0.84, 0.25, 1.0),
        roughness=0.3,
        emission=(1.0, 0.86, 0.28, 1.0),
        emission_strength=6.2,
    )
    fobjs: list[bpy.types.Object] = []
    bm_e = bmesh.new()
    _add_cyl(bm_e, (0.0, 0.0, 0.10), 0.44, 0.30, 0.08, segments=10)
    fobjs.append(_create_mesh_obj("Campfire_Embers", bm_e, ember, uv_scale=1.0))

    bm_fo = bmesh.new()
    _add_cyl(bm_fo, (0.0, 0.0, 0.42), 0.28, 0.01, 0.62, segments=7)
    _add_cyl(bm_fo, (0.14, 0.08, 0.34), 0.18, 0.01, 0.46, segments=6, rot_euler=(0.14, 0.18, 0.4))
    _add_cyl(bm_fo, (-0.15, 0.10, 0.36), 0.19, 0.01, 0.50, segments=6, rot_euler=(-0.15, -0.14, 1.2))
    _add_cyl(bm_fo, (-0.06, -0.15, 0.32), 0.16, 0.01, 0.42, segments=6, rot_euler=(0.2, -0.1, 2.3))
    fobjs.append(_create_mesh_obj("Campfire_FlamesOuter", bm_fo, flame_outer, uv_scale=1.0))

    bm_fi = bmesh.new()
    _add_cyl(bm_fi, (0.0, 0.0, 0.34), 0.14, 0.01, 0.44, segments=6)
    _add_cyl(bm_fi, (0.07, -0.04, 0.28), 0.10, 0.01, 0.30, segments=6, rot_euler=(0.1, 0.1, 0.5))
    fobjs.append(_create_mesh_obj("Campfire_FlamesInner", bm_fi, flame_inner, uv_scale=1.0))

    _export_glb(fobjs, OUT_DIR / "Campfire_Flames.glb")


def build_maypole() -> None:
    reset_scene()
    rock = _make_textured_mv_mat("MI_RockTrim", "MI_RockTrim")
    wood = _make_textured_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    banner = _make_banner_mat()
    gold = _make_simple_mat("SK_MaypoleGold", (0.88, 0.72, 0.22, 1.0), roughness=0.45, metallic=0.35)
    cream = _make_simple_mat("SK_MaypoleCream", (0.90, 0.85, 0.72, 1.0), roughness=0.78)
    garland = _make_simple_mat("SK_MaypoleGarland", (0.18, 0.44, 0.16, 1.0), roughness=0.88)

    objs: list[bpy.types.Object] = []

    # Stone collar base + 8 anchor pegs
    bm_stone = bmesh.new()
    _add_cyl(bm_stone, (0.0, 0.0, 0.14), 0.72, 0.62, 0.28, segments=10)
    objs.append(_create_mesh_obj("Maypole_Base", bm_stone, rock, uv_scale=0.8))

    # Tall turned pole (6.8 m) + crossed top wheel spokes + ground pegs
    bm_wood = bmesh.new()
    _add_cyl(bm_wood, (0.0, 0.0, 3.45), 0.18, 0.11, 6.75, segments=10)
    # Wreath crossbar spokes at z = 5.45 m
    _add_box(bm_wood, (0.0, 0.0, 5.45), (2.25, 0.12, 0.12))
    _add_box(bm_wood, (0.0, 0.0, 5.45), (0.12, 2.25, 0.12))
    for i in range(8):
        ang = (2.0 * math.pi * i) / 8.0
        _add_cyl(bm_wood, (math.cos(ang) * 2.15, math.sin(ang) * 2.15, 0.18), 0.055, 0.04, 0.38, segments=6)
    objs.append(_create_mesh_obj("Maypole_Pole", bm_wood, wood, uv_scale=0.45))

    # Green leaf garland ring + pole spiral wrap
    bm_garland = bmesh.new()
    for i in range(16):
        ang = (2.0 * math.pi * i) / 16.0
        _add_box(bm_garland, (math.cos(ang) * 1.12, math.sin(ang) * 1.12, 5.45), (0.48, 0.24, 0.24), (0.0, 0.0, ang + math.pi / 2))
    for i in range(12):
        ang = (2.0 * math.pi * i) / 12.0
        _add_box(bm_garland, (math.cos(ang) * 0.20, math.sin(ang) * 0.20, 1.4 + i * 0.34), (0.16, 0.16, 0.14), (0.0, 0.0, ang))
    objs.append(_create_mesh_obj("Maypole_Garland", bm_garland, garland, uv_scale=1.0))

    # Top gold finial orb + ribbon rosettes
    bm_gold = bmesh.new()
    bmesh.ops.create_uvsphere(bm_gold, u_segments=10, v_segments=6, radius=0.22, matrix=Matrix.Translation((0.0, 0.0, 6.95)))
    for i in range(8):
        ang = (2.0 * math.pi * i) / 8.0
        _add_box(bm_gold, (math.cos(ang) * 1.24, math.sin(ang) * 1.24, 5.45), (0.16, 0.16, 0.16), (0.0, 0.0, ang))
    objs.append(_create_mesh_obj("Maypole_Finial", bm_gold, gold, uv_scale=1.0))

    # 8 sweeping festoon ribbons (4 team-color MI_Banner + 4 warm cream)
    for is_team in (True, False):
        bm_rib = bmesh.new()
        indices = (0, 2, 4, 6) if is_team else (1, 3, 5, 7)
        for idx in indices:
            ang0 = (2.0 * math.pi * idx) / 8.0
            ang_end = ang0 + math.radians(48.0)
            steps = 10
            prev_l = prev_r = None
            for s in range(steps + 1):
                t = s / steps
                ang = ang0 + (ang_end - ang0) * t
                r = 0.22 + (2.15 - 0.22) * t
                # Gentle catenary sag between top collar (z=6.35) and ground peg (z=0.32)
                z = 6.35 * (1.0 - t) + 0.32 * t - 0.48 * math.sin(math.pi * t)
                tx = -math.sin(ang) * 0.115
                ty = math.cos(ang) * 0.115
                vl = bm_rib.verts.new((math.cos(ang) * r - tx, math.sin(ang) * r - ty, z))
                vr = bm_rib.verts.new((math.cos(ang) * r + tx, math.sin(ang) * r + ty, z))
                if prev_l is not None and prev_r is not None:
                    bm_rib.faces.new((prev_l, prev_r, vr, vl))
                prev_l, prev_r = vl, vr
        name = "Maypole_RibbonsTeam" if is_team else "Maypole_RibbonsCream"
        objs.append(_create_mesh_obj(name, bm_rib, banner if is_team else cream, uv_scale=1.0))

    _export_glb(objs, OUT_DIR / "Maypole_Assembly.glb")


def build_shrines() -> None:
    # Shrine 1: Wayside stone tabernacle niche with pitched timber cap
    reset_scene()
    rock = _make_textured_mv_mat("MI_RockTrim", "MI_RockTrim")
    wood = _make_textured_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    metal = _make_textured_mv_mat("MI_MetalOrnaments", "MI_MetalOrnaments")

    objs: list[bpy.types.Object] = []
    bm_stone = bmesh.new()
    _add_box(bm_stone, (0.0, 0.0, 0.14), (2.20, 2.20, 0.28))
    _add_box(bm_stone, (0.0, 0.0, 0.38), (1.72, 1.72, 0.22))
    # Pedestal + alcove back & side piers
    _add_box(bm_stone, (0.0, 0.0, 1.05), (1.28, 1.08, 1.12))
    _add_box(bm_stone, (0.0, -0.34, 2.18), (1.22, 0.34, 1.24))
    _add_box(bm_stone, (-0.50, 0.06, 2.18), (0.28, 0.62, 1.24))
    _add_box(bm_stone, (0.50, 0.06, 2.18), (0.28, 0.62, 1.24))
    # Lintel arch bar
    _add_box(bm_stone, (0.0, 0.02, 2.86), (1.36, 0.96, 0.26))
    objs.append(_create_mesh_obj("Shrine_TabernacleStone", bm_stone, rock, uv_scale=0.6))

    bm_wood = bmesh.new()
    # Pitched gable roof cap
    _add_box(bm_wood, (-0.42, 0.0, 3.24), (1.08, 1.38, 0.16), (0.0, math.radians(-38), 0.0))
    _add_box(bm_wood, (0.42, 0.0, 3.24), (1.08, 1.38, 0.16), (0.0, math.radians(38), 0.0))
    _add_box(bm_wood, (0.0, 0.0, 3.55), (0.20, 1.44, 0.16))
    objs.append(_create_mesh_obj("Shrine_TabernacleRoof", bm_wood, wood, uv_scale=0.65))

    bm_metal = bmesh.new()
    # Finial cross atop gable
    _add_box(bm_metal, (0.0, 0.0, 3.96), (0.10, 0.10, 0.72))
    _add_box(bm_metal, (0.0, 0.0, 4.06), (0.48, 0.09, 0.10))
    objs.append(_create_mesh_obj("Shrine_TabernacleCross", bm_metal, metal, uv_scale=1.0))

    _export_glb(objs, OUT_DIR / "Shrine_Tabernacle.glb")

    # Shrine 2: Octagonal stepped cross pedestal monument
    reset_scene()
    rock = _make_textured_mv_mat("MI_RockTrim", "MI_RockTrim")
    objs2: list[bpy.types.Object] = []
    bm_s2 = bmesh.new()
    _add_cyl(bm_s2, (0.0, 0.0, 0.14), 1.32, 1.24, 0.28, segments=8)
    _add_cyl(bm_s2, (0.0, 0.0, 0.42), 0.96, 0.88, 0.28, segments=8)
    _add_cyl(bm_s2, (0.0, 0.0, 0.74), 0.62, 0.50, 0.36, segments=8)
    # Tapered stone shaft + carved medieval wheel-cross
    _add_box(bm_s2, (0.0, 0.0, 1.88), (0.42, 0.36, 1.98))
    _add_box(bm_s2, (0.0, 0.0, 3.16), (0.34, 0.26, 0.96))
    _add_box(bm_s2, (0.0, 0.0, 3.24), (1.12, 0.24, 0.28))
    _add_cyl(bm_s2, (0.0, 0.0, 3.24), 0.38, 0.38, 0.18, segments=12, rot_euler=(math.pi / 2.0, 0.0, 0.0))
    objs2.append(_create_mesh_obj("Shrine_CrossPedestal", bm_s2, rock, uv_scale=0.6))
    _export_glb(objs2, OUT_DIR / "Shrine_CrossPedestal.glb")


def build_banner_stand() -> None:
    reset_scene()
    rock = _make_textured_mv_mat("MI_RockTrim", "MI_RockTrim")
    wood = _make_textured_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    metal = _make_textured_mv_mat("MI_MetalOrnaments", "MI_MetalOrnaments")

    objs: list[bpy.types.Object] = []
    bm_stone = bmesh.new()
    _add_cyl(bm_stone, (0.0, 0.0, 0.14), 0.44, 0.34, 0.28, segments=8)
    objs.append(_create_mesh_obj("BannerStand_Base", bm_stone, rock, uv_scale=0.8))

    bm_wood = bmesh.new()
    _add_cyl(bm_wood, (0.0, 0.0, 1.85), 0.08, 0.065, 3.45, segments=8)
    objs.append(_create_mesh_obj("BannerStand_Pole", bm_wood, wood, uv_scale=0.6))

    bm_metal = bmesh.new()
    _add_cyl(bm_metal, (0.0, 0.0, 3.68), 0.09, 0.01, 0.28, segments=8)
    objs.append(_create_mesh_obj("BannerStand_Finial", bm_metal, metal, uv_scale=1.0))

    _export_glb(objs, OUT_DIR / "Banner_PoleStand.glb")


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_well()
    build_campfire()
    build_maypole()
    build_shrines()
    build_banner_stand()
    print(f"KITBASH_DONE -> {OUT_DIR}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
