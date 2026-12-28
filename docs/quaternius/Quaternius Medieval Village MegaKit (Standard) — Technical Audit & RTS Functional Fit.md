# **Quaternius Medieval Village MegaKit (Standard) — Technical Audit & RTS Functional Fit**

# **1\. Executive Summary & Pack Provenance**

* **Source Pack:** [Quaternius Medieval Village MegaKit](https://quaternius.com/packs/medievalvillagemegakit.html) ([itch.io distribution](https://quaternius.itch.io/medieval-village-megakit)), released January 2025\.  
* **License:** [CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/) (public domain dedication; unrestricted commercial, derivative, and open-source redistribution; no generative AI used).  
* **Tier Audited:** **Standard (Free Edition)** — 176 modular `.gltf` \+ `.bin` 3D models and 22 PBR `.png` textures (\~153 MB archive; glTF \+ binary \+ texture payload \~57.6 MB uncompressed).  
* **Paid Tier Comparison (from official pack documentation):**  
  * **Standard (Free, 153 MB):** 176 modular models in `.FBX`, `.OBJ`, and `.glTF` with full PBR textures.  
  * **Pro (\$9.99+ USD, 291 MB):** Full 304-model catalog in `.FBX`, `.OBJ`, and `.glTF` without engine projects or `.blend` files.  
  * **Source (\$14.99+ USD, 675 MB):** All 304 models plus `.BLEND` source files, custom optimized collision meshes, and pre-configured Unity (URP 2022.3.4+), Unreal Engine (4.27.2+), and Godot (4.3+) projects with customizable wear shaders.  
* **Verdict:** Technically disciplined, grid-locked modular architecture well suited as a Blender orthographic/isometric rendering base for AI restyling of **civilian and economic medieval RTS buildings**. It is **not** a standalone complete RTS pack: it contains zero fortifications/battlements, zero animated units, zero terrain tiles, and zero trees/crops.

# **2\. Global Technical Specifications**

| Metric | Specification Detail |
| :---- | :---- |
| Total Unique Models (Standard) | 176 (`.gltf` \+ external `.bin` buffers) |
| Format & Exporter | glTF 2.0, exported via `Khronos glTF Blender I/O v4.0.44` |
| Coordinate System | Right-handed, Y-up, meters (`1 unit = 1 m`) |
| Total Geometry (Entire Pack) | 132,294 vertices / 117,880 triangles across 299 primitives |
| Per-Model Vertex Distribution | Min 8 \| Median 192 \| Mean 751.7 \| Max 7,004 |
| Per-Model Triangle Distribution | Min 4 \| Median 126 \| Mean 669.8 \| Max 6,356 |
| Vertex Attributes | `POSITION` (299/299), `NORMAL` (299/299), `TEXCOORD_0` (299/299), `TEXCOORD_1` (159/299); no `TANGENT`, `COLOR_0`, `JOINTS_0`, or `WEIGHTS_0` |
| Rigging & Animations | 0 skins / armatures, 0 animation clips (100% static geometry) |
| Materials & Alpha Modes | 11 shared PBR materials; all 11 flagged `doubleSided: true`; 286 `OPAQUE` primitives, 7 `BLEND` (`MI_WindowGlass`), 6 `MASK` (`MI_Vine`) |
| Textures | 22 PNG files (51.58 MB total) — 2048x2048 architectural maps \+ 512x512 ornament/foliage maps |

# **3\. Vertex & Geometry Data by Category**

| Category | Models | Vertices (Min–Max / Avg) | Triangles (Min–Max / Avg) | Typical Dimensions (X × Y × Z m) | UV2 (TEXCOORD\_1) Prims |
| :---- | :---- | :---- | :---- | :---- | :---- |
| Roof | 39 | 48–7,004 / 1,813.2 | 24–6,356 / 1,591.2 | 2x1 to 8x14 footprints (up to 9.95 × 6.78 × 15.71) | 54 / 77 |
| Prop | 23 | 28–3,966 / 501.8 | 16–3,988 / 453.7 | Bricks (0.35 m) to Wagon (1.95 × 1.53 × 4.02) | 1 / 24 |
| Overhang | 20 | 72–536 / 302.2 | 36–440 / 222.5 | 2.00 × 3.12 × 1.32–2.20 (sides up to 6.12 m tall) | 30 / 48 |
| Wall | 20 | 48–394 / 153.7 | 36–248 / 116.0 | 2.00 × 3.123 × 0.406 | 42 / 53 |
| Stairs (Exterior) | 15 | 24–118 / 72.0 | 12–68 / 42.0 | 2.00 × 1.00 × 2.00 | 0 / 24 |
| Floor | 12 | 8–64 / 40.0 | 4–32 / 20.0 | 2.00 × 0.02 × 2.00 (half-tiles 1.00 m) | 0 / 12 |
| Corner | 8 | 18–2,424 / 607.1 | 8–3,102 / 761.5 | 0.21–0.71 × 3.00 × 0.24–0.76 | 0 / 8 |
| Door | 8 | 576–4,336 / 1,972.1 | 314–6,188 / 2,175.5 | 1.12 × 2.10–2.33 × 0.12–0.26 | 16 / 16 |
| WindowShutters | 8 | 192–268 / 230.0 | 96–136 / 116.0 | 0.85–2.48 × 1.42–1.65 × 0.14–0.46 | 8 / 8 |
| Window | 6 | 92–583 / 305.7 | 46–418 / 192.7 | 0.79–1.61 × 1.18–1.73 × 0.34–1.18 | 8 / 12 |
| HoleCover | 5 | 20–40 / 30.4 | 10–20 / 15.2 | 1.00–2.12 × 0.21 × 0.24–2.12 | 0 / 5 |
| Balcony | 4 | 252–3,456 / 1,485.0 | 132–2,240 / 939.0 | 2.00–2.10 × 1.23 × 0.21–2.10 | 0 / 4 |
| DoorFrame | 4 | 108–1,616 / 894.2 | 56–2,046 / 1,075.5 | 1.41–1.60 × 2.31–2.59 × 0.39–0.54 | 0 / 4 |
| Stair (Interior) | 4 | 416–3,640 / 1,346.0 | 208–3,144 / 1,008.5 | 1.68–1.77 × 3.04–3.93 × 4.56–6.16 | 0 / 4 |

## **Geometry & Vertex Density Notes**

* **Hard-edge vertex split ratios** (exported indexed vertices vs. unique 3D XYZ positions): `Floor_Brick` 1.00x (8/8), `Door_2_Round` 1.25x (4,336/3,482), `Corner_Exterior_Brick` 1.51x (2,424/1,605), `Wall_Plaster_Straight` 1.60x (134/84), `Roof_RoundTiles_4x4` 2.13x (2,380/1,115), `Prop_Wagon` 2.37x (2,331/984). Splits reflect clean hard-edge normals and UV seams rather than unoptimized duplication.  
* **Polycount Outliers (Top Heavy Meshes):**  
  * `Roof_RoundTiles_8x12`: 7,004 verts / 6,356 tris (individual 3D ridge/tile geometry)  
  * `Door_2_Round` (6,188 tris) & `Door_2_Flat` (6,032 tris): heavily tessellated 3D ironwork hinges/ornaments (`MI_MetalOrnaments`)  
  * `Roof_RoundTiles_8x14` (5,484 tris), `Roof_RoundTiles_6x14` (5,372 tris), `Roof_RoundTiles_6x12` (4,752 tris)  
  * `Roof_Tower_RoundTiles`: 4,479 verts / 4,024 tris  
  * `Prop_MetalFence_Ornament`: 3,966 verts / 3,988 tris  
  * `Stair_Interior_Rails`: 3,640 verts / 3,144 tris  
  * `Corner_Exterior_Brick` (3,102 tris) & `Corner_ExteriorWide_Brick` (2,882 tris): individually sculpted corner quoins  
  * `Balcony_Simple_Corner` (2,240 tris) & `DoorFrame_Round_Brick` (2,046 tris)  
* **Second UV Channel (`TEXCOORD_1`):** Present on 159/299 primitives—specifically 100% of Doors and WindowShutters, plus most Walls (42/53), Roofs (54/77), Windows (8/12), and Overhangs (30/48)—built to support lightmapping and the Source-tier wear mask shader.

# **4\. PBR Material & Texture Audit**

| Material | Models | BaseColor | MetallicRoughness / ORM | Normal | Metallic / Roughness Factor | Alpha |
| :---- | :---- | :---- | :---- | :---- | :---- | :---- |
| `MI_WoodTrim` | 118 | `T_WoodTrim_BaseColor.png (2K RGB)` | `T_WoodTrim_Roughness.png (2K RGB)` | `T_WoodTrim_Normal.png (2K RGB)` | 0.0 / 1.0 | OPAQUE |
| `MI_Plaster` | 47 | `T_Plaster_BaseColor.png (2K RGB)` | `T_Plaster_ORM.png (2K RGB)` | `T_Plaster_Normal.png (2K RGB)` | 1.0 / 1.0 | OPAQUE |
| `MI_RockTrim` | 26 | `T_RockTrim_BaseColor.png (2K RGB)` | `T_RockTrim_ORM.png (2K RGB)` | `T_RockTrim_Normal.png (2K RGB)` | 1.0 / 1.0 | OPAQUE |
| `MI_WoodTrim_Wear` | 26 | `T_WoodTrim_BaseColor.png (2K RGB)` | `T_WoodTrim_Roughness.png (2K RGB)` | `T_WoodTrim_Normal.png (2K RGB)` | 0.0 / 1.0 | OPAQUE |
| `MI_Brick` | 22 | `T_Brick_BaseColor.png (2K RGB)` | `T_Brick_Roughness.png (2K)` | `T_Brick_Normal.png (2K)` | 0.0 / 1.0 | OPAQUE |
| `MI_RoundTiles` | 19 | `T_RoundTiles_BaseColor.png (2K RGBA)` | `T_RoundTiles_Roughness.png (2K RGB)` | `T_RoundTiles_Normal.png (2K RGBA)` | 0.0 / 1.0 | OPAQUE |
| `MI_UnevenBrick` | 18 | `T_UnevenBrick_BaseColor.png (2K RGB)` | `T_UnevenBrick_Roughness.png (2K RGB)` | `T_UnevenBrick_Normal.png (2K RGB)` | 0.0 / 1.0 | OPAQUE |
| `MI_MetalOrnaments` | 9 | `T_MetalOrnaments_BaseColor.png (512)` | `T_MetalOrnaments_Roughness.png (512 RGB)` | None | 1.0 / 1.0 | OPAQUE |
| `MI_WindowGlass` | 7 | None (solid color) | None | None | 0.0 / 0.5 | BLEND |
| `MI_Vine` | 6 | `T_VineLeaf_png.png (512 RGBA)` | None | None | 0.0 / 0.5 | MASK |
| `MI_RedBrick` | 1 | `T_RedBrick_BaseColor.png (2K RGB)` | `T_Brick_Roughness.png (2K)` | `T_Brick_Normal.png (2K)` | 0.0 / 1.0 | OPAQUE |

## **Material Pipeline Gotchas**

1. **Mixed ORM vs. Roughness Packing:** `MI_Plaster` and `MI_RockTrim` pack Occlusion-Roughness-Metallic into `T_*_ORM.png` (with `metallicFactor: 1.0`, though `occlusionTexture` is unbound in glTF), whereas `MI_WoodTrim`, `MI_Brick`, `MI_RedBrick`, `MI_RoundTiles`, and `MI_UnevenBrick` use standalone grayscale `T_*_Roughness.png` maps with `metallicFactor: 0.0`. Automated Blender/engine importers must handle both schemas.  
2. **`MI_WoodTrim_Wear` Parity:** In the Standard glTF exports, `MI_WoodTrim_Wear` binds the exact same textures and factors as `MI_WoodTrim`. The customizable wear-tint shader only ships in the Source tier engine projects, though the material slot split is preserved for custom shader overrides (ideal for faction-color or weathering masks).  
3. **Normal Map Green Channel:** Verify normal map Y-orientation on import; downstream Godot/glTF pipelines have noted needing to flip the green channel (DirectX Y-down vs. OpenGL Y-up) on `T_*_Normal.png` to avoid inverted bevel shading.  
4. **Global `doubleSided: true`:** Every material has backface culling disabled in glTF. For Blender orthographic rendering this prevents accidental hollow backsides on roofs/foliage, but real-time 3D pipelines should re-enable backface culling on opaque masonry/wood materials.

# **5\. Ligature, Grid-Snapping & Pivot Mechanics**

* **Master Modular Grid:**  
  * **Horizontal cell:** **2.000 m × 2.000 m** (`X ∈ [-1.000, +1.000]`, `Z ∈ [-1.000, +1.000]`), with **1.000 m** half-step support (`Floor_WoodDark_Half1/2/3`, `HoleCover_StraightHalf`).  
  * **Vertical story pitch:** **3.000 m** floor-to-floor (`Y ∈ [0.000, 3.000]`), plus a **\+0.123 m** upper beam/trim cap (`Y_max = 3.123 m`) on walls and overhangs.  
  * **Exterior stair pitch:** **1.000 m rise × 2.000 m run** (`Stairs_Exterior_*`); three stacked modules equal one 3.0 m story.  
  * **Interior stair pitch:** Full **3.000 m** story rise (`Y: 3.025–3.028 m`, `Z` run `4.56–4.71 m`, or `6.16 m` extended; `Stair_Interior_Rails` reaches `Y = 3.953 m` at the upper balustrade).  
* **Wall Dual-Face Asymmetry & Perimeter Placement:**  
  * All 18 standard plaster/brick walls span `X ∈ [-1.000, +1.000]` (exact 2.0 m) and **`Z ∈ [-0.314, +0.092]`** (total thickness **0.406 m**).  
  * **Key ligature rule:** The origin `Z = 0` is **not** centered in the wall thickness. The exterior face sits near `Z = +0.092 m` while the interior face extends inward to `Z = -0.314 m`. Place walls directly on the building perimeter grid line (`Z = 0`); floors (`X, Z ∈ [-1.0, +1.0]`, `Y ∈ [-0.010, +0.010]`) then tuck cleanly underneath without exterior z-fighting.  
  * `Wall_Plaster_Door_RoundInset` recesses deeply inward (`Z ∈ [-1.000, +0.092]`) for an arched porch entrance.  
  * **Minor wall tolerances:** `Wall_Plaster_Straight_L` (`X_max = +1.002 m`) and `Wall_Plaster_Straight_R` (`X_min = -1.002 m`) carry a 2 mm trim overlap; `Wall_Plaster_Window_Wide_Flat2` extends to `Y_min = -0.023 m`.  
* **Corner Ligatures (`Corner_*`):**  
  * Wooden exterior corner posts (`Corner_Exterior_Wood`: 0.21 × 3.00 × 0.24 m; `Corner_ExteriorWide_Wood`: 0.29 × 3.00 × 0.33 m) sit centered at `(0, 0, 0)` to cap the miter where two perpendicular walls meet.  
  * Brick exterior quoins (`Corner_Exterior_Brick`, `Corner_ExteriorWide_Brick`) wrap asymmetrically (`X: [-0.353, +0.178]`, `Z: [-0.199, +0.377]`) around the corner seam.  
  * Interior corners (`Corner_Interior_Small` at `X: [+0.195, +0.405], Z: [-0.420, -0.180]`) are **pre-offset** from origin so they snap onto the exact same grid vertex as the exterior corner.  
* **Door & DoorFrame Ligatures (Hinge Pivot vs. Centered Frame):**  
  * `DoorFrame_*` pieces are **X-centered** (`X ∈ [-0.786, +0.788]` flat; `[-0.804, +0.799]` round), `Y ∈ [0.000, 2.304–2.584 m]`, and `Z ∈ [-0.295, +0.299 m]` so they straddle both interior and exterior wall faces when dropped at the wall's exact origin.  
  * `Door_*` leaves (`Door_1/2/4/8_Flat/Round`, width \~1.12 m, height 2.10 m flat / 2.33 m round) place their **origin at the left hinge axis** (`X ∈ [-0.046, +1.072]`, `Y_min = +0.033–0.040 m` floor clearance). They swing cleanly around local Y, requiring a `-0.55 m` X offset relative to the wall/frame center when instancing closed doors.  
* **Window & Shutter Drop-In Ligatures:**  
  * Wall windows (`Window_Thin/Wide_Flat1/Round1`) are X-centered with sills pre-elevated to **`Y_min = 0.944–1.016 m`** and `Z ∈ [-0.267, +0.417 m]`—drop directly onto the wall's `(X, 0, Z)` origin.  
  * Shutters (`WindowShutters_*`, Open and Closed variants) are pre-elevated to **`Y_min = 1.093 m`** and pre-offset forward to **`Z_min = +0.059–0.171 m`** for zero-offset wall snapping.  
* **Overhang (Jettying) & HoleCover Fascia Ligatures:**  
  * Second-story overhangs project **`+1.123 m` (Short)** or **`+2.000 m` (Long)** along `+Z`, paired with 2-story side enclosures (`Overhang_Side_*`, `Y ∈ [0.000, 6.117 m]`, pre-offset to `X ∈ ±[0.686, 1.165]`).  
  * `HoleCover_*` fascia strips (`Y ∈ [-0.105, +0.105 m]`, `Z ∈ [-1.120, -0.880 m]`) plug the 0.21 m structural slab seam between stacked stories and stair landings.  
* **Roof Ligatures & Measured Pivot Anomalies:**  
  * Monolithic gable roofs (`Roof_RoundTiles_4x4` through `8x14`) are designed to sit on the `Y = 3.0 m` wall top plane with negative-Y eave drape (`Y_min = -0.516 m` for 4-wide; `-0.782 m` for 6- and 8-wide) and matching brick gable-end triangles (`Roof_Front_Brick2/4/6/8` plus `_Half_L/_R`).  
  * **CRITICAL PIVOT ANOMALY:** While all other `Roof_RoundTiles_WxL` meshes are centered at `Z = 0` (`Z ∈ [-L/2, +L/2]`), **`Roof_RoundTiles_6x4` is offset to `Z ∈ [-0.138, +4.854 m]`** (origin shifted to one gable end). Similarly, `Roof_RoundTile_2x1` and `Roof_RoundTile_2x1_Long` span `Z ∈ [-0.469, +1.483 m]`. Procedural assemblers must compensate for these offsets.

# **6\. Complete Standard Pack Inventory (176 Models)**

* **Wall (20):** `Wall_Arch`, `Wall_BottomCover`, `Wall_Plaster_Door_Flat`, `Wall_Plaster_Door_Round`, `Wall_Plaster_Door_RoundInset`, `Wall_Plaster_Straight`, `Wall_Plaster_Straight_Base`, `Wall_Plaster_Straight_L`, `Wall_Plaster_Straight_R`, `Wall_Plaster_Window_Thin_Round`, `Wall_Plaster_Window_Wide_Flat`, `Wall_Plaster_Window_Wide_Flat2`, `Wall_Plaster_Window_Wide_Round`, `Wall_Plaster_WoodGrid`, `Wall_UnevenBrick_Door_Flat`, `Wall_UnevenBrick_Door_Round`, `Wall_UnevenBrick_Straight`, `Wall_UnevenBrick_Window_Thin_Round`, `Wall_UnevenBrick_Window_Wide_Flat`, `Wall_UnevenBrick_Window_Wide_Round`.  
* **Roof (39):** `Roof_2x4_RoundTile`, `Roof_Dormer_RoundTile`, `Roof_FrontSupports`, `Roof_Front_Brick2`, `Roof_Front_Brick4`, `Roof_Front_Brick4_Half_L`, `Roof_Front_Brick4_Half_R`, `Roof_Front_Brick6`, `Roof_Front_Brick6_Half_L`, `Roof_Front_Brick6_Half_R`, `Roof_Front_Brick8`, `Roof_Front_Brick8_Half_L`, `Roof_Front_Brick8_Half_R`, `Roof_Log`, `Roof_Modular_RoundTiles`, `Roof_RoundTile_2x1`, `Roof_RoundTile_2x1_Long`, `Roof_RoundTiles_4x4`, `Roof_RoundTiles_4x6`, `Roof_RoundTiles_4x8`, `Roof_RoundTiles_6x4`, `Roof_RoundTiles_6x6`, `Roof_RoundTiles_6x8`, `Roof_RoundTiles_6x10`, `Roof_RoundTiles_6x12`, `Roof_RoundTiles_6x14`, `Roof_RoundTiles_8x8`, `Roof_RoundTiles_8x10`, `Roof_RoundTiles_8x12`, `Roof_RoundTiles_8x14`, `Roof_Support2`, `Roof_Tower_RoundTiles`, `Roof_Wooden_2x1`, `Roof_Wooden_2x1_Center`, `Roof_Wooden_2x1_Center_Mirror`, `Roof_Wooden_2x1_Corner`, `Roof_Wooden_2x1_L`, `Roof_Wooden_2x1_Middle`, `Roof_Wooden_2x1_R`.  
* **Overhang (20):** `Overhang_Plaster_Corner`, `Overhang_Plaster_Corner_Front`, `Overhang_Plaster_Long`, `Overhang_Plaster_Short`, `Overhang_RoofIncline_Plaster`, `Overhang_RoofIncline_UnevenBricks`, `Overhang_Roof_Plaster`, `Overhang_Roof_UnevenBricks`, `Overhang_Side_Plaster_Long_L`, `Overhang_Side_Plaster_Long_R`, `Overhang_Side_Plaster_Short_L`, `Overhang_Side_Plaster_Short_R`, `Overhang_Side_UnevenBrick_Long_L`, `Overhang_Side_UnevenBrick_Long_R`, `Overhang_Side_UnevenBrick_Short_L`, `Overhang_Side_UnevenBrick_Short_R`, `Overhang_UnevenBrick_Corner`, `Overhang_UnevenBrick_Corner_Front`, `Overhang_UnevenBrick_Long`, `Overhang_UnevenBrick_Short`.  
* **Prop (23):** `Prop_Brick1`, `Prop_Brick2`, `Prop_Brick3`, `Prop_Brick4`, `Prop_Chimney`, `Prop_Chimney2`, `Prop_Crate`, `Prop_ExteriorBorder_Corner`, `Prop_ExteriorBorder_Straight1`, `Prop_ExteriorBorder_Straight2`, `Prop_MetalFence_Ornament`, `Prop_MetalFence_Simple`, `Prop_Support`, `Prop_Vine1`, `Prop_Vine2`, `Prop_Vine4`, `Prop_Vine5`, `Prop_Vine6`, `Prop_Vine9`, `Prop_Wagon`, `Prop_WoodenFence_Extension1`, `Prop_WoodenFence_Extension2`, `Prop_WoodenFence_Single`.  
* **Stairs — Exterior (15):** `Stairs_Exterior_NoFirstStep`, `Stairs_Exterior_Platform`, `Stairs_Exterior_Platform45`, `Stairs_Exterior_Platform45Clean`, `Stairs_Exterior_PlatformU`, `Stairs_Exterior_SidePlatform`, `Stairs_Exterior_Sides`, `Stairs_Exterior_Sides45`, `Stairs_Exterior_SidesU`, `Stairs_Exterior_SingleSide`, `Stairs_Exterior_SingleSideThick`, `Stairs_Exterior_Straight`, `Stairs_Exterior_Straight_Center`, `Stairs_Exterior_Straight_L`, `Stairs_Exterior_Straight_R`.  
* **Stair — Interior (4):** `Stair_Interior_Rails`, `Stair_Interior_Simple`, `Stair_Interior_Solid`, `Stair_Interior_SolidExtended`.  
* **Floor (12):** `Floor_Brick`, `Floor_RedBrick`, `Floor_UnevenBrick`, `Floor_WoodDark`, `Floor_WoodDark_Half1`, `Floor_WoodDark_Half2`, `Floor_WoodDark_Half3`, `Floor_WoodDark_OverhangCorner`, `Floor_WoodDark_OverhangCorner2`, `Floor_WoodLight`, `Floor_WoodLight_OverhangCorner`, `Floor_WoodLight_OverhangCorner2`.  
* **Corner (8):** `Corner_ExteriorWide_Brick`, `Corner_ExteriorWide_Wood`, `Corner_Exterior_Brick`, `Corner_Exterior_TopDown`, `Corner_Exterior_TopOnly`, `Corner_Exterior_Wood`, `Corner_Interior_Big`, `Corner_Interior_Small`.  
* **Door (8):** `Door_1_Flat`, `Door_1_Round`, `Door_2_Flat`, `Door_2_Round`, `Door_4_Flat`, `Door_4_Round`, `Door_8_Flat`, `Door_8_Round`.  
* **WindowShutters (8):** `WindowShutters_Thin_Flat_Closed`, `WindowShutters_Thin_Flat_Open`, `WindowShutters_Thin_Round_Closed`, `WindowShutters_Thin_Round_Open`, `WindowShutters_Wide_Flat_Closed`, `WindowShutters_Wide_Flat_Open`, `WindowShutters_Wide_Round_Closed`, `WindowShutters_Wide_Round_Open`.  
* **Window (6):** `Window_Roof_Thin`, `Window_Roof_Wide`, `Window_Thin_Flat1`, `Window_Thin_Round1`, `Window_Wide_Flat1`, `Window_Wide_Round1`.  
* **HoleCover (5):** `HoleCover_90Angle`, `HoleCover_90Half`, `HoleCover_90Stairs`, `HoleCover_Straight`, `HoleCover_StraightHalf`.  
* **Balcony (4):** `Balcony_Cross_Corner`, `Balcony_Cross_Straight`, `Balcony_Simple_Corner`, `Balcony_Simple_Straight`.  
* **DoorFrame (4):** `DoorFrame_Flat_Brick`, `DoorFrame_Flat_WoodDark`, `DoorFrame_Round_Brick`, `DoorFrame_Round_WoodDark`.

# **7\. Functional Fit: Medieval / Late-Ancient RTS & AI-Restyling Pipeline**

## **Coverage Matrix (What Fits vs. What Is Missing)**

| RTS Domain | Fit Rating | Details & Gaps |
| :---- | :---- | :---- |
| **Civilian & Economic Buildings** | **Strong (90%)** | Easily assembles cottages, hovels, granaries, storehouses, taverns, town halls, churches/chapels, workshops, and jettied multi-story guildhalls via 2 m × 2 m walls, plaster/brick variants, balconies, chimneys, dormers, and 4x4–8x14 gable roofs. |
| **Village Dressing & Enclosures** | **Moderate (60%)** | Includes wooden & wrought-iron fences, carts/wagons, crates, chimneys, exterior stone steps, borders, and 6 vine clusters. Missing barrels, market stalls, wells, haystacks, anvils/forges (available in Quaternius *Fantasy Props MegaKit*). |
| **Fortifications & Military** | **Weak (15%)** | Only `Roof_Tower_RoundTiles` and brick walls exist. **Missing:** crenellated curtain walls, gatehouses, portcullises, keeps, watchtowers, palisades, moats, and siege engines. Pair with **Kenney Retro Medieval Kit** or **Kenney Castle Kit** (both CC0). |
| **Units, Villagers & Fauna** | **None (0%)** | Zero rigged or animated characters/animals. Pair with **0 A.D.** (CC-BY-SA) or rigged CC0 character packs. |
| **Terrain, Flora & Agriculture** | **None (0%)** | Zero ground tiles, cliffs, water, trees, wheat fields, or windmills. Pair with **Quaternius Stylized Nature MegaKit** (CC0). |
| **Historical Era Fit** | **High/Late Medieval** | Half-timbered plaster (`Wall_Plaster_*`), jettied overhangs, and clay round-tile roofs read distinctly High/Late Medieval European (12th–16th c.); less suited to Late Antiquity (4th–6th c.) without heavy material/roof restyling. |

## **Suitability as a Base for an AI Image / Restyling Model**

* **Strengths for Conditioning:** Exact 2 m × 3 m grid discipline and clean silhouette geometry make it ideal for assembling complete RTS building blueprints in Blender, then rendering **locked orthographic/isometric multi-pass outputs** (flat albedo/material-ID, depth, normal, AO, and hard alpha mask) for ControlNet or img2img restyling.  
* **Key Preprocessing Steps Before Feeding a Model:**  
  1. **Assemble whole buildings before rendering:** Don't restyle individual 2 m wall segments in isolation (diffusion models will break cross-tile lighting and brick seams). Compose full building footprints (`4x4`, `4x6`, `6x6`, etc.) in Blender first, render, restyle as one cohesive sprite, and slice only if needed for modular walls.  
  2. **Normalize normal maps & ORM channels** in Blender before baking normal/depth passes so bevel lighting stays consistent across `MI_Plaster`/`MI_RockTrim` (ORM) and `MI_WoodTrim`/`MI_Brick` (Roughness).  
  3. **Use material IDs (`MI_WoodTrim`, `MI_Plaster`, `MI_Brick`, `MI_RoundTiles`, `MI_MetalOrnaments`) as semantic masks** to keep roofs, timber beams, and masonry cleanly separated during restyling and to drive team-color/weathering passes.  
  4. **Watch the `Roof_RoundTiles_6x4` Z-pivot offset** (`Z ∈ [-0.138, +4.854]`) and the `Door_*` hinge pivot (`X = 0` at left edge) in any automated Blender assembly script.

