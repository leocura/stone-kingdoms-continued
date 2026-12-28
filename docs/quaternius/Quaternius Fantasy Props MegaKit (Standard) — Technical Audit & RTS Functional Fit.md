# **Quaternius Fantasy Props MegaKit (Standard) — Technical Audit & RTS Functional Fit**

# **1\. Executive Summary & Pack Provenance**

* **Source Pack:** [Quaternius Fantasy Props MegaKit](https://quaternius.itch.io/fantasy-props-megakit) ([Godot Asset Store Standard](https://store.godotengine.org/asset/quaternius/fantasy-props-megakit/)).  
* **License:** [CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/) (unrestricted commercial, derivative, and open-source redistribution; no generative AI used).  
* **Tier Audited:** **Standard (Free Edition)** — **94 of 200+** models in `.FBX`, `.OBJ`, and `.glTF` \+ 13 PBR `.png` textures (plus dedicated `Textures/Normals-UnrealEngine/` DirectX normal maps; \~144 MB archive).  
* **Paid Tier Comparison (from official pack documentation):**  
  * **Standard (Free, \~143–144 MB):** 94 models in `.FBX`, `.OBJ`, and `.glTF` with full trim-sheet PBR textures.  
  * **Pro (\$9.99+ USD, 249 MB):** Full 200+ model catalog without engine projects or `.blend` files.  
  * **Source (\$14.99+ USD, 545 MB):** All 200+ models plus `.BLEND` source files, custom simple collisions, worn texture variants, Wizard's Den preview scene, and Unity (URP 2022.3.4+), Unreal Engine (4.27.2+), and Godot (4.3+) projects with custom shaders.  
* **Verdict:** The cleanest material architecture of all three Quaternius MegaKits (94 props driven by just **4 shared 2K ORM trim sheets** with explicit OpenGL vs. Unreal/DirectX normal map separation). Directly closes the economic/market/blacksmith/stockpile/banner prop gaps left by Medieval Village MegaKit.

# **2\. Global Technical Specifications**

| Parameter | Specification |
| :---- | :---- |
| **Total Unique Models (Standard)** | 94 of 200+ (`.gltf` \+ external `.bin` buffers) |
| **Format & Exporter** | glTF 2.0 (`Khronos glTF Blender I/O v4.0.44` on 93 models; `v4.3.47` on `Chest_Wood.gltf`) |
| **Coordinate System** | Right-handed, Y-up, meters (`1 unit = 1 m`) |
| **Total Geometry (Entire Pack)** | 117,116 vertices / 121,603 triangles across 155 primitives |
| **Per-Model Vertex Distribution** | Min 58 \| Median 680 \| Mean 1,245.9 \| Max 5,815 |
| **Per-Model Triangle Distribution** | Min 52 \| Median 776 \| Mean 1,293.6 \| Max 5,738 |
| **Vertex Attributes** | `POSITION` (155/155), `NORMAL` (155/155), `TEXCOORD_0` (155/155), `COLOR_0` (110/155), `TEXCOORD_1` (16/155), `JOINTS_0` (4/155), `WEIGHTS_0` (4/155) |
| **Rigging & Animations** | **1 rigged & animated asset** (`Chest_Wood.gltf`: 1 skin with 3 joints; 4 clips: `Chest_Close`, `Chest_Closed`, `Chest_Open`, `Chest_Opened`); all other 93 models are static |
| **Materials & Alpha Modes** | 8 shared materials (all `OPAQUE`, all `doubleSided: true`) |
| **Textures** | 13 PNG files in `/Textures/` (four 2048×2048 PBR trim sets \+ one 4096×4096 `T_Page_Noise.png`) plus mirrored DirectX normals in `/Textures/Normals-UnrealEngine/` |

# **3\. Vertex & Geometry Data by Functional Group**

| Functional Group | Models | Representative Assets | Triangle Range | Typical Height (Y m) |
| :---- | :---- | :---- | :---- | :---- |
| **Market, Stockpile & Economy** | 12 | `Stall_Empty`, `Stall_Cart_Empty`, `Barrel` (3), `Crate` (2), `FarmCrate` (3), `Bag`, `Chest_Wood` | 824–5,262 | 0.24–2.63 |
| **Blacksmith, Military & Tools** | 9 | `Anvil`, `Anvil_Log`, `Whetstone`, `WeaponStand`, `Dummy`, `Sword_Bronze`, `Axe_Bronze`, `Pickaxe_Bronze`, `Shield_Wooden` | 750–3,808 | 0.35–1.86 |
| **Banners & Heraldry** | 4 | `Banner_1`, `Banner_1_Cloth`, `Banner_2`, `Banner_2_Cloth` | 119–448 | 1.93–2.39 |
| **Furniture, Shelving & Workbenches** | 15 | `Table_Large`, `Workbench`, `Workbench_Drawers`, `Bookcase_2`, `Cabinet`, `Bed_Twin1/2`, `Bench`, `Chair_1`, `Stool`, `Nightstand_Shelf`, `Shelf` (3), `BookStand` | 152–5,234 | 0.24–2.54 |
| **Lighting & Fire** | 8 | `CandleStick_Stand`, `Chandelier`, `Lantern_Wall`, `Torch_Metal`, `CandleStick` (2), `Candle_1/2` | 210–5,738 | 0.13–1.46 |
| **Books, Scrolls & Alchemy** | 18 | `BookGroup` (6), `Book` (5), `Scroll` (2), `Potion` (3), `Bottle_1`, `SmallBottle`, `SmallBottles_1` | 52–724 | 0.06–0.36 |
| **Tableware, Containers & Clutter** | 28 | `Table_Plate/Fork/Knife/Spoon`, `Mug`, `Chalice`, `Pot_1/Lid`, `Cauldron`, `Bucket` (2), `Vase` (3), `Coin` (3), `Key` (2), `Rope` (3), `Chain_Coil`, `Cage_Small`, `Carrot`, `Pouch_Large`, `Peg_Rack` | 54–4,588 | 0.01–0.82 |

## **Geometry & Vertex Density Notes**

* **Hard-edge vertex split ratios** (exported indexed vertices vs. unique 3D XYZ positions): `Anvil` 1.60x (610/382), `SmallBottle` 1.71x (123/72), `Pot_1` 1.73x (961/556), `Cabinet` 1.75x (2,511/1,437), `BookGroup_Medium_2` 1.80x (648/360), `Coin_Pile` 2.01x (1,044/520).  
* **Polycount Outliers (Top 10 Heavy Meshes):**  
  * `CandleStick_Stand` (4,795 verts / 5,738 tris) & `Chandelier` (5,815 verts / 5,680 tris)  
  * `FarmCrate_Carrot` (5,262 tris) & `FarmCrate_Apple` (4,028 tris) — every individual fruit/vegetable is modeled in 3D  
  * `Shelf_Small_Bottles` (5,234 tris) & `Cage_Small` (4,588 tris)  
  * `Stall_Cart_Empty` (3,936 tris), `Anvil_Log` (3,808 tris), `Chain_Coil` (3,744 tris), `Dummy` (2,858 tris)  
* **Vertex Color Channel (`COLOR_0`):** Present on **110 of 155 primitives**, powering the `MI_Trim_Props_Vertex` (34 models) and `MI_Trim_Metal_Vertex` (5 models) color/wear tinting slots.

# **4\. PBR Material & Texture Audit**

| Material | Models | BaseColor | ORM (metallicRoughness) | Normal | Metallic / Roughness |
| :---- | :---- | :---- | :---- | :---- | :---- |
| `MI_Trim_Metal` | 55 | `T_Trim_Metal_BaseColor.png (2K RGB)` | `T_Trim_Metal_ORM.png (2K RGB)` | `T_Trim_Metal_Normal.png (2K RGB)` | 1.0 / 1.0 |
| `MI_Trim_Furniture` | 41 | `T_Trim_Furniture_BaseColor.png (2K RGB)` | `T_Trim_Furniture_ORM.png (2K RGB)` | `T_Trim_Furniture_Normal.png (2K RGB)` | 1.0 / 1.0 |
| `MI_Trim_Props_Vertex` | 34 | `T_Trim_Props_BaseColor.png (2K RGB)` | `T_Trim_Props_ORM.png (2K RGB)` | `T_Trim_Props_Normal.png (2K RGB)` | 1.0 / 1.0 |
| `MI_Banner` | 6 | `T_Trim_Cloth_BaseColor.png (2K RGBA)` | `T_Trim_Cloth_ORM.png (2K RGB)` | `T_Trim_Cloth_Normal.png (2K RGB)` | 1.0 / 1.0 |
| `MI_Trim_Metal_Vertex` | 5 | `T_Trim_Metal_BaseColor.png (2K RGB)` | `T_Trim_Metal_ORM.png (2K RGB)` | `T_Trim_Metal_Normal.png (2K RGB)` | 1.0 / 1.0 |
| `MI_Trim_Props` | 5 | `T_Trim_Props_BaseColor.png (2K RGB)` | `T_Trim_Props_ORM.png (2K RGB)` | `T_Trim_Props_Normal.png (2K RGB)` | 1.0 / 1.0 |
| `MI_Trim_Cloth` | 4 | `T_Trim_Cloth_BaseColor.png (2K RGBA)` | `T_Trim_Cloth_ORM.png (2K RGB)` | `T_Trim_Cloth_Normal.png (2K RGB)` | 1.0 / 1.0 |
| `MI_Page_Empty` | 2 | `T_Page_Noise.png (4K RGBA, 7.3 MB)` | None | None | 0.0 / 0.5 |

## **Material Pipeline Notes & Gotchas**

* **100% Consistent ORM Trim Sheets:** Unlike Medieval Village's mixed ORM/Roughness packing, every trim-sheet material here uses identical `BaseColor` \+ `Normal` \+ `ORM` packing (`metallicFactor: 1.0`, `roughnessFactor: 1.0`). As in Medieval Village, `occlusionTexture` is not wired in the glTF JSON, so extract the R channel of `T_*_ORM.png` if you want baked AO in Blender/engines.  
* **Explicit OpenGL vs. DirectX Normal Maps:** Standard `/Textures/` contains OpenGL-convention normals (glTF/Blender/Godot ready), while `/Textures/Normals-UnrealEngine/` contains flipped-Y DirectX normals for Unreal Engine.  
* **Oversized Page Texture:** `T_Page_Noise.png` is **4096×4096 RGBA (7.31 MB)**—by far the largest texture in the pack—yet is only referenced by 2 models (`MI_Page_Empty`). Downscale to 512×512 or drop it for RTS sprite rendering.  
* **Faction Banner Shader Hook:** `MI_Banner` is split cleanly from `MI_Trim_Cloth`, making `Banner_1_Cloth` and `Banner_2_Cloth` drop-in targets for an RTS team-color mask shader.

# **5\. Ligature, Sub-Assembly & Pivot Mechanics**

* **Ground-Contact Standing Props (`Y_min ≈ 0`):** 77 of 94 props rest cleanly on `Y = 0` (`±0.02 m`), ready to snap onto Medieval Village's `Floor_*` (`Y_max = +0.01 m`) or terrain planes.  
* **Hanging / Ceiling / Wall-Mount Pivots (`Y_min < 0`):**  
  * `Banner_1_Cloth` (`Y ∈ [-2.246, 0.000]`) and `Banner_2_Cloth` (`Y ∈ [-1.931, 0.000]`) pivot at their **top crossbar hang line** so they drape downward from `Banner_1` / `Banner_2` frames (`Y ∈ [-1.549, +0.844]`).  
  * `Chandelier` (`Y ∈ [-1.422, +0.036]`) pivots at the **ceiling hook**.  
  * `Shelf_Arch` (`Y ∈ [-0.615, +0.975]`) and `Shelf_Simple` (`Y ∈ [-0.201, +0.108]`) pivot at their **wall-mount center**; `Lantern_Wall` (`Y ∈ [+0.082, +1.419]`) mounts above origin.  
* **Zero-Offset Sub-Assembly Pairs:**  
  * `Workbench_Drawers` (`Y ∈ [+0.884, +1.127]`) is pre-elevated to snap directly on top of `Workbench` (`Y_max = 0.895 m`) at the same world origin.  
  * `Pot_1_Lid` pairs directly with `Pot_1`; `Barrel_Apples` shares exact dimensions (`0.698 × 0.898 × 0.698 m`) with `Barrel` for instant filled/empty state swaps.  
  * `FarmCrate_Empty`, `FarmCrate_Apple`, and `FarmCrate_Carrot` share identical `0.714 m` crate footprints for resource stockpile fill states.  
* **Handheld / Weapon Grip Pivots:** `Pickaxe_Bronze` (`Y ∈ [-0.494, +0.704]`), `Shield_Wooden` (`Y ∈ [-0.310, +0.310]`), and `Torch_Metal` (`Y ∈ [-0.278, +0.371]`) pivot near the hand-grip center rather than the base.

# **6\. Complete Standard Pack Inventory (94 Models)**

* **Anvil (2):** `Anvil`, `Anvil_Log`.  
* **Axe / Pickaxe / Sword / Shield (4):** `Axe_Bronze`, `Pickaxe_Bronze`, `Sword_Bronze`, `Shield_Wooden`.  
* **Bag / Pouch (2):** `Bag`, `Pouch_Large`.  
* **Banner (4):** `Banner_1`, `Banner_1_Cloth`, `Banner_2`, `Banner_2_Cloth`.  
* **Barrel (3):** `Barrel`, `Barrel_Apples`, `Barrel_Holder`.  
* **Bed / Bench / Chair / Stool (5):** `Bed_Twin1`, `Bed_Twin2`, `Bench`, `Chair_1`, `Stool`.  
* **Book / BookGroup / BookStand / Bookcase / Scroll (15):** `Book_5`, `Book_7`, `Book_Simplified_Single`, `Book_Stack_1`, `Book_Stack_2`, `BookGroup_Medium_1`–`3`, `BookGroup_Small_1`–`3`, `BookStand`, `Bookcase_2`, `Scroll_1`, `Scroll_2`.  
* **Bottle / Potion (6):** `Bottle_1`, `SmallBottle`, `SmallBottles_1`, `Potion_1`, `Potion_2`, `Potion_4`.  
* **Bucket / Cauldron / Pot / Vase (8):** `Bucket_Metal`, `Bucket_Wooden_1`, `Cauldron`, `Pot_1`, `Pot_1_Lid`, `Vase_2`, `Vase_4`, `Vase_Rubble_Medium`.  
* **Cabinet / Chest / Nightstand / Shelf / Workbench (9):** `Cabinet`, `Chest_Wood` *(rigged/animated)*, `Nightstand_Shelf`, `Shelf_Arch`, `Shelf_Simple`, `Shelf_Small_Bottles`, `Workbench`, `Workbench_Drawers`, `Peg_Rack`.  
* **Cage / Chain / Rope (5):** `Cage_Small`, `Chain_Coil`, `Rope_1`, `Rope_2`, `Rope_3`.  
* **Candle / CandleStick / Chandelier / Lantern / Torch (8):** `Candle_1`, `Candle_2`, `CandleStick`, `CandleStick_Stand`, `CandleStick_Triple`, `Chandelier`, `Lantern_Wall`, `Torch_Metal`.  
* **Coin / Key (5):** `Coin`, `Coin_Pile`, `Coin_Pile_2`, `Key_Gold`, `Key_Metal`.  
* **Crate / FarmCrate (5):** `Crate_Metal`, `Crate_Wooden`, `FarmCrate_Apple`, `FarmCrate_Carrot`, `FarmCrate_Empty`.  
* **Market / Military Yard (4):** `Stall_Empty`, `Stall_Cart_Empty`, `Dummy`, `WeaponStand`, `Whetstone` *(5 total across Stall \+ Yard)*.  
* **Table & Tableware / Food (8):** `Table_Large`, `Table_Plate`, `Table_Fork`, `Table_Knife`, `Table_Spoon`, `Mug`, `Chalice`, `Carrot`.

# **7\. Functional Fit: Medieval / Late-Ancient RTS & AI-Restyling Pipeline**

* **What Fits Out of the Box:** Turns generic Medieval Village shells into instantly readable RTS building archetypes when composited in Blender before orthographic rendering:  
  * **Marketplace / Trading Post:** `Stall_Empty`, `Stall_Cart_Empty`, `FarmCrate_Apple/Carrot`, `Barrel_Apples`, `Bag`, `Coin_Pile`, `Chest_Wood`.  
  * **Blacksmith / Armory / Barracks Yard:** `Anvil_Log`, `Whetstone`, `WeaponStand`, `Dummy`, `Shield_Wooden`, `Sword_Bronze`, `Axe_Bronze`, `Crate_Metal`, `Chain_Coil`.  
  * **Stockpile / Granary / Treasury:** `Barrel`, `Barrel_Holder`, `Crate_Wooden`, `FarmCrate_*`, `Bag`, `Chest_Wood` (open/closed animation frames).  
  * **Faction Banners & Landmarks:** `Banner_1/2` \+ `Banner_1/2_Cloth` (`MI_Banner` material slot for team-color masks).  
* **What Is Missing (at RTS Scale):** Many of the 94 models are tiny interior tabletop clutter (forks, spoons, keys, single coins, small bottles, individual books) that disappear below 1–2 pixels at RTS camera zoom. Still missing outdoor rural/fortification props like wells, haystacks, logs/lumber piles, gallows/stocks, siege weapons, and tents.  
* **AI-Restyling Pipeline Fit:** Ideal for **composite diorama dressing** in Blender. Drop `Stall_*`, `Anvil_Log`, `Barrel_*`, `Crate_*`, `Dummy`, and `Banner_*` directly around assembled Medieval Village buildings before rendering orthographic albedo \+ depth \+ normal \+ material-ID passes—this gives the restyling model unmistakable functional silhouettes (e.g., an anvil \+ weapon rack outside a timber house immediately reads as an Armory/Blacksmith).

