"""Audited PBR material normalizer for Quaternius MegaKits inside Blender 4.2.

Enforces exact pack-specific contracts verified from technical audits and pixel measurements:
- Medieval Village:
  * Normals swapped to Textures/Normals Godot-Unity/ (verified OpenGL Y+; glTF/ is DirectX Y-).
  * Mixed ORM vs Roughness: MI_Plaster & MI_RockTrim unpack T_*_ORM.png (R=AO, G=Roughness, B=Metallic);
    MI_WoodTrim, MI_WoodTrim_Wear, MI_Brick, MI_RedBrick, MI_RoundTiles, MI_UnevenBrick bind standalone
    grayscale T_*_Roughness.png with metallic=0.0 (ignoring T_WoodTrim_ORM.png).
- Fantasy Props:
  * Uniform ORM trim sheets (T_Trim_*_ORM.png).
  * OpenGL normals from Exports/glTF/ (explicitly ignoring Textures/Normals-UnrealEngine/).
  * Skips 4K 7.14 MB T_Page_Noise.png on MI_Page_Empty (lightweight parchment fallback).
  * Flags MI_Banner for team_mask.png isolation.
  * Multiplies COLOR_0 vertex color attribute into BaseColor on *_Vertex materials when present.
- Stylized Nature:
  * Explicit texture bindings (zero *Normal* filename globs!):
    Bark_NormalTree -> BaseColor=Bark_NormalTree.png, Normal=Bark_NormalTree_Normal.png, OPAQUE!
  * Optional Flowers.png 1008x981 -> 1024x1024 POT resize cache (preserves normalized [0,1] UVs).
  * Supports seasonal/biome BaseColor swaps & linear RGB tints (Leaf_Pine.png, Leaves_NormalTree.png,
    Leaves_TwistedTree.png, Rocks_Desert_Diffuse.png).
"""

from __future__ import annotations

from pathlib import Path
from typing import Any

from ligature_rules import PACK_DIRS, QUATERNIUS_ROOT, resolve_pack_texture

# Explicit material contracts: no fragile substring globs!
MEDIEVAL_VILLAGE_SPECS: dict[str, dict[str, Any]] = {
    "MI_Plaster": {
        "base_color": "T_Plaster_BaseColor.png",
        "orm": "T_Plaster_ORM.png",
        "normal": "T_Plaster_Normal.png",
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_RockTrim": {
        "base_color": "T_RockTrim_BaseColor.png",
        "orm": "T_RockTrim_ORM.png",
        "normal": "T_RockTrim_Normal.png",
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_WoodTrim": {
        "base_color": "T_WoodTrim_BaseColor.png",
        "roughness_map": "T_WoodTrim_Roughness.png",
        "normal": "T_WoodTrim_Normal.png",
        "metallic": 0.0,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_WoodTrim_Wear": {
        "base_color": "T_WoodTrim_BaseColor.png",
        "roughness_map": "T_WoodTrim_Roughness.png",
        "normal": "T_WoodTrim_Normal.png",
        "metallic": 0.0,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_Brick": {
        "base_color": "T_Brick_BaseColor.png",
        "roughness_map": "T_Brick_Roughness.png",
        "normal": "T_Brick_Normal.png",
        "metallic": 0.0,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_RedBrick": {
        "base_color": "T_RedBrick_BaseColor.png",
        "roughness_map": "T_Brick_Roughness.png",
        "normal": "T_Brick_Normal.png",
        "metallic": 0.0,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_RoundTiles": {
        "base_color": "T_RoundTiles_BaseColor.png",
        "roughness_map": "T_RoundTiles_Roughness.png",
        "normal": "T_RoundTiles_Normal.png",
        "metallic": 0.0,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_UnevenBrick": {
        "base_color": "T_UnevenBrick_BaseColor.png",
        "roughness_map": "T_UnevenBrick_Roughness.png",
        "normal": "T_UnevenBrick_Normal.png",
        "metallic": 0.0,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_MetalOrnaments": {
        "base_color": "T_MetalOrnaments_BaseColor.png",
        "roughness_map": "T_MetalOrnaments_Roughness.png",
        "normal": None,
        "metallic": 1.0,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_WindowGlass": {
        "solid_color": (0.14, 0.19, 0.24, 1.0),
        "metallic": 0.0,
        "roughness": 0.15,
        "alpha_mode": "BLEND",
        "alpha": 0.58,
        "double_sided": True,
    },
    "MI_Vine": {
        "base_color": "T_VineLeaf_png.png",
        "metallic": 0.0,
        "roughness": 0.72,
        "alpha_mode": "MASK",
        "alpha_cutoff": 0.2,
        "double_sided": True,
    },
}

FANTASY_PROPS_SPECS: dict[str, dict[str, Any]] = {
    "MI_Trim_Metal": {
        "base_color": "T_Trim_Metal_BaseColor.png",
        "orm": "T_Trim_Metal_ORM.png",
        "normal": "T_Trim_Metal_Normal.png",
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_Trim_Metal_Vertex": {
        "base_color": "T_Trim_Metal_BaseColor.png",
        "orm": "T_Trim_Metal_ORM.png",
        "normal": "T_Trim_Metal_Normal.png",
        "use_vertex_color": True,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_Trim_Furniture": {
        "base_color": "T_Trim_Furniture_BaseColor.png",
        "orm": "T_Trim_Furniture_ORM.png",
        "normal": "T_Trim_Furniture_Normal.png",
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_Trim_Props": {
        "base_color": "T_Trim_Props_BaseColor.png",
        "orm": "T_Trim_Props_ORM.png",
        "normal": "T_Trim_Props_Normal.png",
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_Trim_Props_Vertex": {
        "base_color": "T_Trim_Props_BaseColor.png",
        "orm": "T_Trim_Props_ORM.png",
        "normal": "T_Trim_Props_Normal.png",
        "use_vertex_color": True,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_Trim_Cloth": {
        "base_color": "T_Trim_Cloth_BaseColor.png",
        "orm": "T_Trim_Cloth_ORM.png",
        "normal": "T_Trim_Cloth_Normal.png",
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "MI_Banner": {
        "base_color": "T_Trim_Cloth_BaseColor.png",
        "orm": "T_Trim_Cloth_ORM.png",
        "normal": "T_Trim_Cloth_Normal.png",
        "alpha_mode": "OPAQUE",
        "double_sided": True,
        "team_color": True,
    },
    "MI_Page_Empty": {
        # Skip 4096x4096 (7.14 MB) T_Page_Noise.png for lightweight RTS sprites / .glb export
        "solid_color": (0.85, 0.79, 0.65, 1.0),
        "metallic": 0.0,
        "roughness": 0.85,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
}

STYLIZED_NATURE_SPECS: dict[str, dict[str, Any]] = {
    "Bark_NormalTree": {
        "base_color": "Bark_NormalTree.png",
        "normal": "Bark_NormalTree_Normal.png",
        "metallic": 0.0,
        "roughness": 0.92,
        # Audited fix: override glTF MASK -> OPAQUE!
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "Bark_DeadTree": {
        "base_color": "Bark_DeadTree.png",
        "normal": "Bark_DeadTree_Normal.png",
        "metallic": 0.0,
        "roughness": 0.94,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "Bark_TwistedTree": {
        "base_color": "Bark_TwistedTree.png",
        "normal": "Bark_TwistedTree_Normal.png",
        "metallic": 0.0,
        "roughness": 0.94,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "PathRocks": {
        "base_color": "PathRocks_Diffuse.png",
        "metallic": 0.0,
        "roughness": 0.88,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "Rocks": {
        "base_color": "Rocks_Diffuse.png",
        "metallic": 0.0,
        "roughness": 0.90,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "Grass": {
        "base_color": "Grass.png",
        "metallic": 0.0,
        "roughness": 0.88,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "Mushrooms": {
        "base_color": "Mushrooms.png",
        "metallic": 0.0,
        "roughness": 0.85,
        "alpha_mode": "OPAQUE",
        "double_sided": True,
    },
    "Leaves": {
        "base_color": "Leaves.png",
        "metallic": 0.0,
        "roughness": 0.85,
        "alpha_mode": "MASK",
        "alpha_cutoff": 0.2,
        "double_sided": True,
    },
    "Leaves_Pine": {
        "base_color": "Leaf_Pine_C.png",
        "metallic": 0.0,
        "roughness": 0.85,
        "alpha_mode": "MASK",
        "alpha_cutoff": 0.2,
        "double_sided": True,
    },
    "Leaves_NormalTree": {
        "base_color": "Leaves_NormalTree_C.png",
        "metallic": 0.0,
        "roughness": 0.85,
        "alpha_mode": "MASK",
        "alpha_cutoff": 0.2,
        "double_sided": True,
    },
    "Leaves_TwistedTree": {
        "base_color": "Leaves_TwistedTree_C.png",
        "metallic": 0.0,
        "roughness": 0.85,
        "alpha_mode": "MASK",
        "alpha_cutoff": 0.2,
        "double_sided": True,
    },
    "Flowers": {
        "base_color": "Flowers.png",
        "metallic": 0.0,
        "roughness": 0.82,
        "alpha_mode": "MASK",
        "alpha_cutoff": 0.2,
        "double_sided": True,
        "pot_resize": (1024, 1024),
    },
}

PACK_MATERIAL_SPECS: dict[str, dict[str, dict[str, Any]]] = {
    "medieval_village": MEDIEVAL_VILLAGE_SPECS,
    "fantasy_props": FANTASY_PROPS_SPECS,
    "stylized_nature": STYLIZED_NATURE_SPECS,
}


def base_material_name(blender_mat_name: str) -> str:
    """Strip Blender duplicate suffix like '.001'."""
    parts = blender_mat_name.rsplit(".", 1)
    if len(parts) == 2 and parts[1].isdigit():
        return parts[0]
    return blender_mat_name


def _ensure_pot_image(src_path: Path, target_size: tuple[int, int]) -> Path:
    """Resize non-POT texture (e.g. Flowers.png 1008x981) into gitignored _normalized cache."""
    import bpy

    cache_dir = QUATERNIUS_ROOT / "stylized_nature" / "_normalized"
    cache_dir.mkdir(parents=True, exist_ok=True)
    dst_path = cache_dir / f"{src_path.stem}_{target_size[0]}x{target_size[1]}.png"
    if dst_path.is_file():
        return dst_path

    img = bpy.data.images.load(str(src_path), check_existing=True)
    if img.size[0] == target_size[0] and img.size[1] == target_size[1]:
        return src_path

    copy = img.copy()
    copy.scale(target_size[0], target_size[1])
    copy.filepath_raw = str(dst_path)
    copy.file_format = "PNG"
    copy.save()
    bpy.data.images.remove(copy)
    return dst_path


def _load_image(path: Path, colorspace: str) -> Any:
    import bpy

    resolved = str(path.resolve())
    for img in bpy.data.images:
        if img.filepath and Path(bpy.path.abspath(img.filepath)).resolve() == Path(resolved):
            img.colorspace_settings.name = colorspace
            return img
    img = bpy.data.images.load(resolved, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def _ensure_gltf_settings_group() -> Any:
    """Create Blender's glTF Material Output node group for ORM Occlusion export compatibility."""
    import bpy

    group_name = "glTF Settings"
    if group_name in bpy.data.node_groups:
        return bpy.data.node_groups[group_name]
    ng = bpy.data.node_groups.new(group_name, "ShaderNodeTree")
    ng.interface.new_socket(name="Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    return ng


def _rgba_mix_sockets(mix_node: Any) -> tuple[Any, Any, Any, Any]:
    """Return (factor, a_rgba, b_rgba, result_rgba) sockets on a Blender 4.x ShaderNodeMix."""
    fac = next(s for s in mix_node.inputs if s.name == "Factor" and s.type == "VALUE")
    rgba_in = [s for s in mix_node.inputs if s.type == "RGBA"]
    rgba_out = next(s for s in mix_node.outputs if s.type == "RGBA")
    return fac, rgba_in[0], rgba_in[1], rgba_out


def _build_normalized_material(
    mat: Any,
    pack_id: str,
    spec: dict[str, Any],
    override: dict[str, Any] | None,
    has_vertex_color: bool,
    ao_mix_for_cycles: float = 0.0,
) -> dict[str, Any]:
    """Rebuild material node tree deterministically according to audited pack spec."""
    override = override or {}
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    out.location = (600, 0)

    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (260, 0)
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    # Defaults for specular balance matching stylized PBR look
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.42

    alpha_mode = override.get("alpha_mode", spec.get("alpha_mode", "OPAQUE"))
    alpha_cutoff = float(spec.get("alpha_cutoff", 0.2))
    double_sided = bool(spec.get("double_sided", True))
    mat.use_backface_culling = not double_sided

    # Store custom semantic metadata on material for utility passes & glb auditing
    mat["sk_base_name"] = base_material_name(mat.name)
    mat["sk_pack"] = pack_id
    mat["sk_alpha_mode"] = alpha_mode
    mat["sk_alpha_cutoff"] = alpha_cutoff
    mat["sk_team_color"] = bool(override.get("team_color", spec.get("team_color", False)))

    # 1. BaseColor source
    bc_filename = override.get("base_color_texture", spec.get("base_color"))
    color_socket = None
    alpha_socket = None
    bc_tex_node = None
    if bc_filename:
        bc_path = resolve_pack_texture(pack_id, bc_filename, prefer_opengl_normal=False)
        pot_size = spec.get("pot_resize")
        if pot_size and bc_filename == spec.get("base_color"):
            bc_path = _ensure_pot_image(bc_path, pot_size)
        bc_tex_node = nt.nodes.new("ShaderNodeTexImage")
        bc_tex_node.location = (-520, 260)
        bc_tex_node.label = "BaseColor"
        bc_tex_node.image = _load_image(bc_path, "sRGB")
        color_socket = bc_tex_node.outputs["Color"]
        alpha_socket = bc_tex_node.outputs["Alpha"]
    else:
        solid = spec.get("solid_color", (0.8, 0.8, 0.8, 1.0))
        bsdf.inputs["Base Color"].default_value = solid

    # Optional vertex color multiply (Fantasy Props *_Vertex materials)
    if color_socket is not None and spec.get("use_vertex_color") and has_vertex_color:
        vcol = nt.nodes.new("ShaderNodeVertexColor")
        vcol.location = (-520, 480)
        mix_vc = nt.nodes.new("ShaderNodeMix")
        mix_vc.data_type = "RGBA"
        mix_vc.blend_type = "MULTIPLY"
        mix_vc.location = (-220, 320)
        fac, in_a, in_b, res = _rgba_mix_sockets(mix_vc)
        fac.default_value = 1.0
        nt.links.new(color_socket, in_a)
        nt.links.new(vcol.outputs["Color"], in_b)
        color_socket = res

    # Optional seasonal / biome linear RGB tint
    tint = override.get("tint_rgb")
    if color_socket is not None and tint is not None:
        mix_tint = nt.nodes.new("ShaderNodeMix")
        mix_tint.data_type = "RGBA"
        mix_tint.blend_type = "MULTIPLY"
        mix_tint.location = (-60, 260)
        fac, in_a, in_b, res = _rgba_mix_sockets(mix_tint)
        fac.default_value = 1.0
        in_b.default_value = (float(tint[0]), float(tint[1]), float(tint[2]), 1.0)
        nt.links.new(color_socket, in_a)
        color_socket = res
    elif tint is not None and bc_filename is None:
        base_col = bsdf.inputs["Base Color"].default_value
        bsdf.inputs["Base Color"].default_value = (
            base_col[0] * float(tint[0]),
            base_col[1] * float(tint[1]),
            base_col[2] * float(tint[2]),
            1.0,
        )

    # 2. ORM vs standalone Roughness unpacking
    orm_filename = spec.get("orm")
    rough_filename = spec.get("roughness_map")
    if orm_filename:
        orm_path = resolve_pack_texture(pack_id, orm_filename, prefer_opengl_normal=False)
        orm_node = nt.nodes.new("ShaderNodeTexImage")
        orm_node.location = (-520, -40)
        orm_node.label = "ORM"
        orm_node.image = _load_image(orm_path, "Non-Color")

        sep = nt.nodes.new("ShaderNodeSeparateColor")
        sep.location = (-240, -40)
        nt.links.new(orm_node.outputs["Color"], sep.inputs["Color"])

        # Connect G -> Roughness, B -> Metallic (unless overridden)
        if "roughness" in override:
            bsdf.inputs["Roughness"].default_value = float(override["roughness"])
        else:
            nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])

        if "metallic" in override:
            bsdf.inputs["Metallic"].default_value = float(override["metallic"])
        else:
            nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

        # Connect R -> glTF Material Output Occlusion for clean .glb export
        gltf_out = nt.nodes.new("ShaderNodeGroup")
        gltf_out.node_tree = _ensure_gltf_settings_group()
        gltf_out.location = (600, -180)
        nt.links.new(sep.outputs["Red"], gltf_out.inputs["Occlusion"])

        # Optionally multiply subtle R-channel AO into BaseColor for Cycles beauty renders only
        if color_socket is not None and ao_mix_for_cycles > 0.0:
            mix_ao = nt.nodes.new("ShaderNodeMix")
            mix_ao.data_type = "RGBA"
            mix_ao.blend_type = "MULTIPLY"
            mix_ao.location = (80, 200)
            fac, in_a, in_b, res = _rgba_mix_sockets(mix_ao)
            fac.default_value = float(ao_mix_for_cycles)
            nt.links.new(color_socket, in_a)
            nt.links.new(sep.outputs["Red"], in_b)
            color_socket = res
    else:
        eff_rough_map = override.get("roughness_map", rough_filename)
        eff_metal_map = override.get("metallic_map", spec.get("metallic_map"))
        if eff_rough_map and "roughness" not in override:
            r_path = resolve_pack_texture(pack_id, eff_rough_map, prefer_opengl_normal=False)
            r_node = nt.nodes.new("ShaderNodeTexImage")
            r_node.location = (-520, -40)
            r_node.label = "Roughness"
            r_node.image = _load_image(r_path, "Non-Color")
            nt.links.new(r_node.outputs["Color"], bsdf.inputs["Roughness"])
        else:
            bsdf.inputs["Roughness"].default_value = float(override.get("roughness", spec.get("roughness", 0.85)))
        if eff_metal_map and "metallic" not in override:
            m_path = resolve_pack_texture(pack_id, eff_metal_map, prefer_opengl_normal=False)
            m_node = nt.nodes.new("ShaderNodeTexImage")
            m_node.location = (-520, -200)
            m_node.label = "Metallic"
            m_node.image = _load_image(m_path, "Non-Color")
            nt.links.new(m_node.outputs["Color"], bsdf.inputs["Metallic"])
        else:
            bsdf.inputs["Metallic"].default_value = float(override.get("metallic", spec.get("metallic", 0.0)))

    if color_socket is not None:
        nt.links.new(color_socket, bsdf.inputs["Base Color"])

    # 3. OpenGL Y+ Normal Map binding
    norm_filename = spec.get("normal")
    if norm_filename:
        norm_path = resolve_pack_texture(pack_id, norm_filename, prefer_opengl_normal=True)
        n_node = nt.nodes.new("ShaderNodeTexImage")
        n_node.location = (-520, -340)
        n_node.label = "Normal_OpenGL"
        n_node.image = _load_image(norm_path, "Non-Color")

        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nmap.space = "TANGENT"
        nmap.inputs["Strength"].default_value = 1.0
        nmap.location = (-160, -300)
        nt.links.new(n_node.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    # 4. Alpha mode enforcement
    if alpha_mode == "OPAQUE":
        bsdf.inputs["Alpha"].default_value = 1.0
        if hasattr(mat, "blend_method"):
            mat.blend_method = "OPAQUE"
    elif alpha_mode == "MASK" and alpha_socket is not None:
        gt = nt.nodes.new("ShaderNodeMath")
        gt.operation = "GREATER_THAN"
        gt.inputs[1].default_value = alpha_cutoff
        gt.location = (-120, 80)
        nt.links.new(alpha_socket, gt.inputs[0])
        nt.links.new(gt.outputs["Value"], bsdf.inputs["Alpha"])
        # Preserve image alpha reference for utility pass cutout masking
        mat["sk_alpha_node_name"] = gt.name
        if hasattr(mat, "blend_method"):
            mat.blend_method = "CLIP"
        if hasattr(mat, "alpha_threshold"):
            mat.alpha_threshold = alpha_cutoff
    elif alpha_mode == "BLEND":
        bsdf.inputs["Alpha"].default_value = float(spec.get("alpha", 0.6))
        if hasattr(mat, "blend_method"):
            mat.blend_method = "BLEND"

    return {
        "material": mat.name,
        "base_name": base_material_name(mat.name),
        "pack": pack_id,
        "alpha_mode": alpha_mode,
        "orm": bool(orm_filename),
        "roughness_map": bool(rough_filename),
        "normal_opengl": norm_filename is not None,
        "team_color": bool(mat["sk_team_color"]),
    }


def normalize_object_materials(
    mesh_objects: list[Any],
    pack_id: str,
    material_overrides: dict[str, dict[str, Any]] | None = None,
    team_color_materials: set[str] | None = None,
    ao_mix_for_cycles: float = 0.0,
) -> list[dict[str, Any]]:
    """Normalize all materials referenced by `mesh_objects` belonging to `pack_id`.

    Duplicates materials when overrides are present so different parts or variants
    using the same base material never clobber one another.
    """
    pack_specs = PACK_MATERIAL_SPECS.get(pack_id, {})
    overrides = material_overrides or {}
    team_set = team_color_materials or {"MI_Banner"}
    report: list[dict[str, Any]] = []
    seen_mats: set[str] = set()
    # Reuse a single canonical Blender material datablock per unmodified (pack_id, base_name, team_flag)
    # so exported .glb files stay compact instead of duplicating identical textures/materials.
    canonical_mats: dict[tuple[str, str, bool], Any] = {}

    for existing in list(getattr(__import__("bpy").data, "materials", [])):
        if existing.get("sk_pack") == pack_id and existing.get("sk_canonical"):
            key = (pack_id, str(existing.get("sk_base_name")), bool(existing.get("sk_team_color", False)))
            canonical_mats[key] = existing

    for obj in mesh_objects:
        if obj.type != "MESH" or not obj.data:
            continue
        has_vcol = bool(getattr(obj.data, "color_attributes", None))
        for slot in obj.material_slots:
            mat = slot.material
            if mat is None:
                continue
            bname = base_material_name(mat.name)
            has_override = bool(overrides.get(bname))
            override = dict(overrides.get(bname, {}))
            if bname in team_set and "team_color" not in override:
                override["team_color"] = True
            team_flag = bool(override.get("team_color", False))

            # Share canonical unmodified material across repeated modular parts
            if not has_override and not has_vcol:
                ckey = (pack_id, bname, team_flag)
                if ckey in canonical_mats:
                    slot.material = canonical_mats[ckey]
                    continue

            # Duplicate shared material if this part applies a custom override
            if has_override:
                mat = mat.copy()
                mat.name = f"{bname}_ovr"
                slot.material = mat
            elif not has_vcol:
                ckey = (pack_id, bname, team_flag)
                mat.name = bname
                mat["sk_canonical"] = True
                canonical_mats[ckey] = mat

            if mat.name in seen_mats:
                continue
            seen_mats.add(mat.name)

            spec = pack_specs.get(bname)
            if spec is None:
                # Preserve unknown material metadata safely
                mat["sk_base_name"] = bname
                mat["sk_pack"] = pack_id
                mat["sk_alpha_mode"] = "OPAQUE"
                mat["sk_team_color"] = bname in team_set
                continue

            info = _build_normalized_material(
                mat=mat,
                pack_id=pack_id,
                spec=spec,
                override=override,
                has_vertex_color=has_vcol,
                ao_mix_for_cycles=ao_mix_for_cycles,
            )
            report.append(info)
    return report


def enable_cycles_orm_ao(materials: list[Any], ao_factor: float = 0.50) -> list[tuple[Any, Any, Any, Any]]:
    """Temporarily insert ORM R-channel AO multiply before Principled BSDF Base Color for Cycles.

    Returns undo tokens so .glb export stays pure glTF 2.0 (without double-darkening AO).
    """
    undo: list[tuple[Any, Any, Any, Any]] = []
    if ao_factor <= 0.0:
        return undo

    for mat in materials:
        if not mat.use_nodes or not mat.node_tree:
            continue
        nt = mat.node_tree
        orm_node = next((n for n in nt.nodes if n.label == "ORM"), None)
        bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if not orm_node or not bsdf:
            continue
        bc_in = bsdf.inputs["Base Color"]
        if not bc_in.is_linked:
            continue
        prev_link = bc_in.links[0]
        from_sock = prev_link.from_socket
        sep = next((n for n in nt.nodes if n.type == "SEPARATE_COLOR"), None)
        if not sep:
            continue

        mix_ao = nt.nodes.new("ShaderNodeMix")
        mix_ao.data_type = "RGBA"
        mix_ao.blend_type = "MULTIPLY"
        mix_ao.location = (bsdf.location.x - 160, bsdf.location.y + 180)
        fac, in_a, in_b, res = _rgba_mix_sockets(mix_ao)
        fac.default_value = float(ao_factor)
        nt.links.remove(prev_link)
        nt.links.new(from_sock, in_a)
        nt.links.new(sep.outputs["Red"], in_b)
        nt.links.new(res, bc_in)
        undo.append((mat, mix_ao, from_sock, bc_in))
    return undo


def revert_cycles_orm_ao(undo: list[tuple[Any, Any, Any, Any]]) -> None:
    for mat, mix_ao, from_sock, bc_in in undo:
        nt = mat.node_tree
        nt.links.new(from_sock, bc_in)
        nt.nodes.remove(mix_ao)
