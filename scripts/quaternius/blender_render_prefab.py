"""Headless Blender 4.2 assembler, .glb exporter, and multi-pass dimetric renderer.

Reads a declarative prefab blueprint JSON (assets/prefabs/schema.json), imports
all referenced Quaternius glTF modules, applies audited ligature & PBR material
normalizations, exports a reusable 3D-ready .glb prefab, and renders locked 2:1
dimetric orthographic multi-pass PNGs + UI action-bar icon (*_ab.png).

Usage:
    oc_assets/tools/blender/blender --background --python-exit-code 1 \
      --python scripts/quaternius/blender_render_prefab.py -- \
      --blueprint assets/prefabs/calibration/house_cottage_4x4.json \
      --out-dir oc_assets/quaternius/renders/house_cottage_4x4 \
      --glb-out assets/prefabs/calibration/house_cottage_4x4.glb \
      --icon-out oc_assets/quaternius/renders/house_cottage_4x4/house_cottage_4x4_ab.png
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import sys
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix, Vector

import ligature_rules as lr
import material_normalizer as mn

# High-contrast semantic palette for common Quaternius material IDs (linear RGB)
SEMANTIC_MAT_ID_COLORS: dict[str, tuple[float, float, float]] = {
    "MI_Plaster": (0.90, 0.85, 0.65),
    "MI_WoodTrim": (0.55, 0.30, 0.12),
    "MI_WoodTrim_Wear": (0.42, 0.22, 0.10),
    "MI_RockTrim": (0.50, 0.52, 0.58),
    "MI_Brick": (0.72, 0.28, 0.20),
    "MI_RedBrick": (0.85, 0.18, 0.15),
    "MI_UnevenBrick": (0.60, 0.38, 0.30),
    "MI_RoundTiles": (0.95, 0.38, 0.12),
    "MI_MetalOrnaments": (0.20, 0.28, 0.42),
    "MI_WindowGlass": (0.20, 0.78, 0.95),
    "MI_Vine": (0.18, 0.75, 0.22),
    "MI_Trim_Metal": (0.30, 0.55, 0.85),
    "MI_Trim_Metal_Vertex": (0.22, 0.45, 0.78),
    "MI_Trim_Furniture": (0.78, 0.52, 0.22),
    "MI_Trim_Props": (0.85, 0.68, 0.18),
    "MI_Trim_Props_Vertex": (0.72, 0.58, 0.16),
    "MI_Trim_Cloth": (0.65, 0.20, 0.78),
    "MI_Banner": (1.00, 0.08, 0.55),
    "MI_Page_Empty": (0.96, 0.92, 0.78),
    "Bark_NormalTree": (0.48, 0.28, 0.16),
    "Bark_DeadTree": (0.38, 0.34, 0.30),
    "Bark_TwistedTree": (0.32, 0.22, 0.28),
    "Leaves_Pine": (0.10, 0.55, 0.26),
    "Leaves_NormalTree": (0.24, 0.72, 0.18),
    "Leaves_TwistedTree": (0.16, 0.62, 0.38),
    "Leaves": (0.34, 0.80, 0.20),
    "Flowers": (0.95, 0.32, 0.70),
    "Grass": (0.44, 0.85, 0.24),
    "PathRocks": (0.62, 0.60, 0.56),
    "Rocks": (0.45, 0.48, 0.54),
    "Mushrooms": (0.88, 0.45, 0.24),
}


def mat_id_color(base_name: str) -> tuple[float, float, float]:
    if base_name in SEMANTIC_MAT_ID_COLORS:
        return SEMANTIC_MAT_ID_COLORS[base_name]
    digest = hashlib.sha256(base_name.encode("utf-8")).digest()
    return (
        0.15 + 0.8 * (digest[0] / 255.0),
        0.15 + 0.8 * (digest[1] / 255.0),
        0.15 + 0.8 * (digest[2] / 255.0),
    )


def parse_args() -> argparse.Namespace:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser(description="Assemble & render a declarative 3D prefab blueprint.")
    parser.add_argument("--blueprint", required=True, help="Path to prefab blueprint JSON.")
    parser.add_argument("--out-dir", required=True, help="Directory for multi-pass PNGs and render_meta.json.")
    parser.add_argument("--glb-out", help="Optional output path for assembled .glb prefab.")
    parser.add_argument("--icon-out", help="Optional output path for UI action-bar icon (*_ab.png).")
    parser.add_argument("--layers", help="Comma-separated layer subset to render (default: blueprint.layers).")
    parser.add_argument("--supersample", type=int, help="Override supersample factor.")
    parser.add_argument("--samples", type=int, help="Override Cycles beauty samples.")
    parser.add_argument("--skip-glb", action="store_true")
    parser.add_argument("--skip-icon", action="store_true")
    return parser.parse_args(argv)


def reset_scene() -> bpy.types.Scene:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.use_denoising = False
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.adaptive_threshold = 0.02
    scene.cycles.max_bounces = 4
    scene.cycles.diffuse_bounces = 2
    scene.cycles.glossy_bounces = 2
    scene.cycles.transparent_max_bounces = 16
    scene.cycles.sample_clamp_indirect = 4.0
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_depth = "8"
    scene.render.image_settings.compression = 15
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    return scene


def _find_matching_action(requested: str, candidate_actions: list[bpy.types.Action]) -> bpy.types.Action | None:
    for act in candidate_actions:
        if act.name == requested:
            return act
    for act in candidate_actions:
        if act.name.startswith(requested + "_") or act.name.startswith(requested):
            return act
    return None


def assemble_blueprint(
    scene: bpy.types.Scene,
    blueprint: dict[str, Any],
) -> tuple[dict[str, dict[str, Any]], list[bpy.types.Material], list[dict[str, Any]]]:
    """Import every blueprint part, apply ligature fixes & normalized materials."""
    root_empty = bpy.data.objects.new(blueprint["id"], None)
    root_empty.empty_display_type = "PLAIN_AXES"
    root_empty["sk_prefab_id"] = blueprint["id"]
    root_empty["sk_footprint_w"] = int(blueprint["footprint"]["width"])
    root_empty["sk_footprint_l"] = int(blueprint["footprint"]["length"])
    root_empty["sk_tile_size_m"] = float(blueprint["footprint"].get("tile_size_m", 2.0))
    scene.collection.objects.link(root_empty)

    sub_empties: dict[str, bpy.types.Object] = {}
    bp_mat_overrides = blueprint.get("material_overrides") or {}
    team_set = set(blueprint.get("team_color_materials") or ["MI_Banner"])

    part_records: dict[str, dict[str, Any]] = {}
    all_materials: dict[str, bpy.types.Material] = {}
    mat_reports: list[dict[str, Any]] = []

    for part in blueprint["parts"]:
        pid = part["id"]
        pack_id = part["pack"]
        asset_name = part["asset"]
        asset_path = lr.resolve_pack_asset(pack_id, asset_name)

        before_objs = set(bpy.data.objects)
        before_actions = set(bpy.data.actions)
        bpy.ops.import_scene.gltf(filepath=str(asset_path))
        new_objs = [o for o in bpy.data.objects if o not in before_objs]
        new_actions = [a for a in bpy.data.actions if a not in before_actions]

        part_root = bpy.data.objects.new(pid, None)
        part_root.empty_display_type = "PLAIN_AXES"
        part_root["sk_pack"] = pack_id
        part_root["sk_asset"] = asset_name
        part_root["sk_layers"] = list(part.get("layers", ["exterior"]))
        scene.collection.objects.link(part_root)

        sub_name = part.get("sub_assembly")
        if sub_name:
            if sub_name not in sub_empties:
                sub = bpy.data.objects.new(f"sub_{sub_name}", None)
                sub.empty_display_type = "PLAIN_AXES"
                scene.collection.objects.link(sub)
                sub.parent = root_empty
                sub_empties[sub_name] = sub
            part_root.parent = sub_empties[sub_name]
        else:
            part_root.parent = root_empty

        # Parent top-level imported nodes to part_root (preserves armature hierarchy)
        new_obj_set = set(new_objs)
        for obj in new_objs:
            if obj.parent is None or obj.parent not in new_obj_set:
                obj.parent = part_root

        # Apply audited pivot compensation, door swing, scale, and Y-up->Z-up transform
        tx_info = lr.apply_part_transform(part_root, part)

        # Optional armature pose
        pose_cfg = part.get("armature_pose")
        pose_applied = None
        if pose_cfg:
            armatures = [o for o in new_objs if o.type == "ARMATURE"]
            action = _find_matching_action(pose_cfg["action"], new_actions)
            if armatures and action:
                arm = armatures[0]
                if not arm.animation_data:
                    arm.animation_data_create()
                arm.animation_data.action = action
                frame = int(pose_cfg.get("frame", 1))
                scene.frame_set(frame)
                bpy.context.view_layer.update()
                pose_applied = {"action": action.name, "frame": frame}
            else:
                print(
                    f"[warn] Part '{pid}': pose {pose_cfg['action']!r} not matched "
                    f"(armatures={len(armatures)}, actions={[a.name for a in new_actions]})"
                )

        # Clip sloped-terrain root skirts below Blender Z=0 (glTF Y=0)
        meshes = [o for o in new_objs if o.type == "MESH"]
        clipped = False
        if lr.should_clip_below_ground(asset_name, part):
            for mesh_obj in meshes:
                if lr.clip_object_below_z(mesh_obj, z_plane=0.0):
                    clipped = True

        # Merge blueprint-level and part-level material overrides
        merged_overrides: dict[str, dict[str, Any]] = {}
        for k, v in bp_mat_overrides.items():
            merged_overrides[k] = dict(v)
        for k, v in (part.get("material_overrides") or {}).items():
            merged = dict(merged_overrides.get(k, {}))
            merged.update(v)
            merged_overrides[k] = merged

        # Normalize materials for this pack
        mat_reports.extend(
            mn.normalize_object_materials(
                meshes,
                pack_id=pack_id,
                material_overrides=merged_overrides,
                team_color_materials=team_set,
                ao_mix_for_cycles=0.0,
            )
        )
        for mesh_obj in meshes:
            mesh_obj.visible_shadow = bool(part.get("cast_shadow", True))
            for slot in mesh_obj.material_slots:
                if slot.material:
                    all_materials[slot.material.name] = slot.material

        part_records[pid] = {
            "root": part_root,
            "objects": new_objs,
            "meshes": meshes,
            "layers": set(part.get("layers", ["exterior"])),
            "include_in_icon": bool(part.get("include_in_icon", True)),
            "clipped_below_ground": clipped,
            "pose_applied": pose_applied,
            "transform": tx_info,
        }

    bpy.context.view_layer.update()
    return part_records, list(all_materials.values()), mat_reports


def export_glb(part_records: dict[str, dict[str, Any]], glb_path: Path) -> None:
    glb_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")

    selected_roots = set()
    for rec in part_records.values():
        p_root = rec["root"]
        p_root.hide_viewport = False
        p_root.hide_render = False
        p_root.select_set(True)
        for obj in rec["objects"]:
            obj.hide_viewport = False
            obj.hide_render = False
            obj.select_set(True)
        parent = p_root.parent
        while parent is not None and parent not in selected_roots:
            parent.select_set(True)
            selected_roots.add(parent)

    bpy.ops.export_scene.gltf(
        filepath=str(glb_path),
        export_format="GLB",
        use_selection=True,
        export_apply=False,
        export_yup=True,
        export_animations=True,
        export_materials="EXPORT",
        export_extras=True,
        export_normals=True,
        export_texcoords=True,
    )


def set_layer_visibility(part_records: dict[str, dict[str, Any]], layer_name: str, icon_only: bool = False) -> None:
    for rec in part_records.values():
        visible = layer_name in rec["layers"]
        if icon_only and not rec["include_in_icon"]:
            visible = False
        rec["root"].hide_render = not visible
        for obj in rec["objects"]:
            obj.hide_render = not visible


def collect_world_bbox_corners(
    part_records: dict[str, dict[str, Any]],
    layers: set[str],
    icon_only: bool = False,
) -> list[Vector]:
    depsgraph = bpy.context.evaluated_depsgraph_get()
    pts: list[Vector] = []
    for rec in part_records.values():
        if not (rec["layers"] & layers):
            continue
        if icon_only and not rec["include_in_icon"]:
            continue
        for mesh_obj in rec["meshes"]:
            ev = mesh_obj.evaluated_get(depsgraph)
            if not ev.data or not ev.data.vertices:
                continue
            mw = ev.matrix_world
            # Use actual vertices for tight foliage/cutaway framing (bound_box includes rotated slop)
            for v in ev.data.vertices:
                pts.append(mw @ v.co)
    if not pts:
        raise RuntimeError(f"No mesh vertices visible in layers {sorted(layers)}")
    return pts


def build_camera_and_lighting(
    scene: bpy.types.Scene,
    render_cfg: dict[str, Any],
) -> tuple[bpy.types.Object, bpy.types.Object, bpy.types.World, bpy.types.Object, Vector, Vector, Vector, Vector]:
    elev_deg = float(render_cfg.get("elevation_deg", lr.DIMETRIC_ELEVATION_DEG))
    yaw_deg = float(render_cfg.get("yaw_deg", lr.DIMETRIC_YAW_DEG))
    c_dir_t, c_right_t, c_up_t = lr.compute_dimetric_camera_basis(elev_deg, yaw_deg)
    cam_dir = Vector(c_dir_t)
    cam_right = Vector(c_right_t)
    cam_up = Vector(c_up_t)

    cam_data = bpy.data.cameras.new("DimetricCam")
    cam_data.type = "ORTHO"
    cam_data.sensor_fit = "HORIZONTAL"
    cam_data.clip_start = 0.1
    cam_data.clip_end = 500.0
    cam_obj = bpy.data.objects.new("DimetricCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    rot_mat = Matrix((
        (cam_right.x, cam_up.x, cam_dir.x),
        (cam_right.y, cam_up.y, cam_dir.y),
        (cam_right.z, cam_up.z, cam_dir.z),
    ))
    cam_obj.rotation_euler = rot_mat.to_euler("XYZ")

    # Key Sun light — default camera-relative upper-right matching TerrainBake.SUN_SCREEN_DIR
    sun_az_deg = float(render_cfg.get("sun_azimuth_deg", 32.0))
    sun_el_deg = float(render_cfg.get("sun_elevation_deg", 46.0))
    az = math.radians(sun_az_deg)
    el = math.radians(sun_el_deg)
    # Horizontal right-forward direction relative to camera view
    cam_fwd_horiz = Vector((-cam_dir.x, -cam_dir.y, 0.0)).normalized()
    sun_horiz = math.cos(az) * cam_right - math.sin(az) * cam_fwd_horiz
    sun_dir_to_sky = (sun_horiz * math.cos(el) + Vector((0.0, 0.0, math.sin(el)))).normalized()

    sun_data = bpy.data.lights.new("KeySun", type="SUN")
    sun_data.energy = float(render_cfg.get("sun_energy", 3.4))
    sun_data.color = (1.0, 0.96, 0.89)
    sun_data.angle = math.radians(1.8)
    sun_obj = bpy.data.objects.new("KeySun", sun_data)
    scene.collection.objects.link(sun_obj)
    # Sun shines along -Z of its local frame, so +Z points toward sky sun
    sun_quat = sun_dir_to_sky.to_track_quat("Z", "Y")
    sun_obj.rotation_euler = sun_quat.to_euler("XYZ")

    # Cool skylight fill world for painterly RTS shadow contrast
    world = bpy.data.worlds.new("SkyWorld")
    scene.world = world
    world.use_nodes = True
    w_nt = world.node_tree
    w_nt.nodes.clear()
    w_bg = w_nt.nodes.new("ShaderNodeBackground")
    w_bg.inputs["Color"].default_value = (0.72, 0.82, 0.98, 1.0)
    w_bg.inputs["Strength"].default_value = 0.75
    w_out = w_nt.nodes.new("ShaderNodeOutputWorld")
    w_nt.links.new(w_bg.outputs["Background"], w_out.inputs["Surface"])

    # Transparent ground-contact shadow catcher plane at Z = -0.002
    bpy.ops.mesh.primitive_plane_add(size=80.0, location=(0.0, 0.0, -0.002))
    catcher = bpy.context.active_object
    catcher.name = "GroundShadowCatcher"
    catcher.is_shadow_catcher = True
    catcher_mat = bpy.data.materials.new("ShadowCatcherMat")
    catcher_mat.use_nodes = True
    c_bsdf = catcher_mat.node_tree.nodes.get("Principled BSDF")
    if c_bsdf:
        c_bsdf.inputs["Base Color"].default_value = (0.04, 0.05, 0.07, 1.0)
        c_bsdf.inputs["Roughness"].default_value = 1.0
    catcher.data.materials.append(catcher_mat)
    catcher.hide_render = not bool(render_cfg.get("shadow_catcher", True))

    return cam_obj, sun_obj, world, catcher, cam_dir, cam_right, cam_up, sun_dir_to_sky


def configure_camera_frame(
    scene: bpy.types.Scene,
    cam_obj: bpy.types.Object,
    cam_dir: Vector,
    cam_right: Vector,
    cam_up: Vector,
    blueprint: dict[str, Any],
    part_records: dict[str, dict[str, Any]],
    active_layers: set[str],
    supersample: int,
    sun_dir_to_sky: Vector | None = None,
) -> dict[str, Any]:
    fp = blueprint["footprint"]
    render_cfg = blueprint.get("render") or {}
    pad_cfg = render_cfg.get("padding_px") or {}
    pad_t = int(pad_cfg.get("top", 4))
    pad_b = int(pad_cfg.get("bottom", 2))
    pad_l = int(pad_cfg.get("left", 4))
    pad_r = int(pad_cfg.get("right", 4))

    nx = int(fp["width"])
    ny = int(fp["length"])
    tile_size_m = float(fp.get("tile_size_m", 2.0))
    sprite_mode = fp.get("sprite_mode", "building")
    trim_px = int(fp.get("trim_px", 2 if sprite_mode in ("building", "tile") else 0))

    px_per_m = lr.compute_px_per_meter(tile_size_m)
    w_m = nx * tile_size_m
    l_m = ny * tile_size_m

    # Footprint diamond corners in glTF Y-up (x_g, 0, z_g) -> Blender (x_g, -z_g, 0)
    footprint_corners_yup = {
        "north": (-w_m * 0.5, 0.0, -l_m * 0.5),
        "east": (w_m * 0.5, 0.0, -l_m * 0.5),
        "south": (w_m * 0.5, 0.0, l_m * 0.5),
        "west": (-w_m * 0.5, 0.0, l_m * 0.5),
        "center": (0.0, 0.0, 0.0),
    }
    footprint_bl = {k: Vector(lr.yup_to_blender_vec(v)) for k, v in footprint_corners_yup.items()}

    fp_us = [p.dot(cam_right) for p in footprint_bl.values()]
    fp_vs = [p.dot(cam_up) for p in footprint_bl.values()]
    fp_min_u, fp_max_u = min(fp_us), max(fp_us)
    fp_min_v, fp_max_v = min(fp_vs), max(fp_vs)

    geom_pts = collect_world_bbox_corners(part_records, active_layers)
    g_us = [p.dot(cam_right) for p in geom_pts]
    g_vs = [p.dot(cam_up) for p in geom_pts]
    g_ds = [p.dot(cam_dir) for p in geom_pts]

    g_min_u, g_max_u = min(g_us), max(g_us)
    g_min_v, g_max_v = min(g_vs), max(g_vs)
    depth_min_m, depth_max_m = min(g_ds), max(g_ds)

    shadow_pad_applied = False
    if sprite_mode == "building":
        target_w = int(render_cfg.get("canvas_width_px", 16 * (nx + ny) - trim_px))
        u_center = 0.0
        v_bottom = fp_min_v - (pad_b / px_per_m)
        geom_top_v = max(g_max_v, fp_max_v)
        auto_h = math.ceil((geom_top_v - v_bottom) * px_per_m) + pad_t
        target_h = int(render_cfg.get("canvas_height_px", max(auto_h, 8 * (nx + ny) + pad_b + pad_t)))
        v_center = v_bottom + (target_h / px_per_m) * 0.5
    elif sprite_mode == "tile":
        target_w = int(render_cfg.get("canvas_width_px", 16 * (nx + ny) - trim_px))
        u_center = 0.0
        v_bottom = fp_min_v - (pad_b / px_per_m)
        auto_h = 8 * (nx + ny) + pad_b + pad_t
        target_h = int(render_cfg.get("canvas_height_px", auto_h))
        v_center = v_bottom + (target_h / px_per_m) * 0.5
    else:  # "prop"
        pad_min_u, pad_max_u = g_min_u, g_max_u
        pad_min_v, pad_max_v = g_min_v, g_max_v
        if (
            sun_dir_to_sky is not None
            and bool(render_cfg.get("shadow_catcher", True))
            and bool(render_cfg.get("auto_shadow_padding", True))
            and sun_dir_to_sky.z > 0.15
        ):
            shadow_plane_z = -0.002
            for p in geom_pts:
                if p.z > shadow_plane_z:
                    t = (p.z - shadow_plane_z) / sun_dir_to_sky.z
                    sp = p - sun_dir_to_sky * t
                    su = sp.dot(cam_right)
                    sv = sp.dot(cam_up)
                    if su < pad_min_u:
                        pad_min_u = su
                    if su > pad_max_u:
                        pad_max_u = su
                    if sv < pad_min_v:
                        pad_min_v = sv
                    if sv > pad_max_v:
                        pad_max_v = sv
            shadow_pad_applied = True
        min_u = min(pad_min_u, fp_min_u) - (pad_l / px_per_m)
        max_u = max(pad_max_u, fp_max_u) + (pad_r / px_per_m)
        min_v = min(pad_min_v, fp_min_v) - (pad_b / px_per_m)
        max_v = max(pad_max_v, fp_max_v) + (pad_t / px_per_m)
        target_w = int(render_cfg.get("canvas_width_px", math.ceil((max_u - min_u) * px_per_m)))
        target_h = int(render_cfg.get("canvas_height_px", math.ceil((max_v - min_v) * px_per_m)))
        u_center = 0.5 * (min_u + max_u)
        v_center = 0.5 * (min_v + max_v)

    cam_dist = max(40.0, (depth_max_m - depth_min_m) * 2.5 + 20.0)
    target_pt = cam_right * u_center + cam_up * v_center
    cam_obj.location = target_pt + cam_dir * cam_dist
    cam_obj.data.ortho_scale = target_w / px_per_m
    cam_obj.data.shift_x = 0.0
    cam_obj.data.shift_y = 0.0

    scene.render.resolution_x = target_w * supersample
    scene.render.resolution_y = target_h * supersample
    scene.render.resolution_percentage = 100
    scene.render.pixel_aspect_x = 1.0
    scene.render.pixel_aspect_y = 1.0
    bpy.context.view_layer.update()

    # Exact projected 1x pixel coordinates (origin = top-left of PNG, Y down)
    projected_fp: dict[str, list[float]] = {}
    for k, pt in footprint_bl.items():
        ndc = world_to_camera_view(scene, cam_obj, pt)
        projected_fp[k] = [round(ndc.x * target_w, 4), round((1.0 - ndc.y) * target_h, 4)]

    # Check whether any geometry clips outside horizontal/vertical canvas
    clipped_margin = {
        "left_px": round((g_min_u - (u_center - 0.5 * target_w / px_per_m)) * px_per_m, 2),
        "right_px": round(((u_center + 0.5 * target_w / px_per_m) - g_max_u) * px_per_m, 2),
        "top_px": round(((v_center + 0.5 * target_h / px_per_m) - g_max_v) * px_per_m, 2),
        "bottom_px": round((g_min_v - (v_center - 0.5 * target_h / px_per_m)) * px_per_m, 2),
    }

    return {
        "sprite_mode": sprite_mode,
        "footprint_tiles": [nx, ny],
        "tile_size_m": tile_size_m,
        "trim_px": trim_px,
        "px_per_meter": round(px_per_m, 6),
        "ortho_scale_m": round(cam_obj.data.ortho_scale, 6),
        "target_size_px": [target_w, target_h],
        "supersample": supersample,
        "render_size_px": [target_w * supersample, target_h * supersample],
        "projected_footprint_1x_px": projected_fp,
        "depth_range_m": [round(depth_min_m, 5), round(depth_max_m, 5)],
        "geometry_margins_1x_px": clipped_margin,
        "shadow_pad_applied": shadow_pad_applied,
    }


def _save_and_clear_material_outputs(materials: list[bpy.types.Material]) -> list[tuple[Any, Any, Any, list[Any]]]:
    saved = []
    for mat in materials:
        if not mat.use_nodes or not mat.node_tree:
            continue
        nt = mat.node_tree
        out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL" and n.is_active_output), None)
        if not out:
            out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None)
        if not out:
            continue
        surf_in = out.inputs["Surface"]
        prev_socket = surf_in.links[0].from_socket if surf_in.is_linked else None
        for lnk in list(surf_in.links):
            nt.links.remove(lnk)
        saved.append((mat, out, prev_socket, []))
    return saved


def _attach_emission_pass(
    saved_outputs: list[tuple[Any, Any, Any, list[Any]]],
    pass_kind: str,
    cam_dir: Vector,
    cam_right: Vector,
    cam_up: Vector,
    depth_min_m: float,
    depth_max_m: float,
) -> dict[str, list[int]]:
    """Temporarily wire unshaded Emission shader for utility pass while preserving MASK alpha."""
    mat_id_legend: dict[str, list[int]] = {}
    depth_span = max(1e-4, depth_max_m - depth_min_m)

    for mat, out, _prev, temp_nodes in saved_outputs:
        nt = mat.node_tree
        em = nt.nodes.new("ShaderNodeEmission")
        em.inputs["Strength"].default_value = 1.0
        temp_nodes.append(em)

        bname = str(mat.get("sk_base_name", mn.base_material_name(mat.name)))
        if pass_kind == "alpha":
            em.inputs["Color"].default_value = (1.0, 1.0, 1.0, 1.0)
        elif pass_kind == "team_mask":
            is_team = bool(mat.get("sk_team_color", False))
            val = 1.0 if is_team else 0.0
            em.inputs["Color"].default_value = (val, val, val, 1.0)
        elif pass_kind == "mat_id":
            r, g, b = mat_id_color(bname)
            em.inputs["Color"].default_value = (r, g, b, 1.0)
            mat_id_legend[bname] = [int(round(r * 255)), int(round(g * 255)), int(round(b * 255))]
        elif pass_kind == "normal":
            geom = nt.nodes.new("ShaderNodeNewGeometry")
            temp_nodes.append(geom)
            dot_r = nt.nodes.new("ShaderNodeVectorMath")
            dot_r.operation = "DOT_PRODUCT"
            dot_r.inputs[1].default_value = tuple(cam_right)
            dot_u = nt.nodes.new("ShaderNodeVectorMath")
            dot_u.operation = "DOT_PRODUCT"
            dot_u.inputs[1].default_value = tuple(cam_up)
            dot_d = nt.nodes.new("ShaderNodeVectorMath")
            dot_d.operation = "DOT_PRODUCT"
            dot_d.inputs[1].default_value = tuple(cam_dir)
            temp_nodes.extend([dot_r, dot_u, dot_d])
            nt.links.new(geom.outputs["Normal"], dot_r.inputs[0])
            nt.links.new(geom.outputs["Normal"], dot_u.inputs[0])
            nt.links.new(geom.outputs["Normal"], dot_d.inputs[0])

            comb = nt.nodes.new("ShaderNodeCombineColor")
            temp_nodes.append(comb)
            for idx, (dot_n, sock_name) in enumerate([(dot_r, "Red"), (dot_u, "Green"), (dot_d, "Blue")]):
                mr = nt.nodes.new("ShaderNodeMapRange")
                mr.clamp = True
                mr.inputs["From Min"].default_value = -1.0
                mr.inputs["From Max"].default_value = 1.0
                mr.inputs["To Min"].default_value = 0.0
                mr.inputs["To Max"].default_value = 1.0
                temp_nodes.append(mr)
                nt.links.new(dot_n.outputs["Value"], mr.inputs["Value"])
                nt.links.new(mr.outputs["Result"], comb.inputs[sock_name])
            nt.links.new(comb.outputs["Color"], em.inputs["Color"])
        elif pass_kind == "depth":
            geom = nt.nodes.new("ShaderNodeNewGeometry")
            dot_d = nt.nodes.new("ShaderNodeVectorMath")
            dot_d.operation = "DOT_PRODUCT"
            dot_d.inputs[1].default_value = tuple(cam_dir)
            mr = nt.nodes.new("ShaderNodeMapRange")
            mr.clamp = True
            mr.inputs["From Min"].default_value = depth_min_m
            mr.inputs["From Max"].default_value = depth_max_m
            # Map far=0.08 .. near=1.0 so foreground pixels stay clearly distinct from background 0.0
            mr.inputs["To Min"].default_value = 0.08
            mr.inputs["To Max"].default_value = 1.0
            temp_nodes.extend([geom, dot_d, mr])
            nt.links.new(geom.outputs["Position"], dot_d.inputs[0])
            nt.links.new(dot_d.outputs["Value"], mr.inputs["Value"])
            comb = nt.nodes.new("ShaderNodeCombineColor")
            temp_nodes.append(comb)
            nt.links.new(mr.outputs["Result"], comb.inputs["Red"])
            nt.links.new(mr.outputs["Result"], comb.inputs["Green"])
            nt.links.new(mr.outputs["Result"], comb.inputs["Blue"])
            nt.links.new(comb.outputs["Color"], em.inputs["Color"])
        else:
            raise ValueError(f"Unknown pass_kind: {pass_kind}")

        # Preserve alpha cutout on MASK materials (e.g. leaves, vines, flowers)
        alpha_node_name = mat.get("sk_alpha_node_name")
        alpha_mode = mat.get("sk_alpha_mode", "OPAQUE")
        if alpha_mode == "MASK" and alpha_node_name and alpha_node_name in nt.nodes:
            transp = nt.nodes.new("ShaderNodeBsdfTransparent")
            mix_sh = nt.nodes.new("ShaderNodeMixShader")
            temp_nodes.extend([transp, mix_sh])
            nt.links.new(nt.nodes[alpha_node_name].outputs["Value"], mix_sh.inputs["Fac"])
            nt.links.new(transp.outputs["BSDF"], mix_sh.inputs[1])
            nt.links.new(em.outputs["Emission"], mix_sh.inputs[2])
            nt.links.new(mix_sh.outputs["Shader"], out.inputs["Surface"])
        else:
            nt.links.new(em.outputs["Emission"], out.inputs["Surface"])

    return mat_id_legend


def _cleanup_temp_nodes(saved_outputs: list[tuple[Any, Any, Any, list[Any]]]) -> None:
    for mat, out, _prev, temp_nodes in saved_outputs:
        nt = mat.node_tree
        for lnk in list(out.inputs["Surface"].links):
            nt.links.remove(lnk)
        for node in temp_nodes:
            nt.nodes.remove(node)
        temp_nodes.clear()


def _restore_material_outputs(saved_outputs: list[tuple[Any, Any, Any, list[Any]]]) -> None:
    for mat, out, prev_socket, temp_nodes in saved_outputs:
        nt = mat.node_tree
        for lnk in list(out.inputs["Surface"].links):
            nt.links.remove(lnk)
        for node in temp_nodes:
            nt.nodes.remove(node)
        temp_nodes.clear()
        if prev_socket is not None:
            nt.links.new(prev_socket, out.inputs["Surface"])


def _set_world_bg(world: bpy.types.World, rgba: tuple[float, float, float, float], strength: float) -> None:
    bg = next((n for n in world.node_tree.nodes if n.type == "BACKGROUND"), None)
    if bg:
        bg.inputs["Color"].default_value = rgba
        bg.inputs["Strength"].default_value = strength


def render_layer_passes(
    scene: bpy.types.Scene,
    world: bpy.types.World,
    catcher: bpy.types.Object,
    materials: list[bpy.types.Material],
    cam_dir: Vector,
    cam_right: Vector,
    cam_up: Vector,
    depth_min_m: float,
    depth_max_m: float,
    layer_out_dir: Path,
    render_cfg: dict[str, Any],
    samples: int,
) -> dict[str, Any]:
    layer_out_dir.mkdir(parents=True, exist_ok=True)
    orig_catcher_hidden = catcher.hide_render

    # 1. Beauty pass (Cycles CPU with AO multiply, transparent film, optional shadow catcher)
    ao_undo = mn.enable_cycles_orm_ao(materials, ao_factor=0.50)
    scene.view_settings.view_transform = str(render_cfg.get("color_management", "Standard"))
    scene.view_settings.look = "Medium High Contrast" if scene.view_settings.view_transform == "Standard" else "None"
    scene.view_settings.exposure = float(render_cfg.get("exposure", -0.25))
    scene.view_settings.gamma = 1.0
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    scene.cycles.samples = samples
    scene.cycles.pixel_filter_type = "BLACKMAN_HARRIS"
    scene.cycles.filter_width = 1.1
    scene.render.filepath = str(layer_out_dir / "beauty.png")
    bpy.ops.render.render(write_still=True)
    mn.revert_cycles_orm_ao(ao_undo)

    # 2. Utility passes (Raw linear space, 1 sample, BOX filter 0.01, no dithering, no shadow catcher)
    catcher.hide_render = True
    orig_dither = scene.render.dither_intensity
    scene.render.dither_intensity = 0.0
    scene.view_settings.view_transform = "Raw"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0.0
    scene.view_settings.gamma = 1.0
    scene.cycles.samples = 1
    scene.cycles.use_adaptive_sampling = False
    scene.cycles.pixel_filter_type = "BOX"
    scene.cycles.filter_width = 0.01
    scene.render.film_transparent = False

    saved = _save_and_clear_material_outputs(materials)
    mat_id_legend: dict[str, list[int]] = {}
    pass_specs = [
        ("alpha", "alpha.png", "BW", "8", (0.0, 0.0, 0.0, 1.0)),
        ("depth", "depth.png", "BW", "16", (0.0, 0.0, 0.0, 1.0)),
        ("normal", "normal.png", "RGB", "8", (0.5, 0.5, 1.0, 1.0)),
        ("mat_id", "mat_id.png", "RGB", "8", (0.0, 0.0, 0.0, 1.0)),
        ("team_mask", "team_mask.png", "BW", "8", (0.0, 0.0, 0.0, 1.0)),
    ]
    try:
        for pass_kind, filename, color_mode, color_depth, bg_rgba in pass_specs:
            _cleanup_temp_nodes(saved)
            _set_world_bg(world, bg_rgba, 1.0)
            legend = _attach_emission_pass(
                saved, pass_kind, cam_dir, cam_right, cam_up, depth_min_m, depth_max_m
            )
            if pass_kind == "mat_id":
                mat_id_legend = legend
            scene.render.image_settings.color_mode = color_mode
            scene.render.image_settings.color_depth = color_depth
            scene.render.filepath = str(layer_out_dir / filename)
            bpy.ops.render.render(write_still=True)
    finally:
        _restore_material_outputs(saved)
        _set_world_bg(world, (0.72, 0.82, 0.98, 1.0), 0.75)
        catcher.hide_render = orig_catcher_hidden
        scene.render.dither_intensity = orig_dither
        scene.cycles.use_adaptive_sampling = True

    return {
        "passes": [spec[1] for spec in pass_specs] + ["beauty.png"],
        "material_id_palette": mat_id_legend,
    }


def render_ui_icon(
    scene: bpy.types.Scene,
    cam_obj: bpy.types.Object,
    catcher: bpy.types.Object,
    materials: list[bpy.types.Material],
    part_records: dict[str, dict[str, Any]],
    cam_dir: Vector,
    cam_right: Vector,
    cam_up: Vector,
    icon_path: Path,
    render_cfg: dict[str, Any],
    primary_layer: str,
) -> None:
    icon_path.parent.mkdir(parents=True, exist_ok=True)
    icon_size = int(render_cfg.get("icon_size_px", 128))
    supersample = 2

    set_layer_visibility(part_records, primary_layer, icon_only=True)
    pts = collect_world_bbox_corners(part_records, {primary_layer}, icon_only=True)
    us = [p.dot(cam_right) for p in pts]
    vs = [p.dot(cam_up) for p in pts]
    ds = [p.dot(cam_dir) for p in pts]
    span_u = max(us) - min(us)
    span_v = max(vs) - min(vs)
    ortho = max(span_u, span_v) * 1.12
    u_c = 0.5 * (min(us) + max(us))
    v_c = 0.5 * (min(vs) + max(vs))
    dist = max(40.0, (max(ds) - min(ds)) * 2.5 + 20.0)

    cam_obj.location = cam_right * u_c + cam_up * v_c + cam_dir * dist
    cam_obj.data.ortho_scale = ortho
    scene.render.resolution_x = icon_size * supersample
    scene.render.resolution_y = icon_size * supersample
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    scene.view_settings.view_transform = str(render_cfg.get("color_management", "Standard"))
    scene.view_settings.look = "Medium High Contrast" if scene.view_settings.view_transform == "Standard" else "None"
    scene.view_settings.exposure = float(render_cfg.get("exposure", -0.25))
    scene.cycles.samples = max(16, min(32, int(render_cfg.get("samples", 32))))
    scene.cycles.pixel_filter_type = "BLACKMAN_HARRIS"
    scene.cycles.filter_width = 1.2
    catcher.hide_render = True

    ao_undo = mn.enable_cycles_orm_ao(materials, ao_factor=0.50)
    raw_icon_path = icon_path.with_name(icon_path.stem + "_2x.png")
    scene.render.filepath = str(raw_icon_path)
    bpy.ops.render.render(write_still=True)
    mn.revert_cycles_orm_ao(ao_undo)

    # Cleanly downsample 2x icon using premultiplied-alpha math via Blender image API
    img = bpy.data.images.load(str(raw_icon_path), check_existing=False)
    img.scale(icon_size, icon_size)
    img.filepath_raw = str(icon_path)
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    raw_icon_path.unlink(missing_ok=True)


def main() -> int:
    args = parse_args()
    blueprint_path = Path(args.blueprint).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    blueprint = lr.load_blueprint(blueprint_path)
    render_cfg = blueprint.get("render") or {}
    supersample = int(args.supersample or render_cfg.get("supersample", 4))
    samples = int(args.samples or render_cfg.get("samples", 32))
    layers_to_render = (
        [x.strip() for x in args.layers.split(",") if x.strip()]
        if args.layers
        else list(blueprint.get("layers", ["exterior"]))
    )

    scene = reset_scene()
    part_records, materials, mat_reports = assemble_blueprint(scene, blueprint)

    # Export clean PBR glTF 2.0 .glb before Cycles-only AO multiply or utility overrides
    glb_info = None
    if args.glb_out and not args.skip_glb:
        glb_path = Path(args.glb_out).resolve()
        export_glb(part_records, glb_path)
        glb_info = {
            "path": str(glb_path),
            "size_bytes": glb_path.stat().st_size,
        }
        print(f"EXPORTED_GLB: {glb_path} ({glb_info['size_bytes']} bytes)")

    cam_obj, _sun_obj, world, catcher, cam_dir, cam_right, cam_up, sun_dir_to_sky = build_camera_and_lighting(
        scene, render_cfg
    )

    # Frame camera once across ALL requested layers so exterior & interior cutaways align 1:1
    active_layer_union = set(layers_to_render)
    cam_meta = configure_camera_frame(
        scene, cam_obj, cam_dir, cam_right, cam_up, blueprint, part_records, active_layer_union, supersample,
        sun_dir_to_sky=sun_dir_to_sky,
    )

    layer_results: dict[str, Any] = {}
    for layer_name in layers_to_render:
        set_layer_visibility(part_records, layer_name, icon_only=False)
        layer_dir = out_dir / layer_name
        layer_results[layer_name] = render_layer_passes(
            scene=scene,
            world=world,
            catcher=catcher,
            materials=materials,
            cam_dir=cam_dir,
            cam_right=cam_right,
            cam_up=cam_up,
            depth_min_m=cam_meta["depth_range_m"][0],
            depth_max_m=cam_meta["depth_range_m"][1],
            layer_out_dir=layer_dir,
            render_cfg=render_cfg,
            samples=samples,
        )

    icon_info = None
    if args.icon_out and not args.skip_icon and render_cfg.get("render_icon", True):
        icon_path = Path(args.icon_out).resolve()
        primary_layer = "exterior" if "exterior" in layers_to_render else layers_to_render[0]
        render_ui_icon(
            scene, cam_obj, catcher, materials, part_records, cam_dir, cam_right, cam_up,
            icon_path, render_cfg, primary_layer,
        )
        icon_info = {"path": str(icon_path), "size_px": int(render_cfg.get("icon_size_px", 128))}

    meta = {
        "prefab_id": blueprint["id"],
        "display_name": blueprint.get("display_name", blueprint["id"]),
        "category": blueprint["category"],
        "blueprint_path": str(blueprint_path),
        "glb": glb_info,
        "icon": icon_info,
        "camera": cam_meta,
        "layers_rendered": layers_to_render,
        "layer_outputs": layer_results,
        "parts_summary": {
            pid: {
                "layers": sorted(rec["layers"]),
                "clipped_below_ground": rec["clipped_below_ground"],
                "pose_applied": rec["pose_applied"],
                "transform": rec["transform"],
            }
            for pid, rec in part_records.items()
        },
        "materials_normalized": mat_reports,
        "postprocess": blueprint.get("postprocess") or {},
    }
    meta_path = out_dir / "render_meta.json"
    meta_path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    print(f"RENDER_DONE: {blueprint['id']} -> {out_dir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
