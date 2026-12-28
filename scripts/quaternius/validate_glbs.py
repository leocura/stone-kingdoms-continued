#!/usr/bin/env python3
"""Validate all exported Quaternius 3D prefab .glb files and derived kitbash/stump .glb files.

Checks:
  1. glTF 2.0 binary container integrity (magic, version, length, chunk alignment & bounds)
  2. Clean scene/node hierarchy (cycles, orphans, index bounds, finite TRS/matrices, max depth)
  3. Metric scale & world-space AABB (Y-up meters, negative-scale winding flip, grounding, footprint ratio)
  4. PBR material & texture bindings (embedded bufferView vs relative URI, PNG/JPEG dims, alphaMode,
     Bark_NormalTree OPAQUE fix, oversized 4K textures, SHA-256 embedded-texture duplication analysis)
  5. Backface-cull & 3D engine readiness (doubleSided classification, NORMAL presence, vertex normal
     unit-length/NaN check, triangle winding vs vertex normal consistency, degenerate triangles)

Writes detailed JSON report to oc_assets/quaternius/glb_validation_report.json.
Uses Python 3 stdlib (+ optional numpy for fast vertex/winding verification).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import struct
import sys
from collections import defaultdict
from pathlib import Path
from typing import Any

try:
    import numpy as np  # type: ignore

    HAS_NUMPY = True
except ImportError:
    np = None
    HAS_NUMPY = False

REPO_ROOT = Path(__file__).resolve().parents[2]
PREFABS_DIR = REPO_ROOT / "assets" / "prefabs"
RENDERS_DIR = REPO_ROOT / "oc_assets" / "quaternius" / "renders"
QUATERNIUS_DIR = REPO_ROOT / "oc_assets" / "quaternius"
DEFAULT_OUT = QUATERNIUS_DIR / "glb_validation_report.json"

GLB_MAGIC = 0x46546C67  # b"glTF"
CHUNK_JSON = 0x4E4F534A  # b"JSON"
CHUNK_BIN = 0x004E4942  # b"BIN\x00"

COMPONENT_TYPE_INFO = {
    5120: ("b", 1, "i1"),
    5121: ("B", 1, "u1"),
    5122: ("h", 2, "<i2"),
    5123: ("H", 2, "<u2"),
    5125: ("I", 4, "<u4"),
    5126: ("f", 4, "<f4"),
}
TYPE_ARITY = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT2": 4, "MAT3": 9, "MAT4": 16}

DOUBLE_SIDED_ALLOWED_TOKENS = (
    "leaf",
    "leaves",
    "foliage",
    "grass",
    "flower",
    "fern",
    "bush",
    "plant",
    "banner",
    "cloth",
    "flag",
    "sail",
    "ribbon",
    "flame",
    "fire",
    "glass",
    "windowglass",
    "page",
)


def is_double_sided_expected(mat_name: str, alpha_mode: str) -> bool:
    """Thin alpha-cutout foliage, cloth, flame, and glass cards legitimately use doubleSided."""
    if alpha_mode in ("MASK", "BLEND"):
        return True
    low = mat_name.lower()
    return any(tok in low for tok in DOUBLE_SIDED_ALLOWED_TOKENS)


def read_png_dimensions_bytes(data: bytes) -> tuple[int, int] | None:
    if len(data) >= 24 and data[:8] == b"\x89PNG\r\n\x1a\n":
        w, h = struct.unpack(">II", data[16:24])
        return int(w), int(h)
    return None


def mat4_identity() -> list[list[float]]:
    return [
        [1.0, 0.0, 0.0, 0.0],
        [0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 1.0, 0.0],
        [0.0, 0.0, 0.0, 1.0],
    ]


def mat4_mul(a: list[list[float]], b: list[list[float]]) -> list[list[float]]:
    return [
        [sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)]
        for i in range(4)
    ]


def mat4_det3(m: list[list[float]]) -> float:
    return (
        m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1])
        - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0])
        + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
    )


def node_local_matrix(node: dict[str, Any]) -> tuple[list[list[float]], bool]:
    """Return (4x4 row-major matrix, all_finite)."""
    if "matrix" in node:
        vals = node["matrix"]
        if len(vals) != 16 or not all(isinstance(v, (int, float)) and math.isfinite(v) for v in vals):
            return mat4_identity(), False
        # glTF matrix is column-major
        m = [[float(vals[col * 4 + row]) for col in range(4)] for row in range(4)]
        return m, True

    t = node.get("translation", [0.0, 0.0, 0.0])
    r = node.get("rotation", [0.0, 0.0, 0.0, 1.0])  # x, y, z, w
    s = node.get("scale", [1.0, 1.0, 1.0])
    if (
        len(t) != 3
        or len(r) != 4
        or len(s) != 3
        or not all(isinstance(v, (int, float)) and math.isfinite(v) for v in (*t, *r, *s))
    ):
        return mat4_identity(), False

    qx, qy, qz, qw = float(r[0]), float(r[1]), float(r[2]), float(r[3])
    sx, sy, sz = float(s[0]), float(s[1]), float(s[2])
    xx, yy, zz = qx * qx, qy * qy, qz * qz
    xy, xz, yz = qx * qy, qx * qz, qy * qz
    wx, wy, wz = qw * qx, qw * qy, qw * qz

    m = [
        [(1.0 - 2.0 * (yy + zz)) * sx, (2.0 * (xy - wz)) * sy, (2.0 * (xz + wy)) * sz, float(t[0])],
        [(2.0 * (xy + wz)) * sx, (1.0 - 2.0 * (xx + zz)) * sy, (2.0 * (yz - wx)) * sz, float(t[1])],
        [(2.0 * (xz - wy)) * sx, (2.0 * (yz + wx)) * sy, (1.0 - 2.0 * (xx + yy)) * sz, float(t[2])],
        [0.0, 0.0, 0.0, 1.0],
    ]
    return m, True


def transform_point(m: list[list[float]], p: tuple[float, float, float]) -> tuple[float, float, float]:
    return (
        m[0][0] * p[0] + m[0][1] * p[1] + m[0][2] * p[2] + m[0][3],
        m[1][0] * p[0] + m[1][1] * p[1] + m[1][2] * p[2] + m[1][3],
        m[2][0] * p[0] + m[2][1] * p[1] + m[2][2] * p[2] + m[2][3],
    )


def parse_glb(path: Path) -> tuple[dict[str, Any], bytes, list[str]]:
    """Parse GLB header + JSON chunk + BIN chunk, returning (gltf_json, bin_bytes, errors)."""
    errors: list[str] = []
    file_size = path.stat().st_size
    if file_size < 20:
        return {}, b"", [f"File too small ({file_size} bytes) to be a valid GLB"]

    raw = path.read_bytes()
    magic, version, declared_length = struct.unpack_from("<III", raw, 0)
    if magic != GLB_MAGIC:
        return {}, b"", [f"Invalid GLB magic: 0x{magic:08x}"]
    if version != 2:
        errors.append(f"Unexpected GLB version {version} (expected 2)")
    if declared_length != file_size:
        errors.append(f"GLB header length {declared_length} != file size {file_size}")

    offset = 12
    gltf_json: dict[str, Any] = {}
    bin_bytes = b""
    chunk_idx = 0
    while offset + 8 <= len(raw):
        clen, ctype = struct.unpack_from("<II", raw, offset)
        offset += 8
        if clen % 4 != 0:
            errors.append(f"Chunk {chunk_idx} length {clen} is not 4-byte aligned")
        if offset + clen > len(raw):
            errors.append(f"Chunk {chunk_idx} overruns EOF ({offset + clen} > {len(raw)})")
            break
        payload = raw[offset : offset + clen]
        offset += clen
        if chunk_idx == 0:
            if ctype != CHUNK_JSON:
                errors.append(f"First chunk is 0x{ctype:08x}, expected JSON")
                break
            try:
                gltf_json = json.loads(payload.decode("utf-8"))
            except (UnicodeDecodeError, json.JSONDecodeError) as exc:
                errors.append(f"Invalid JSON chunk: {exc}")
                break
        elif ctype == CHUNK_BIN:
            if bin_bytes:
                errors.append("Multiple BIN chunks present")
            bin_bytes = payload
        chunk_idx += 1

    if offset != len(raw):
        errors.append(f"Trailing bytes after last GLB chunk ({len(raw) - offset} bytes)")

    return gltf_json, bin_bytes, errors


def read_accessor_array(
    gltf: dict[str, Any], bin_bytes: bytes, acc_idx: int
) -> tuple[Any, str | None]:
    """Read an accessor into a numpy 2D float32/int64 array (or None on error)."""
    if not HAS_NUMPY:
        return None, None
    accessors = gltf.get("accessors", [])
    buffer_views = gltf.get("bufferViews", [])
    if acc_idx < 0 or acc_idx >= len(accessors):
        return None, f"Accessor index {acc_idx} out of bounds"
    acc = accessors[acc_idx]
    if "sparse" in acc:
        return None, None
    bv_idx = acc.get("bufferView")
    if bv_idx is None or bv_idx < 0 or bv_idx >= len(buffer_views):
        return None, f"Accessor {acc_idx} missing valid bufferView"
    bv = buffer_views[bv_idx]
    if bv.get("buffer", 0) != 0:
        return None, None
    ctype = acc.get("componentType")
    atype = acc.get("type")
    if ctype not in COMPONENT_TYPE_INFO or atype not in TYPE_ARITY:
        return None, f"Accessor {acc_idx} unsupported type {ctype}/{atype}"
    _, elem_size, np_dtype = COMPONENT_TYPE_INFO[ctype]
    arity = TYPE_ARITY[atype]
    count = int(acc.get("count", 0))
    byte_offset = int(bv.get("byteOffset", 0)) + int(acc.get("byteOffset", 0))
    bv_end = int(bv.get("byteOffset", 0)) + int(bv.get("byteLength", 0))
    row_size = elem_size * arity
    stride = int(bv.get("byteStride") or row_size)
    if count == 0:
        return np.zeros((0, arity), dtype=np_dtype), None
    needed_end = byte_offset + (count - 1) * stride + row_size
    if byte_offset < 0 or needed_end > len(bin_bytes) or bv_end > len(bin_bytes):
        return None, f"Accessor {acc_idx} buffer slice out of bounds ({needed_end} > {len(bin_bytes)})"

    if stride == row_size:
        arr = np.frombuffer(bin_bytes, dtype=np_dtype, count=count * arity, offset=byte_offset)
        arr = arr.reshape((count, arity))
    else:
        raw_bytes = np.frombuffer(
            bin_bytes, dtype=np.uint8, count=(count - 1) * stride + row_size, offset=byte_offset
        )
        # Build strided view for interleaved buffers
        arr = np.lib.stride_tricks.as_strided(
            raw_bytes, shape=(count, row_size), strides=(stride, 1)
        ).copy().view(np_dtype).reshape((count, arity))
    return arr, None


def validate_one_glb(
    glb_path: Path,
    blueprint: dict[str, Any] | None,
    global_image_hashes: dict[str, int],
    kind: str,
) -> dict[str, Any]:
    errors: list[str] = []
    warnings: list[str] = []

    file_bytes = glb_path.stat().st_size
    gltf, bin_bytes, parse_errors = parse_glb(glb_path)
    errors.extend(parse_errors)
    if not gltf:
        return {
            "path": glb_path.relative_to(REPO_ROOT).as_posix(),
            "id": glb_path.stem,
            "kind": kind,
            "size_bytes": file_bytes,
            "valid": False,
            "errors": errors,
            "warnings": warnings,
        }

    # --- 1. Buffers & BufferViews ---
    buffers = gltf.get("buffers", [])
    buffer_views = gltf.get("bufferViews", [])
    accessors = gltf.get("accessors", [])
    meshes = gltf.get("meshes", [])
    nodes = gltf.get("nodes", [])
    scenes = gltf.get("scenes", [])
    materials = gltf.get("materials", [])
    textures = gltf.get("textures", [])
    images = gltf.get("images", [])
    skins = gltf.get("skins", [])
    animations = gltf.get("animations", [])

    if buffers:
        b0 = buffers[0]
        if "uri" in b0:
            ext_buf = glb_path.parent / b0["uri"]
            if not ext_buf.is_file():
                errors.append(f"Missing external buffer URI: {b0['uri']}")
        elif int(b0.get("byteLength", 0)) > len(bin_bytes):
            errors.append(f"Buffer[0] byteLength {b0.get('byteLength')} > BIN chunk {len(bin_bytes)}")

    for i, bv in enumerate(buffer_views):
        if bv.get("buffer", 0) == 0:
            off = int(bv.get("byteOffset", 0))
            ln = int(bv.get("byteLength", 0))
            if off < 0 or ln < 0 or off + ln > len(bin_bytes):
                errors.append(f"bufferView[{i}] out of bounds: {off}+{ln} > {len(bin_bytes)}")

    # --- 2. Scene & Node Hierarchy ---
    if not scenes:
        errors.append("No scenes defined")
    default_scene_idx = gltf.get("scene", 0)
    if scenes and (default_scene_idx < 0 or default_scene_idx >= len(scenes)):
        errors.append(f"Default scene index {default_scene_idx} out of bounds")

    visited_nodes: set[int] = set()
    cycle_found = False
    max_depth = 0
    neg_scale_nodes: list[str] = []
    non_finite_transforms = 0
    empty_wrapper_nodes = 0
    mesh_nodes = 0
    world_matrices: dict[int, list[list[float]]] = {}
    node_names_seen: defaultdict[str, int] = defaultdict(int)
    empty_name_nodes = 0

    for n in nodes:
        nm = n.get("name")
        if not nm:
            empty_name_nodes += 1
        else:
            node_names_seen[nm] += 1

    def walk(node_idx: int, parent_m: list[list[float]], depth: int, stack: set[int]) -> None:
        nonlocal cycle_found, max_depth, non_finite_transforms, empty_wrapper_nodes, mesh_nodes
        if node_idx < 0 or node_idx >= len(nodes):
            errors.append(f"Node index {node_idx} out of bounds")
            return
        if node_idx in stack:
            cycle_found = True
            errors.append(f"Cycle detected at node[{node_idx}]")
            return
        visited_nodes.add(node_idx)
        max_depth = max(max_depth, depth)
        node = nodes[node_idx]
        local_m, finite_ok = node_local_matrix(node)
        if not finite_ok:
            non_finite_transforms += 1
            errors.append(f"Non-finite transform on node[{node_idx}] ({node.get('name', '')})")
        world_m = mat4_mul(parent_m, local_m)
        world_matrices[node_idx] = world_m
        if mat4_det3(world_m) < 0.0:
            neg_scale_nodes.append(str(node.get("name", f"node_{node_idx}")))

        if "mesh" in node:
            mi = node["mesh"]
            mesh_nodes += 1
            if mi < 0 or mi >= len(meshes):
                errors.append(f"Node[{node_idx}] mesh index {mi} out of bounds")
        elif "camera" not in node and "skin" not in node:
            empty_wrapper_nodes += 1

        if "skin" in node:
            si = node["skin"]
            if si < 0 or si >= len(skins):
                errors.append(f"Node[{node_idx}] skin index {si} out of bounds")

        next_stack = stack | {node_idx}
        for child_idx in node.get("children", []):
            walk(child_idx, world_m, depth + 1, next_stack)

    if scenes and 0 <= default_scene_idx < len(scenes):
        for root_idx in scenes[default_scene_idx].get("nodes", []):
            walk(root_idx, mat4_identity(), 1, set())

    orphan_nodes = len(nodes) - len(visited_nodes)
    if orphan_nodes > 0:
        warnings.append(f"{orphan_nodes} node(s) unreachable from default scene")
    if neg_scale_nodes:
        errors.append(
            f"{len(neg_scale_nodes)} node(s) have negative-determinant scale (flips winding): {neg_scale_nodes[:5]}"
        )
    if empty_name_nodes > 0:
        warnings.append(f"{empty_name_nodes} unnamed node(s)")

    dup_node_names = sum(1 for c in node_names_seen.values() if c > 1)

    # --- 3. Metric Scale & World AABB + Geometry / Winding Checks ---
    aabb_min = [math.inf, math.inf, math.inf]
    aabb_max = [-math.inf, -math.inf, -math.inf]
    total_triangles = 0
    total_vertices = 0
    primitives_missing_normals = 0
    primitives_missing_uvs = 0
    non_unit_normals = 0
    nan_vertices = 0
    nan_normals = 0
    degenerate_triangles = 0
    winding_checked_tris = 0
    winding_flipped_tris = 0
    winding_solid_checked_tris = 0
    winding_solid_flipped_tris = 0
    geometry_bytes = 0
    geometry_bvs: set[int] = set()

    # Check primitives on reachable mesh nodes
    mesh_winding_cache: dict[tuple[Any, ...], tuple[int, int, int, int, int, int, int, int]] = {}
    for node_idx in visited_nodes:
        node = nodes[node_idx]
        if "mesh" not in node:
            continue
        mi = node["mesh"]
        if mi < 0 or mi >= len(meshes):
            continue
        world_m = world_matrices[node_idx]
        det_sign = -1.0 if mat4_det3(world_m) < 0.0 else 1.0
        mesh = meshes[mi]

        for prim in mesh.get("primitives", []):
            mode = prim.get("mode", 4)  # 4 = TRIANGLES
            attrs = prim.get("attributes", {})
            pos_idx = attrs.get("POSITION")
            norm_idx = attrs.get("NORMAL")
            mat_idx = prim.get("material")
            mat_obj = materials[mat_idx] if (mat_idx is not None and 0 <= mat_idx < len(materials)) else {}
            prim_is_card = is_double_sided_expected(
                str(mat_obj.get("name", "")),
                str(mat_obj.get("alphaMode", "OPAQUE")),
            )
            if pos_idx is None or pos_idx < 0 or pos_idx >= len(accessors):
                errors.append(f"Mesh '{mesh.get('name', mi)}' primitive missing valid POSITION")
                continue
            pos_acc = accessors[pos_idx]
            bv_p = pos_acc.get("bufferView")
            if bv_p is not None:
                geometry_bvs.add(bv_p)
            total_vertices += int(pos_acc.get("count", 0))

            pmin = pos_acc.get("min")
            pmax = pos_acc.get("max")
            if pmin and pmax and len(pmin) == 3 and len(pmax) == 3:
                for x in (pmin[0], pmax[0]):
                    for y in (pmin[1], pmax[1]):
                        for z in (pmin[2], pmax[2]):
                            wx, wy, wz = transform_point(world_m, (float(x), float(y), float(z)))
                            if not (math.isfinite(wx) and math.isfinite(wy) and math.isfinite(wz)):
                                errors.append(f"Non-finite transformed AABB on mesh '{mesh.get('name', mi)}'")
                                continue
                            aabb_min[0] = min(aabb_min[0], wx)
                            aabb_min[1] = min(aabb_min[1], wy)
                            aabb_min[2] = min(aabb_min[2], wz)
                            aabb_max[0] = max(aabb_max[0], wx)
                            aabb_max[1] = max(aabb_max[1], wy)
                            aabb_max[2] = max(aabb_max[2], wz)

            if mode == 4 and norm_idx is None:
                primitives_missing_normals += 1
            if mode == 4 and "TEXCOORD_0" not in attrs:
                primitives_missing_uvs += 1
            if norm_idx is not None and 0 <= norm_idx < len(accessors):
                bv_n = accessors[norm_idx].get("bufferView")
                if bv_n is not None:
                    geometry_bvs.add(bv_n)
            if "TEXCOORD_0" in attrs and 0 <= attrs["TEXCOORD_0"] < len(accessors):
                bv_u = accessors[attrs["TEXCOORD_0"]].get("bufferView")
                if bv_u is not None:
                    geometry_bvs.add(bv_u)

            ind_idx = prim.get("indices")
            if ind_idx is not None and 0 <= ind_idx < len(accessors):
                bv_i = accessors[ind_idx].get("bufferView")
                if bv_i is not None:
                    geometry_bvs.add(bv_i)
                tri_count = int(accessors[ind_idx].get("count", 0)) // 3 if mode == 4 else 0
            else:
                tri_count = int(pos_acc.get("count", 0)) // 3 if mode == 4 else 0
            total_triangles += tri_count

            # Deep numpy vertex/normal/winding validation
            if HAS_NUMPY and mode == 4 and tri_count > 0:
                cache_key = (mi, pos_idx, norm_idx, ind_idx, prim_is_card)
                # Cache per unique primitive geometry so instanced meshes stay instant
                if cache_key not in mesh_winding_cache:
                    pos_arr, pe = read_accessor_array(gltf, bin_bytes, pos_idx)
                    if pe:
                        errors.append(pe)
                        mesh_winding_cache[cache_key] = (0, 0, 0, 0, 0, 0, 0, 0)
                        continue
                    pos_f = pos_arr.astype(np.float32, copy=False)
                    n_nan_v = int(np.count_nonzero(~np.isfinite(pos_f).all(axis=1)))

                    n_nan_n = 0
                    n_non_unit = 0
                    n_degen = 0
                    n_checked = 0
                    n_flipped = 0
                    n_solid_checked = 0
                    n_solid_flipped = 0

                    norm_f = None
                    if norm_idx is not None:
                        norm_arr, ne = read_accessor_array(gltf, bin_bytes, norm_idx)
                        if ne:
                            errors.append(ne)
                        elif norm_arr is not None:
                            norm_f = norm_arr.astype(np.float32, copy=False)
                            finite_n = np.isfinite(norm_f).all(axis=1)
                            n_nan_n = int(np.count_nonzero(~finite_n))
                            if np.any(finite_n):
                                lens = np.linalg.norm(norm_f[finite_n], axis=1)
                                n_non_unit = int(np.count_nonzero((lens < 0.85) | (lens > 1.15)))

                    if ind_idx is not None:
                        idx_arr, ie = read_accessor_array(gltf, bin_bytes, ind_idx)
                        if ie:
                            errors.append(ie)
                            idx_flat = None
                        else:
                            idx_flat = idx_arr.reshape(-1).astype(np.int64, copy=False)
                    else:
                        idx_flat = np.arange(len(pos_f), dtype=np.int64)

                    if idx_flat is not None and len(idx_flat) >= 3:
                        tris = idx_flat[: (len(idx_flat) // 3) * 3].reshape(-1, 3)
                        if tris.max() < len(pos_f) and tris.min() >= 0:
                            v0 = pos_f[tris[:, 0]]
                            v1 = pos_f[tris[:, 1]]
                            v2 = pos_f[tris[:, 2]]
                            fn = np.cross(v1 - v0, v2 - v0)
                            flen = np.linalg.norm(fn, axis=1)
                            n_degen = int(np.count_nonzero(flen < 1e-8))
                            if norm_f is not None and tris.max() < len(norm_f):
                                vn = (norm_f[tris[:, 0]] + norm_f[tris[:, 1]] + norm_f[tris[:, 2]]) / 3.0
                                vlen = np.linalg.norm(vn, axis=1)
                                valid_mask = (flen >= 1e-8) & (vlen >= 0.1) & np.isfinite(flen) & np.isfinite(vlen)
                                if np.any(valid_mask):
                                    dots = np.sum(fn[valid_mask] * vn[valid_mask], axis=1)
                                    n_checked = int(dots.shape[0])
                                    if det_sign > 0:
                                        n_flipped = int(np.count_nonzero(dots < -1e-6))
                                    else:
                                        n_flipped = int(np.count_nonzero(dots > 1e-6))
                                    if not prim_is_card:
                                        n_solid_checked = n_checked
                                        n_solid_flipped = n_flipped
                        else:
                            errors.append(f"Mesh '{mesh.get('name', mi)}' triangle index out of bounds")

                    mesh_winding_cache[cache_key] = (
                        n_nan_v,
                        n_nan_n,
                        n_non_unit,
                        n_degen,
                        n_checked,
                        n_flipped,
                        n_solid_checked,
                        n_solid_flipped,
                    )
                c_nan_v, c_nan_n, c_non_u, c_deg, c_chk, c_flip, c_schk, c_sflip = mesh_winding_cache[cache_key]
                nan_vertices += c_nan_v
                nan_normals += c_nan_n
                non_unit_normals += c_non_u
                degenerate_triangles += c_deg
                winding_checked_tris += c_chk
                winding_flipped_tris += c_flip
                winding_solid_checked_tris += c_schk
                winding_solid_flipped_tris += c_sflip

    for bv_i in geometry_bvs:
        if 0 <= bv_i < len(buffer_views):
            geometry_bytes += int(buffer_views[bv_i].get("byteLength", 0))

    if primitives_missing_normals > 0:
        warnings.append(f"{primitives_missing_normals} triangle primitive(s) missing NORMAL attribute")
    if nan_vertices > 0 or nan_normals > 0:
        errors.append(f"Non-finite geometry detected: {nan_vertices} NaN/Inf vertices, {nan_normals} NaN/Inf normals")
    if non_unit_normals > 0:
        warnings.append(f"{non_unit_normals} vertex normal(s) outside unit-length tolerance [0.85, 1.15]")

    has_valid_aabb = all(math.isfinite(v) for v in (*aabb_min, *aabb_max))
    size_xyz = (
        [round(aabb_max[i] - aabb_min[i], 4) for i in range(3)]
        if has_valid_aabb
        else [0.0, 0.0, 0.0]
    )
    min_y = round(aabb_min[1], 4) if has_valid_aabb else None
    max_y = round(aabb_max[1], 4) if has_valid_aabb else None
    if not has_valid_aabb or total_triangles == 0:
        errors.append("No valid mesh geometry / triangles found")

    footprint_ratio_xz: list[float] | None = None
    sprite_mode = None
    expected_footprint_m = None
    if blueprint:
        fp = blueprint.get("footprint", {})
        ts = float(fp.get("tile_size_m", 2.0))
        fw = float(fp.get("width", 1)) * ts
        fl = float(fp.get("length", 1)) * ts
        sprite_mode = fp.get("sprite_mode")
        expected_footprint_m = [round(fw, 2), round(fl, 2)]
        if fw > 0 and fl > 0 and has_valid_aabb:
            footprint_ratio_xz = [round(size_xyz[0] / fw, 2), round(size_xyz[2] / fl, 2)]
            if max(footprint_ratio_xz) > 2.5 and sprite_mode == "building":
                warnings.append(
                    f"World XZ span {size_xyz[0]:.2f}x{size_xyz[2]:.2f}m exceeds 2.5x blueprint footprint "
                    f"{fw:.1f}x{fl:.1f}m"
                )
        if min_y is not None and min_y > 0.25 and "fall" not in glb_path.stem:
            warnings.append(f"Mesh appears elevated above ground plane (min_y={min_y:.3f}m)")

    # --- 4. Materials, Textures, Images & Deduplication ---
    embedded_images = 0
    external_images = 0
    embedded_image_bytes = 0
    unique_image_bytes_local = 0
    local_hashes: set[str] = set()
    oversized_textures: list[str] = []
    double_sided_total = 0
    double_sided_solid_opaque = 0
    double_sided_solid_names: list[str] = []
    bark_mask_violations = 0
    mat_names_seen: defaultdict[str, int] = defaultdict(int)
    dup_mat_suffixes = 0
    mats_missing_pbr = 0
    mats_textureless_pbr = 0
    packs_referenced: set[str] = set()

    # Track image resolution by image index
    img_info: dict[int, dict[str, Any]] = {}
    for i, img in enumerate(images):
        mime = img.get("mimeType", "")
        if "bufferView" in img:
            embedded_images += 1
            bvi = img["bufferView"]
            if bvi < 0 or bvi >= len(buffer_views):
                errors.append(f"Image[{i}] bufferView {bvi} out of bounds")
                continue
            bv = buffer_views[bvi]
            off = int(bv.get("byteOffset", 0))
            ln = int(bv.get("byteLength", 0))
            payload = bin_bytes[off : off + ln]
            embedded_image_bytes += ln
            digest = hashlib.sha256(payload).hexdigest()
            if digest not in local_hashes:
                local_hashes.add(digest)
                unique_image_bytes_local += ln
            global_image_hashes[digest] = ln
            dims = read_png_dimensions_bytes(payload) if mime == "image/png" else None
            if dims and max(dims) >= 4096:
                oversized_textures.append(f"{img.get('name', f'img_{i}')} ({dims[0]}x{dims[1]})")
            img_info[i] = {"embedded": True, "mime": mime, "bytes": ln, "dims": dims, "sha256": digest[:12]}
        elif "uri" in img:
            external_images += 1
            uri = img["uri"]
            if not uri.startswith("data:") and not (glb_path.parent / uri).is_file():
                errors.append(f"Image[{i}] missing relative URI: {uri}")
            img_info[i] = {"embedded": False, "uri": uri}
        else:
            errors.append(f"Image[{i}] has neither bufferView nor uri")

    for i, tex in enumerate(textures):
        src = tex.get("source")
        if src is None or src < 0 or src >= len(images):
            errors.append(f"Texture[{i}] invalid image source index {src}")

    for i, mat in enumerate(materials):
        mname = str(mat.get("name", f"mat_{i}"))
        mat_names_seen[mname] += 1
        if "." in mname and mname.rsplit(".", 1)[-1].isdigit():
            dup_mat_suffixes += 1
        extras = mat.get("extras") or {}
        if isinstance(extras, dict) and extras.get("sk_pack"):
            packs_referenced.add(str(extras["sk_pack"]))

        alpha_mode = str(mat.get("alphaMode", "OPAQUE"))
        if "bark_normaltree" in mname.lower() and alpha_mode == "MASK":
            bark_mask_violations += 1
            errors.append(f"Material '{mname}' still uses alphaMode=MASK (expected OPAQUE)")

        if mat.get("doubleSided", False):
            double_sided_total += 1
            if not is_double_sided_expected(mname, alpha_mode):
                double_sided_solid_opaque += 1
                double_sided_solid_names.append(mname)

        pbr = mat.get("pbrMetallicRoughness")
        if not isinstance(pbr, dict):
            mats_missing_pbr += 1
            continue

        has_any_tex = False
        for slot_name, slot in (
            ("baseColorTexture", pbr.get("baseColorTexture")),
            ("metallicRoughnessTexture", pbr.get("metallicRoughnessTexture")),
            ("normalTexture", mat.get("normalTexture")),
            ("occlusionTexture", mat.get("occlusionTexture")),
            ("emissiveTexture", mat.get("emissiveTexture")),
        ):
            if slot is None:
                continue
            has_any_tex = True
            tidx = slot.get("index")
            if tidx is None or tidx < 0 or tidx >= len(textures):
                errors.append(f"Material '{mname}' {slot_name} index {tidx} out of bounds")
        if not has_any_tex:
            mats_textureless_pbr += 1

    if oversized_textures:
        warnings.append(f"Oversized embedded textures (>=4K): {', '.join(oversized_textures[:4])}")
    if dup_mat_suffixes > 0:
        warnings.append(f"{dup_mat_suffixes} Blender-deduped material name(s) (.001 suffix) present")
    if mats_missing_pbr > 0:
        warnings.append(f"{mats_missing_pbr} material(s) missing pbrMetallicRoughness")

    flipped_pct = (
        round(100.0 * winding_flipped_tris / winding_checked_tris, 2)
        if winding_checked_tris > 0
        else 0.0
    )
    solid_flipped_pct = (
        round(100.0 * winding_solid_flipped_tris / winding_solid_checked_tris, 2)
        if winding_solid_checked_tris > 0
        else 0.0
    )

    return {
        "path": glb_path.relative_to(REPO_ROOT).as_posix(),
        "id": glb_path.stem,
        "kind": kind,
        "category": blueprint.get("category") if blueprint else kind,
        "size_bytes": file_bytes,
        "valid": len(errors) == 0,
        "errors": errors,
        "warnings": warnings,
        "hierarchy": {
            "scenes": len(scenes),
            "nodes": len(nodes),
            "reachable_nodes": len(visited_nodes),
            "orphan_nodes": orphan_nodes,
            "mesh_nodes": mesh_nodes,
            "empty_wrapper_nodes": empty_wrapper_nodes,
            "max_depth": max_depth,
            "duplicate_node_names": dup_node_names,
            "has_cycle": cycle_found,
            "skins": len(skins),
            "animations": len(animations),
        },
        "metrics": {
            "meshes": len(meshes),
            "vertices": total_vertices,
            "triangles": total_triangles,
            "degenerate_triangles": degenerate_triangles,
            "aabb_min_m": [round(v, 4) for v in aabb_min] if has_valid_aabb else None,
            "aabb_max_m": [round(v, 4) for v in aabb_max] if has_valid_aabb else None,
            "size_m": size_xyz,
            "min_y_m": min_y,
            "max_y_m": max_y,
            "expected_footprint_m": expected_footprint_m,
            "footprint_ratio_xz": footprint_ratio_xz,
            "sprite_mode": sprite_mode,
            "geometry_bytes": geometry_bytes,
        },
        "materials": {
            "count": len(materials),
            "textures": len(textures),
            "embedded_images": embedded_images,
            "external_images": external_images,
            "embedded_image_bytes": embedded_image_bytes,
            "unique_embedded_image_bytes_local": unique_image_bytes_local,
            "mats_missing_pbr": mats_missing_pbr,
            "mats_textureless_pbr": mats_textureless_pbr,
            "dup_mat_suffixes": dup_mat_suffixes,
            "bark_mask_violations": bark_mask_violations,
            "oversized_textures": oversized_textures,
            "packs_referenced": sorted(packs_referenced),
        },
        "backface_cull": {
            "negative_scale_nodes": len(neg_scale_nodes),
            "double_sided_total": double_sided_total,
            "double_sided_solid_opaque": double_sided_solid_opaque,
            "double_sided_solid_sample": double_sided_solid_names[:6],
            "primitives_missing_normals": primitives_missing_normals,
            "primitives_missing_uvs": primitives_missing_uvs,
            "non_unit_normals": non_unit_normals,
            "winding_checked_tris": winding_checked_tris,
            "winding_flipped_tris": winding_flipped_tris,
            "winding_flipped_pct": flipped_pct,
            "winding_solid_checked_tris": winding_solid_checked_tris,
            "winding_solid_flipped_tris": winding_solid_flipped_tris,
            "winding_solid_flipped_pct": solid_flipped_pct,
        },
    }


def load_blueprints() -> dict[str, dict[str, Any]]:
    bps: dict[str, dict[str, Any]] = {}
    for p in sorted(PREFABS_DIR.rglob("*.json")):
        if p.name == "schema.json":
            continue
        data = json.loads(p.read_text(encoding="utf-8"))
        bid = str(data.get("id", p.stem))
        bps[bid] = data
    return bps


def summarize(records: list[dict[str, Any]], global_image_hashes: dict[str, int], bps: dict[str, dict[str, Any]]) -> dict[str, Any]:
    prefab_recs = [r for r in records if r["kind"] == "prefab"]
    derived_recs = [r for r in records if r["kind"] == "derived"]
    total_size = sum(r["size_bytes"] for r in records)
    prefab_size = sum(r["size_bytes"] for r in prefab_recs)
    derived_size = sum(r["size_bytes"] for r in derived_recs)
    total_embedded_img = sum(r.get("materials", {}).get("embedded_image_bytes", 0) for r in prefab_recs)
    total_geom = sum(r.get("metrics", {}).get("geometry_bytes", 0) for r in prefab_recs)
    unique_global_img = sum(global_image_hashes.values())

    prefab_ids = {r["id"] for r in prefab_recs}
    missing_for_bp = sorted(set(bps) - prefab_ids)
    extra_without_bp = sorted(prefab_ids - set(bps))

    winding_issues = [
        {"id": r["id"], "flipped_pct": r["backface_cull"]["winding_flipped_pct"], "flipped_tris": r["backface_cull"]["winding_flipped_tris"]}
        for r in records
        if r.get("backface_cull", {}).get("winding_flipped_pct", 0.0) > 5.0
    ]
    solid_winding_issues = [
        {"id": r["id"], "solid_flipped_pct": r["backface_cull"]["winding_solid_flipped_pct"], "solid_flipped_tris": r["backface_cull"]["winding_solid_flipped_tris"]}
        for r in records
        if r.get("backface_cull", {}).get("winding_solid_flipped_pct", 0.0) > 5.0
    ]
    ds_solid_glbs = sum(1 for r in prefab_recs if r.get("backface_cull", {}).get("double_sided_solid_opaque", 0) > 0)
    ds_solid_mats = sum(r.get("backface_cull", {}).get("double_sided_solid_opaque", 0) for r in prefab_recs)
    textureless_glbs = sum(1 for r in prefab_recs if r.get("materials", {}).get("mats_textureless_pbr", 0) > 0)
    dup_mat_glbs = sum(1 for r in prefab_recs if r.get("materials", {}).get("dup_mat_suffixes", 0) > 0)
    missing_norm_glbs = sum(1 for r in prefab_recs if r.get("backface_cull", {}).get("primitives_missing_normals", 0) > 0)
    neg_scale_glbs = sum(1 for r in records if r.get("backface_cull", {}).get("negative_scale_nodes", 0) > 0)
    bark_viol_glbs = sum(1 for r in records if r.get("materials", {}).get("bark_mask_violations", 0) > 0)
    oversized_glbs = sum(1 for r in records if r.get("materials", {}).get("oversized_textures"))
    elevated_warnings = [
        {"id": r["id"], "min_y_m": r["metrics"]["min_y_m"]}
        for r in prefab_recs
        if r.get("metrics", {}).get("min_y_m") is not None and r["metrics"]["min_y_m"] > 0.25 and "fall" not in r["id"]
    ]
    fp_warnings = [
        {"id": r["id"], "ratio_xz": r["metrics"]["footprint_ratio_xz"], "size_m": r["metrics"]["size_m"], "expected_m": r["metrics"]["expected_footprint_m"]}
        for r in prefab_recs
        if r.get("metrics", {}).get("sprite_mode") == "building"
        and r.get("metrics", {}).get("footprint_ratio_xz")
        and max(r["metrics"]["footprint_ratio_xz"]) > 2.5
    ]

    largest_5 = sorted(
        ({"id": r["id"], "path": r["path"], "size_mb": round(r["size_bytes"] / (1024 * 1024), 2)} for r in prefab_recs),
        key=lambda x: -x["size_mb"],
    )[:5]

    return {
        "numpy_deep_check": HAS_NUMPY,
        "blueprints_total": len(bps),
        "prefab_glbs_total": len(prefab_recs),
        "prefab_glbs_valid": sum(1 for r in prefab_recs if r["valid"]),
        "prefab_glbs_invalid": sum(1 for r in prefab_recs if not r["valid"]),
        "derived_glbs_total": len(derived_recs),
        "derived_glbs_valid": sum(1 for r in derived_recs if r["valid"]),
        "derived_glbs_invalid": sum(1 for r in derived_recs if not r["valid"]),
        "tracked_glbs_in_assets_prefabs": len(list(PREFABS_DIR.rglob("*.glb"))),
        "missing_glbs_for_blueprints": missing_for_bp,
        "extra_glbs_without_blueprints": extra_without_bp,
        "sizes": {
            "total_all_glbs_mb": round(total_size / (1024 * 1024), 2),
            "prefab_glbs_mb": round(prefab_size / (1024 * 1024), 2),
            "derived_glbs_mb": round(derived_size / (1024 * 1024), 2),
            "prefab_embedded_images_mb": round(total_embedded_img / (1024 * 1024), 2),
            "prefab_geometry_mb": round(total_geom / (1024 * 1024), 2),
            "unique_embedded_images_global_count": len(global_image_hashes),
            "unique_embedded_images_global_mb": round(unique_global_img / (1024 * 1024), 2),
            "duplication_factor": round(total_embedded_img / max(1, unique_global_img), 1),
            "largest_prefab_glbs": largest_5,
        },
        "checks": {
            "negative_scale_glbs": neg_scale_glbs,
            "bark_normaltree_mask_violations": bark_viol_glbs,
            "primitives_missing_normals_glbs": missing_norm_glbs,
            "oversized_4k_texture_glbs": oversized_glbs,
            "double_sided_solid_opaque_glbs": ds_solid_glbs,
            "double_sided_solid_opaque_materials": ds_solid_mats,
            "duplicate_mat_suffix_glbs": dup_mat_glbs,
            "textureless_procedural_pbr_glbs": textureless_glbs,
            "winding_flipped_gt_5pct_count": len(winding_issues),
            "winding_flipped_gt_5pct_sample": sorted(winding_issues, key=lambda x: -x["flipped_pct"])[:15],
            "winding_solid_flipped_gt_5pct_count": len(solid_winding_issues),
            "winding_solid_flipped_gt_5pct_sample": sorted(solid_winding_issues, key=lambda x: -x["solid_flipped_pct"])[:15],
            "elevated_min_y_warnings": elevated_warnings,
            "footprint_overhang_warnings": fp_warnings,
        },
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate exported Quaternius GLB prefabs.")
    parser.add_argument("--out", default=str(DEFAULT_OUT))
    args = parser.parse_args()

    bps = load_blueprints()
    prefab_glbs = sorted(RENDERS_DIR.rglob("*.glb"))
    derived_glbs = sorted(QUATERNIUS_DIR.glob("*/_derived/**/*.glb"))

    global_image_hashes: dict[str, int] = {}
    records: list[dict[str, Any]] = []

    for p in prefab_glbs:
        records.append(validate_one_glb(p, bps.get(p.stem), global_image_hashes, "prefab"))
    for p in derived_glbs:
        records.append(validate_one_glb(p, None, global_image_hashes, "derived"))

    summary = summarize(records, global_image_hashes, bps)
    report = {
        "schema_version": 1,
        "summary": summary,
        "records": records,
    }

    out_path = Path(args.out).resolve()
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    s = summary
    sz = s["sizes"]
    ck = s["checks"]
    print(f"GLB Validation Complete (numpy_deep_check={s['numpy_deep_check']}):")
    print(f"  Prefabs: {s['prefab_glbs_valid']}/{s['prefab_glbs_total']} structurally valid "
          f"(blueprints={s['blueprints_total']}, missing={len(s['missing_glbs_for_blueprints'])}, "
          f"tracked_in_assets_prefabs={s['tracked_glbs_in_assets_prefabs']})")
    print(f"  Derived: {s['derived_glbs_valid']}/{s['derived_glbs_total']} structurally valid")
    print(f"  Size:    {sz['prefab_glbs_mb']:.1f} MB prefabs + {sz['derived_glbs_mb']:.1f} MB derived = {sz['total_all_glbs_mb']:.1f} MB total")
    print(f"  Dedup:   {sz['prefab_embedded_images_mb']:.1f} MB embedded images -> "
          f"{sz['unique_embedded_images_global_mb']:.1f} MB unique ({sz['unique_embedded_images_global_count']} PNGs, "
          f"{sz['duplication_factor']}x duplication); geometry={sz['prefab_geometry_mb']:.1f} MB")
    print(f"  Checks:  neg_scale={ck['negative_scale_glbs']}, bark_mask={ck['bark_normaltree_mask_violations']}, "
          f"missing_normals={ck['primitives_missing_normals_glbs']}, 4K_tex={ck['oversized_4k_texture_glbs']}, "
          f"doubleSided_solid_glbs={ck['double_sided_solid_opaque_glbs']} ({ck['double_sided_solid_opaque_materials']} mats), "
          f"dup_mat_glbs={ck['duplicate_mat_suffix_glbs']}, textureless_pbr_glbs={ck['textureless_procedural_pbr_glbs']}, "
          f"winding_gt5pct={ck['winding_flipped_gt_5pct_count']} (solid_non_foliage={ck['winding_solid_flipped_gt_5pct_count']}), "
          f"elevated={len(ck['elevated_min_y_warnings'])}, "
          f"fp_overhang={len(ck['footprint_overhang_warnings'])}")
    print(f"  Wrote:   {out_path}")

    invalid = [r for r in records if not r["valid"]]
    if invalid:
        print(f"  INVALID GLBs ({len(invalid)}):")
        for r in invalid[:15]:
            print(f"    - {r['path']}: {r['errors']}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
