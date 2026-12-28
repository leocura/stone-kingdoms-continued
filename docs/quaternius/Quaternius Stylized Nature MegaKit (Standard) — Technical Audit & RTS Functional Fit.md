# **Quaternius Stylized Nature MegaKit (Standard) — Technical Audit & RTS Functional Fit**

# **1\. Executive Summary & Pack Provenance**

* **Source Pack:** [Quaternius Stylized Nature MegaKit](https://quaternius.com/packs/stylizednaturemegakit.html) ([itch.io distribution](https://quaternius.itch.io/stylized-nature-megakit) \| [Godot Asset Store Standard](https://store.godotengine.org/asset/quaternius/stylized-nature-megakit/)), released July 2024\.  
* **License:** [CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/) (verified from bundled `License_Standard.txt`; unrestricted commercial, derivative, and open-source redistribution).  
* **Tier Audited:** **Standard (Free Edition)** — **68 of 116** total models in `.FBX`, `.FBX (Unity)`, `.OBJ`, and `.glTF` \+ 20 `.png` textures (\~100 MB archive).  
* **Paid Tier Comparison (from official pack documentation & `License_Standard.txt`):**  
  * **Standard (Free, \~99–104 MB):** 68 models in `.FBX`, `.OBJ`, and `.glTF` with full textures.  
  * **Pro (\$9.99+ USD, 172 MB):** Full 116-model catalog (40 trees, 35 plants/flowers, 27 rocks, grass, bushes) without engine projects or `.blend` files.  
  * **Source (\$14.99+ USD, 684 MB):** All 116 models plus `.BLEND` source files and pre-configured Unity (URP 2022.3.3+), Unreal Engine (4.27.2+), and Godot (4.2.2+/4.3+) projects with custom wind-sway grass and stylized leaf shaders.  
* **Verdict:** High-detail foliage, tree silhouettes, boulders, and **2.0 m modular stone paths** that align directly with Medieval Village's road grid. Poly counts on trees (`TwistedTree_*` up to 10,104 tris) are substantially higher than Medieval Village walls, and small flora (`Grass_*`, `Flower_*`) is oversized (\~1–2.5 m) and must be scaled down for RTS proportions.

# **2\. Global Technical Specifications**

| Specification Metric | Verified Value |
| :---- | :---- |
| Total Unique Models (Standard) | 68 of 116 (`.gltf` \+ external `.bin` buffers) |
| Format & Exporter | glTF 2.0, exported via `Khronos glTF Blender I/O v4.0.44` |
| Coordinate System | Right-handed, Y-up, meters (`1 unit = 1 m`) |
| Total Geometry (Entire Pack) | 216,582 vertices / 148,947 triangles across 88 primitives |
| Per-Model Vertex Distribution | Min 14 \| Median 1,165 \| Mean 3,185.0 \| Max 15,647 |
| Per-Model Triangle Distribution | Min 13 \| Median 755 \| Mean 2,190.4 \| Max 10,104 |
| Vertex Attributes | `POSITION` (88/88), `NORMAL` (88/88), `TEXCOORD_0` (88/88), `COLOR_0` (55/88); zero `TEXCOORD_1`, `TANGENT`, `JOINTS_0`, or `WEIGHTS_0` |
| Rigging & Animations | 0 skins / armatures, 0 animation clips (100% static geometry; wind motion relies on vertex-color shaders in Source tier) |
| Materials & Alpha Modes | 12 shared materials; all 12 flagged `doubleSided: true`; 48 `MASK` primitives (`alphaCutoff: 0.2`), 40 `OPAQUE` primitives |
| Textures | 20 PNG files (15 referenced directly by glTF \+ 5 bonus/alternate leaf & desert-rock maps in `/Textures/`) |

# **3\. Vertex & Geometry Data by Category**

| Category | Models | Vertices (Min–Max / Avg) | Triangles (Min–Max / Avg) | Height Range (Y m) |
| :---- | :---- | :---- | :---- | :---- |
| Pebble | 11 | 96–292 / 195.0 | 48–136 / 95.2 | 0.09–0.17 |
| RockPath | 10 | 1,165–7,084 / 3,037.9 | 559–3,500 / 1,483.9 | 0.10–0.18 |
| CommonTree | 5 | 4,873–9,458 / 6,817.4 | 3,182–6,265 / 4,533.2 | 7.01–9.44 |
| DeadTree | 5 | 7,499–8,635 / 7,951.8 | 5,648–6,557 / 5,975.6 | 9.50–16.44 |
| Petal | 5 | 14–25 / 17.4 | 13–30 / 17.6 | 0.19–0.29 |
| Pine | 5 | 2,315–6,573 / 4,789.6 | 1,646–4,964 / 3,515.0 | 7.32–10.24 |
| TwistedTree | 5 | 13,407–15,647 / 14,499.8 | 9,134–10,104 / 9,698.2 | 15.66–18.95 |
| Flower | 4 | 227–1,302 / 652.2 | 285–1,690 / 843.0 | 2.05–2.49 |
| Grass | 4 | 153–644 / 414.8 | 155–622 / 399.2 | 1.07–1.87 |
| Plant | 4 | 54–360 / 165.0 | 48–360 / 160.0 | 0.25–3.76 |
| Rock | 3 | 249–531 / 377.0 | 244–522 / 369.3 | 1.90–2.32 |
| Bush | 2 | 1,800–2,515 / 2,157.5 | 900–1,368 / 1,134.0 | 1.58–1.58 |
| Clover | 2 | 267–433 / 350.0 | 379–615 / 497.0 | 1.14–1.26 |
| Mushroom | 2 | 555–1,806 / 1,180.5 | 880–3,216 / 2,048.0 | 0.46–0.77 |
| Fern | 1 | 243 / 243.0 | 288 / 288.0 | 2.69 |

## **Geometry & Vertex Density Notes**

* **Hard-edge vertex split ratios** (exported indexed vertices vs. unique 3D XYZ positions): `Bush_Common` 1.00x (1,800/1,800 — smooth foliage cards), `Grass_Wispy_Tall` 1.18x (644/545), `Pine_4` 2.19x (4,888/2,228), `DeadTree_3` 2.57x (7,936/3,085), `Pebble_Square_4` 3.69x (96/26), `RockPath_Square_Small_1` 3.96x (1,633/412 — heavily faceted flat-shaded paving stones).  
* **Polycount Outliers (Top Heavy Meshes):**  
  * `TwistedTree_5` (15,647 verts / 10,104 tris), `TwistedTree_3` (10,089 tris), `TwistedTree_4` (9,600 tris), `TwistedTree_1` (9,564 tris), `TwistedTree_2` (9,134 tris)  
  * `DeadTree_2` (6,557 tris), `CommonTree_1` (6,265 tris), `DeadTree_1` (6,169 tris), `DeadTree_3` (5,802 tris), `DeadTree_4` (5,702 tris)  
  * `RockPath_Round_Wide` / `RockPath_Square_Wide` (up to 3,500 tris for a single 2 m stone path tile)  
* **Vertex Color Channel (`COLOR_0`):** Present on 55 of 88 primitives (trees, foliage, bushes, grass) to encode canopy gradient/AO and wind-sway weights.

# **4\. Material & Texture Audit**

| Material | Models | BaseColor | Normal | Metallic / Roughness | Alpha Mode |
| :---- | :---- | :---- | :---- | :---- | :---- |
| `PathRocks` | 21 | `PathRocks_Diffuse.png` (1K RGB) | None | 0.0 / 1.0 | OPAQUE |
| `Leaves` | 11 | `Leaves.png` (2K RGBA) | None | 0.0 / 1.0 | MASK (0.2) |
| `Bark_NormalTree` | 10 | `Bark_NormalTree.png` (2K RGBA) | `Bark_NormalTree_Normal.png (2K RGBA)` | 0.0 / 1.0 | MASK (0.2) |
| `Flowers` | 10 | `Flowers.png` (1008×981 RGBA) | None | 0.0 / 1.0 | MASK (0.2) |
| `Leaves_NormalTree` | 6 | `Leaves_NormalTree_C.png` (1K RGBA) | None | 0.0 / 1.0 | MASK (0.2) |
| `Leaves_TwistedTree` | 6 | `Leaves_TwistedTree_C.png` (1K RGBA) | None | 0.0 / 1.0 | MASK (0.2) |
| `Bark_DeadTree` | 5 | `Bark_DeadTree.png` (2K RGBA) | `Bark_DeadTree_Normal.png (2K RGBA)` | 0.0 / 1.0 | OPAQUE |
| `Bark_TwistedTree` | 5 | `Bark_TwistedTree.png` (2K RGBA) | `Bark_TwistedTree_Normal.png (2K RGBA)` | 0.0 / 1.0 | OPAQUE |
| `Leaves_Pine` | 5 | `Leaf_Pine_C.png` (2K RGBA) | None | 0.0 / 1.0 | MASK (0.2) |
| `Grass` | 4 | `Grass.png` (512×512 RGBA) | None | 0.0 / 1.0 | OPAQUE |
| `Rocks` | 3 | `Rocks_Diffuse.png` (2K RGB) | None | 0.0 / 1.0 | OPAQUE |
| `Mushrooms` | 2 | `Mushrooms.png` (1K RGB) | None | 0.0 / 1.0 | OPAQUE |

## **Material & Texture Pipeline Gotchas**

* **Zero Roughness/Metallic Maps:** Unlike Medieval Village and Fantasy Props, **none** of the 12 materials include ORM or roughness textures (`metallicFactor: 0`, `roughnessFactor: 1.0` matte shading everywhere). Only the 3 tree bark materials include normal maps.  
* **Filename Glob Trap (`Bark_NormalTree.png`):** "NormalTree" means "common tree"—`Bark_NormalTree.png` is the **diffuse/albedo** map, while `Bark_NormalTree_Normal.png` is the actual normal map. Automated importers matching `*Normal*` will misassign the bark diffuse texture as a normal map.  
* **Misflagged Bark Alpha Mode:** `Bark_NormalTree` is set to `alphaMode: MASK` (`alphaCutoff: 0.2`) even though it is solid bark. Force it to `OPAQUE` in Blender/engines to avoid unnecessary alpha-test overhead.  
* **Non-Power-of-Two Texture:** `Flowers.png` is **1008×981 RGBA**—pad or resize to 1024×1024 if targeting strict POT mipmap pipelines.  
* **5 Bonus Unreferenced Textures in `/Textures/`:** `Leaf_Pine.png` (2K), `Leaves_NormalTree.png` (1K), `Leaves_TwistedTree.png` (1K), `Leaves_GiantPine_C.png` (1K), and `Rocks_Desert_Diffuse.png` (2K). The non-`_C` leaf files are neutral/untinted masks designed for seasonal (autumn/winter/spring) color tinting; `Rocks_Desert_Diffuse.png` provides an instant arid-biome swap.

# **5\. Ligature, Ground-Contact & Modular Road Mechanics**

* **Sloped-Terrain Root Skirts (`Y_min < 0`):** 30 of 68 models intentionally extend **0.20 m to 0.34 m below `Y = 0`** (`DeadTree_1..5`: `-0.336 m`; `Rock_Medium_3`: `-0.316 m`; `Rock_Medium_1`: `-0.271 m`; `Fern_1`: `-0.248 m`; `CommonTree_1..5`: `-0.243 m`; `TwistedTree_1..5`: `-0.202 m`). When rendering isolated RTS tree/rock sprites on a flat ground plane, clip or mask below `Y = 0` so the buried root skirt doesn't poke into the sprite shadow/footprint.  
* **Floating Outlier:** `Plant_7` (`Y_min = +0.079 m`) and `Plant_7_Big` (`Y_min = +0.050 m`) sit slightly above `Y = 0` and need a downward Z/Y nudge on flat ground.  
* **Modular Cobblestone Paths (`RockPath_*`) — Direct Grid Match to Medieval Village:**  
  * `RockPath_Square_Wide` (`2.05 × 1.99 m`, `X: [-1.024, 1.028]`, `Z: [-1.000, 0.987]`) and `RockPath_Round_Wide` (`2.11 × 2.13 m`) match Medieval Village's **2.0 m × 2.0 m** modular street grid.  
  * `RockPath_Square_Thin` (`1.56 × 1.99 m`) and `RockPath_Round_Thin` (`1.46 × 2.09 m`) provide 1.5 m alleys/footpaths.  
  * `RockPath_*_Small_1..3` (`~1.0 × 1.0–1.48 m`) act as 1.0 m stepping-stone connectors and transitions.  
* **Scale Calibration Warning:** Trees (`7–19 m` tall) fit hero forest/canopy scale alongside Medieval Village's 3.0 m stories, but `Grass_*` (`1.07–1.87 m`), `Clover_*` (`1.14–1.26 m`), `Flower_*` (`2.05–2.49 m`), and `Fern_1` (`2.69 m`) are **2×–4× oversized** for historical medieval RTS scale and should be uniformly scaled down (`0.25x–0.45x`) before sprite rendering.

# **6\. Complete Standard Pack Inventory (68 Models)**

* **CommonTree (5):** `CommonTree_1`, `CommonTree_2`, `CommonTree_3`, `CommonTree_4`, `CommonTree_5`.  
* **Pine (5):** `Pine_1`, `Pine_2`, `Pine_3`, `Pine_4`, `Pine_5`.  
* **DeadTree (5):** `DeadTree_1`, `DeadTree_2`, `DeadTree_3`, `DeadTree_4`, `DeadTree_5`.  
* **TwistedTree (5):** `TwistedTree_1`, `TwistedTree_2`, `TwistedTree_3`, `TwistedTree_4`, `TwistedTree_5`.  
* **RockPath (10):** `RockPath_Round_Small_1`, `RockPath_Round_Small_2`, `RockPath_Round_Small_3`, `RockPath_Round_Thin`, `RockPath_Round_Wide`, `RockPath_Square_Small_1`, `RockPath_Square_Small_2`, `RockPath_Square_Small_3`, `RockPath_Square_Thin`, `RockPath_Square_Wide`.  
* **Pebble (11):** `Pebble_Round_1`–`5`, `Pebble_Square_1`–`6`.  
* **Rock (3):** `Rock_Medium_1`, `Rock_Medium_2`, `Rock_Medium_3`.  
* **Bush (2):** `Bush_Common`, `Bush_Common_Flowers`.  
* **Grass (4):** `Grass_Common_Short`, `Grass_Common_Tall`, `Grass_Wispy_Short`, `Grass_Wispy_Tall`.  
* **Flower (4):** `Flower_3_Group`, `Flower_3_Single`, `Flower_4_Group`, `Flower_4_Single`.  
* **Plant (4):** `Plant_1`, `Plant_1_Big`, `Plant_7`, `Plant_7_Big`.  
* **Clover (2):** `Clover_1`, `Clover_2`.  
* **Mushroom (2):** `Mushroom_Common`, `Mushroom_Laetiporus`.  
* **Fern (1):** `Fern_1`.  
* **Petal (5):** `Petal_1`–`5`.

# **7\. Functional Fit: Medieval / Late-Ancient RTS & AI-Restyling Pipeline**

* **What Fits Out of the Box:** Excellent **timber/forest resource nodes** (20 distinct trees across broadleaf, pine, deadwood, and ancient/twisted silhouettes), **stone/quarry boulders** (`Rock_Medium_1..3` \+ desert biome texture), **modular 2 m cobblestone roads** (`RockPath_*`), and undergrowth/bushes.  
* **What Is Missing:** No flat terrain/ground tiles, cliffs, water/riverbanks, tree stumps/felled logs (needed for woodcutter states), wheat/barley/orchard crops, or iron/gold ore veins (though `Rock_Medium_*` can be tinted/restyled into ore outcrops).  
* **AI-Restyling Pipeline Fit:** Very strong silhouette base for isometric tree/rock/road sprites. Because the raw canopies use Ghibli-style flat alpha cards with no normal maps, render **depth \+ alpha silhouette \+ soft top-down ambient occlusion** in Blender, clip below `Y = 0`, and let the restyling model repaint the painterly/pixel leaf clusters (swap the untinted `Leaves_*.png` masks to generate green/autumn/snowy seasonal variants cleanly).

