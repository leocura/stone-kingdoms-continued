"""Generate 100%-pack-compatible 3D stumps, felled logs, and multi-frame chop/fall renders.

Slices the exact Stylized Nature tree bases inside Blender 4.2 at Z = 0.55 m:
- Stump (.glb + 6-pass sprite): Z in [0.0, 0.55 m] with concentric tree-ring cut-cap material
- Felled Log (.glb): bark-only trunk section Z in [0.55, 4.2 m] with capped cut ends
- Falling frames (fall_1..7): full tree tilted rightward around cut pivot (0, 0, 0.55 m)
- Chop/bucking frames (chop_1..3):
    chop_1 = full felled tree resting horizontally (88 deg)
    chop_2 = delimbed felled log lying on ground
    chop_3 = shortened half-log lying on ground

Usage:
    oc_assets/tools/blender/blender --background --python-exit-code 1 \
      --python scripts/quaternius/generate_tree_harvest_assets.py -- \
      --out-root oc_assets/quaternius/renders/env_harvest \
      --glb-dir oc_assets/quaternius/stylized_nature/_derived/stumps
"""

from __future__ import annotations

import argparse
import json
import math
import sys
import time
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import bmesh
import bpy
from mathutils import Matrix, Vector

import blender_render_prefab as brp
import ligature_rules as lr
import material_normalizer as mn

SPECIES_CONFIGS: dict[str, dict[str, Any]] = {
    "pine": {
        "asset": "Pine_1.gltf",
        "scale": 1.0,
        "rot_y_deg": 15.0,
        "cut_cap_tex": "Bark_CutCap_Pine.png",
        "bark_mat": "Bark_NormalTree",
        "overrides": {
            "Leaves_Pine": {"base_color_texture": "Leaf_Pine.png", "tint_rgb": [0.16, 0.36, 0.10]},
        },
        "cut_z_m": 0.55,
        "log_len_m": 2.6,
    },
    "oak": {
        "asset": "CommonTree_1.gltf",
        "scale": 1.0,
        "rot_y_deg": 20.0,
        "cut_cap_tex": "Bark_CutCap.png",
        "bark_mat": "Bark_NormalTree",
        "overrides": {
            "Leaves_NormalTree": {"base_color_texture": "Leaves_NormalTree.png", "tint_rgb": [0.36, 0.62, 0.14]},
        },
        "cut_z_m": 0.55,
        "log_len_m": 2.5,
    },
    "chestnut": {
        "asset": "TwistedTree_1.gltf",
        "scale": 0.62,
        "rot_y_deg": 12.0,
        "cut_cap_tex": "Bark_CutCap_Chestnut.png",
        "bark_mat": "Bark_TwistedTree",
        "overrides": {
            "Leaves_TwistedTree": {"base_color_texture": "Leaves_TwistedTree.png", "tint_rgb": [0.40, 0.68, 0.18]},
        },
        "cut_z_m": 0.55,
        "log_len_m": 2.4,
    },
    "birch": {
        "asset": "CommonTree_3.gltf",
        "scale": 1.0,
        "rot_y_deg": 25.0,
        "cut_cap_tex": "Bark_CutCap_Birch.png",
        "bark_mat": "Bark_NormalTree",
        "overrides": {
            "Bark_NormalTree": {"base_color_texture": "Bark_Birch.png", "roughness": 0.86},
            "Leaves_NormalTree": {"base_color_texture": "Leaves_NormalTree.png", "tint_rgb": [0.56, 0.74, 0.18]},
        },
        "cut_z_m": 0.55,
        "log_len_m": 2.6,
    },
}

FALL_ANGLES_DEG: list[float] = [6.0, 14.0, 25.0, 39.0, 55.0, 71.0, 86.0]


def make_cut_cap_material(tex_name: str, mat_name: str) -> bpy.types.Material:
    mat = bpy.data.materials.new(mat_name)
    mat.use_nodes = True
    mat.use_backface_culling = False
    mat["sk_base_name"] = "Bark_CutCap"
    mat["sk_pack"] = "stylized_nature"
    mat["sk_alpha_mode"] = "OPAQUE"
    mat["sk_team_color"] = False
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.88
    bsdf.inputs["Metallic"].default_value = 0.0
    tex_path = lr.resolve_pack_texture("stylized_nature", tex_name)
    tex_node = nt.nodes.new("ShaderNodeTexImage")
    tex_node.image = mn._load_image(tex_path, "sRGB")
    nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def _keep_bark_only(mesh_obj: bpy.types.Object) -> None:
    """Remove non-bark (foliage) faces from a duplicated tree mesh object."""
    bark_indices = {
        idx
        for idx, slot in enumerate(mesh_obj.material_slots)
        if slot.material and "Bark" in str(slot.material.get("sk_base_name", slot.material.name))
    }
    if not bark_indices:
        return
    bm = bmesh.new()
    bm.from_mesh(mesh_obj.data)
    drop = [f for f in bm.faces if f.material_index not in bark_indices]
    if drop:
        bmesh.ops.delete(bm, geom=drop, context="FACES")
    bm.normal_update()
    bm.to_mesh(mesh_obj.data)
    bm.free()
    mesh_obj.data.update()


def _slice_trunk_band(
    mesh_obj: bpy.types.Object,
    z_min: float,
    z_max: float,
    cap_mat: bpy.types.Material,
) -> bool:
    """Keep world-Z band [z_min, z_max] of bark geometry, cap open cut planes, and planar-UV caps."""
    bpy.context.view_layer.update()
    mw = mesh_obj.matrix_world.copy()
    mw_inv = mw.inverted_safe()

    cap_slot = len(mesh_obj.data.materials)
    mesh_obj.data.materials.append(cap_mat)

    bm = bmesh.new()
    bm.from_mesh(mesh_obj.data)
    uv_layer = bm.loops.layers.uv.verify()
    bm.transform(mw)

    def _cap_and_uv(plane_z: float) -> None:
        b_edges = [
            e for e in bm.edges
            if e.is_boundary
            and abs(e.verts[0].co.z - plane_z) < 0.01
            and abs(e.verts[1].co.z - plane_z) < 0.01
        ]
        if not b_edges:
            return
        try:
            res = bmesh.ops.edgeloop_fill(bm, edges=b_edges)
        except Exception:
            return
        new_faces = [g for g in res.get("faces", []) if isinstance(g, bmesh.types.BMFace)]
        if not new_faces:
            return
        xs = [v.co.x for f in new_faces for v in f.verts]
        ys = [v.co.y for f in new_faces for v in f.verts]
        cx = 0.5 * (min(xs) + max(xs))
        cy = 0.5 * (min(ys) + max(ys))
        rad = max(0.05, 0.5 * max(max(xs) - min(xs), max(ys) - min(ys)))
        for f in new_faces:
            f.material_index = cap_slot
            for loop in f.loops:
                u = 0.5 + 0.48 * (loop.vert.co.x - cx) / rad
                v = 0.5 + 0.48 * (loop.vert.co.y - cy) / rad
                loop[uv_layer].uv = (u, v)

    # Slice top (clear above z_max)
    bmesh.ops.bisect_plane(
        bm,
        geom=list(bm.verts) + list(bm.edges) + list(bm.faces),
        dist=1e-5,
        plane_co=Vector((0.0, 0.0, z_max)),
        plane_no=Vector((0.0, 0.0, 1.0)),
        clear_inner=False,
        clear_outer=True,
    )
    _cap_and_uv(z_max)

    # Slice bottom (clear below z_min)
    if z_min > 0.005:
        bmesh.ops.bisect_plane(
            bm,
            geom=list(bm.verts) + list(bm.edges) + list(bm.faces),
            dist=1e-5,
            plane_co=Vector((0.0, 0.0, z_min)),
            plane_no=Vector((0.0, 0.0, 1.0)),
            clear_inner=True,
            clear_outer=False,
        )
        _cap_and_uv(z_min)

    if len(bm.verts) == 0:
        bm.free()
        return False

    bm.transform(mw_inv)
    bm.normal_update()
    bm.to_mesh(mesh_obj.data)
    bm.free()
    mesh_obj.data.update()
    return True


def _duplicate_meshes(scene: bpy.types.Scene, meshes: list[bpy.types.Object], name_prefix: str) -> list[bpy.types.Object]:
    dups: list[bpy.types.Object] = []
    for idx, src in enumerate(meshes):
        cp = src.copy()
        cp.data = src.data.copy()
        cp.name = f"{name_prefix}_{idx}"
        cp.parent = None
        cp.matrix_world = src.matrix_world.copy()
        scene.collection.objects.link(cp)
        dups.append(cp)
    return dups


def _collect_materials(objs: list[bpy.types.Object]) -> list[bpy.types.Material]:
    mats: dict[str, bpy.types.Material] = {}
    for o in objs:
        if o.type == "MESH":
            for s in o.material_slots:
                if s.material:
                    mats[s.material.name] = s.material
    return list(mats.values())


def _export_objs_glb(objs: list[bpy.types.Object], glb_path: Path) -> int:
    glb_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.hide_viewport = False
        o.hide_render = False
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=str(glb_path),
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_materials="EXPORT",
        export_extras=True,
        export_normals=True,
        export_texcoords=True,
    )
    return glb_path.stat().st_size


def _render_variant_frame(
    scene: bpy.types.Scene,
    cam_obj: bpy.types.Object,
    world: bpy.types.World,
    catcher: bpy.types.Object,
    cam_dir: Vector,
    cam_right: Vector,
    cam_up: Vector,
    sun_dir_to_sky: Vector,
    visible_objs: list[bpy.types.Object],
    all_objs: list[bpy.types.Object],
    frame_id: str,
    display_name: str,
    out_dir: Path,
    render_cfg: dict[str, Any],
    samples: int,
    supersample: int,
    glb_info: dict[str, Any] | None = None,
) -> None:
    vis_set = set(visible_objs)
    for o in all_objs:
        o.hide_render = o not in vis_set
    bpy.context.view_layer.update()

    recs = {
        "frame": {
            "layers": {"exterior"},
            "meshes": [o for o in visible_objs if o.type == "MESH"],
            "include_in_icon": True,
        }
    }
    fake_bp = {
        "id": frame_id,
        "footprint": {"width": 1, "length": 1, "tile_size_m": 2.0, "sprite_mode": "prop", "trim_px": 0},
        "render": render_cfg,
    }
    cam_meta = brp.configure_camera_frame(
        scene, cam_obj, cam_dir, cam_right, cam_up, fake_bp, recs, {"exterior"}, supersample,
        sun_dir_to_sky=sun_dir_to_sky,
    )
    mats = _collect_materials(visible_objs)
    layer_res = brp.render_layer_passes(
        scene=scene,
        world=world,
        catcher=catcher,
        materials=mats,
        cam_dir=cam_dir,
        cam_right=cam_right,
        cam_up=cam_up,
        depth_min_m=cam_meta["depth_range_m"][0],
        depth_max_m=cam_meta["depth_range_m"][1],
        layer_out_dir=out_dir / "exterior",
        render_cfg=render_cfg,
        samples=samples,
    )
    meta = {
        "prefab_id": frame_id,
        "display_name": display_name,
        "category": "environment",
        "blueprint_path": str(Path(__file__).resolve()),
        "glb": glb_info,
        "icon": None,
        "camera": cam_meta,
        "layers_rendered": ["exterior"],
        "layer_outputs": {"exterior": layer_res},
        "postprocess": {
            "alpha_cutout": 0.35,
            "preserve_shadow_alpha": True,
            "shadow_alpha_scale": 0.78,
            "saturation": 1.04,
            "contrast": 1.0,
            "brightness": 1.0,
        },
    }
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "render_meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")


def _min_world_z(objs: list[bpy.types.Object]) -> float:
    deps = bpy.context.evaluated_depsgraph_get()
    mz = 1e9
    for o in objs:
        if o.type != "MESH":
            continue
        ev = o.evaluated_get(deps)
        mw = ev.matrix_world
        for v in ev.data.vertices:
            z = (mw @ v.co).z
            if z < mz:
                mz = z
    return mz if mz < 1e8 else 0.0


def _tilt_around_pivot(
    objs: list[bpy.types.Object],
    base_matrices: dict[str, Matrix],
    pivot: Vector,
    axis: Vector,
    angle_deg: float,
    ground_drop_to_z: float | None = None,
    shift_vec: Vector | None = None,
) -> None:
    rot = Matrix.Rotation(math.radians(-angle_deg), 4, axis)
    tx = Matrix.Translation(pivot) @ rot @ Matrix.Translation(-pivot)
    if shift_vec is not None:
        tx = Matrix.Translation(shift_vec) @ tx
    for o in objs:
        o.matrix_world = tx @ base_matrices[o.name]
    bpy.context.view_layer.update()
    if ground_drop_to_z is not None:
        # Place the rotated trunk pivot axis at ground_drop_to_z so fallen logs kiss the ground
        # beside the stump instead of floating high when side twigs dip below Z=0.
        dz = ground_drop_to_z - pivot.z
        if shift_vec is not None:
            dz -= shift_vec.z
        shift = Matrix.Translation(Vector((0.0, 0.0, dz)))
        for o in objs:
            o.matrix_world = shift @ o.matrix_world
        bpy.context.view_layer.update()


def process_species(
    species: str,
    cfg: dict[str, Any],
    out_root: Path,
    glb_dir: Path,
    samples: int,
    supersample: int,
) -> None:
    t0 = time.monotonic()
    render_cfg = {
        "elevation_deg": 30.0,
        "yaw_deg": 45.0,
        "supersample": supersample,
        "samples": samples,
        "padding_px": {"top": 4, "bottom": 4, "left": 4, "right": 4},
        "shadow_catcher": True,
        "auto_shadow_padding": True,
        "sun_azimuth_deg": 32.0,
        "sun_elevation_deg": 56.0,
        "sun_energy": 3.4,
        "color_management": "Standard",
        "exposure": -0.2,
    }
    scene = brp.reset_scene()
    bp = {
        "id": f"harvest_{species}",
        "category": "environment",
        "footprint": {"width": 1, "length": 1, "tile_size_m": 2.0, "sprite_mode": "prop"},
        "material_overrides": cfg["overrides"],
        "parts": [
            {
                "id": "base_tree",
                "pack": "stylized_nature",
                "asset": cfg["asset"],
                "position": [0.0, 0.0, 0.0],
                "rotation_deg": [0.0, cfg["rot_y_deg"], 0.0],
                "scale": cfg["scale"],
                "clip_below_ground": True,
                "layers": ["exterior"],
            }
        ],
    }
    part_records, _mats, _reports = brp.assemble_blueprint(scene, bp)
    base_meshes = part_records["base_tree"]["meshes"]
    cut_z = float(cfg["cut_z_m"])
    log_len = float(cfg["log_len_m"])
    cap_mat = make_cut_cap_material(cfg["cut_cap_tex"], f"Bark_CutCap_{species}")

    # Create stump (0..cut_z) and full/half felled log copies from exact base tree geometry
    stump_meshes = _duplicate_meshes(scene, base_meshes, f"stump_{species}")
    valid_stumps = []
    for o in stump_meshes:
        _keep_bark_only(o)
        if _slice_trunk_band(o, 0.0, cut_z, cap_mat):
            valid_stumps.append(o)

    full_log_meshes = _duplicate_meshes(scene, base_meshes, f"log_{species}")
    valid_logs = []
    for o in full_log_meshes:
        _keep_bark_only(o)
        if _slice_trunk_band(o, cut_z, cut_z + log_len, cap_mat):
            valid_logs.append(o)

    half_log_meshes = _duplicate_meshes(scene, base_meshes, f"halflog_{species}")
    valid_half_logs = []
    for o in half_log_meshes:
        _keep_bark_only(o)
        if _slice_trunk_band(o, cut_z, cut_z + log_len * 0.5, cap_mat):
            valid_half_logs.append(o)

    # Export reusable 3D stump & felled log .glb meshes
    stump_glb_path = glb_dir / f"tree_{species}_stump.glb"
    stump_bytes = _export_objs_glb(valid_stumps, stump_glb_path)
    log_glb_path = glb_dir / f"tree_{species}_log.glb"
    log_bytes = _export_objs_glb(valid_logs, log_glb_path)
    print(f"[{species}] exported stump.glb ({stump_bytes} B) and log.glb ({log_bytes} B)")

    # Camera & lighting rig
    cam_obj, _sun_obj, world, catcher, cam_dir, cam_right, cam_up, sun_dir_to_sky = brp.build_camera_and_lighting(
        scene, render_cfg
    )
    tilt_axis = cam_right.cross(Vector((0.0, 0.0, 1.0))).normalized()
    pivot = Vector((0.0, 0.0, cut_z))

    all_objs = list(base_meshes) + stump_meshes + full_log_meshes + half_log_meshes
    base_mats = {o.name: o.matrix_world.copy() for o in all_objs}

    # 1. Stump sprite
    _render_variant_frame(
        scene, cam_obj, world, catcher, cam_dir, cam_right, cam_up, sun_dir_to_sky,
        valid_stumps, all_objs,
        f"tree_{species}_stump", f"{species.title()} Tree Stump",
        out_root / f"tree_{species}_stump", render_cfg, samples, supersample,
        glb_info={"path": str(stump_glb_path), "size_bytes": stump_bytes},
    )

    def _keep_upper_and_clip_ground(objs: list[bpy.types.Object], clip_z: float) -> list[bpy.types.Object]:
        out: list[bpy.types.Object] = []
        for src in objs:
            cp = src.copy()
            cp.data = src.data.copy()
            cp.parent = None
            cp.matrix_world = src.matrix_world.copy()
            scene.collection.objects.link(cp)
            lr.clip_object_below_z(cp, z_plane=clip_z)
            out.append(cp)
        return out

    # 2. Falling tilt frames: keep upper tree (Z >= cut_z) anchored on stump pivot and clip sub-ground tips
    upper_template = _duplicate_meshes(scene, base_meshes, f"upper_{species}")
    for o in upper_template:
        lr.clip_object_below_z(o, z_plane=cut_z)
    upper_base_mats = {o.name: o.matrix_world.copy() for o in upper_template}

    temp_objs: list[bpy.types.Object] = []
    for idx, angle_deg in enumerate(FALL_ANGLES_DEG, start=1):
        _tilt_around_pivot(upper_template, upper_base_mats, pivot, tilt_axis, angle_deg)
        clipped_frame = _keep_upper_and_clip_ground(upper_template, clip_z=0.02)
        _render_variant_frame(
            scene, cam_obj, world, catcher, cam_dir, cam_right, cam_up, sun_dir_to_sky,
            clipped_frame + valid_stumps, all_objs + upper_template + temp_objs + clipped_frame,
            f"tree_{species}_fall_{idx}", f"{species.title()} Tree Fall {idx} ({int(angle_deg)} deg)",
            out_root / f"tree_{species}_fall_{idx}", render_cfg, samples, supersample,
        )
        for c in clipped_frame:
            bpy.data.objects.remove(c, do_unlink=True)

    # 3. Chop / bucking frames:
    #    chop_1 = felled full tree hinged directly at stump top (sub-ground twig tips clipped at Z=0.02)
    #    chop_2 = delimbed felled log resting flat beside the stump (Z=0.22 m centerline)
    #    chop_3 = shortened half-log resting flat beside the stump
    _tilt_around_pivot(upper_template, upper_base_mats, pivot, tilt_axis, 88.0)
    chop1_frame = _keep_upper_and_clip_ground(upper_template, clip_z=0.02)
    _render_variant_frame(
        scene, cam_obj, world, catcher, cam_dir, cam_right, cam_up, sun_dir_to_sky,
        chop1_frame + valid_stumps, all_objs + upper_template + chop1_frame,
        f"tree_{species}_chop_1", f"{species.title()} Tree Chop 1 (Felled)",
        out_root / f"tree_{species}_chop_1", render_cfg, samples, supersample,
    )
    for c in chop1_frame:
        bpy.data.objects.remove(c, do_unlink=True)

    beside_stump = cam_right * 0.42
    _tilt_around_pivot(valid_logs, base_mats, pivot, tilt_axis, 90.0, ground_drop_to_z=0.24, shift_vec=beside_stump)
    chop2_frame = _keep_upper_and_clip_ground(valid_logs, clip_z=0.01)
    _render_variant_frame(
        scene, cam_obj, world, catcher, cam_dir, cam_right, cam_up, sun_dir_to_sky,
        chop2_frame + valid_stumps, all_objs + upper_template + chop2_frame,
        f"tree_{species}_chop_2", f"{species.title()} Tree Chop 2 (Log)",
        out_root / f"tree_{species}_chop_2", render_cfg, samples, supersample,
        glb_info={"path": str(log_glb_path), "size_bytes": log_bytes},
    )
    for c in chop2_frame:
        bpy.data.objects.remove(c, do_unlink=True)

    _tilt_around_pivot(valid_half_logs, base_mats, pivot, tilt_axis, 90.0, ground_drop_to_z=0.24, shift_vec=beside_stump)
    chop3_frame = _keep_upper_and_clip_ground(valid_half_logs, clip_z=0.01)
    _render_variant_frame(
        scene, cam_obj, world, catcher, cam_dir, cam_right, cam_up, sun_dir_to_sky,
        chop3_frame + valid_stumps, all_objs + upper_template + chop3_frame,
        f"tree_{species}_chop_3", f"{species.title()} Tree Chop 3 (Half Log)",
        out_root / f"tree_{species}_chop_3", render_cfg, samples, supersample,
    )
    for c in chop3_frame:
        bpy.data.objects.remove(c, do_unlink=True)

    print(f"[{species}] harvest complete (11 frames + 2 glbs) in {time.monotonic() - t0:.1f}s")


def parse_args() -> argparse.Namespace:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Generate Blender-sliced stumps, logs, and chop/fall frames.")
    parser.add_argument("--out-root", required=True)
    parser.add_argument("--glb-dir", required=True)
    parser.add_argument("--species", help="Comma-separated subset (default: pine,oak,chestnut,birch).")
    parser.add_argument("--samples", type=int, default=16)
    parser.add_argument("--supersample", type=int, default=4)
    return parser.parse_args(argv)


def main() -> int:
    args = parse_args()
    out_root = Path(args.out_root).resolve()
    glb_dir = Path(args.glb_dir).resolve()
    species_list = (
        [s.strip() for s in args.species.split(",") if s.strip()]
        if args.species
        else list(SPECIES_CONFIGS.keys())
    )
    for sp in species_list:
        process_species(sp, SPECIES_CONFIGS[sp], out_root, glb_dir, args.samples, args.supersample)
    print("HARVEST_DONE:", ", ".join(species_list))
    return 0


if __name__ == "__main__":
    sys.exit(main())
