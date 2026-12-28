# Stone Kingdoms — Quaternius 3D-to-2D Asset Adaptation Plan

## Overview & Guiding Principles

Adapt three CC0 3D modular asset packs — **Quaternius Medieval Village MegaKit (Standard, 176 models)**, **Quaternius Fantasy Props MegaKit (Standard, 94 models)**, and **Quaternius Stylized Nature MegaKit (Standard, 68 models)** — into Stone Kingdoms' current 2D isometric LÖVE 11.4 engine while authoring reusable, grid-locked **3D prefab blueprints (`.json` + `.glb`)** that carry directly into the game's upcoming 3D transition.

### Hard Guardrails

1. **No Direct Image Generation of Full Sprites:** Unconditioned or text-to-image generation of sprites is strictly prohibited. Every game sprite must originate from deterministic headless Blender orthographic renders of assembled 3D glTF models.
2. **Conditioned AI Restyling Allowed Only Over Locked 3D Multi-Pass Renders:** Every prefab render emits locked geometric/semantic passes (`beauty`, `depth`, `normal`, `mat_id`, `alpha`, `team_mask`) on **whole assembled prefabs** (never isolated wall tiles) so optional conditioned restyling preserves 100% pixel-exact silhouettes, isometric seams, and lighting.
3. **100%-Compatible 3D Modular Extensions First; Exceptional Prop Generation Requires Human Sign-Off:** Maximize what can be built from the 338 native models plus 100% visually and functionally compatible 3D Blender kitbashes (reusing Quaternius's `2.0 m` grid, Y-up meter scale, glTF 2.0 conventions, and `T_WoodTrim` / `T_RockTrim` / `T_Plaster` / `T_Brick` / `T_Trim_*` PBR trim sheets). Generating non-existent props is an exceptional last resort requiring **express human approval per item**.
4. **Non-Destructive Engine Integration:** Do not overwrite or bloat the legacy 54.8 MB `assets/tiles/stronghold_assets_packed_v12-hd.png` (`8192×16384`). Pack rendered Quaternius sprites into a dedicated secondary atlas (`assets/tiles/quaternius_atlas.png` + `objects/quaternius_quads.lua`) rendered through a parallel per-chunk instanced mesh batch so legacy sprites (units, fortifications, siege) and new Quaternius sprites coexist seamlessly.

---

## Technical Specifications & Audited Ligature Rules

### 1. Projection & Footprint Calibration (2D Isometric <-> 3D Meters)
- **Stone Kingdoms Tile Diamond:** `_G.tileWidth = 32` px, `_G.tileHeight = 16` px (`2:1` dimetric ratio).
- **Exact Camera Angles:** Orthographic camera at **`30.0°` elevation above horizontal** (`60.0°` Blender X-tilt from Z-up, `sin(30°) = 0.5`) and **`45.0°` yaw**, yielding an exact `2:1` ground-tile diamond and `cos(30°) ≈ 0.866025` vertical foreshortening.
- **Building Slicing Contract (`_G.indexBuildingQuads`):** An `N × N` tile building footprint renders to width `32 * N - 2` px (`1×1 = 30`, `2×2 = 62`, `3×3 = 94`, `4×4 = 126`, `5×5 = 158`, `6×6 = 190`, `9×9 = 286`, `13×13 = 414`), sliced into `(N - 1)` left `16 px` strips, `1` center `32 px` strip, and `(N - 1)` right `16 px` strips (`14 px` on the final trimmed strip) for depth-sorted instanced chunk rendering.
- **Quaternius Grid Mapping:** `2.000 m × 2.000 m` horizontal modular cell (`3.000 m` story rise, `+0.123 m` upper beam cap). Prefab blueprints declare both their 3D modular assembly in meters and their target `WIDTH × LENGTH` game-tile footprint so ortho scale is computed deterministically.

### 2. Automated Importer & Ligature Fixes (From Technical Audits)
- **Medieval Village MegaKit:**
  - *Mixed ORM vs. Roughness:* Wire `R=AO, G=Roughness, B=Metallic` for `MI_Plaster` and `MI_RockTrim` (`T_*_ORM.png`), and standalone grayscale Roughness (`metallicFactor = 0`) for `MI_WoodTrim`, `MI_WoodTrim_Wear`, `MI_Brick`, `MI_RedBrick`, `MI_RoundTiles`, and `MI_UnevenBrick`. Verify OpenGL Y+ normal green channel orientation.
  - *Perimeter Wall Asymmetry:* Walls span `Z ∈ [-0.314, +0.092 m]` (exterior at `+0.092 m`); place on perimeter grid lines (`Z = 0`) over `Floor_*` (`Y ∈ [-0.01, +0.01]`).
  - *Door Hinge Offset:* `Door_*` pivots at the left hinge (`X = 0`); shift `-0.55 m` along local X relative to centered `DoorFrame_*`.
  - *Roof Pivot Anomalies:* Auto-compensate `Roof_RoundTiles_6x4` (`Z ∈ [-0.138, +4.854 m]` -> shift `-2.358 m` to center) and `Roof_RoundTile_2x1` / `Roof_RoundTile_2x1_Long` (`Z ∈ [-0.469, +1.483 m]`).
- **Fantasy Props MegaKit:**
  - *Uniform ORM Trim Sheets:* Bind `/Textures/T_Trim_*_ORM.png` (including `R`-channel AO); ignore `/Textures/Normals-UnrealEngine/` DirectX normals; downscale or omit 4K `T_Page_Noise.png`.
  - *Team-Color & State Hooks:* Isolate `MI_Banner` (`Banner_1/2_Cloth`, top-crossbar pivot `Y ≤ 0`) into `team_mask.png`; support `Chest_Wood` armature clips (`Chest_Closed` / `Chest_Opened`) and zero-offset sub-assemblies (`Workbench_Drawers` on `Workbench`, `FarmCrate_*` / `Barrel_*` fill swaps).
- **Stylized Nature MegaKit:**
  - *Filename Glob Trap & Alpha Fix:* Explicitly bind `Bark_NormalTree.png` to BaseColor and `Bark_NormalTree_Normal.png` to Normal; override `Bark_NormalTree` from `MASK` to `OPAQUE`. Pad `Flowers.png` (`1008×981`) to `1024×1024` if needed.
  - *Ground Plane Root Clipping & Floating Fix:* Clip geometry below `Y = 0` (`-0.20 m` to `-0.34 m` sloped-terrain root skirts on `CommonTree_*`, `DeadTree_*`, `TwistedTree_*`, `Rock_Medium_*`, `Fern_1`) for flat isometric sprite footprints; nudge `Plant_7` (`+0.079 m`) and `Plant_7_Big` (`+0.050 m`) down to `Y = 0`.
  - *RTS Flora Scale & Seasonal Masks:* Scale oversized small flora (`Grass_*`, `Clover_*`, `Flower_*`, `Fern_1`) by `0.25×–0.45×`; support swapping neutral untinted `Leaf_Pine.png`, `Leaves_NormalTree.png`, `Leaves_TwistedTree.png`, and `Rocks_Desert_Diffuse.png` for seasonal/biome variants.

---

## Implementation Phases

### Phase 1: Asset Acquisition, Headless Blender Setup & Source Verification
Fetch the three CC0 Standard packs and a portable headless Blender 4.2 LTS runtime into gitignored workspace storage, vendor the three technical audits into `docs/quaternius/`, and verify every model and texture deterministically.

- [x] Copy the three Quaternius technical audit Markdown files from `~/Downloads/` into `docs/quaternius/` for permanent in-repo reference.
- [x] Ensure `oc_assets/` (already in `.gitignore`) is structured cleanly as `oc_assets/quaternius/{medieval_village,fantasy_props,stylized_nature}/` and `oc_assets/tools/blender/`.
- [x] Fetch and extract the three CC0 **Standard Edition** archives (`Medieval Village MegaKit`, `Fantasy Props MegaKit`, `Stylized Nature MegaKit`) from official Quaternius / Godot Asset Store sources into `oc_assets/quaternius/`.
- [x] Fetch and extract portable Linux `x86_64` **Blender 4.2 LTS** into `oc_assets/tools/blender/` (or detect a valid local Blender 4.x binary) and verify headless CLI execution (`blender --background --version`).
- [x] Write `scripts/quaternius/verify_sources.py` to validate exact `.gltf` + `.bin` model counts (`176 + 94 + 68 = 338`), texture presence/resolutions, and a headless Blender glTF import smoke test across 1 sample asset per pack.

### Phase 2: Declarative 3D Prefab Assembler, Ligature Normalizer & Multi-Pass Renderer
Build the dual-purpose 3D prefab assembly and deterministic orthographic rendering pipeline in Python/Blender so every asset is defined once as a reusable 3D blueprint (`.json` -> `.glb` + 2D sprite passes).

- [x] Define the declarative prefab blueprint schema (`assets/prefabs/schema.json`) supporting `2.0 m` grid transforms, sub-assemblies, `exterior` vs. `interior` (roof-hidden cutaway) visibility layers, armature poses, seasonal material overrides, and Stone Kingdoms `WIDTH × LENGTH` tile footprints.
- [x] Implement `scripts/quaternius/material_normalizer.py` and `scripts/quaternius/ligature_rules.py` inside Blender Python to enforce all audited ORM/Roughness node graphs, `Bark_NormalTree` fixes, pivot anomaly compensations (`Roof_RoundTiles_6x4`, `Door_*` hinges, `Plant_7*`), and `Y < 0` root-skirt clipping.
- [x] Implement `scripts/quaternius/blender_render_prefab.py` with a locked `2:1` dimetric orthographic camera (`30.0°` elevation, `45.0°` yaw), calibrated Sun/Sky + AO + ground-contact shadow rig, `.glb` assembled prefab export, UI action-bar icon render (`*_ab.png`), and `4×` supersampled multi-pass outputs (`beauty.png`, `depth.png`, `normal.png`, `mat_id.png`, `alpha.png`, `team_mask.png`).
- [x] Implement `scripts/quaternius/postprocess_sprite.py` to downsample `beauty.png` + `alpha.png` cleanly to target isometric pixel dimensions (with crisp alpha cutout, palette/lighting harmony, exact `quad_offset` anchor computation, and an optional pluggable hook for geometry-locked conditioned restyling).
- [x] Author and render 3 calibration prefabs (`RockPath_Square_Wide` 1×1 tile, `House` 4×4 cottage exterior/interior, `Pine_1` tree with `Y=0` root clip) and verify exact `32×16` footprint diamond alignment.

### Phase 3: Non-Destructive Secondary Atlas & LÖVE Instanced Rendering Bridge
Wire a secondary Quaternius sprite atlas and per-chunk instanced mesh batch into LÖVE so new sprites drop in without touching `stronghold_assets_packed_v12-hd.png` or breaking existing quads.

- [x] Build `scripts/quaternius/pack_atlas.py` to pack post-processed Quaternius sprites into `assets/tiles/quaternius_atlas.png` and generate `objects/quaternius_quads.lua` (quad definitions, per-quad atlas tag/scale metadata, and `quadOffset` entries).
- [x] Update `_G.indexBuildingQuads` in `global.lua` to read texture dimensions dynamically from `quad:getTextureDimensions()` and preserve atlas source tags across sliced `16 px` / `32 px` building strips.
- [x] Add secondary per-chunk instanced batch/mesh support (`quaterniusBatch[cx][cy]` / `quaterniusMesh[cx][cy]`) in `objects/State.lua`, `objects/Object.lua`, `objects/Structure.lua`, `objects/Environment/Tree.lua`, and `objects/objects.lua`, plus quad-atlas lookup in `objects/Controllers/BuildController.lua` placement previews.
- [x] Add `spec/quaternius_atlas_bridge_spec.lua` testing strip slicing, chunk vertex allocation, save/load serialization parity, and fallback to legacy `_G.objectAtlas`; confirm all Busted tests and `luacheck` pass with 0 warnings/errors.

### Phase 4: Environment, Flora, Rocks/Ore & Roads (`Stylized Nature MegaKit`)
Adapt all natural environment assets from `Stylized Nature MegaKit` plus 100%-compatible Blender 3D cut/tilt states for gameplay harvesting loops.

- [x] Author 3D prefabs and seasonal/palette variants for `PineTree` (`Pine_1..5`), `OakTree` & `ChestnutTree` (`CommonTree_1..5`, `TwistedTree_1..5`), `BirchTree` (pale bark tint override on slender `CommonTree`/`DeadTree`), and dead trees (`DeadTree_1..5`) using neutral leaf masks (`Leaf_Pine.png`, `Leaves_NormalTree.png`, `Leaves_TwistedTree.png`).
- [x] Generate 100%-pack-compatible 3D stump/trunk meshes (sliced in Blender from the exact tree bases + `Bark_*` materials) and deterministic multi-frame chop/falling tilt renders so woodcutter harvesting animations work end-to-end.
- [x] Author 3D prefabs for `Rock_1x1`, `Rock_2x2`, `Rock_3x3`, `Rock_4x4`, quarry `Stone` outcrops, and `Iron` ore veins using `Rock_Medium_1..3` + `Pebble_*` clusters (with iron-oxide/metallic vein material overrides on `Rocks_Diffuse.png`).
- [x] Author prefabs for `Shrub` (`Bush_Common*`, calibrated `0.35×` `Fern_1`/`Grass_*`/`Flower_*`), `SmallGarden`/`MediumGarden`/`LargeGarden` (`RockPath_*` + hedges/flowers/benches), and modular `RockPath_*` cobblestone tiles.
- [x] Pack into `quaternius_atlas.png`, wire into `objects/Environment/*.lua` and garden structures, and verify with Busted specs + headless render checks.

### Phase 5: Housing, Civic, Religion, Tavern & Market Buildings (`Medieval Village` + `Fantasy Props`)
Assemble cohesive medieval village building dioramas (including furnished interior hover cutaways) and wire them into gameplay and UI icons.

- [x] Author 3D prefab blueprints for residential buildings: `House` (hovel/cottage variations), `Residence`, `BigResidence`, and `SaxonHall` using `Wall_Plaster_*`, `Wall_UnevenBrick_*`, `Overhang_*`, `Roof_RoundTiles_*`, `Roof_Wooden_*`, `Prop_Chimney*`, and `Prop_WoodenFence_*`.
- [x] Author 3D prefab blueprints (with roof-off `_inside` cutaways) for `Inn` (`Table_Large`, `Bench`, `Barrel`, `Mug`, `CandleStick_*`), `Apothecary` (`Shelf_Small_Bottles`, `Potion_*`, `Cauldron`, `Bookcase_2`), `Market` (`Stall_Empty`, `Stall_Cart_Empty`, `FarmCrate_Apple/Carrot`, `Bag`, `Coin_Pile`, `Chest_Wood`), and `Granary`.
- [x] Author 3D prefab blueprints for `Chapel`, `Church`, and `Cathedral` (multi-story masonry/plaster halls, `Wall_Arch`, `Roof_Tower_RoundTiles`, `Bench` pews, `Chandelier`, `CandleStick_Stand`, `BookStand`).
- [x] Author village amenities & heraldry prefabs: `Well` (100% pack-compatible 3D kitbash from `MI_RockTrim` + `MI_WoodTrim` + `Roof_Wooden_2x1` + `Bucket_Wooden_1` + `Rope_*`), `Campfire` (`Pot_1` + `Torch_Metal`/logs), `Maypole`, `Shrine`, and `Banner` (`Banner_1/2` + `MI_Banner` team-color mask).
- [x] Pack atlas & UI `*_ab.png` action-bar icons, wire `objects/Structures/*.lua` offsets/footprints, and run Busted + `luacheck` verification.

### Phase 6: Workshops, Extraction, Agriculture, Guilds & Stockpile Fill States
Complete all economic production buildings, workshop cutaways, resource extraction sites, military yards, and multi-step stockpile/goods fill visuals.

- [x] Author exterior + furnished `_inside` cutaway 3D prefabs for all artisan workshops: `Blacksmith` (`Anvil_Log`, `Whetstone`, `WeaponStand`, `Sword_Bronze`), `Armorer` (`Workbench`, `Shield_Wooden`, `Crate_Metal`), `Armoury`, `Fletcher`, `Poleturner`, `TannerWorkshop`, `Bakery`, and `Brewery` (`Barrel*`, `Cauldron`).
- [x] Author 3D prefabs for extraction & agricultural structures: `WoodcutterHut` (`Axe_Bronze`, `MI_WoodTrim` log/plank stacks), `HunterHut`, `Quarry` (`Pickaxe_Bronze`, `Prop_Brick*`, `MI_RockTrim` blocks + wooden crane frame), `Mine`, `OxTether`, `PitchRig` (`Cauldron`, `Barrel`), `Windmill` (3D modular tower + compatible `MI_WoodTrim`/`MI_Trim_Cloth` sail assembly frames), `WheatFarm`, `HopsFarm`, `DairyFarm`, and `Orchard`.
- [x] Author 3D prefabs for military training/guild structures (non-castle): `Barracks`, `StoneBarracks`, `Stable`, `EngineersGuild`, `TunnelersGuild`, `ArcheryTarget`, and `MeleeTarget` (`Dummy`).
- [x] Author deterministic multi-level fill prefabs (`1..N` visual count parity) for `Stockpile` and stored goods (`wood_stockpile`, `stone_stockpile`, `iron_stockpile`, `wheat_stockpile`, `flour_stockpile`, `hops_stockpile`, `kegs_stockpile`, `pitch_stockpile`, `apple_goods`, `bread_goods`, `cheese_goods`, `meat_goods`, weapon stacks) using `Barrel*`, `Crate_*`, `FarmCrate_*`, `Bag`, `Prop_Brick*`, and 100%-pack-compatible `MI_WoodTrim`/`MI_RockTrim` lumber/ingot meshes.
- [x] Pack atlas, wire structure/goods quads and `*_ab.png` icons, and verify economy/stockpile visual state transitions in Busted tests.

### Phase 7: Coverage Audit, 3D Prefab Validation & Remaining Gap Ledger
Verify end-to-end 2D gameplay and 3D `.glb` readiness across everything adapted from the three kits, then present a clear accounting of remaining gaps before any external kit additions or human-approved prop exceptions.

- [x] Extend `scripts/audit_assets.py` to report Quaternius prefab provenance, `.glb` export validity, `quaternius_atlas.png` utilization, and legacy-vs-Quaternius quad coverage in `docs/ASSET_LIBRARY.md` and `docs/asset_manifest.json`.
- [x] Validate every exported `.glb` prefab in `assets/prefabs/` (clean hierarchy, metric scale, embedded/relative PBR material bindings, backface-cull readiness for the future 3D engine).
- [x] Produce `docs/QUATERNIUS_GAP_LEDGER.md` accounting for all remaining unadapted domains — **Fortifications & Castles** (curtain walls, crenelations, gatehouses, towers, keeps, moats), **Animated Units & Wildlife** (villagers, soldiers, horses, herd animals), **Siege Engines**, **Field Crop Growth Stages**, and **Fear-Factor Props** (`Gallows`, `Gibbet`, `Dungeon`, `Rack`, `Stocks`, `DuckingStool`) — categorized into:
  1. Solvable via 100%-compatible 3D Blender kitbashing,
  2. Recommended CC0 3D companion packs (e.g., Kenney Castle Kit / Retro Medieval Kit / CC0 rigged characters), or
  3. Exceptional missing props submitted for **express human approval** prior to any generation.
- [x] Run full CI verification (`love . --test` headless Busted suite + repo-wide `luacheck` gates).

---

## Current State

- **Repository Health (Verified 2026-12-26):**
  - Branch `main` is at commit `1e468861` (`chore: remove root patch file and untrack libraries/linux/https.so`), clean working tree (`ahead 1, behind 2` vs `origin/main` after rolling back botched commits `dbd34482` and `4dee40e1`).
  - Headless Busted suite passes: **1,120 successes, 0 failures, 0 errors**.
  - Repo-wide `luacheck` gate passes: **0 warnings / 0 errors across 456 files**.
- **Pipeline Status:**
  - **Phase 1 complete (2026-12-26):**
    - Vendored all 3 Quaternius technical audit Markdown files into `docs/quaternius/`.
    - Downloaded and extracted all 3 CC0 1.0 Standard Edition archives from `store.godotengine.org` into gitignored `oc_assets/quaternius/` (temp `.zip` archives and download logs cleaned up after extraction):
      - `medieval_village` (`download/142`, 169 MB extracted): `Medieval Village MegaKit[Standard]/glTF/` — **176** `.gltf` + **176** `.bin` + **22** glTF PNGs (+ **32** PNGs in `Textures/`, including `T_WoodTrim_ORM.png` and `Normals Godot-Unity/`).
      - `fantasy_props` (`download/141`, 157 MB extracted): `Exports/glTF/` — **94** `.gltf` + **94** `.bin` + **13** glTF PNGs (+ **17** PNGs in `Textures/`, including `Normals-UnrealEngine/`).
      - `stylized_nature` (`download/31`, 118 MB extracted): `glTF/` — **68** `.gltf` + **68** `.bin` + **20** glTF PNGs (+ **20** PNGs in `Textures/`, including 5 bonus untinted leaf/desert-rock maps).
    - Downloaded and extracted portable Linux `x86_64` **Blender 4.2.23 LTS** (`blender-4.2.23-linux-x64.tar.xz`, 1.3 GB extracted) into `oc_assets/tools/blender/`.
    - Added and ran `scripts/quaternius/verify_sources.py` — **PASS** (`338/338` `.gltf` + `.bin`, zero missing buffer/image URIs, all PNGs readable, CC0 1.0 verified in every pack's `License_Standard.txt`, full JSON report written to `oc_assets/quaternius/source_verification_report.json`).
    - Headless Blender glTF import smoke test passed on all 3 packs (`Wall_Plaster_Straight.gltf`, `Chest_Wood.gltf` with armature + 4 actions, `Pine_1.gltf` showing `-0.2351 m` root skirt below Z=0 in Blender Z-up).
  - **Key Findings for Phase 2 (`material_normalizer.py` / `ligature_rules.py`):**
    - `medieval_village`: `Textures/Normals Godot-Unity/*_Normal.png` differs by SHA-256 on **6/6** maps from `glTF/*_Normal.png` (and `Textures/*_Normal.png`), confirming Phase 2 must prefer `Textures/Normals Godot-Unity/` for OpenGL Y+ normal orientation inside Blender.
    - `fantasy_props`: `Textures/Normals-UnrealEngine/*_Normal.png` differs by SHA-256 on **4/4** maps from `glTF/*_Normal.png` (use `glTF/` or `Textures/`, ignore `Normals-UnrealEngine/`). Also `Chest_Wood.gltf` Blender Z-up bbox printed `[-0.9511, -1.0, -1.0] -> [0.9511, 1.0, 1.06]` (inspect whether armature/helper geometry extends below Z=0 during Phase 2), and action names carry the `_Chest_Armature` suffix (`Chest_Close_Chest_Armature`, `Chest_Closed_Chest_Armature`, `Chest_Open_Chest_Armature`, `Chest_Opened_Chest_Armature`).
    - `stylized_nature`: Confirmed `Flowers.png` is non-POT (`1008×981`), `T_Page_Noise.png` in Fantasy Props is `4096×4096` (`7.14 MB`), and 5 unreferenced seasonal/biome PNGs are present in `glTF/` (`Leaf_Pine.png`, `Leaves_GiantPine_C.png`, `Leaves_NormalTree.png`, `Leaves_TwistedTree.png`, `Rocks_Desert_Diffuse.png`).
    - Python tooling: `.venv/bin/python` has Python 3.12 with `Pillow 11.1.0` and `numpy 2.1.3`; system `python3` is 3.14.8 with `Pillow 12.3.0`.
  - **Phase 2 complete (2026-12-26):**
    - Authored `assets/prefabs/schema.json` (JSON Schema Draft 2020-12) covering `2.0 m` horizontal / `3.0 m` story grid transforms, `sub_assembly` grouping, `exterior` / `interior` cutaway visibility layers, `armature_pose` clips, `material_overrides`, `team_color_materials`, `restyle_hook`, and `building` / `tile` / `prop` footprint modes.
    - Implemented `scripts/quaternius/ligature_rules.py` (safely importable both inside and outside Blender): zero-dependency blueprint validator, exact Y-up → Blender Z-up conversions, `30°`/`45°` dimetric camera basis (`px_per_meter = 8√2 ≈ 11.3137` at `tile_size_m = 2.0`), `Door_*` `-0.55 m` hinge offset + `door_open_deg` swing, `Roof_RoundTiles_6x4` (`-2.358 m` Z) & `Roof_RoundTile_2x1*` (`-0.507 m` Z) recentering, `Plant_7` (`-0.079 m` Y) / `Plant_7_Big` (`-0.050 m` Y) ground nudges, small-flora `0.35×` / `0.40×` defaults, and `bmesh.ops.bisect_plane` `Z = 0` root-skirt clipping (including `Pine_1..5`).
    - Implemented `scripts/quaternius/material_normalizer.py` with explicit zero-glob material specs across all 3 packs:
      - Pixel-verified OpenGL Y+ normal maps: Medieval Village `glTF/` normals are DirectX Y- (`|glTF_G - (255 - Godot_G)| = 0.00`), so the normalizer binds `Textures/Normals Godot-Unity/`; Fantasy Props `Exports/glTF/` normals are OpenGL Y+ (visually confirmed on `T_Trim_Furniture_Normal.png`), ignoring `Textures/Normals-UnrealEngine/`.
      - Mixed ORM vs Roughness (`MI_Plaster` & `MI_RockTrim` unpack `R/G/B` with `glTF Settings` Occlusion socket for `.glb` export and temporary Cycles-only `ORM.R` AO multiply for beauty renders; `MI_WoodTrim*`/`MI_Brick`/`MI_RedBrick`/`MI_RoundTiles`/`MI_UnevenBrick` use standalone `Roughness` with `metallic = 0.0`, ignoring `T_WoodTrim_ORM.png`).
      - `MI_Page_Empty` skips 4K `7.14 MB` `T_Page_Noise.png`; `Bark_NormalTree` forces `OPAQUE` + explicit diffuse/normal bindings; `Flowers.png` (`1008×981`) auto-resizes to cached `1024×1024` preserving normalized UVs; Blender 4.2 `ShaderNodeMix` RGBA sockets selected by type; unmodified canonical materials deduplicated per `(pack_id, base_name, team_flag)`.
    - Implemented `scripts/quaternius/blender_render_prefab.py` (headless Cycles CPU, transparent film, upper-right key sun + cool sky fill + shadow catcher, `.glb` export with custom `sk_*` extras, `*_ab.png` icon render, and `4×` supersampled `beauty.png`, `alpha.png`, 16-bit `depth.png`, OpenGL camera-space `normal.png` with `[128,128,255]` bg, semantic `mat_id.png`, and `team_mask.png` with `dither_intensity = 0.0` during utility passes and preserved `MASK` alpha cutouts).
    - Implemented `scripts/quaternius/postprocess_sprite.py` (premultiplied-alpha Lanczos downsampling, crisp geometry cutout + optional soft ground-contact shadow, color harmony controls, pluggable `restyle_hook` verified to strictly lock alpha silhouette, exact `quad_offset`/`structure_offset` calculation, and `4×` magenta footprint-diamond overlay debug previews).
    - Authored and verified 3 calibration blueprints (`assets/prefabs/calibration/*.json`, raw multi-pass renders, `.glb`s, and sprites in gitignored `oc_assets/quaternius/renders/`):
      - `rockpath_square_wide` (`tile`, 1×1): `30×18 px`, diamond `[32.0, 16.0]`, err `[0.0, 0.0]`, ratio `2.0`, `quad_offset=[1, -2]`, `team_vals=[0]`, `mat_unique=2` (`1 + bg`), `.glb` `0.98 MB`.
      - `pine_1` (`prop`, 1×1, `Z = 0` root clip): `62×88 px`, diamond `[32.0, 16.0]`, err `[0.0, 0.0]`, ratio `2.0`, `quad_offset=[-14.86, -67.68]`, `team_vals=[0]`, `mat_unique=3` (`2 + bg`), `.glb` `8.66 MB`.
      - `house_cottage_4x4` (`building`, 4×4, 40 parts across all 3 packs, `exterior` + front-wall/roof-hidden `interior` cutaway + `Chest_Closed` armature pose + `Banner_1` `MI_Banner` team mask): `126×123 px`, diamond `[128.0, 64.0]`, err `[0.0, 0.0]`, ratio `2.0`, `struct_offset=[0, -59]`, `team_px=100` (`team_vals=[0, 255]`), `mat_unique=13/9` (`13 + bg`), `.glb` `75.56 MB` round-trip verified (`42` meshes, `25` mats, `28` imgs, `4` actions).
    - **Note for Phase 3 & Phase 7:** No Lua files were modified in Phase 2 (prior Busted/luacheck status unchanged: 1,120 passing specs, 0 luacheck warnings). Embedded-PNG `.glb` bundles are kept in gitignored `oc_assets/quaternius/renders/` during calibration because Blender embeds raw 2K PNGs per `.glb` (`~75 MB` for a 3-pack house); Phase 7 should decide on shared external texture URIs or downscaled texture variants before tracking `.glb` files in git. Also note `global.lua` `_G.indexBuildingQuads` defaults `lastWidthOffset` to `8` when `trimLast=true` (pass `2` explicitly for `32*N - 2` widths in Phase 3!).
  - **Phase 3 complete (2026-12-26):**
    - Built `scripts/quaternius/pack_atlas.py` (deterministic height-desc shelf packer, power-of-two RGBA PNG, `4 px` transparent gap matching legacy packing, bounds/overlap validation) and packed the 3 calibration prefabs (4 sprites) into **`assets/tiles/quaternius_atlas.png`** (`512×256`, `44,466` bytes, `28.2%` fill) and **`objects/quaternius_quads.lua`** (`atlasTag = "quaternius"`, exact atlas dims, `_G.quadAtlas`, `_G.quadMeta`, non-zero `_G.quadOffset` entries). Legacy `assets/tiles/stronghold_assets_packed_v12-hd.png` is untouched.
    - Updated `global.lua`: added `_G.quadAtlas`, `_G.quadMeta`, `_G.getQuadAtlasTag`, `_G.getAtlasImageForQuad`, `_G.getChunkMesh`; parameterized `_G.getFreeVertexFromTile` / `_G.freeVertexFromTile` with optional `atlasTag` (isolating `"quaternius"` frees so `tileKeeper`/`cliffKeeper`/`objectMesh` are never touched); updated `_G.indexBuildingQuads(quadString, trimLast, lastWidthOffset, quadSource)` to resolve legacy or `quaternius_quads` quads, read dimensions from `quad:getTextureDimensions()`, clamp `1×1` trimmed buildings to viewport width, and propagate `_G.quadAtlas` + `_G.quadMeta` across sliced strips.
    - Parameterized `libraries/compact_array.lua` with optional `meshKey` (default `"objectMesh"`) and nil-safe mesh lookups.
    - Updated `main.lua` to load `_G.quaterniusAtlas` synchronously in `_G.testMode` and asynchronously in runtime with a `pendingAtlases` gate before `loader.quit()`.
    - Added parallel per-chunk `quaterniusBatch[cx][cy]`, `quaterniusMesh[cx][cy]` (capacity `chunkWidth * chunkHeight * 2 + 256`), `quaterniusVertexKeeper[cx][cy]`, and `State:bindQuaterniusAtlas(atlas)` in `objects/State.lua`.
    - Updated `objects/Object.lua`, `objects/Structure.lua`, and `objects/Environment/Tree.lua` to route vertex allocation, updates, alias writes, `onVertChange` compaction, and frees by atlas tag, migrating vertices cleanly whenever a quad swaps between `"legacy"` and `"quaternius"`. `Tree.lua` now reads `quadOffset[quad] or _G.quadOffset[quad]` so Quaternius offsets apply in `_G.testMode` too.
    - Added `uniform int u_alphaMode;` to `shaders/main.glsl` and wired `objects/objects.lua` to render Cycles' baked soft ground-contact shadows (`0 < a < 1`, `u_alphaMode = 1`, `depthWrite = false`, `u_billboardDepthBias = -SHADOW_DEPTH_BIAS`) and solid sprites (`a == 1`, `u_alphaMode = 0`, `depthWrite = true`) depth-sorted alongside `objectBatch` in the same chunk loop, skipping chunks with 0 active Quaternius vertices (zero draw calls when empty). Also caught and fixed a Lua multi-return truncation bug in `objects.lua` where `qCount` would have stayed `0`.
    - Updated `objects/Controllers/BuildController.lua` placement previews to select `_G.quaterniusAtlas` for Quaternius quads (falling back to legacy `objectAtlas`).
    - Updated `spec/love-mocks.lua` (`Quadmt:getTextureDimensions`, 4-value `getViewport`, mesh `setTexture`/`getTexture` state) and added `spec/quaternius_atlas_bridge_spec.lua` (registered in `spec/objects_spec.lua`).
    - **Verification (2026-12-26):**
      - Headless Busted suite (`love . --test`): **1,131 successes, 0 failures, 0 errors, 0 pending** (14.999 s; +11 new specs).
      - Repo-wide CI `luacheck` gate (`--exclude-files 'busted/*' 'libraries/*' --only 11 12 13 14 41 42 43`): **0 warnings / 0 errors in 458 files**.
      - Full `luacheck` on all newly created/edited strict-clean files (`main.lua`, `libraries/compact_array.lua`, `objects/State.lua`, `objects/Object.lua`, `objects/Environment/Tree.lua`, `objects/Controllers/BuildController.lua`, `objects/quaternius_quads.lua`, `spec/objects_spec.lua`, `spec/quaternius_atlas_bridge_spec.lua`): **0 warnings / 0 errors**.
    - **Notes for Phases 4–5:**
      - Always pass `lastWidthOffset = 2` explicitly to `_G.indexBuildingQuads` for Quaternius `32*N - 2` buildings (legacy default `8` preserved for Stronghold sprites).
      - In the visual inspection of `assets/tiles/quaternius_atlas.png`, the soft Cycles cast shadow on `house_cottage_4x4` and `pine_1` clips slightly at the left sprite edge (`x=0`); consider adding horizontal camera shadow padding when rendering the Phase 4/5 production prefabs.
  - **Phase 4 complete (2026-12-26):**
    - Upgraded pipeline cleanly while preserving Phase 2/3 calibration assets untouched:
      - `assets/prefabs/schema.json` + `scripts/quaternius/ligature_rules.py`: added `auto_shadow_padding`, `roughness_map`/`metallic_map` material overrides, and `stylized_nature/_derived/textures` search path (raw CC0 packs untouched).
      - `scripts/quaternius/material_normalizer.py`: wired per-override `Non-Color` `roughness_map` and `metallic_map` bindings for non-ORM materials (enabling matte slate + metallic iron-ore veins on `Iron`).
      - `scripts/quaternius/blender_render_prefab.py`: added exact projected cast-shadow framing (`auto_shadow_padding`) for `prop`-mode sprites, eliminating the Phase 3 left-edge shadow clipping across all Phase 4 trees, shrubs, rocks, and harvest frames.
    - Built `scripts/quaternius/generate_nature_assets.py` (8 deterministic derived PBR maps: `Bark_Birch.png`, `Rocks_Iron_{Diffuse,Roughness,Metallic}.png`, `Bark_CutCap{,_Pine,_Birch,_Chestnut}.png` + **77** validated JSON blueprints across trees, rocks/ore, flora, gardens, and roads), `scripts/quaternius/batch_render_prefabs.py` (single-session Blender batch renderer; 77 prefabs in 129.2 s), and `scripts/quaternius/generate_tree_harvest_assets.py` (Blender `bmesh` trunk slicing at `Z = 0.55 m` with planar-UV growth-ring cut caps, exporting 4 stump + 4 log `.glb`s and 44 harvest frames in 65 s).
    - Caught and fixed visual artifacts during inspection before finalizing: lifted leaf tints for `CommonTree`/`TwistedTree`, widened iron vein outcrops, anchored falling/chopped upper trees directly on the stump pivot with `Z >= 0.01..0.02 m` clipping (eliminating the `TwistedTree`/`Pine` floating-log bug), and dropped horizontal felled logs directly beside stumps at `Z = 0.24 m`.
    - Post-processed all **121** new Phase 4 sprites (`77/77` + `44/44`) with `--strict-alignment` (`err < 0.05 px`, exact `2:1` diamond ratio) and packed **125** total sprites (including untouched Phase 2/3 calibration assets) into **`assets/tiles/quaternius_atlas.png`** (**`1024×1024`**, `839,582` bytes, **`78.0%` fill**) and **`objects/quaternius_quads.lua`**.
    - Added `objects/Environment/env_quads.lua` (safe registry loader, atomic species/list fallback, exact `N×N` strip offset math) and wired `Tree.lua` (`pallete = 0` guard for RGBA Quaternius sprites + base-anchored `spriteScale` for Medium/Small/Very small trees + `variant`/`spriteScale` serialization), `PineTree.lua`, `OakTree.lua`, `ChestnutTree.lua`, `BirchTree.lua`, `Shrub.lua` (atlas-aware routing + `pallete = 0` + fixed latent nil `baseOffsetX` in `cut()`), `Stone.lua`, `Iron.lua`, `Rock_1x1.lua`, `Rock_2x2.lua`, `Rock_3x3.lua`, `Rock_4x4.lua` (preserving `IS_ALIAS`/`unserializable`), `SmallGarden.lua`, `MediumGarden.lua`, `LargeGarden.lua`, and garden placement previews in `objects/buildings.lua`. Legacy `assets/ui/*_garden_ab.png` left untouched (garden `*_ab.png` icons saved in `oc_assets/quaternius/renders/env/` for Phase 5).
    - Added `spec/quaternius_environment_spec.lua` (registered in `spec/objects_spec.lua`) covering atlas bounds, `road_rockpath_*` tiles, all 4 tree species' `pallete=0`/scale/fall/chop/stump lifecycles, `Shrub`, `Rock_1x1..4x4`, `Small/Medium/LargeGarden` strip `topY` alignment + `buildings.lua` previews, and `Stone`/`Iron` legacy-fallback + `bitser` serialization parity.
    - **Verification (2026-12-26):**
      - Headless Busted suite (`HOME=/tmp/love_data XDG_DATA_HOME=/tmp/love_data XDG_RUNTIME_DIR=/tmp/love_rt love . --test`): **1,136 successes, 0 failures, 0 errors, 0 pending** (15.078 s; +5 new Phase 4 specs).
      - Repo-wide CI `luacheck` gate: **0 warnings / 0 errors**.
      - Strict `luacheck` on all 19 Phase 4 Lua files: **0 warnings / 0 errors**.
    - **Note for Phase 5:** `assets/tiles/quaternius_atlas.png` is at `78.0%` fill in `1024×1024`; Phase 5 housing/civic/religion buildings will automatically bump it cleanly to `2048×1024` via `pack_atlas.py`. Always pass `lastWidthOffset = 2` to `_G.indexBuildingQuads` and use `env_quads.getBuildingOffsets` (or equivalent helper) for seamless `16 px` / `32 px` strip alignment.
  - **Phase 5 complete (2026-12-27):**
    - Extended `assets/prefabs/schema.json` and `scripts/quaternius/ligature_rules.py` to allow `.glb` kitbash sub-assemblies via `PACK_DIRS["medieval_village"]["derived_models"]` fallback (raw CC0 packs untouched).
    - Built `scripts/quaternius/generate_amenity_kitbashes.py` (headless Blender 4.2) exporting 7 pack-compatible `.glb` kitbashes using exact Quaternius PBR materials (`MI_RockTrim`, `MI_WoodTrim`, `MI_MetalOrnaments`, `MI_Banner`) into gitignored `oc_assets/quaternius/medieval_village/_derived/kitbashes/`: `Well_StoneCurbAndFrame.glb`, `Campfire_Unlit.glb`, `Campfire_Flames.glb`, `Maypole_Assembly.glb`, `Shrine_Tabernacle.glb`, `Shrine_CrossPedestal.glb`, `Banner_PoleStand.glb`.
    - Built `scripts/quaternius/generate_phase5_blueprints.py` generating and validating **21** declarative blueprints (**26** rendered sprites + `.glb` exports + `*_ab.png` icons) under `assets/prefabs/buildings/`:
      - `housing/` (6): `house_1` (`4×4`), `house_2` (`4×4`), `flat` (`4×4`), `residence` (`4×4`), `big_residence` (`4×4`), `saxon_hall` (`7×7`).
      - `civic/` (4, all with `exterior` + `interior` cutaway layers): `inn` (`5×5`), `apothecary` (`6×6`), `market` (`5×5`, closed ext / open int `Chest_Wood` + `Scroll_1` ledger), `granary` (`4×4`, open plank interior preserving `3×3` foodpile grid).
      - `religion/` (3): `chapel` (`6×6`, `exterior` + `interior` pews/chalice/candelabra cutaway), `church` (`9×9`), `cathedral` (`13×13`).
      - `amenities/` (8): `well` (`2×2`), `campfire` & `campfire_lit` (`2×2`), `maypole` (`3×3`, `MI_Banner` festoon ribbons), `shrine_1` & `shrine_2` (`2×2`), `banner_1` & `banner_2` (`1×1`).
    - Batch-rendered all 21 prefabs (148.3 s) in `oc_assets/quaternius/renders/phase5/`, post-processed with `--strict-alignment` (`alignment_ok=True`, `err <= 0.0001 px`, exact `2:1` diamond ratio across all 26 sprites; team masks verified on `banner_1`, `banner_2`, `big_residence`, `cathedral`, `church`, `inn`, `market`, `maypole`, `saxon_hall`).
    - Visually inspected contact sheets (`review_buildings.png`, `review_amenities.png`, `review_polished_9.png`) and re-rendered 9 polished prefabs (74.2 s): rotated `shrine_1` alcove `180°` to face the camera, pulled `shrine_2` flowers onto pad, scaled `campfire` pot, elevated `big_residence` spirelet, enclosed `chapel` 4-sided stone belfry (moved fences to `EXT` only), leveled `church` transept roofs, trimmed `cathedral` nave roof to `8×12` behind twin west towers and raised the crossing lantern spire majestically above them, and widened `maypole` ribbons (`0.075 → 0.115`, team mask `215 → 305 px`).
    - Packed **151 sprites** from **145 manifests** into **`assets/tiles/quaternius_atlas.png`** (**`2048×1024`**, `1.38 MB`, **`68.6%` fill**) and **`objects/quaternius_quads.lua`** (`50 KB`). Legacy `assets/tiles/stronghold_assets_packed_v12-hd.png` remains untouched.
    - Deployed **17** premultiplied-Lanczos aspect-fit `*_ab.png` action-bar icons at exact legacy pixel dimensions (including Phase 4's deferred `small_garden_ab.png`, `medium_garden_ab.png`, `large_garden_ab.png`, plus `hovel_ab.png`, `flat_ab.png`, `residence_ab.png`, `bigresidence_ab.png`, `inn_ab.png`, `apothecary_ab.png`, `market_ab.png`, `granary_ab.png`, `chapel_ab.png`, `church_ab.png`, `cathedral_ab.png`, `maypole_ab.png`, `decor/shrine_ab.png`, `decor/well_ab.png`). Preserved top-level category emblem `assets/ui/house_ab.png`.
    - Extended `objects/Environment/env_quads.lua` with `getStructureOffsetY` and `getPropOffsets`, wired all 16 Phase 5 structure modules (`House` [2 deterministic variants + `variant` serialization], `Flat`, `Residence`, `BigResidence`, `SaxonHall` [baked doors, skipping `SaxonHallDoor`], `Inn` [suppresses legacy 2D `InnAnimation` while keeping `AleController` state], `Apothecary` [advances `ApothecaryCooking` timer without legacy 2D sprites], `Market` [added `enterHover`/`exitHover`], `Granary` [fixed right-strip `offsetX` `14 → 16`], `Chapel` [added `enterHover`/`exitHover`], `Church`, `Cathedral`, `Well`, `Campfire` [swaps `campfire` ↔ `campfire_lit` on peasant occupancy], `Maypole`, `Shrine`) and `objects/buildings.lua` ghost previews (all with seamless legacy fallbacks).
    - Caught & fixed two real bugs via tests: (1) interior quad keys in `quaternius_quads.lua` use `*_interior` (not `*_inside`), and (2) `global.lua` `resolveBuildingQuad` checks legacy `tileQuads` before `quaternius_quads` — **always pass `envQuads.getRegistry()` as the 4th `quadSource` argument to `_G.indexBuildingQuads`** (especially critical for colliding names like `inn`, `apothecary`, `market`, and Phase 6 workshops!).
    - Updated `spec/quaternius_atlas_bridge_spec.lua` to use still-legacy `WoodcutterHut` (instead of now-Quaternius `House`) and added `spec/quaternius_village_spec.lua` (5 specs, registered in `spec/objects_spec.lua`).
    - **Verification (2026-12-27):**
      - Headless Busted suite (`HOME=/tmp/love_data XDG_DATA_HOME=/tmp/love_data XDG_RUNTIME_DIR=/tmp/love_rt love . --test`): **1,141 successes, 0 failures, 0 errors, 0 pending** (17.101 s; +5 new Phase 5 specs).
      - Repo-wide CI `luacheck` gate (`--exclude-files 'busted/*' 'libraries/*' --only 11 12 13 14 41 42 43`): **0 warnings / 0 errors in 461 files**.
    - **Notes for Phase 6:**
      - Always pass `4` arguments to `_G.indexBuildingQuads(key, true, 2, envQuads.getRegistry())` to avoid legacy `tileQuads` name collisions, and use `*_interior` for cutaway layers emitted by `pack_atlas.py`.
      - `assets/tiles/quaternius_atlas.png` is at `68.6%` fill in `2048×1024`; Phase 6 workshops, farms, and stockpiles will automatically expand it to `2048×2048` via `pack_atlas.py`.
      - When wiring Phase 6 `WoodcutterHut`, update `spec/quaternius_atlas_bridge_spec.lua` to use a remaining legacy structure (e.g., `StoneWall` or `WoodenTower` / a dedicated test class).
  - **Phase 6 complete (2026-12-27):**
    - Built `scripts/quaternius/generate_phase6_kitbashes.py` exporting **18** pack-compatible `.glb` sub-assemblies reusing Quaternius PBR trim sheets (`MI_RockTrim`, `MI_WoodTrim`, `MI_Plaster`, `MI_UnevenBrick`, `MI_RoundTiles`, `MI_MetalOrnaments`) into gitignored `oc_assets/quaternius/medieval_village/_derived/kitbashes/`: `Forge_Hearth`, `Bakery_BrickOven`, `Tanner_Rack`, `Lumber_YardStack`, `Lumber_Sawbuck`, `Quarry_CraneAndBlocks`, `Mine_ShaftHeadframe`, `OxTether_PostAndTrough`, `PitchRig_TarPit`, `Windmill_TowerBase`, `Windmill_SailCross`, `Crop_WheatPatch`, `Crop_HopsTrellis`, `Dairy_YardProps`, `Archery_TargetStand`, `Stockpile_Platform`, `Guild_EngineersGear`, `Guild_TunnelPortal`.
    - Built `scripts/quaternius/generate_phase6_blueprints.py` generating and validating **34** declarative building blueprints (**42** sprites + `.glb` exports + `*_ab.png` icons) under `assets/prefabs/buildings/{workshops,extraction,agriculture,military,stockpile}/`:
      - `workshops/` (8, all `4×4` with `exterior` + `interior` cutaway layers): `blacksmith`, `armorer`, `armoury` (open floor preserving 4 weaponpile quadrants), `fletcher`, `poleturner`, `tanner`, `bakery`, `brewery`.
      - `extraction/` (6): `woodcutter_hut` (`3×3`), `hunter_hut` (`3×3`), `quarry` (`6×6`), `mine` (`4×4`, iron-vein ore material overrides), `ox_tether` (`2×2`), `pitch_rig` (`4×4`).
      - `agriculture/` (12): `windmill_1..windmill_8` (`3×3`, `94×119`, `11.25°` sail rotation steps, zero edge clipping verified on all 8 frames), `wheat_farm` (`3×3`), `hops_farm` (`3×3`), `dairy_farm` (`3×3`), `orchard` (`3×3` cottage preserving surrounding `OrchardTree` yard).
      - `military/` (7): `barracks` (`5×5`), `stone_barracks` (`5×5`), `stable` (`6×6`), `engineers_guild` (`5×5`), `tunnelers_guild` (`5×5`), `archery_target` (`1×1` prop), `melee_target` (`1×1` prop).
      - `stockpile/` (1): `stockpile` (`5×5` stone-and-timber 4-quadrant yard).
    - Batch-rendered all 34 Phase 6 buildings (150.3 s) in `oc_assets/quaternius/renders/phase6/`, post-processed with `--strict-alignment` (34/34 passing), visually inspected contact sheets (`review_workshops.png`, `review_phase6_other.png`, `review_polished.png`), and re-rendered 5 polished buildings (`blacksmith` raised chimney, `fletcher` test target framed beside door, `hops_farm` earthy olive trellises, `woodcutter_hut` & `hunter_hut` yard props pulled cleanly inside `94 px` strip edges) plus 2 pile types (`flour_stockpile` warm burlap, `hops_stockpile` olive bales).
    - Built `scripts/quaternius/generate_phase6_stockpiles.py` (one persistent Cycles scene per resource type, camera locked to full `N`-piece bbox so existing items never shift across `1..N`, 27.3 s total!) and `scripts/quaternius/postprocess_phase6_stockpiles.py` generating **20** declarative specs (`assets/prefabs/stockpile/*.json`), 20 canonical full-count `.glb`s, and **456** multi-level fill sprites (`1..N` parity: `wood/stone/iron_stockpile` ×48, `wheat/flour_stockpile` ×32, `hops/kegs/pitch_stockpile` ×16, `apple_goods` ×8, `bread_goods` ×32, `cheese/meat_goods` ×16, `bow/crossbow/spear/pike/mace/sword/leather/shield_goods` ×16).
    - Packed **649 sprites** from **199 manifests** into **`assets/tiles/quaternius_atlas.png`** (**`1024×4096`**, `2.63 MB`, **`82.2%` fill** — `1/32`nd pixel count of legacy `8192×16384`) and **`objects/quaternius_quads.lua`** (`203 KB`). Legacy `stronghold_assets_packed_v12-hd.png` remains untouched.
    - Deployed **25/25** exact-dimension premultiplied-Lanczos aspect-fit `assets/ui/*_ab.png` icons (`blacksmith`, `armorer`, `armoury`, `fletcher`, `poleturner`, `tanner`, `bakery`, `brewery`, `woodcutter_hut`, `hunter`, `quarry`, `iron_mine`, `ox`, `pitch_rig`, `windmill`, `wheat_farm`, `hops`, `cheese_farm`, `apple_farm`, `barracks`, `stoneBarracks`, `stable`, `engineersGuild`, `tunnelersGuild`, `stockpile`).
    - Extended `objects/Environment/env_quads.lua` with `envQuads.advanceProductionTimer(obj, dt, isProduction)` (preserves `PopularityController` productivity scaling while suppressing mismatched legacy 2D animation overlays).
    - Wired all 27 Phase 6 structure modules (`Blacksmith`, `Armorer`, `Armoury`, `Fletcher`, `Poleturner`, `TannerWorkshop`, `Bakery`, `Brewery`, `WoodcutterHut`, `HunterHut`, `Quarry`, `Mine`, `OxTether`, `PitchRig`, `Windmill` [8-frame `setSailFrame`], `WheatFarm`, `HopsFarm`, `DairyFarm` [numeric `tileKey` guard], `Orchard`, `Barracks`, `StoneBarracks`, `Stable`, `EngineersGuild`, `TunnelersGuild`, `ArcheryTarget`, `MeleeTarget`, `Stockpile` [guarded legacy `vw - 2` patch + 8 `*_stockpile_1..N` maps at `offsetY=-10`]) + `Granary` (4 `*_goods_1..N` food maps at `baseOffsetY=0`) + `Armoury` (8 weapon `*_goods_1..16` maps at `offsetY=-8`). Fixed legacy right-strip `offsetX` `14 -> 16` on `WheatFarm`, `HopsFarm`, `Orchard`, `Quarry`, and `OxTether`.
    - Refactored `objects/buildings.lua` preview locals into a single `local preview = { ... }` table (avoiding LuaJIT's 200-local-variable limit and reclaiming ~115 locals) while wiring all 26 Phase 6 placement ghost previews.
    - Updated `spec/quaternius_atlas_bridge_spec.lua` (legacy fixture `WoodcutterHut` → `WoodenTower`), updated `spec/quaternius_village_spec.lua` atlas bound check (`<= 2048` → `<= 4096`), and added `spec/quaternius_economy_spec.lua` (5 specs, registered in `spec/objects_spec.lua`).
    - **Verification (2026-12-27):**
      - Headless Busted suite (`HOME=/tmp/love_data XDG_DATA_HOME=/tmp/love_data XDG_RUNTIME_DIR=/tmp/love_rt love . --test`): **1,146 successes, 0 failures, 0 errors, 0 pending** (17.887 s; +5 new Phase 6 specs).
      - Repo-wide CI `luacheck` gate (`--exclude-files 'busted/*' 'libraries/*' --only 11 12 13 14 41 42 43`): **0 warnings / 0 errors in 462 files** (+ targeted re-check on edited specs and `OxTether.lua`: **0 warnings / 0 errors**).
    - **Notes for Phase 7:**
      - `oc_assets/quaternius/renders/` holds all gitignored `.glb` assemblies (`env/`, `env_harvest/`, `phase5/`, `phase6/`, `phase6_piles/`); note that Blender embeds raw 2K PNGs into multi-pack building `.glb`s (`~75 MB` each), so Phase 7 validation should report sizes and decide on external/downscaled texture sharing before tracking any `.glb`s in git.
      - Pre-existing note: `Armoury:enterHover`/`exitHover` iterate `_G.BuildingManager:getPlayerBuildings(Armoury)` and `exitHover(true)` returns early if *any* armoury has `v.hover == true`.
  - **Phase 7 complete (2026-12-27):**
    - Built and ran `scripts/quaternius/validate_glbs.py` (with `numpy` deep vertex/normal/winding validation) across all exported `.glb`s in gitignored `oc_assets/quaternius/`, writing `oc_assets/quaternius/glb_validation_report.json`:
      - **`155/155` prefab `.glb`s structurally valid** (`155` blueprints in `assets/prefabs/`, `0` missing, `0` `.glb`s currently tracked in `assets/prefabs/`), **`33/33` derived kitbash/stump/log `.glb`s valid**.
      - Exact disk & dedup audit: `3,747.6 MB` prefabs + `377.1 MB` derived = **`4,124.7 MB`** total. Embedded PNGs total `3,664.7 MB` vs **`116.2 MB` unique** (**`54` PNGs**, **`31.5×` duplication**) + **`66.0 MB` raw geometry** (externalizing shared texture URIs would reduce the 155-prefab library from `3.75 GB` to **`~182 MB`** before any downscaling/KTX2).
      - Hard 3D-readiness checks: `neg_scale=0`, `bark_normaltree_mask=0`, `missing_normals=0`, `4K_textures=0`, `elevated_min_y=0`, `footprint_overhang=0`, **`winding_gt5pct=32` (`solid_non_foliage=0`)** — confirmed all 32 entries are Stylized Nature `alphaMode=MASK` foliage cards / grass blades with outward spherical artist shading normals.
      - Export optimization findings documented for future 3D git-tracking pass: `151` prefab `.glb`s (`925` solid opaque materials) carry Blender's default `doubleSided: true`; `66` `.glb`s contain Blender `.001`-suffixed material names; `68` `.glb`s include uniform procedural PBR materials (`SK_Pile*`, `MI_WindowGlass`, `SK_ForgeCoal`).
    - Extended `scripts/audit_assets.py` (schema v2) and regenerated `docs/ASSET_LIBRARY.md` & `docs/asset_manifest.json`:
      - Added `parse_quaternius_atlas()`, `scan_quaternius_prefabs()`, `scan_quaternius_module_coverage()`, skipped `objects/quaternius_quads.lua` from Lua caller scans, recognized `quaternius_quads` keys in `indexBuildingQuads(...)` (preventing false broken-ref flags), recognized `"quaternius"` in `Tree.lua`, and added Section 1 summary rows + Section 9 (`9.1–9.4`).
      - Fixed `scan_audio()` to parse the current lazy-loaded `fxPaths`/`fxSpeechFiles`/`speechFiles`/`table.insert(music[...], "...")` format so regenerating the audit preserves exact audio stats (`FX 375/761`, `Speech 71/84`, `Music 31`, `0` broken audio refs).
      - Coverage snapshot: `quaternius_atlas.png` (`1024×4096`, `2.51 MB`, **`82.2%` fill**, `649` sprites, `629` wired, `19` packed prefabs unused in Lua; `32.0×` fewer px and `20.8×` smaller PNG than legacy `8192×16384` `52.32 MB` atlas), `objects/Structures/*.lua` **`46/97` (47.4%)**, `objects/Environment/*.lua` **`12/13` (92.3%, `OrchardTree` remaining)**, native `.gltf` direct blueprint refs `188/338` (`medieval_village`: `73/176`, `fantasy_props`: `54/94`, `stylized_nature`: `61/68`), UI `assets/ui/` `463/481` wired, `0` broken animation tables, `0` broken quad/image/audio refs, `0` placeholder fallbacks.
    - Authored `docs/QUATERNIUS_GAP_LEDGER.md` cataloging every remaining unadapted domain (`51` legacy Structures, `OrchardTree`, `63` Unit classes / `20` Animation tables, Siege Engines, Wheat/Hops crop growth stages, all `13` fear-factor/execution/statue/graveyard props, terrain/roads/banners/unused variants, `57` remaining legacy `*_ab.png` icons, and 3D `.glb` optimization notes) cleanly separated into **Bucket 1 (Blender kitbashing)**, **Bucket 2 (recommended CC0 companion packs)**, and **Bucket 3 (express human approval prior to any generation)**.
    - **Verification (2026-12-27):**
      - Headless Busted suite (`HOME=/tmp/love_data XDG_DATA_HOME=/tmp/love_data XDG_RUNTIME_DIR=/tmp/love_rt love . --test`): **`1,146` successes, `0` failures, `0` errors, `0` pending** (`15.904 s`).
      - Repo-wide CI `luacheck` gate (`--exclude-files 'busted/*' 'libraries/*' --only 11 12 13 14 41 42 43`): **`0` warnings / `0` errors in `462` files**.
  - **Next incomplete phase:** None — **all 7 phases complete.** Future follow-ons live in `docs/QUATERNIUS_GAP_LEDGER.md` §5.
  - Legacy world sprites still render from `assets/tiles/stronghold_assets_packed_v12-hd.png` (`8192×16384`) via `objectBatch`/`objectMesh`; Quaternius sprites render in parallel from `assets/tiles/quaternius_atlas.png` via `quaterniusBatch`/`quaterniusMesh`.

---

## Important File Paths

- **Technical Audits (Vendored into `docs/quaternius/` in Phase 1):**
  - `docs/quaternius/Quaternius Medieval Village MegaKit (Standard) — Technical Audit & RTS Functional Fit.md`
  - `docs/quaternius/Quaternius Fantasy Props MegaKit (Standard) — Technical Audit & RTS Functional Fit.md`
  - `docs/quaternius/Quaternius Stylized Nature MegaKit (Standard) — Technical Audit & RTS Functional Fit.md`
- **Phase 1 Artifacts & Tooling (Created):**
  - `scripts/quaternius/verify_sources.py` — Deterministic pack count, glTF URI, PNG texture, normal-map variant, CC0 license, and headless Blender import smoke-test verifier.
  - `oc_assets/quaternius/{medieval_village,fantasy_props,stylized_nature}/` — Gitignored extracted CC0 1.0 Standard Edition packs (`338` `.gltf` + `.bin` total).
  - `oc_assets/quaternius/source_verification_report.json` — Gitignored JSON verification report emitted by `verify_sources.py`.
  - `oc_assets/tools/blender/blender` — Gitignored portable Linux `x86_64` Blender 4.2.23 LTS runtime.
- **Phase 2 Pipeline & Calibration Blueprints (Created):**
  - `assets/prefabs/schema.json` — Declarative JSON Schema (Draft 2020-12) for 3D modular prefab blueprints.
  - `assets/prefabs/calibration/rockpath_square_wide.json` — 1×1 cobblestone tile calibration blueprint.
  - `assets/prefabs/calibration/pine_1.json` — 1×1 pine tree calibration blueprint (`Z = 0` root clip).
  - `assets/prefabs/calibration/house_cottage_4x4.json` — 4×4 medieval cottage calibration blueprint (`exterior` + `interior` cutaway, 40 parts across all 3 packs).
  - `scripts/quaternius/ligature_rules.py` — Grid/pivot/root-clip rules, Y-up ↔ Blender Z-up conversions, dimetric camera basis, and zero-dependency blueprint validator.
  - `scripts/quaternius/material_normalizer.py` — Audited pack-specific PBR normalizer (OpenGL Y+ swap, ORM vs Roughness, `Bark_NormalTree` fix, `MI_Page_Empty` skip, `Flowers.png` POT cache, material deduplication, seasonal/biome overrides).
  - `scripts/quaternius/blender_render_prefab.py` — Headless Cycles CPU multi-pass dimetric renderer, `.glb` exporter, and `*_ab.png` UI icon generator.
  - `scripts/quaternius/postprocess_sprite.py` — Premultiplied-alpha downsampler, crisp cutout/shadow compositor, `restyle_hook` silhouette lock, `quad_offset` / `structure_offset` calculator, and `4×` diamond-alignment overlay generator.
  - `oc_assets/quaternius/renders/{rockpath_square_wide,pine_1,house_cottage_4x4}/` — Gitignored calibration `.glb`s, `4×` multi-pass PNGs, `*_ab.png` icons, `1×` sprites, `render_meta.json`, and `sprite_manifest.json`.
- **Phase 3 Secondary Atlas & Rendering Bridge (Created/Modified):**
  - `scripts/quaternius/pack_atlas.py` — Deterministic shelf-packer producing `assets/tiles/quaternius_atlas.png` and `objects/quaternius_quads.lua`.
  - `assets/tiles/quaternius_atlas.png` — Secondary RGBA sprite atlas (`512×256`, 44 KB; 4 calibration sprites).
  - `objects/quaternius_quads.lua` — Auto-generated quad definitions, `_G.quadAtlas` / `_G.quadMeta` entries, and non-zero `_G.quadOffset` registrations.
  - `global.lua` — Atlas lookup helpers, `atlasTag`-aware vertex alloc/free, and dynamic `indexBuildingQuads` (`getTextureDimensions()` + strip tag propagation).
  - `libraries/compact_array.lua` — Optional `meshKey` parameter and nil-safe mesh lookups for parallel `quaterniusVertexKeeper`.
  - `main.lua` — Sync/async `_G.quaterniusAtlas` loading with `pendingAtlases` completion guard before `loader.quit()`.
  - `objects/State.lua` — Parallel `quaterniusBatch`, `quaterniusMesh`, `quaterniusVertexKeeper`, and `State:bindQuaterniusAtlas`.
  - `objects/Object.lua`, `objects/Structure.lua`, `objects/Environment/Tree.lua` — Atlas-aware vertex routing, compaction, cleanup, and cross-atlas migration.
  - `shaders/main.glsl` & `objects/objects.lua` — `u_alphaMode` baked soft-shadow pass (`depthWrite = false`) + depth-sorted solid pass alongside `objectBatch` (empty chunks skipped).
  - `objects/Controllers/BuildController.lua` — Atlas-aware placement preview lookup with legacy fallback.
  - `spec/love-mocks.lua`, `spec/objects_spec.lua`, `spec/quaternius_atlas_bridge_spec.lua` — Quad dimension mocks and 11-spec Phase 3 verification suite.
- **Phase 4 Environment, Harvest, Rocks, Gardens & Roads (Created/Modified):**
  - `scripts/quaternius/generate_nature_assets.py` — Generates derived PBR maps (`Bark_Birch.png`, `Rocks_Iron_*.png`, `Bark_CutCap*.png`) and 77 validated Phase 4 blueprints.
  - `scripts/quaternius/batch_render_prefabs.py` — Single-session Blender 4.2 batch renderer wrapping `blender_render_prefab`.
  - `scripts/quaternius/generate_tree_harvest_assets.py` — Blender trunk slicer (`Z = 0.55 m` + planar-UV growth-ring caps) exporting 4 stump + 4 log `.glb`s and 44 chop/fall frames.
  - `assets/prefabs/environment/{trees,rocks,flora,gardens}/*.json` & `assets/prefabs/roads/*.json` — 77 tracked declarative Phase 4 blueprints.
  - `oc_assets/quaternius/stylized_nature/_derived/{textures,stumps}/` & `oc_assets/quaternius/renders/{env,env_harvest}/` — Gitignored derived PBR maps, 8 stump/log `.glb`s, 77 env `.glb`s, 3 garden `*_ab.png` icons, and 121 multi-pass renders/sprites.
  - `assets/tiles/quaternius_atlas.png` & `objects/quaternius_quads.lua` — Updated secondary atlas (`1024×1024`, 840 KB, 78.0% fill; 125 sprites).
  - `objects/Environment/env_quads.lua` — Registry loader, atomic tree/list fallback, and exact `N×N` strip offset math.
  - `objects/Environment/{Tree,PineTree,OakTree,ChestnutTree,BirchTree,Shrub,Stone,Iron,Rock_1x1,Rock_2x2,Rock_3x3,Rock_4x4}.lua` — Wired to Quaternius quads with `pallete = 0` RGBA guards, anchored tree scaling, harvest lifecycle, and legacy fallbacks.
  - `objects/Structures/{SmallGarden,MediumGarden,LargeGarden}.lua` & `objects/buildings.lua` — Wired to Quaternius `32*N - 2` garden quads and placement previews.
  - `spec/quaternius_environment_spec.lua` & `spec/objects_spec.lua` — Phase 4 Busted verification suite (5 specs).
- **Phase 5 Housing, Civic, Religion, Tavern, Market & Amenities (Created/Modified):**
  - `scripts/quaternius/ligature_rules.py` & `assets/prefabs/schema.json` — Added `.glb` kitbash asset support and `medieval_village` `derived_models` fallback search path.
  - `scripts/quaternius/generate_amenity_kitbashes.py` — Blender generator producing 7 pack-compatible `.glb` kitbashes (`Well_StoneCurbAndFrame`, `Campfire_Unlit`, `Campfire_Flames`, `Maypole_Assembly`, `Shrine_Tabernacle`, `Shrine_CrossPedestal`, `Banner_PoleStand`).
  - `scripts/quaternius/generate_phase5_blueprints.py` — Generates and validates 21 Phase 5 blueprints (26 sprites) under `assets/prefabs/buildings/{housing,civic,religion,amenities}/`.
  - `oc_assets/quaternius/medieval_village/_derived/kitbashes/` & `oc_assets/quaternius/renders/phase5/` — Gitignored kitbash `.glb`s, 21 assembled `.glb`s, multi-pass renders, `*_ab.png` icons, and review contact sheets.
  - `assets/tiles/quaternius_atlas.png` & `objects/quaternius_quads.lua` — Updated secondary atlas (`2048×1024`, 1.38 MB, 68.6% fill; 151 sprites).
  - `assets/ui/{hovel,flat,residence,bigresidence,inn,apothecary,market,granary,chapel,church,cathedral,maypole,small_garden,medium_garden,large_garden}_ab.png` & `assets/ui/decor/{shrine,well}_ab.png` — 17 deployed exact-dimension RGBA action-bar icons.
  - `objects/Environment/env_quads.lua` — Added `getStructureOffsetY` and `getPropOffsets` helpers.
  - `objects/Structures/{House,Flat,Residence,BigResidence,SaxonHall,Inn,Apothecary,Market,Granary,Chapel,Church,Cathedral,Well,Campfire,Maypole,Shrine}.lua` & `objects/buildings.lua` — Wired all 16 Phase 5 buildings/amenities and placement previews with `envQuads.getRegistry()` quadSource isolation and legacy fallbacks.
  - `spec/quaternius_village_spec.lua`, `spec/quaternius_atlas_bridge_spec.lua`, & `spec/objects_spec.lua` — Phase 5 Busted suite (5 specs) and bridge spec update (`WoodcutterHut` as legacy fixture).
- **Phase 6 Workshops, Extraction, Agriculture, Guilds & Stockpile Fill States (Created/Modified):**
  - `scripts/quaternius/generate_phase6_kitbashes.py` — Blender generator producing 18 pack-compatible `.glb` sub-assemblies (`Forge_Hearth`, `Bakery_BrickOven`, `Tanner_Rack`, `Lumber_YardStack`, `Lumber_Sawbuck`, `Quarry_CraneAndBlocks`, `Mine_ShaftHeadframe`, `OxTether_PostAndTrough`, `PitchRig_TarPit`, `Windmill_TowerBase`, `Windmill_SailCross`, `Crop_WheatPatch`, `Crop_HopsTrellis`, `Dairy_YardProps`, `Archery_TargetStand`, `Stockpile_Platform`, `Guild_EngineersGear`, `Guild_TunnelPortal`).
  - `scripts/quaternius/generate_phase6_blueprints.py` — Generates and validates 34 Phase 6 blueprints (42 sprites) under `assets/prefabs/buildings/{workshops,extraction,agriculture,military,stockpile}/`.
  - `scripts/quaternius/generate_phase6_stockpiles.py` & `scripts/quaternius/postprocess_phase6_stockpiles.py` — Persistent-scene Blender fill generator and premultiplied-Lanczos postprocessor creating 20 specs (`assets/prefabs/stockpile/*.json`), 20 full-count `.glb`s, and 456 fill sprites (`1..N` parity).
  - `oc_assets/quaternius/renders/{phase6,phase6_piles}/` — Gitignored assembled `.glb`s, multi-pass renders, `*_ab.png` icons, 456 pile sprites, and visual review contact sheets.
  - `assets/tiles/quaternius_atlas.png` & `objects/quaternius_quads.lua` — Updated secondary atlas (`1024×4096`, 2.63 MB, 82.2% fill; 649 sprites across 199 manifests).
  - `assets/ui/{blacksmith,armorer,armoury,fletcher,poleturner,tanner,bakery,brewery,woodcutter_hut,hunter,quarry,iron_mine,ox,pitch_rig,windmill,wheat_farm,hops,cheese_farm,apple_farm,barracks,stoneBarracks,stable,engineersGuild,tunnelersGuild,stockpile}_ab.png` — 25 deployed exact-dimension RGBA action-bar icons.
  - `objects/Environment/env_quads.lua` — Added `advanceProductionTimer` helper preserving `PopularityController` productivity scaling.
  - `objects/Structures/{Blacksmith,Armorer,Armoury,Fletcher,Poleturner,TannerWorkshop,Bakery,Brewery,WoodcutterHut,HunterHut,Quarry,Mine,OxTether,PitchRig,Windmill,WheatFarm,HopsFarm,DairyFarm,Orchard,Barracks,StoneBarracks,Stable,EngineersGuild,TunnelersGuild,ArcheryTarget,MeleeTarget,Stockpile,Granary}.lua` & `objects/buildings.lua` — Wired all 27 Phase 6 structures, `Granary`/`Armoury`/`Stockpile` multi-level fill maps, `Windmill` 8-frame sail rotation, and refactored `preview` table staying well below LuaJIT's 200-local limit.
  - `spec/quaternius_economy_spec.lua`, `spec/quaternius_atlas_bridge_spec.lua`, `spec/quaternius_village_spec.lua`, & `spec/objects_spec.lua` — Phase 6 Busted suite (5 specs), `WoodenTower` legacy bridge fixture, and `4096` atlas bound update.
- **Phase 7 Coverage Audit, GLB Validation & Gap Ledger (Created/Modified):**
  - `scripts/quaternius/validate_glbs.py` — Pure-Python (+ optional `numpy`) glTF 2.0 `.glb` container, hierarchy, metric AABB, PBR texture binding, SHA-256 deduplication, and backface-cull / triangle-winding validator.
  - `oc_assets/quaternius/glb_validation_report.json` — Gitignored validation report across all 155 exported prefab `.glb`s and 33 derived kitbash/stump `.glb`s.
  - `scripts/audit_assets.py` — Extended to schema v2 with Quaternius atlas utilization, blueprint/pack provenance, `.glb` validation ingestion, legacy-vs-Quaternius module coverage, and lazy-loader audio parsing.
  - `docs/ASSET_LIBRARY.md` & `docs/asset_manifest.json` — Regenerated deterministic audit outputs including Section 9 Quaternius metrics.
  - `docs/QUATERNIUS_GAP_LEDGER.md` — Complete accounting of remaining unadapted domains categorized into Bucket 1 (Blender kitbashing), Bucket 2 (CC0 companion packs), and Bucket 3 (express human approval).
- **Asset & Rendering Core (Existing):**
  - `main.lua` — Loads `_G.objectAtlas` (`assets/tiles/stronghold_assets_packed_v12-hd.png`).
  - `global.lua` — `_G.indexBuildingQuads` (`16 px` / `32 px` vertical strip slicer for multi-tile isometric buildings) and `_G.indexQuads`.
  - `objects/State.lua` — `State:allocateMesh(cx, cy)` per-chunk instanced mesh and `objectBatch` texture binding.
  - `objects/Object.lua` — `Object:render()`, `Object:renderAlias()`, `Object:inferZ()`, and chunk vertex allocation.
  - `objects/Structure.lua` — Base building class, damage states, terrain shadow calculation, and animations.
  - `objects/objects.lua` — Chunk draw loop (`love.graphics.drawInstanced`), shader uniforms, and module loader.
  - `objects/Controllers/BuildController.lua` — Building placement ghost preview (`love.graphics.draw(objectAtlas, quad, ...)`).
  - `objects/object_quads.lua` & `objects/quad_offset.lua` — Legacy quad viewports and anchor offsets.
  - `objects/Structures/*.lua` & `objects/Environment/*.lua` — Target building and environment entity definitions.
  - `scripts/audit_assets.py`, `docs/ASSET_LIBRARY.md`, `docs/asset_manifest.json` — Deterministic asset audit tooling and manifests.
- **Planned Pipeline & Output Paths (Phases 1–7):**
  - `oc_assets/quaternius/` & `oc_assets/tools/blender/` — Gitignored raw Quaternius glTF/PBR packs and headless Blender runtime.
  - `docs/quaternius/` — In-repo copies of the three Quaternius technical audits + `docs/QUATERNIUS_GAP_LEDGER.md`.
  - `assets/prefabs/` — Tracked declarative 3D prefab blueprints (`.json`) and exported 3D-ready assemblies (`.glb`).
  - `scripts/quaternius/` — `verify_sources.py`, `material_normalizer.py`, `ligature_rules.py`, `blender_render_prefab.py`, `postprocess_sprite.py`, `pack_atlas.py`.
  - `assets/tiles/quaternius_atlas.png` & `objects/quaternius_quads.lua` — Non-destructive secondary sprite atlas and quad registry.
  - `spec/quaternius_atlas_bridge_spec.lua` — Busted test suite for secondary atlas slicing, instancing, and serialization.
