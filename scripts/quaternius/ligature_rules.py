"""Audited Quaternius ligature rules, coordinate conversions, and blueprint validation.

Designed to be safely importable both inside Blender Python (bpy/bmesh/mathutils)
and outside Blender (.venv/bin/python) for validation and post-processing.
"""

from __future__ import annotations

import json
import math
import re
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[2]
QUATERNIUS_ROOT = REPO_ROOT / "oc_assets" / "quaternius"

PACK_DIRS: dict[str, dict[str, Path]] = {
    "medieval_village": {
        "root": QUATERNIUS_ROOT / "medieval_village" / "Medieval Village MegaKit[Standard]",
        "gltf": QUATERNIUS_ROOT / "medieval_village" / "Medieval Village MegaKit[Standard]" / "glTF",
        "textures": QUATERNIUS_ROOT / "medieval_village" / "Medieval Village MegaKit[Standard]" / "Textures",
        "normals_opengl": (
            QUATERNIUS_ROOT
            / "medieval_village"
            / "Medieval Village MegaKit[Standard]"
            / "Textures"
            / "Normals Godot-Unity"
        ),
        "derived_models": QUATERNIUS_ROOT / "medieval_village" / "_derived" / "kitbashes",
    },
    "fantasy_props": {
        "root": QUATERNIUS_ROOT / "fantasy_props",
        "gltf": QUATERNIUS_ROOT / "fantasy_props" / "Exports" / "glTF",
        "textures": QUATERNIUS_ROOT / "fantasy_props" / "Textures",
        "normals_opengl": QUATERNIUS_ROOT / "fantasy_props" / "Exports" / "glTF",
    },
    "stylized_nature": {
        "root": QUATERNIUS_ROOT / "stylized_nature",
        "gltf": QUATERNIUS_ROOT / "stylized_nature" / "glTF",
        "textures": QUATERNIUS_ROOT / "stylized_nature" / "Textures",
        "normals_opengl": QUATERNIUS_ROOT / "stylized_nature" / "Textures",
        "derived": QUATERNIUS_ROOT / "stylized_nature" / "_derived" / "textures",
    },
}

# Master modular grid constants (Quaternius right-handed Y-up meters)
GRID_CELL_M = 2.0
STORY_HEIGHT_M = 3.0
WALL_UPPER_CAP_M = 0.123
WALL_EXTERIOR_Z_M = 0.092
WALL_INTERIOR_Z_M = -0.314

# Stone Kingdoms tile diamond constants
TILE_WIDTH_PX = 32
TILE_HEIGHT_PX = 16
DIMETRIC_ELEVATION_DEG = 30.0
DIMETRIC_YAW_DEG = 45.0

# Audited door hinge offset (Door_* left-hinge origin vs X-centered DoorFrame_*)
DOOR_HINGE_OFFSET_X_M = -0.55

# Audited pivot anomalies (local Y-up meter translation applied to recenter mesh)
# Measured from glTF accessor bounds:
#   Roof_RoundTiles_6x4: Z in [-0.138, +4.854] -> center = +2.358 -> shift -2.358
#   Roof_RoundTile_2x1 / _Long: Z in [-0.469, +1.483] -> center = +0.507 -> shift -0.507
ROOF_PIVOT_OFFSETS_YUP: dict[str, tuple[float, float, float]] = {
    "Roof_RoundTiles_6x4": (0.0, 0.0, -2.358),
    "Roof_RoundTile_2x1": (0.0, 0.0, -0.507),
    "Roof_RoundTile_2x1_Long": (0.0, 0.0, -0.507),
}

# Audited floating flora downward nudges (Y-up meters)
GROUND_NUDGE_OFFSETS_YUP: dict[str, tuple[float, float, float]] = {
    "Plant_7": (0.0, -0.079, 0.0),
    "Plant_7_Big": (0.0, -0.050, 0.0),
}

# Audited hanging props whose pivot sits at top/mount rather than ground contact
HANGING_ASSETS: frozenset[str] = frozenset({
    "Banner_1_Cloth",
    "Banner_2_Cloth",
    "Chandelier",
    "Shelf_Arch",
    "Shelf_Simple",
})

# Sloped-terrain root skirts below Y=0 (glTF Y-up / Blender Z-up)
# Pine_1 measured Z_min = -0.2351 m in Phase 1 Blender smoke test.
ROOT_CLIP_PREFIXES: tuple[str, ...] = (
    "CommonTree_",
    "DeadTree_",
    "TwistedTree_",
    "Pine_",
    "Rock_Medium_",
    "Fern_1",
)

# Audited RTS downscale defaults for oversized small flora
SMALL_FLORA_SCALE_PREFIXES: tuple[tuple[str, float], ...] = (
    ("Grass_", 0.35),
    ("Clover_", 0.35),
    ("Flower_", 0.35),
    ("Fern_1", 0.40),
)

VALID_CATEGORIES: frozenset[str] = frozenset({
    "calibration",
    "environment",
    "road",
    "housing",
    "civic",
    "religion",
    "workshop",
    "extraction",
    "agriculture",
    "military",
    "stockpile",
    "prop",
})
VALID_SPRITE_MODES: frozenset[str] = frozenset({"building", "tile", "prop"})
VALID_ALPHA_MODES: frozenset[str] = frozenset({"OPAQUE", "MASK", "BLEND"})
ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]*$")
PART_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]*$")


def strip_gltf_ext(asset_name: str) -> str:
    lower = asset_name.lower()
    if lower.endswith(".gltf"):
        return asset_name[:-5]
    if lower.endswith(".glb"):
        return asset_name[:-4]
    return asset_name


def resolve_pack_asset(pack_id: str, asset_name: str) -> Path:
    if pack_id not in PACK_DIRS:
        raise ValueError(f"Unknown pack '{pack_id}'. Expected one of {sorted(PACK_DIRS)}")
    dirs = PACK_DIRS[pack_id]
    search_order = [dirs["gltf"]]
    if "derived_models" in dirs:
        search_order.append(dirs["derived_models"])
    for folder in search_order:
        asset_path = folder / asset_name
        if asset_path.is_file():
            return asset_path
    raise FileNotFoundError(
        f"Missing glTF asset '{asset_name}' for pack '{pack_id}' in {[str(p) for p in search_order]}"
    )


def resolve_pack_texture(pack_id: str, filename: str, prefer_opengl_normal: bool = False) -> Path:
    """Resolve a texture filename inside a pack without glob traps."""
    if pack_id not in PACK_DIRS:
        raise ValueError(f"Unknown pack '{pack_id}'")
    dirs = PACK_DIRS[pack_id]
    search_order: list[Path] = []
    if prefer_opengl_normal:
        search_order.append(dirs["normals_opengl"])
    search_order.extend([dirs["gltf"], dirs["textures"]])
    if "derived" in dirs:
        search_order.append(dirs["derived"])
    for folder in search_order:
        candidate = folder / filename
        if candidate.is_file():
            return candidate
    raise FileNotFoundError(
        f"Texture '{filename}' not found for pack '{pack_id}' in {[str(p) for p in search_order]}"
    )


def yup_to_blender_vec(vec: tuple[float, float, float] | list[float]) -> tuple[float, float, float]:
    """Proper rotation +90 deg about +X: (x, y, z)_gltf -> (x, -z, y)_blender."""
    return (float(vec[0]), -float(vec[2]), float(vec[1]))


def compute_part_world_pos_yup(part: dict[str, Any]) -> tuple[float, float, float]:
    """Combine optional 2m/3m grid coordinates and meter position in Y-up space."""
    pos = part.get("position", [0.0, 0.0, 0.0])
    grid = part.get("grid")
    gx = float(grid[0]) * GRID_CELL_M if grid else 0.0
    gy = float(grid[1]) * STORY_HEIGHT_M if grid else 0.0
    gz = float(grid[2]) * GRID_CELL_M if grid else 0.0
    return (gx + float(pos[0]), gy + float(pos[1]), gz + float(pos[2]))


def get_local_pivot_offset_yup(asset_name: str, part: dict[str, Any]) -> tuple[float, float, float]:
    """Return local Y-up pivot compensation before the part's world rotation/translation."""
    if not part.get("auto_compensate_pivot", True):
        return (0.0, 0.0, 0.0)
    stem = strip_gltf_ext(asset_name)
    if stem in ROOF_PIVOT_OFFSETS_YUP:
        return ROOF_PIVOT_OFFSETS_YUP[stem]
    if stem in GROUND_NUDGE_OFFSETS_YUP:
        return GROUND_NUDGE_OFFSETS_YUP[stem]
    if stem.startswith("Door_") and not stem.startswith("DoorFrame_"):
        return (DOOR_HINGE_OFFSET_X_M, 0.0, 0.0)
    return (0.0, 0.0, 0.0)


def is_door_leaf(asset_name: str) -> bool:
    stem = strip_gltf_ext(asset_name)
    return stem.startswith("Door_") and not stem.startswith("DoorFrame_")


def get_default_flora_scale(asset_name: str) -> float:
    stem = strip_gltf_ext(asset_name)
    for prefix, scale in SMALL_FLORA_SCALE_PREFIXES:
        if stem.startswith(prefix):
            return scale
    return 1.0


def should_clip_below_ground(asset_name: str, part: dict[str, Any]) -> bool:
    explicit = part.get("clip_below_ground")
    if explicit is not None:
        return bool(explicit)
    stem = strip_gltf_ext(asset_name)
    return any(stem.startswith(prefix) for prefix in ROOT_CLIP_PREFIXES)


def normalize_scale_vec(scale_val: Any, asset_name: str, apply_default_flora: bool) -> tuple[float, float, float]:
    if scale_val is None:
        s = get_default_flora_scale(asset_name) if apply_default_flora else 1.0
        return (s, s, s)
    if isinstance(scale_val, (int, float)):
        s = float(scale_val)
        if apply_default_flora and abs(s - 1.0) < 1e-6:
            s = get_default_flora_scale(asset_name)
        return (s, s, s)
    return (float(scale_val[0]), float(scale_val[1]), float(scale_val[2]))


def compute_px_per_meter(tile_size_m: float) -> float:
    """Exact horizontal pixels per camera-plane meter for a 2:1 dimetric 32x16 tile diamond."""
    return (TILE_WIDTH_PX * 0.5 * math.sqrt(2.0)) / float(tile_size_m)


def compute_dimetric_camera_basis(
    elevation_deg: float = DIMETRIC_ELEVATION_DEG,
    yaw_deg: float = DIMETRIC_YAW_DEG,
) -> tuple[tuple[float, float, float], tuple[float, float, float], tuple[float, float, float]]:
    """Return (cam_dir, cam_right, cam_up) unit vectors in Blender Z-up space.

    For elevation=30 deg, yaw=45 deg:
      - Camera looks from glTF (+X, +Y, +Z) = Blender (+X, -Y, +Z) toward origin.
      - glTF +X (game +gx) projects down-right on screen.
      - glTF +Z (game +gy) projects down-left on screen.
    """
    el = math.radians(elevation_deg)
    yaw = math.radians(yaw_deg)
    cos_el = math.cos(el)
    sin_el = math.sin(el)

    # Direction from origin toward camera in Blender Z-up:
    # glTF (sin(yaw)*cos(el), sin(el), cos(yaw)*cos(el))
    # -> Blender (sin(yaw)*cos(el), -cos(yaw)*cos(el), sin(el))
    cx = math.sin(yaw) * cos_el
    cy = -math.cos(yaw) * cos_el
    cz = sin_el

    # Horizontal right = normalize(cross(world_up, cam_dir)) where world_up = (0, 0, 1)
    rx, ry, rz = -cy, cx, 0.0
    rlen = math.hypot(rx, ry)
    if rlen < 1e-8:
        rx, ry, rz = 1.0, 0.0, 0.0
    else:
        rx, ry = rx / rlen, ry / rlen

    # Camera up = cross(cam_dir, cam_right)
    ux = cy * rz - cz * ry
    uy = cz * rx - cx * rz
    uz = cx * ry - cy * rx
    ulen = math.sqrt(ux * ux + uy * uy + uz * uz)
    ux, uy, uz = ux / ulen, uy / ulen, uz / ulen

    return (cx, cy, cz), (rx, ry, rz), (ux, uy, uz)


def validate_blueprint(blueprint: dict[str, Any], source_path: Path | None = None) -> list[str]:
    """Zero-dependency validator mirroring assets/prefabs/schema.json."""
    errors: list[str] = []
    prefix = f"[{source_path.name}] " if source_path else ""

    if not isinstance(blueprint, dict):
        return [f"{prefix}Blueprint root must be a JSON object"]

    for req in ("id", "version", "category", "footprint", "parts"):
        if req not in blueprint:
            errors.append(f"{prefix}Missing required field '{req}'")

    bid = blueprint.get("id")
    if not isinstance(bid, str) or not ID_RE.match(bid):
        errors.append(f"{prefix}Invalid id: {bid!r}")

    if blueprint.get("version") != 1:
        errors.append(f"{prefix}Unsupported schema version: {blueprint.get('version')!r} (expected 1)")

    cat = blueprint.get("category")
    if cat not in VALID_CATEGORIES:
        errors.append(f"{prefix}Invalid category: {cat!r}")

    fp = blueprint.get("footprint")
    if isinstance(fp, dict):
        for dim in ("width", "length"):
            val = fp.get(dim)
            if not isinstance(val, int) or isinstance(val, bool) or val < 1 or val > 20:
                errors.append(f"{prefix}footprint.{dim} must be integer in [1, 20], got {val!r}")
        ts = fp.get("tile_size_m", 2.0)
        if not isinstance(ts, (int, float)) or isinstance(ts, bool) or ts <= 0:
            errors.append(f"{prefix}footprint.tile_size_m must be > 0, got {ts!r}")
        sm = fp.get("sprite_mode", "building")
        if sm not in VALID_SPRITE_MODES:
            errors.append(f"{prefix}footprint.sprite_mode invalid: {sm!r}")
    else:
        errors.append(f"{prefix}footprint must be an object")

    layers = blueprint.get("layers", ["exterior"])
    if not isinstance(layers, list) or not layers or not all(isinstance(x, str) for x in layers):
        errors.append(f"{prefix}layers must be a non-empty list of strings")

    def check_mat_overrides(obj: Any, ctx: str) -> None:
        if obj is None:
            return
        if not isinstance(obj, dict):
            errors.append(f"{prefix}{ctx} must be an object")
            return
        for mname, mcfg in obj.items():
            if not isinstance(mcfg, dict):
                errors.append(f"{prefix}{ctx}.{mname} must be an object")
                continue
            am = mcfg.get("alpha_mode")
            if am is not None and am not in VALID_ALPHA_MODES:
                errors.append(f"{prefix}{ctx}.{mname}.alpha_mode invalid: {am!r}")
            tint = mcfg.get("tint_rgb")
            if tint is not None and (not isinstance(tint, list) or len(tint) != 3):
                errors.append(f"{prefix}{ctx}.{mname}.tint_rgb must be [r, g, b]")

    check_mat_overrides(blueprint.get("material_overrides"), "material_overrides")

    parts = blueprint.get("parts")
    seen_ids: set[str] = set()
    if isinstance(parts, list) and parts:
        for idx, part in enumerate(parts):
            if not isinstance(part, dict):
                errors.append(f"{prefix}parts[{idx}] must be an object")
                continue
            pid = part.get("id")
            if not isinstance(pid, str) or not PART_ID_RE.match(pid):
                errors.append(f"{prefix}parts[{idx}].id invalid: {pid!r}")
            elif pid in seen_ids:
                errors.append(f"{prefix}Duplicate part id '{pid}'")
            else:
                seen_ids.add(pid)
            pack = part.get("pack")
            asset = part.get("asset")
            if pack not in PACK_DIRS:
                errors.append(f"{prefix}parts[{idx}] ({pid}) unknown pack {pack!r}")
            elif not isinstance(asset, str) or not (asset.endswith(".gltf") or asset.endswith(".glb")):
                errors.append(f"{prefix}parts[{idx}] ({pid}) invalid asset {asset!r}")
            else:
                try:
                    resolve_pack_asset(pack, asset)
                except FileNotFoundError as exc:
                    errors.append(f"{prefix}parts[{idx}] ({pid}): {exc}")
            for vec_key in ("grid", "position", "rotation_deg"):
                if vec_key in part:
                    v = part[vec_key]
                    if not isinstance(v, list) or len(v) != 3 or not all(
                        isinstance(c, (int, float)) and not isinstance(c, bool) for c in v
                    ):
                        errors.append(f"{prefix}parts[{idx}] ({pid}).{vec_key} must be [x, y, z]")
            if "scale" in part:
                sc = part["scale"]
                ok_scalar = isinstance(sc, (int, float)) and not isinstance(sc, bool) and sc > 0
                ok_vec = (
                    isinstance(sc, list)
                    and len(sc) == 3
                    and all(isinstance(c, (int, float)) and not isinstance(c, bool) and c > 0 for c in sc)
                )
                if not (ok_scalar or ok_vec):
                    errors.append(f"{prefix}parts[{idx}] ({pid}).scale must be > 0 or [sx, sy, sz] > 0")
            check_mat_overrides(part.get("material_overrides"), f"parts[{idx}].material_overrides")
    else:
        errors.append(f"{prefix}parts must be a non-empty array")

    return errors


def load_blueprint(path: Path) -> dict[str, Any]:
    data = json.loads(path.read_text(encoding="utf-8"))
    errors = validate_blueprint(data, path)
    if errors:
        raise ValueError("Blueprint validation failed:\n  - " + "\n  - ".join(errors))
    return data


# --- Blender-only helpers (lazy bpy/bmesh/mathutils imports) ---


def blender_rotation_matrix_from_yup_deg(rot_deg_yup: tuple[float, float, float] | list[float]):
    """Convert XYZ Euler angles (degrees) from glTF Y-up space to a Blender 3x3 rotation matrix."""
    from mathutils import Euler, Matrix

    # Proper orthogonal basis change M: v_blender = M @ v_gltf
    m_basis = Matrix((
        (1.0, 0.0, 0.0),
        (0.0, 0.0, -1.0),
        (0.0, 1.0, 0.0),
    ))
    e_yup = Euler(
        (math.radians(rot_deg_yup[0]), math.radians(rot_deg_yup[1]), math.radians(rot_deg_yup[2])),
        "XYZ",
    ).to_matrix()
    return m_basis @ e_yup @ m_basis.transposed()


def apply_part_transform(root_obj: Any, part: dict[str, Any]) -> dict[str, Any]:
    """Apply audited pivot compensation, optional door swing, scale, and Y-up->Z-up transform.

    Places `root_obj` (an Empty parent created by the assembler) at the part's final
    world transform, while shifting imported direct children by the local pivot offset.
    Returns metadata describing applied compensations.
    """
    from mathutils import Euler, Matrix, Vector

    asset_name = part["asset"]
    pivot_yup = get_local_pivot_offset_yup(asset_name, part)
    pivot_bl = Vector(yup_to_blender_vec(pivot_yup))
    door_open_deg = float(part.get("door_open_deg", 0.0)) if is_door_leaf(asset_name) else 0.0
    scale_vec = normalize_scale_vec(
        part.get("scale", 1.0),
        asset_name,
        bool(part.get("apply_default_flora_scale", False)),
    )
    # Scale axis mapping: Y-up (sx, sy, sz) -> Blender (sx, sz, sy)
    scale_bl = Vector((scale_vec[0], scale_vec[2], scale_vec[1]))
    pos_yup = compute_part_world_pos_yup(part)
    pos_bl = Vector(yup_to_blender_vec(pos_yup))
    rot_deg = part.get("rotation_deg", [0.0, 0.0, 0.0])
    rot_mat = blender_rotation_matrix_from_yup_deg(rot_deg)

    # Apply local hinge swing + pivot offset onto direct child objects inside root_obj
    if door_open_deg != 0.0 or pivot_bl.length_squared > 1e-12:
        swing_mat = Euler((0.0, 0.0, math.radians(door_open_deg)), "XYZ").to_matrix().to_4x4()
        pivot_mat = Matrix.Translation(pivot_bl)
        local_fix = pivot_mat @ swing_mat
        for child in list(root_obj.children):
            child.matrix_parent_inverse.identity()
            child.matrix_basis = local_fix @ child.matrix_basis

    mat_loc = Matrix.Translation(pos_bl)
    mat_rot = rot_mat.to_4x4()
    mat_sca = Matrix.Diagonal((scale_bl.x, scale_bl.y, scale_bl.z, 1.0))
    root_obj.matrix_world = mat_loc @ mat_rot @ mat_sca

    return {
        "pivot_offset_yup_m": list(pivot_yup),
        "door_open_deg": door_open_deg,
        "scale_yup": list(scale_vec),
        "position_yup_m": list(pos_yup),
        "rotation_deg_yup": [float(c) for c in rot_deg],
    }


def clip_object_below_z(mesh_obj: Any, z_plane: float = 0.0, eps: float = 1e-4) -> bool:
    """Slice away geometry strictly below world Z = z_plane (e.g. sloped-terrain root skirts).

    Operates in world coordinates via bmesh.ops.bisect_plane so UVs/colors interpolate
    cleanly along the cut plane and returns True if geometry was modified.
    """
    import bpy
    import bmesh
    from mathutils import Vector

    if mesh_obj.type != "MESH" or not mesh_obj.data.vertices:
        return False

    bpy.context.view_layer.update()
    mw = mesh_obj.matrix_world.copy()
    mw_inv = mw.inverted_safe()

    min_z = min((mw @ v.co).z for v in mesh_obj.data.vertices)
    if min_z >= z_plane - eps:
        return False

    bm = bmesh.new()
    bm.from_mesh(mesh_obj.data)
    bm.transform(mw)

    geom = list(bm.verts) + list(bm.edges) + list(bm.faces)
    bmesh.ops.bisect_plane(
        bm,
        geom=geom,
        dist=1e-5,
        plane_co=Vector((0.0, 0.0, z_plane)),
        plane_no=Vector((0.0, 0.0, 1.0)),
        clear_inner=True,
        clear_outer=False,
        use_snap_center=False,
    )

    if len(bm.verts) == 0:
        bm.free()
        return False

    # Cap open bottom loops only for watertight trunks/boulders (skip open alpha cards)
    boundary_edges = [e for e in bm.edges if e.is_boundary]
    if boundary_edges:
        bottom_edges = [
            e for e in boundary_edges if abs(e.verts[0].co.z - z_plane) < 2e-3 and abs(e.verts[1].co.z - z_plane) < 2e-3
        ]
        if bottom_edges:
            try:
                bmesh.ops.edgeloop_fill(bm, edges=bottom_edges)
            except Exception:
                pass

    bm.transform(mw_inv)
    bm.normal_update()
    bm.to_mesh(mesh_obj.data)
    bm.free()
    mesh_obj.data.update()
    return True
