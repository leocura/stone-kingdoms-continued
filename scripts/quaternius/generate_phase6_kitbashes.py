"""Generate 100%-pack-compatible 3D kitbash .glb sub-assemblies for Phase 6 buildings.

Reuses Quaternius Medieval Village PBR trim sheets (MI_RockTrim, MI_WoodTrim, MI_Plaster,
MI_UnevenBrick, MI_RoundTiles, MI_MetalOrnaments) and Fantasy Props cloth sheet (MI_Banner)
with metric scale and Y-up glTF export.
Outputs into gitignored oc_assets/quaternius/medieval_village/_derived/kitbashes/.

Usage:
    oc_assets/tools/blender/blender --background --python-exit-code 1 \
      --python scripts/quaternius/generate_phase6_kitbashes.py
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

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


def _make_mv_mat(mat_name: str, spec_name: str) -> bpy.types.Material:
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


def _create_obj(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material, uv_scale: float = 0.55) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _box_uv(bm, scale=uv_scale)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def _box(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    rot: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    mat = (
        Matrix.Translation(center)
        @ Matrix.Rotation(rot[2], 4, "Z")
        @ Matrix.Rotation(rot[1], 4, "Y")
        @ Matrix.Rotation(rot[0], 4, "X")
        @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    )
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def _cyl(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    r1: float,
    r2: float,
    depth: float,
    segments: int = 12,
    rot: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    mat = (
        Matrix.Translation(center)
        @ Matrix.Rotation(rot[2], 4, "Z")
        @ Matrix.Rotation(rot[1], 4, "Y")
        @ Matrix.Rotation(rot[0], 4, "X")
    )
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=r1,
        radius2=r2,
        depth=depth,
        matrix=mat,
    )


def _beam(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    r1: float,
    r2: float | None = None,
    segments: int = 8,
) -> None:
    v0, v1 = Vector(p0), Vector(p1)
    vec = v1 - v0
    length = vec.length
    if length < 1e-4:
        return
    mid = (v0 + v1) * 0.5
    quat = vec.normalized().to_track_quat("Z", "Y")
    mat = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=r1,
        radius2=r1 if r2 is None else r2,
        depth=length,
        matrix=mat,
    )


def _export(objs: list[bpy.types.Object], filename: str) -> None:
    out_path = OUT_DIR / filename
    out_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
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


def build_forge_and_oven() -> None:
    # 1. Blacksmith forge hearth (stone hood, masonry base, glowing coals, bellows)
    reset_scene()
    brick = _make_mv_mat("MI_UnevenBrick", "MI_UnevenBrick")
    rock = _make_mv_mat("MI_RockTrim", "MI_RockTrim")
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    coal = _make_simple_mat(
        "SK_ForgeCoal",
        (0.95, 0.25, 0.03, 1.0),
        roughness=0.85,
        emission=(1.0, 0.34, 0.04, 1.0),
        emission_strength=4.2,
    )
    objs: list[bpy.types.Object] = []
    bm_b = bmesh.new()
    _box(bm_b, (0.0, 0.0, 0.55), (1.80, 1.25, 1.10))
    _box(bm_b, (0.0, 0.42, 1.75), (1.65, 0.42, 1.35))
    # Chimney flue hood
    _cyl(bm_b, (0.0, 0.25, 2.55), 0.72, 0.42, 1.35, segments=4, rot=(0.0, 0.0, math.pi / 4.0))
    _box(bm_b, (0.0, 0.25, 3.60), (0.68, 0.68, 1.00))
    objs.append(_create_obj("Forge_Masonry", bm_b, brick, 0.55))

    bm_r = bmesh.new()
    _box(bm_r, (0.0, 0.0, 1.14), (1.94, 1.38, 0.14))
    _box(bm_r, (0.0, 0.25, 4.14), (0.82, 0.82, 0.16))
    objs.append(_create_obj("Forge_Trim", bm_r, rock, 0.6))

    bm_c = bmesh.new()
    _box(bm_c, (0.0, -0.06, 1.24), (1.10, 0.74, 0.16))
    objs.append(_create_obj("Forge_Coals", bm_c, coal, 1.0))

    bm_w = bmesh.new()
    _box(bm_w, (-1.12, -0.10, 1.18), (0.64, 0.48, 0.34), (0.0, -0.18, 0.0))
    objs.append(_create_obj("Forge_Bellows", bm_w, wood, 0.8))
    _export(objs, "Forge_Hearth.glb")

    # 2. Bakery domed brick oven with glowing mouth & wooden peel
    reset_scene()
    brick = _make_mv_mat("MI_UnevenBrick", "MI_UnevenBrick")
    rock = _make_mv_mat("MI_RockTrim", "MI_RockTrim")
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    ember = _make_simple_mat(
        "SK_OvenEmber",
        (0.95, 0.38, 0.06, 1.0),
        roughness=0.85,
        emission=(1.0, 0.40, 0.06, 1.0),
        emission_strength=3.6,
    )
    objs2: list[bpy.types.Object] = []
    bm_ob = bmesh.new()
    _box(bm_ob, (0.0, 0.0, 0.48), (1.95, 1.55, 0.96))
    bmesh.ops.create_uvsphere(
        bm_ob,
        u_segments=14,
        v_segments=8,
        radius=0.92,
        matrix=Matrix.Translation((0.0, 0.12, 1.10)) @ Matrix.Diagonal((1.05, 0.88, 0.92, 1.0)),
    )
    _box(bm_ob, (0.0, 0.55, 2.25), (0.58, 0.58, 1.40))
    objs2.append(_create_obj("Oven_Brick", bm_ob, brick, 0.6))

    bm_or = bmesh.new()
    _box(bm_or, (0.0, 0.0, 0.98), (2.10, 1.72, 0.12))
    _box(bm_or, (0.0, -0.68, 1.38), (0.86, 0.30, 0.68))
    objs2.append(_create_obj("Oven_StoneMouth", bm_or, rock, 0.7))

    bm_oe = bmesh.new()
    _box(bm_oe, (0.0, -0.78, 1.30), (0.56, 0.14, 0.44))
    objs2.append(_create_obj("Oven_Glow", bm_oe, ember, 1.0))

    bm_ow = bmesh.new()
    _cyl(bm_ow, (1.18, -0.35, 0.90), 0.03, 0.03, 1.85, segments=6, rot=(0.18, -0.10, 0.0))
    _box(bm_ow, (1.10, -0.20, 1.72), (0.34, 0.06, 0.38))
    objs2.append(_create_obj("Oven_Peel", bm_ow, wood, 0.8))
    _export(objs2, "Bakery_BrickOven.glb")


def build_tanner_rack() -> None:
    reset_scene()
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    hide = _make_simple_mat("SK_TannedHide", (0.52, 0.31, 0.16, 1.0), roughness=0.88)
    vat_water = _make_simple_mat("SK_TanningVat", (0.24, 0.14, 0.08, 1.0), roughness=0.14)
    objs: list[bpy.types.Object] = []

    bm_w = bmesh.new()
    # A-frame timber rack
    _beam(bm_w, (-0.75, -0.30, 0.0), (-0.75, 0.05, 1.85), 0.065)
    _beam(bm_w, (0.75, -0.30, 0.0), (0.75, 0.05, 1.85), 0.065)
    _beam(bm_w, (-0.75, 0.45, 0.0), (-0.75, 0.05, 1.85), 0.055)
    _beam(bm_w, (0.75, 0.45, 0.0), (0.75, 0.05, 1.85), 0.055)
    _box(bm_w, (0.0, 0.02, 1.68), (1.72, 0.10, 0.10))
    _box(bm_w, (0.0, -0.22, 0.38), (1.72, 0.10, 0.10))
    # Wooden tanning tub beside rack
    _cyl(bm_w, (1.45, -0.10, 0.32), 0.56, 0.62, 0.64, segments=12)
    objs.append(_create_obj("Tanner_FrameAndTub", bm_w, wood, 0.65))

    bm_h = bmesh.new()
    # Stretched leather hide tilted on rack
    _box(bm_h, (0.0, -0.11, 1.04), (1.16, 0.06, 1.08), (math.radians(-14.0), 0.0, 0.0))
    objs.append(_create_obj("Tanner_Hide", bm_h, hide, 0.8))

    bm_v = bmesh.new()
    _cyl(bm_v, (1.45, -0.10, 0.62), 0.54, 0.54, 0.04, segments=12)
    objs.append(_create_obj("Tanner_VatLiquid", bm_v, vat_water, 0.8))
    _export(objs, "Tanner_Rack.glb")


def build_lumber_stacks() -> None:
    # Medium log stack + sawn plank stack for WoodcutterHut
    reset_scene()
    bark = _make_simple_mat("SK_LogBark", (0.34, 0.22, 0.13, 1.0), roughness=0.92)
    cut = _make_simple_mat("SK_LogCutEnd", (0.70, 0.53, 0.33, 1.0), roughness=0.86)
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    objs: list[bpy.types.Object] = []

    bm_bark = bmesh.new()
    bm_end = bmesh.new()
    rows = [(4, 0.18), (3, 0.49), (2, 0.80)]
    for count, z in rows:
        for i in range(count):
            y = (i - (count - 1) * 0.5) * 0.37
            _cyl(bm_bark, (0.0, y, z), 0.17, 0.17, 2.05, segments=10, rot=(0.0, math.pi / 2.0, 0.0))
            _cyl(bm_end, (-1.03, y, z), 0.16, 0.16, 0.04, segments=10, rot=(0.0, math.pi / 2.0, 0.0))
            _cyl(bm_end, (1.03, y, z), 0.16, 0.16, 0.04, segments=10, rot=(0.0, math.pi / 2.0, 0.0))
    objs.append(_create_obj("Lumber_Logs", bm_bark, bark, 0.6))
    objs.append(_create_obj("Lumber_Ends", bm_end, cut, 0.8))

    # Neat plank stack resting beside logs
    bm_p = bmesh.new()
    for layer in range(5):
        z = 0.08 + layer * 0.14
        for j in range(3):
            y = -1.35 + j * 0.30
            _box(bm_p, (0.0, y, z), (1.85, 0.25, 0.10))
    objs.append(_create_obj("Lumber_Planks", bm_p, wood, 0.6))
    _export(objs, "Lumber_YardStack.glb")

    # Sawbuck trestle with log for WoodcutterHut yard
    reset_scene()
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    bark = _make_simple_mat("SK_SawBark", (0.36, 0.23, 0.14, 1.0), roughness=0.92)
    objs2: list[bpy.types.Object] = []
    bm_t = bmesh.new()
    for sx in (-0.55, 0.55):
        _beam(bm_t, (sx, -0.35, 0.0), (sx, 0.35, 0.92), 0.055)
        _beam(bm_t, (sx, 0.35, 0.0), (sx, -0.35, 0.92), 0.055)
    _box(bm_t, (0.0, 0.0, 0.34), (1.24, 0.10, 0.10))
    objs2.append(_create_obj("Sawbuck_Frame", bm_t, wood, 0.7))
    bm_l = bmesh.new()
    _cyl(bm_l, (0.0, 0.0, 0.72), 0.17, 0.16, 1.90, segments=10, rot=(0.0, math.pi / 2.0, 0.0))
    objs2.append(_create_obj("Sawbuck_Log", bm_l, bark, 0.6))
    _export(objs2, "Lumber_Sawbuck.glb")


def build_quarry_crane_and_blocks() -> None:
    reset_scene()
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    rock = _make_mv_mat("MI_RockTrim", "MI_RockTrim")
    metal = _make_mv_mat("MI_MetalOrnaments", "MI_MetalOrnaments")
    rope = _make_simple_mat("SK_QuarryRope", (0.48, 0.37, 0.22, 1.0), roughness=0.92)
    objs: list[bpy.types.Object] = []

    bm_w = bmesh.new()
    # Heavy timber sill base + mast + angled jib boom + rear stay braces
    _box(bm_w, (0.0, 0.0, 0.18), (2.40, 2.40, 0.36))
    _box(bm_w, (0.0, 0.0, 3.00), (0.34, 0.34, 5.60))
    _beam(bm_w, (0.0, 0.0, 3.60), (2.55, -1.65, 6.20), 0.16, 0.13, segments=8)
    _beam(bm_w, (-1.05, 0.95, 0.32), (0.0, 0.0, 4.40), 0.11, 0.10, segments=6)
    _beam(bm_w, (1.05, 0.95, 0.32), (0.0, 0.0, 4.40), 0.11, 0.10, segments=6)
    _beam(bm_w, (0.0, -1.10, 0.32), (0.0, 0.0, 3.20), 0.11, 0.10, segments=6)
    # Treadwheel winch drum on side
    _cyl(bm_w, (-0.52, 0.45, 1.65), 1.05, 1.05, 0.34, segments=14, rot=(0.0, math.pi / 2.0, 0.0))
    objs.append(_create_obj("Quarry_CraneTimber", bm_w, wood, 0.48))

    bm_m = bmesh.new()
    _cyl(bm_m, (2.50, -1.62, 6.08), 0.24, 0.24, 0.12, segments=12, rot=(0.0, math.pi / 2.0, 0.5))
    # Sling hook
    _box(bm_m, (2.50, -1.62, 2.95), (0.18, 0.18, 0.22))
    objs.append(_create_obj("Quarry_CraneIron", bm_m, metal, 1.0))

    bm_rp = bmesh.new()
    _beam(bm_rp, (0.0, 0.0, 5.72), (2.50, -1.62, 6.18), 0.04, 0.04, segments=6)
    _beam(bm_rp, (2.50, -1.62, 6.05), (2.50, -1.62, 2.98), 0.04, 0.04, segments=6)
    objs.append(_create_obj("Quarry_CraneRope", bm_rp, rope, 1.2))

    # Suspended cut ashlar block & stacked quarry blocks at base
    bm_rk = bmesh.new()
    _box(bm_rk, (2.50, -1.62, 2.28), (1.05, 0.90, 0.85))
    _box(bm_rk, (-1.85, -1.25, 0.50), (1.20, 0.98, 1.00))
    _box(bm_rk, (-0.55, -1.45, 0.45), (1.02, 0.92, 0.90))
    _box(bm_rk, (-1.20, -1.35, 1.38), (1.10, 0.88, 0.82))
    objs.append(_create_obj("Quarry_Blocks", bm_rk, rock, 0.55))

    _export(objs, "Quarry_CraneAndBlocks.glb")


def build_mine_headframe() -> None:
    reset_scene()
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    rock = _make_mv_mat("MI_RockTrim", "MI_RockTrim")
    metal = _make_mv_mat("MI_MetalOrnaments", "MI_MetalOrnaments")
    pit = _make_simple_mat("SK_MineAbyss", (0.02, 0.02, 0.03, 1.0), roughness=0.98)
    ore = _make_simple_mat("SK_SmelterGlow", (0.95, 0.30, 0.04, 1.0), roughness=0.7, emission=(1.0, 0.34, 0.05, 1.0), emission_strength=3.8)
    objs: list[bpy.types.Object] = []

    bm_r = bmesh.new()
    # Stone shaft collar & terraced rock rim
    _box(bm_r, (0.0, 0.0, 0.32), (3.40, 3.00, 0.64))
    # Small side smelter chimney
    _box(bm_r, (2.15, 0.35, 0.85), (1.35, 1.25, 1.70))
    _cyl(bm_r, (2.15, 0.55, 2.35), 0.55, 0.36, 1.50, segments=8)
    objs.append(_create_obj("Mine_StoneCollarAndSmelter", bm_r, rock, 0.5))

    bm_p = bmesh.new()
    _box(bm_p, (0.0, -0.05, 0.66), (1.95, 1.65, 0.14))
    objs.append(_create_obj("Mine_PitDark", bm_p, pit, 1.0))

    bm_g = bmesh.new()
    _box(bm_g, (2.15, -0.25, 0.72), (0.62, 0.16, 0.52))
    objs.append(_create_obj("Mine_SmelterGlow", bm_g, ore, 1.0))

    bm_w = bmesh.new()
    # A-frame pit headframe straddling shaft + winch crossbeam
    for sx in (-1.15, 1.15):
        _beam(bm_w, (sx, -1.05, 0.58), (sx * 0.72, 0.0, 4.45), 0.13, 0.11, segments=6)
        _beam(bm_w, (sx, 1.05, 0.58), (sx * 0.72, 0.0, 4.45), 0.13, 0.11, segments=6)
    _box(bm_w, (0.0, 0.0, 4.42), (2.10, 0.30, 0.28))
    _cyl(bm_w, (0.0, -0.55, 1.55), 0.22, 0.22, 2.35, segments=10, rot=(0.0, math.pi / 2.0, 0.0))
    # Iron rails stub leading away from shaft
    for rx in (-0.42, 0.42):
        _box(bm_w, (rx, -2.05, 0.08), (0.10, 1.55, 0.10))
    objs.append(_create_obj("Mine_HeadframeTimber", bm_w, wood, 0.55))

    bm_m = bmesh.new()
    _cyl(bm_m, (0.0, 0.0, 4.05), 0.52, 0.52, 0.16, segments=14, rot=(0.0, math.pi / 2.0, 0.0))
    _cyl(bm_m, (0.0, 0.0, 2.15), 0.03, 0.03, 3.60, segments=6)
    # Ore cart sitting on short rails
    _box(bm_m, (0.0, -2.05, 0.52), (0.98, 1.25, 0.62))
    objs.append(_create_obj("Mine_IronCartAndPulley", bm_m, metal, 0.8))

    _export(objs, "Mine_ShaftHeadframe.glb")


def build_ox_tether() -> None:
    reset_scene()
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    rock = _make_mv_mat("MI_RockTrim", "MI_RockTrim")
    metal = _make_mv_mat("MI_MetalOrnaments", "MI_MetalOrnaments")
    water = _make_simple_mat("SK_TroughWater", (0.08, 0.20, 0.28, 1.0), roughness=0.08)
    hay = _make_simple_mat("SK_OxHay", (0.76, 0.61, 0.22, 1.0), roughness=0.95)
    objs: list[bpy.types.Object] = []

    bm_r = bmesh.new()
    _cyl(bm_r, (0.0, 0.0, 0.08), 1.55, 1.50, 0.16, segments=12)
    # Stone water trough
    _box(bm_r, (0.78, -0.35, 0.36), (0.95, 0.62, 0.44))
    objs.append(_create_obj("OxTether_BaseAndTrough", bm_r, rock, 0.65))

    bm_wa = bmesh.new()
    _box(bm_wa, (0.78, -0.35, 0.59), (0.78, 0.44, 0.04))
    objs.append(_create_obj("OxTether_Water", bm_wa, water, 1.0))

    bm_w = bmesh.new()
    # Heavy central timber hitching post + Y-brace + cross yoke + fence stub
    _cyl(bm_w, (-0.28, 0.18, 0.92), 0.18, 0.14, 1.72, segments=8)
    _box(bm_w, (-0.28, 0.18, 1.28), (1.35, 0.14, 0.14))
    _beam(bm_w, (-0.88, 0.18, 0.0), (-0.88, 0.18, 1.28), 0.09)
    _beam(bm_w, (0.32, 0.18, 0.0), (0.32, 0.18, 1.28), 0.09)
    objs.append(_create_obj("OxTether_Post", bm_w, wood, 0.6))

    bm_m = bmesh.new()
    _cyl(bm_m, (-0.28, 0.02, 1.08), 0.11, 0.11, 0.04, segments=10, rot=(math.pi / 2.0, 0.0, 0.0))
    objs.append(_create_obj("OxTether_Ring", bm_m, metal, 1.0))

    bm_h = bmesh.new()
    _box(bm_h, (-0.65, -0.58, 0.34), (0.82, 0.62, 0.52), (0.0, 0.0, 0.25))
    _box(bm_h, (-0.52, -0.45, 0.72), (0.58, 0.48, 0.36), (0.0, 0.0, -0.3))
    objs.append(_create_obj("OxTether_Hay", bm_h, hay, 0.9))

    _export(objs, "OxTether_PostAndTrough.glb")


def build_pitch_rig() -> None:
    reset_scene()
    rock = _make_mv_mat("MI_RockTrim", "MI_RockTrim")
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    tar = _make_simple_mat("SK_PitchTar", (0.03, 0.03, 0.04, 1.0), roughness=0.07, metallic=0.15)
    objs: list[bpy.types.Object] = []

    bm_r = bmesh.new()
    # Irregular stone curb encircling bubbling pitch bog
    for i in range(16):
        ang = (2.0 * math.pi * i) / 16.0
        r = 2.15 + (i % 3) * 0.14
        _box(bm_r, (math.cos(ang) * r, math.sin(ang) * r, 0.18), (0.88, 0.52, 0.36), (0.0, 0.0, ang + math.pi / 2.0))
    objs.append(_create_obj("PitchRig_Curb", bm_r, rock, 0.6))

    bm_t = bmesh.new()
    _cyl(bm_t, (0.0, 0.0, 0.08), 2.18, 2.10, 0.16, segments=16)
    objs.append(_create_obj("PitchRig_TarPool", bm_t, tar, 0.5))

    bm_w = bmesh.new()
    # Timber duckboard platform extending onto the bog + dipper crane lever
    for px in (-1.2, -0.8, -0.4, 0.0, 0.4):
        _box(bm_w, (px, -1.55, 0.34), (0.34, 2.20, 0.08))
    _beam(bm_w, (-1.15, -2.15, 0.0), (-1.15, -2.15, 2.45), 0.11)
    _beam(bm_w, (-1.15, -2.15, 2.28), (0.85, -0.35, 3.05), 0.085, 0.065)
    _beam(bm_w, (0.85, -0.35, 3.05), (0.85, -0.35, 0.48), 0.025, 0.025)
    # Dipper bucket hovering over pitch
    _cyl(bm_w, (0.85, -0.35, 0.45), 0.24, 0.28, 0.42, segments=10)
    objs.append(_create_obj("PitchRig_DeckAndLever", bm_w, wood, 0.6))

    _export(objs, "PitchRig_TarPit.glb")


def build_windmill() -> None:
    # 1. Tapered octagonal stone+plaster tower + conical shingled cap + wooden hub facing -Y (glTF +Z)
    reset_scene()
    rock = _make_mv_mat("MI_RockTrim", "MI_RockTrim")
    plaster = _make_mv_mat("MI_Plaster", "MI_Plaster")
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    roof = _make_mv_mat("MI_RoundTiles", "MI_RoundTiles")
    objs: list[bpy.types.Object] = []

    bm_r = bmesh.new()
    # Ground masonry drum base (height 2.8 m)
    _cyl(bm_r, (0.0, 0.0, 0.16), 2.85, 2.75, 0.32, segments=8)
    _cyl(bm_r, (0.0, 0.0, 1.55), 2.60, 2.38, 2.60, segments=8)
    objs.append(_create_obj("Windmill_StoneBase", bm_r, rock, 0.42))

    bm_p = bmesh.new()
    # Upper tapered plaster shaft (2.8 m -> 7.6 m)
    _cyl(bm_p, (0.0, 0.0, 5.20), 2.32, 1.72, 4.95, segments=8)
    objs.append(_create_obj("Windmill_TowerShaft", bm_p, plaster, 0.35))

    bm_rf = bmesh.new()
    # Conical tiled cap (7.6 m -> 10.1 m)
    _cyl(bm_rf, (0.0, 0.0, 8.85), 2.15, 0.16, 2.60, segments=8)
    objs.append(_create_obj("Windmill_RoofCap", bm_rf, roof, 0.52))

    bm_w = bmesh.new()
    # Timber balcony ring around base of plaster shaft (z = 2.85 m) + door frame
    _cyl(bm_w, (0.0, 0.0, 2.85), 2.62, 2.62, 0.18, segments=8)
    for i in range(8):
        ang = (2.0 * math.pi * i) / 8.0
        _cyl(bm_w, (math.cos(ang) * 2.48, math.sin(ang) * 2.48, 3.30), 0.07, 0.07, 0.90, segments=6)
        ang2 = (2.0 * math.pi * (i + 1)) / 8.0
        _beam(bm_w, (math.cos(ang) * 2.48, math.sin(ang) * 2.48, 3.68), (math.cos(ang2) * 2.48, math.sin(ang2) * 2.48, 3.68), 0.06)
    # Front doorway facing +X / -Y
    _box(bm_w, (0.0, -2.52, 1.05), (1.15, 0.36, 1.85))
    # Rear tailpole
    _beam(bm_w, (0.0, 1.65, 7.65), (0.0, 3.85, 0.45), 0.12, 0.09, segments=6)
    # Protruding horizontal axle shaft facing -Y (glTF +Z) at z = 7.75 m
    _cyl(bm_w, (0.0, -2.05, 7.75), 0.24, 0.20, 1.75, segments=8, rot=(math.pi / 2.0, 0.0, 0.0))
    objs.append(_create_obj("Windmill_TimberTrim", bm_w, wood, 0.55))

    _export(objs, "Windmill_TowerBase.glb")

    # 2. Separate rotating 4-blade sail cross centered at (0, 0, 0), lying in Blender X-Z plane (facing -Y -> glTF +Z)
    reset_scene()
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    cloth = _make_simple_mat("SK_SailCloth", (0.93, 0.89, 0.78, 1.0), roughness=0.86)
    objs2: list[bpy.types.Object] = []

    bm_sw = bmesh.new()
    bm_sc = bmesh.new()
    _cyl(bm_sw, (0.0, 0.0, 0.0), 0.32, 0.32, 0.48, segments=8, rot=(math.pi / 2.0, 0.0, 0.0))
    arm_len = 3.55
    for k in range(4):
        ang = k * (math.pi * 0.5)
        ca, sa = math.cos(ang), math.sin(ang)
        # Radial main spar
        _beam(bm_sw, (0.0, 0.0, 0.0), (ca * arm_len, 0.0, sa * arm_len), 0.095, 0.065, segments=6)
        # Tangential lattice frame + cloth sheet offset slightly along arm
        tx, tz = -sa, ca
        for r in (0.95, 1.60, 2.25, 2.90, 3.45):
            _beam(bm_sw, (ca * r - tx * 0.06, 0.0, sa * r - tz * 0.06), (ca * r + tx * 0.92, 0.0, sa * r + tz * 0.92), 0.04, 0.04, segments=4)
        _beam(bm_sw, (ca * 0.95 + tx * 0.92, 0.0, sa * 0.95 + tz * 0.92), (ca * 3.45 + tx * 0.92, 0.0, sa * 3.45 + tz * 0.92), 0.04, 0.04, segments=4)
        # Sail cloth panel slightly angled for crisp shading
        cx = ca * 2.20 + tx * 0.48
        cz = sa * 2.20 + tz * 0.48
        _box(bm_sc, (cx, -0.05, cz), (2.46, 0.04, 0.84), (0.0, -ang, 0.0))
    objs2.append(_create_obj("Windmill_SailLattice", bm_sw, wood, 0.6))
    objs2.append(_create_obj("Windmill_SailCanvas", bm_sc, cloth, 0.5))

    _export(objs2, "Windmill_SailCross.glb")


def build_farm_props() -> None:
    # 1. Golden wheat field patch (for WheatFarm yard)
    reset_scene()
    straw = _make_simple_mat("SK_WheatGold", (0.86, 0.69, 0.22, 1.0), roughness=0.92)
    soil = _make_simple_mat("SK_FarmSoil", (0.28, 0.20, 0.13, 1.0), roughness=0.98)
    objs: list[bpy.types.Object] = []
    bm_s = bmesh.new()
    _box(bm_s, (0.0, 0.0, 0.04), (2.60, 2.20, 0.08))
    objs.append(_create_obj("WheatPatch_Soil", bm_s, soil, 0.6))
    bm_w = bmesh.new()
    for ix in range(-3, 4):
        for iy in range(-2, 3):
            x = ix * 0.34
            y = iy * 0.38
            _cyl(bm_w, (x, y, 0.42), 0.14, 0.07, 0.72, segments=6, rot=(0.06 * ((ix + iy) % 3 - 1), 0.05 * (ix % 2), 0.0))
    objs.append(_create_obj("WheatPatch_Stalks", bm_w, straw, 1.0))
    _export(objs, "Crop_WheatPatch.glb")

    # 2. Hops trellis poles & climbing green bines
    reset_scene()
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    hops = _make_simple_mat("SK_HopsGreen", (0.23, 0.40, 0.14, 1.0), roughness=0.90)
    objs2: list[bpy.types.Object] = []
    bm_p = bmesh.new()
    for px in (-0.95, 0.0, 0.95):
        for py in (-0.65, 0.65):
            _cyl(bm_p, (px, py, 1.15), 0.065, 0.045, 2.30, segments=6)
    _box(bm_p, (0.0, -0.65, 2.15), (2.15, 0.06, 0.06))
    _box(bm_p, (0.0, 0.65, 2.15), (2.15, 0.06, 0.06))
    objs2.append(_create_obj("Hops_Poles", bm_p, wood, 0.7))
    bm_v = bmesh.new()
    for px in (-0.95, 0.0, 0.95):
        for py in (-0.65, 0.65):
            _cyl(bm_v, (px, py, 1.25), 0.14, 0.24, 1.85, segments=7)
    _box(bm_v, (0.0, -0.65, 2.08), (2.05, 0.30, 0.32))
    _box(bm_v, (0.0, 0.65, 2.08), (2.05, 0.30, 0.32))
    objs2.append(_create_obj("Hops_Vines", bm_v, hops, 0.8))
    _export(objs2, "Crop_HopsTrellis.glb")

    # 3. Cheese press & milk churn cluster (for DairyFarm yard)
    reset_scene()
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    cheese = _make_simple_mat("SK_CheeseWax", (0.90, 0.72, 0.24, 1.0), roughness=0.65)
    metal = _make_mv_mat("MI_MetalOrnaments", "MI_MetalOrnaments")
    objs3: list[bpy.types.Object] = []
    bm_c = bmesh.new()
    _cyl(bm_c, (-0.38, -0.15, 0.16), 0.28, 0.28, 0.28, segments=12)
    _cyl(bm_c, (-0.38, -0.15, 0.44), 0.26, 0.26, 0.26, segments=12)
    _cyl(bm_c, (0.18, -0.22, 0.16), 0.28, 0.28, 0.28, segments=12)
    objs3.append(_create_obj("Dairy_CheeseWheels", bm_c, cheese, 1.0))
    bm_cw = bmesh.new()
    _box(bm_cw, (-0.12, 0.35, 0.55), (0.95, 0.62, 0.14))
    for sx in (-0.48, 0.24):
        _box(bm_cw, (sx, 0.35, 0.26), (0.10, 0.54, 0.52))
    objs3.append(_create_obj("Dairy_Table", bm_cw, wood, 0.7))
    bm_cm = bmesh.new()
    _cyl(bm_cm, (0.68, 0.25, 0.34), 0.18, 0.14, 0.68, segments=10)
    _cyl(bm_cm, (0.96, -0.05, 0.30), 0.16, 0.12, 0.60, segments=10)
    objs3.append(_create_obj("Dairy_MilkChurns", bm_cm, metal, 1.0))
    _export(objs3, "Dairy_YardProps.glb")


def build_archery_target() -> None:
    reset_scene()
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    straw = _make_simple_mat("SK_TargetStraw", (0.86, 0.78, 0.54, 1.0), roughness=0.95)
    ring_red = _make_simple_mat("SK_TargetRed", (0.80, 0.16, 0.14, 1.0), roughness=0.88)
    ring_blue = _make_simple_mat("SK_TargetBlue", (0.16, 0.36, 0.76, 1.0), roughness=0.88)
    ring_gold = _make_simple_mat("SK_TargetGold", (0.95, 0.78, 0.14, 1.0), roughness=0.82)
    objs: list[bpy.types.Object] = []

    bm_w = bmesh.new()
    # Easel tripod stand tilted back slightly facing -Y (glTF +Z)
    _beam(bm_w, (-0.52, -0.22, 0.0), (-0.08, 0.06, 2.05), 0.055)
    _beam(bm_w, (0.52, -0.22, 0.0), (0.08, 0.06, 2.05), 0.055)
    _beam(bm_w, (0.0, 0.72, 0.0), (0.0, 0.06, 2.00), 0.055)
    _box(bm_w, (0.0, -0.05, 0.92), (1.05, 0.08, 0.08))
    objs.append(_create_obj("ArcheryTarget_Easel", bm_w, wood, 0.75))

    rot_face = (math.pi / 2.0 - 0.14, 0.0, 0.0)
    bm_st = bmesh.new()
    _cyl(bm_st, (0.0, -0.08, 1.44), 0.64, 0.64, 0.24, segments=16, rot=rot_face)
    objs.append(_create_obj("ArcheryTarget_Straw", bm_st, straw, 0.8))
    bm_bl = bmesh.new()
    _cyl(bm_bl, (0.0, -0.21, 1.42), 0.46, 0.46, 0.03, segments=16, rot=rot_face)
    objs.append(_create_obj("ArcheryTarget_Blue", bm_bl, ring_blue, 1.0))
    bm_rd = bmesh.new()
    _cyl(bm_rd, (0.0, -0.23, 1.42), 0.31, 0.31, 0.03, segments=16, rot=rot_face)
    objs.append(_create_obj("ArcheryTarget_Red", bm_rd, ring_red, 1.0))
    bm_gd = bmesh.new()
    _cyl(bm_gd, (0.0, -0.25, 1.42), 0.15, 0.15, 0.03, segments=16, rot=rot_face)
    objs.append(_create_obj("ArcheryTarget_Gold", bm_gd, ring_gold, 1.0))

    _export(objs, "Archery_TargetStand.glb")


def build_stockpile_platform() -> None:
    reset_scene()
    rock = _make_mv_mat("MI_RockTrim", "MI_RockTrim")
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    objs: list[bpy.types.Object] = []

    bm_r = bmesh.new()
    # Flat 5x5 tile yard (9.90 x 9.90 m) at height 0.18 m
    _box(bm_r, (0.0, 0.0, 0.08), (9.80, 9.80, 0.16))
    # Subtle raised outer stone curb corners leaving cross aisles clear
    for sx in (-4.82, 4.82):
        _box(bm_r, (sx, -2.95, 0.22), (0.24, 3.80, 0.14))
        _box(bm_r, (sx, 2.95, 0.22), (0.24, 3.80, 0.14))
    for sy in (-4.82, 4.82):
        _box(bm_r, (-2.95, sy, 0.22), (3.80, 0.24, 0.14))
        _box(bm_r, (2.95, sy, 0.22), (3.80, 0.24, 0.14))
    objs.append(_create_obj("Stockpile_StoneDeck", bm_r, rock, 0.35))

    bm_w = bmesh.new()
    # Four timber pallet/deck pads exactly matching Stockpile's 4 2x2 quadrants:
    # (-3,-3), (+3,-3), (-3,+3), (+3,+3) in Blender X-Y (glTF X-Z)
    for qx in (-3.0, 3.0):
        for qy in (-3.0, 3.0):
            for s in (-1.45, -0.48, 0.48, 1.45):
                _box(bm_w, (qx, qy + s, 0.19), (3.55, 0.72, 0.06))
    # Short corner bollard posts framing the yard
    for cx in (-4.68, 4.68):
        for cy in (-4.68, 4.68):
            _cyl(bm_w, (cx, cy, 0.56), 0.14, 0.12, 0.88, segments=8)
    objs.append(_create_obj("Stockpile_TimberPads", bm_w, wood, 0.55))

    _export(objs, "Stockpile_Platform.glb")


def build_guild_props() -> None:
    # EngineersGuild: siege timber frame & large wooden pulley gear wheel
    reset_scene()
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    metal = _make_mv_mat("MI_MetalOrnaments", "MI_MetalOrnaments")
    objs: list[bpy.types.Object] = []
    bm_w = bmesh.new()
    # Large spoked wooden gear wheel leaned against rack
    _cyl(bm_w, (0.0, 0.0, 1.15), 1.10, 1.10, 0.18, segments=16, rot=(math.pi / 2.0 - 0.18, 0.0, 0.0))
    # A-frame miniature crane beam
    _beam(bm_w, (-1.15, 0.55, 0.0), (-0.75, 0.05, 2.75), 0.10)
    _beam(bm_w, (-0.35, 0.55, 0.0), (-0.75, 0.05, 2.75), 0.10)
    _beam(bm_w, (-0.75, 0.05, 2.65), (-0.75, -1.65, 3.25), 0.09)
    objs.append(_create_obj("Engineers_SiegeGear", bm_w, wood, 0.55))
    bm_m = bmesh.new()
    _cyl(bm_m, (0.0, 0.0, 1.15), 0.28, 0.28, 0.26, segments=10, rot=(math.pi / 2.0 - 0.18, 0.0, 0.0))
    _beam(bm_m, (-0.75, -1.60, 3.20), (-0.75, -1.60, 1.95), 0.03)
    objs.append(_create_obj("Engineers_IronHub", bm_m, metal, 1.0))
    _export(objs, "Guild_EngineersGear.glb")

    # TunnelersGuild: timbered tunnel portal & mine-shoring frame
    reset_scene()
    wood = _make_mv_mat("MI_WoodTrim", "MI_WoodTrim")
    rock = _make_mv_mat("MI_RockTrim", "MI_RockTrim")
    dark = _make_simple_mat("SK_TunnelVoid", (0.02, 0.02, 0.025, 1.0), roughness=0.98)
    objs2: list[bpy.types.Object] = []
    bm_tr = bmesh.new()
    _box(bm_tr, (0.0, 0.35, 1.15), (2.50, 1.25, 2.30))
    objs2.append(_create_obj("Tunneler_RockMound", bm_tr, rock, 0.55))
    bm_tw = bmesh.new()
    _box(bm_tw, (-0.78, -0.32, 0.96), (0.22, 0.24, 1.92))
    _box(bm_tw, (0.78, -0.32, 0.96), (0.22, 0.24, 1.92))
    _box(bm_tw, (0.0, -0.32, 1.92), (1.92, 0.28, 0.24))
    objs2.append(_create_obj("Tunneler_TimberFrame", bm_tw, wood, 0.6))
    bm_td = bmesh.new()
    _box(bm_td, (0.0, -0.26, 0.88), (1.36, 0.14, 1.76))
    objs2.append(_create_obj("Tunneler_Opening", bm_td, dark, 1.0))
    _export(objs2, "Guild_TunnelPortal.glb")


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_forge_and_oven()
    build_tanner_rack()
    build_lumber_stacks()
    build_quarry_crane_and_blocks()
    build_mine_headframe()
    build_ox_tether()
    build_pitch_rig()
    build_windmill()
    build_farm_props()
    build_archery_target()
    build_stockpile_platform()
    build_guild_props()
    print(f"PHASE6_KITBASH_DONE -> {OUT_DIR}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
