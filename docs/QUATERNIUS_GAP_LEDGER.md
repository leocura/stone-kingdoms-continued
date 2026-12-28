# Stone Kingdoms — Quaternius Adaptation Gap Ledger

> Companion to `docs/ASSET_LIBRARY.md`, `docs/asset_manifest.json`, and `plan.md` Phase 7.
> Every count reflects deterministic scans run on 2026-12-27 (`scripts/audit_assets.py` and `scripts/quaternius/validate_glbs.py`).

## 1. Current Adaptation Baseline

| Metric | Adapted / Valid | Remaining Legacy / Gap | Notes |
|---|---:|---:|---|
| **`objects/Structures/*.lua`** | **46 / 97** (47.4%) | **51 / 97** | Housing, civic, religion, amenities, workshops, extraction, farms, military guilds, and stockpile adapted. |
| **`objects/Environment/*.lua`** | **12 / 13** (92.3%) | **1 / 13** (`OrchardTree`) | All forest trees, harvest states, rocks, iron outcrops, shrubs, and `Tree` base class adapted. |
| **Secondary Atlas (`quaternius_atlas.png`)** | **649 sprites** (`1024×4096`, `2.51 MB`, `82.2%` fill) | **19** packed prefabs unused in Lua | `32.0×` fewer pixels and `20.8×` smaller PNG than legacy `stronghold_assets_packed_v12-hd.png` (`8192×16384`, `52.32 MB`). |
| **Tracked Blueprints (`assets/prefabs/**/*.json`)** | **155 blueprints** | **0** tracked `.glb`s | Gitignored `oc_assets/quaternius/renders/` holds all 155 exported `.glb`s + 33 derived kitbash/stump `.glb`s. |
| **Exported `.glb` Structural Validation** | **155 / 155** prefabs, **33 / 33** derived | `0` structural errors | `neg_scale=0`, `bark_mask=0`, `missing_normals=0`, `4K_tex=0`, `elevated=0`, `fp_overhang=0`, solid non-foliage flipped winding `0`. |
| **Source Pack `.gltf` Direct Usage** | **188 / 338** (`55.6%`) | `150` unused native models | `medieval_village`: `73/176`, `fantasy_props`: `54/94`, `stylized_nature`: `61/68` (many unused Medieval/Fantasy items are overhangs, interior clutter, or roof size variants). |
| **UI Action-Bar Icons (`*_ab.png`)** | **42** updated Quaternius icons | **57** legacy `*_ab.png` icons | Fortifications, defenses, siege, fear/good decor, and category emblems (`house_ab.png`, etc.) remain legacy. |
| **`objects/Units/*.lua` & `objects/Animations/*.lua`** | **0 / 63** units (`20` legacy anim tables) | **63** units, **20** anim tables | All 20 legacy animation tables validate cleanly against `object_quads.lua` (`0` broken refs). |

---

## 2. Classification Categories (Hard Guardrail #3)

Every unadapted domain below is assigned to exactly one primary resolution path:

1. **Bucket 1 — 100%-Compatible 3D Blender Kitbashing:** Solvable cleanly inside Blender using the existing three CC0 packs' `2.0 m` grid, geometry, and PBR trim sheets (`MI_RockTrim`, `MI_WoodTrim`, `MI_Plaster`, `MI_Brick`, `MI_UnevenBrick`, `MI_RoundTiles`, `MI_MetalOrnaments`, `MI_Trim_*`, `Bark_*`, `Leaves_*`). Zero new external downloads or generative AI needed.
2. **Bucket 2 — Recommended CC0 3D Companion Packs:** Best filled by importing additional CC0 1.0 modular 3D packs (or open-licensed packs only if license terms are approved separately) through the existing `material_normalizer.py` + `blender_render_prefab.py` pipeline, avoiding hand-sculpting complex castles, rigged bipeds/quadrupeds, or articulated siege engines from primitive trim sheets.
3. **Bucket 3 — Exceptional Missing Props (Requires Express Human Approval):** Highly specialized historical or stylized props that neither existing kitbashes nor standard CC0 medieval/fantasy packs reliably cover. **No generation or unconditioned sprite creation may occur without express human sign-off per item.**

---

## 3. Domain-by-Domain Gap Accounting

### 3.1 Fortifications, Castles, Water Defenses & Traps (38 Legacy Structure Modules)

*Note: Quaternius `Medieval Village MegaKit` contains only `Wall_UnevenBrick_*`, `Wall_Arch`, and `Roof_Tower_RoundTiles` — no battlements/crenelations, portcullis gatehouses, drawbridges, or keeps (`docs/quaternius/` audit rates Fortifications **15%**).*

| Sub-Domain | Legacy Lua Modules | Count | Bucket | Resolution Plan & Notes |
|---|---|---:|---|---|
| **Stone Curtain Walls, Battlements & Stairs** | `StoneWall`, `StoneStairs` | 2 | **Bucket 2** (partial **Bucket 1**) | Pair **Kenney Castle Kit** or **Kenney Retro Medieval Kit** (CC0) for crenellated ramparts, arrow-slit parapets, corner joins, and diagonal wall variants; temporary prototype possible by kitbashing `MI_RockTrim`/`MI_UnevenBrick` merlons, but full diagonal + damaged connectivity benefits strongly from a dedicated castle kit. |
| **Wooden Palisades, Walkable Walls & Stairs** | `WoodenWall`, `WalkableWoodenWall`, `WoodenStairs`, `WoodPole` | 4 | **Bucket 1** | Build directly in Blender from `MI_WoodTrim` / `Bark_NormalTree` sharpened log palisade stakes, timber catwalk planks, and `Stairs_Exterior_*` / `Stair_Interior_*` (unused native Medieval Village stair variants) for exact visual harmony with Phases 5–6. |
| **Stone & Wooden Gatehouses** | `StoneGate`, `StoneGateBig`, `StoneGateEast`, `StoneGateEastBig`, `StoneGateSouth`, `StoneGateSouthBig`, `WoodenGate`, `WoodenGateBig`, `WoodenGateEast`, `WoodenGateEastBig`, `WoodenGateSouth`, `WoodenGateSouthBig` | 12 | **Bucket 2** (wood gates: **Bucket 1**) | Stone gatehouses need arched double-wide portcullis frames, murder holes, and open/closed animated gate leaf states (**Kenney Castle Kit** / CC0 castle pack). Wooden gatehouses can be kitbashed from `MI_WoodTrim` + `MI_RockTrim` + `Door_*` + iron grate bars (`MI_MetalOrnaments`). |
| **Drawbridges** | `Drawbridge`, `DrawbridgeEast`, `DrawbridgeSouth` | 3 | **Bucket 1** | Kitbash raised/lowered plank decks from `Floor_WoodDark`, `MI_WoodTrim` winch beams, and `Chain_Coil` (unused native Fantasy Props model!) paired with stone bridge abutments (`MI_RockTrim`). |
| **Stone Towers** | `DefenseTower`, `PerimeterTower`, `RoundTower`, `SquareTower` | 4 | **Bucket 2** | Dedicated round/square crenellated masonry towers with turret roofs (`Roof_Tower_RoundTiles` can cap round turrets). Best sourced from **Kenney Castle Kit** / **Kenney Retro Medieval Kit** (CC0) or a CC0 medieval fortress kit. |
| **Wooden Towers** | `WoodenDefenseTower`, `WoodenPerimeterTower`, `WoodenTower` | 3 | **Bucket 1** | Construct multi-tier timber watchtowers from `Corner_Exterior_Wood`, `MI_WoodTrim` bracing, `Floor_WoodDark` hoardings, and crenellated plank parapets. |
| **Keeps & Strongholds** | `Keep`, `Stronghold`, `Fortress`, `WoodenKeep` | 4 | **Bucket 2** (`WoodenKeep`: **Bucket 1**) | `WoodenKeep` can be assembled via `Wall_Wood` + `MI_WoodTrim` timber palisade hall. Multi-tier stone `Keep` / `Fortress` / `Stronghold` with battlements, central donjon, banner mounts, and destroyed states strongly warrant a CC0 Castle Kit. |
| **Boiling Oil, Killing Pits & Pitch Ditch** | `BoilingOilPot`, `KillingPits`, `PitchDitch` | 3 | **Bucket 1** | `BoilingOilPot`: reuse `Cauldron` + `MI_MetalOrnaments` iron brazier tripod + glowing oil shader/pass. `KillingPits`: sharpened `MI_WoodTrim` stakes inside clipped recessed dirt pad. `PitchDitch`: flat recessed black tar strip (derived matte/specular texture) + optional flame overlay. |
| **Moat & Ponds** | `Moat`, `SmallPond`, `LargePond` | 3 | **Bucket 1** (shader/water pass) | Build stone/mud basin borders using `Rock_Medium_*` / `Pebble_*` / `MI_RockTrim` rims and `Fern_1` / `Bush_Common` reeds; animate water surface via LÖVE/3D water shader (matching `docs/TERRAIN_RENDERER.md`) rather than static baked PNGs. |

---

### 3.2 Animated Units, Villagers, Horses, Herd Animals & Wildlife (63 Unit Classes, 20 Anim Tables)

*All three adapted Quaternius packs contain zero rigged characters or animals (`Chest_Wood` is the only rigged/animated mesh across all 338 source `.gltf` files). Each unit in Stone Kingdoms requires 8-direction isometric frames across multiple states (idle, walk, carry/work, attack, die) and future 3D skeletal rigs.*

| Sub-Group | Lua Classes (`objects/Units/*.lua`) | Count | Bucket | Resolution Plan & Notes |
|---|---|---:|---|---|
| **Base / Abstract Classes** | `Unit`, `Worker`, `Soldier`, `SiegeEngine`, `AmbientCivilian` | 5 | N/A | Abstract/base logic classes (no standalone sprite/rig needed). |
| **Peasants & Civilian Townsfolk** | `Peasant`, `Drunkard`, `Innkeeper`, `Priest`, `Healer`, `TownBoy`, `TownGirl`, `TownLady`, `TownMan`, `TownMother`, `TownTrader` | 11 | **Bucket 2** | Source CC0 rigged modular humanoid pack (e.g., **Quaternius Ultimate Modular Characters / Medieval Village Characters** or **KayKit Adventurers/Medieval Characters**, CC0) with shared walk/idle/carry/death armature clips; render 8 directions deterministically from Blender. |
| **Economic Workers & Craftsmen** | `Armourer`, `Baker`, `Blacksmith`, `Brewer`, `DairyFarmer`, `Fletcher`, `HopsFarmer`, `Hunter`, `Miller`, `Miner`, `OrchardFarmer`, `OxHandler`, `Pitcher`, `Poleturner`, `Stonemason`, `Tanner`, `WheatFarmer`, `Woodcutter` | 18 | **Bucket 2** | Same rigged CC0 humanoid base as civilians, differentiated by apron/tunic palettes and held props **already in Fantasy Props** (`Axe_Bronze`, `Pickaxe_Bronze`, `Sword_Bronze`, `FarmCrate_*`, `Bucket_Wooden_1`, `Bag`, `Barrel`). |
| **Combat Soldiers & Hero** | `Archer`, `Crossbowman`, `Spearman`, `Pikeman`, `Maceman`, `Swordsman`, `Knight`, `Monk`, `Engineer`, `Ladderman`, `Digger`, `Lord` | 12 | **Bucket 2** | Rigged CC0 medieval soldier pack (armored/unarmored rigs + team-color tabard mask `MI_Banner`-style), attaching existing `Sword_Bronze`, `Shield_Wooden`, `Axe_Bronze` where stylistically consistent. `Knight` also requires a rigged horse mount. |
| **Siege Engine Entities** | `Ballista`, `BatteringRam`, `Catapult`, `Mangonel`, `PortableShield`, `SiegeTower`, `Trebuchet` | 7 | See §3.3 | Listed separately below under Siege Engines. |
| **Herd Livestock & Mounts** | `Ox`, `Cow`, `Chicken`, `Dog` | 4 | **Bucket 2** | Requires CC0 rigged quadruped/animal pack (e.g., **Quaternius Farm / Ultimate Animals Pack**, CC0) for walk, graze, cart-pull (`Ox` + `OxTether`), and idle animations. |
| **Wildlife** | `Bear`, `Crow`, `Deer`, `Rabbit`, `Seagull`, `Wolf` | 6 | **Bucket 2** | Requires CC0 rigged wildlife/bird pack (e.g., **Quaternius Ultimate Animals / Forest Animals**, CC0) with 8-dir walk/run/fly/attack/die clips. |

---

### 3.3 Siege Engines & Non-Arrow Projectiles (7 Unit Classes + VFX)

| Item | Legacy Modules / Assets | Bucket | Resolution Plan & Notes |
|---|---|---|---|
| **Portable Shield / Pavise** | `PortableShield` (`body_shield_*`) | **Bucket 1** | Simple wheeled/propped timber mantlet kitbash from `MI_WoodTrim` + `Shield_Wooden` + `MI_MetalOrnaments` iron straps. |
| **Battering Ram (Wheeled Canopy)** | `BatteringRam` (`body_ram_*`) | **Bucket 1** (or **Bucket 2**) | Can be kitbashed from `Cart`/`Wagon` wheels (`medieval_village`), `Roof_Wooden_2x1` gabled canopy, `Bark_NormalTree` ram log, `Chain_Coil`, and `MI_MetalOrnaments` ram head. |
| **Catapult, Trebuchet, Mangonel, Ballista, Siege Tower** | `Catapult`, `Trebuchet`, `Mangonel`, `Ballista`, `SiegeTower` | **Bucket 2** (partial **Bucket 1**) | Articulated firing-arm/counterweight/bowstring rigs and multi-tier wheeled boarding ramp towers warrant a dedicated CC0 Medieval Siege pack (keeping clean skeletal animation hooks for fire/reload/roll in 3D). |
| **Non-Arrow Projectiles & Combat VFX** | `assets/projectiles/arrows/` (144 legacy PNGs), `body_missile_*`, `smoke_30_*`, `rock_chips`, `wood_chips`, `anim_inn_fire` | **Bucket 1** (boulders/bolts/fireballs) | Boulders (`Rock_Medium_*` scaled), flaming pitch pot/arrows, timber/stone debris chips (`Prop_Brick*`, `MI_WoodTrim` shards) are 100% kitbashable; multi-frame billowing smoke/fire loops should use runtime particles/flipbook shaders rather than heavy per-angle sprites. |

---

### 3.4 Field Crop Growth Stages & Orchard Trees

| Item | Legacy Module / Quad Family | Bucket | Resolution Plan & Notes |
|---|---|---|---|
| **Orchard Apple Trees** | `objects/Environment/OrchardTree.lua` (`tree_apple`, `tree_apple_apple`, 25 frames each) — *only remaining legacy Environment module!* | **Bucket 1** | Build directly from `CommonTree_*` (scaled compactly) + `Bark_NormalTree` + `Leaves_NormalTree.png` (`env_oak_*` style), adding small red-tinted sphere/apple clusters from `Barrel_Apples` / derived `SK_Apple` PBR material for the `TREE_APPLES` state vs bare `TREE_EMPTY` state. |
| **Wheat Field Growth Stages** | `objects/Structures/WheatFarm.lua` (`tile_farmland_stage_0..4` × 4 variants + `tile_farmland_hay`) | **Bucket 1** | Derive directly from Phase 6's `Crop_WheatPatch.glb` kitbash (`generate_phase6_kitbashes.py`): tilled dark-soil furrows (`stage_0`), short green shoots (`stage_1`), mid stalks (`stage_2`), tall green-gold heads (`stage_3`), ripe golden harvestable stalks (`stage_4`), and bundled hay (`hay`). |
| **Hops Vine Growth Stages** | `objects/Structures/HopsFarm.lua` (`tile_farmland_hops_1..2`, 8 frames each) | **Bucket 1** | Derive directly from Phase 6's `Crop_HopsTrellis.glb` kitbash: pole-and-twine trellis progression from bare poles + sprouts to lush olive-green draped hop vines. |

---

### 3.5 Fear-Factor Props, Executions & Civic Statues / Graveyard (13 Legacy Structure Modules)

*Note: Per Phase 7 instructions and Hard Guardrail #3, **none** of the fear-factor torture/execution props are generated via unconditioned AI. Several can be built cleanly via 100%-compatible Blender kitbashing; historically specialized iron/wood torture apparatus or sculpted statues are flagged for either CC0 dungeon companion packs or **express human approval**.*

| Module | Legacy Assets | Bucket | Rationale & Recommended Path |
|---|---|---|---|
| **`ChoppingBlock`** | `chopping_block_anim` | **Bucket 1** | Tree stump sliced from `Bark_NormalTree` + `Bark_CutCap` (Phase 4 pipeline) + `Axe_Bronze` (`fantasy_props`) wedged into the top face. |
| **`Stake`** (Burning Stake) | `burning_stake`, `anim_stake` | **Bucket 1** | `MI_WoodTrim` vertical post, `Campfire_Unlit` / `Campfire_Flames` kitbash base, `Rope_*` coils. |
| **`HeadOnStick`** | `head_on_stick` | **Bucket 1** (pole) / **Bucket 3** (head) | Wooden pike/pole uses `MI_WoodTrim`; **if a realistic/stylized severed head prop is desired**, request human approval (or source a CC0 skull from a dungeon pack — Bucket 2 — keeping tone PG-13/consistent). |
| **`Stocks`** | `stocks`, `anim_stocks` | **Bucket 1** | Simple hinged plank yoke built from `MI_WoodTrim` + `MI_MetalOrnaments` clasp/hinge over a `Floor_WoodDark` pad. |
| **`Gallows`** | `gallows` | **Bucket 1** | Clean timber beam frame + stairs (`MI_WoodTrim`, `Stair_*`) + `Rope_*` noose loop + trapdoor planks. |
| **`Gibbet`** | `gibbet` | **Bucket 1** (or **Bucket 2**) | `MI_WoodTrim` gallows arm + `Chain_Coil` + **`Cage_Small.gltf`** (already present and currently **unused** in `fantasy_props`!). |
| **`Dungeon`** | `dungeon_closed`, `dungeon_open`, `anim_dungeon` | **Bucket 2** (partial **Bucket 1**) | Stone basement hatch/cellhouse can be kitbashed from `Wall_UnevenBrick_*` + `Door_*` + iron grate (`MI_MetalOrnaments`), OR enhanced with a CC0 Dungeon/Castle pack (**Kenney** / **KayKit Dungeon Remastered**, CC0) for barred pit aesthetics. |
| **`Rack`** & **`StretchingRack`** | `stretching_rack`, `anim_rack` | **Bucket 3** (or **Bucket 2**) | Specialized historical medieval torture apparatus absent from all 3 Quaternius packs. Submit for **express human approval** before modeling/generating, or source from a CC0 dungeon prop pack if available. |
| **`DuckingStool`** | `dunking_stool`, `anim_ducking_stool` | **Bucket 3** | Niche medieval village punishment seesaw-chair over water trough; absent from Quaternius packs and rare in generic CC0 packs. Submit for **express human approval** before any bespoke prop authoring/generation. |
| **`Graveyard`** | `graveyard` | **Bucket 2** (partial **Bucket 1**) | Stone wall fence (`Prop_ExteriorBorder_*`) + dead shrubs/trees (`env_dead_*`) exist, while weathered sculpted headstones/celtic crosses are best pulled from a CC0 Cemetery/Halloween/Dungeon kit (or simple beveled `MI_RockTrim` slabs as Bucket 1). |
| **`Statue`** & **`StatueNordic`** | `statue`, `statues`, `statue_nordic` | **Bucket 2** / **Bucket 3** | Stone pedestals are easy (`MI_RockTrim`), but sculpted heroic figures / Nordic carved monoliths require either a CC0 medieval statue pack (**Bucket 2**) or **express human approval** (**Bucket 3**) for bespoke hero sculptures. |

---

### 3.6 Terrain, Roads, Unused Packed Quaternius Sprites & UI Icons

| Item | Current Status | Bucket | Notes |
|---|---|---|---|
| **Flat Terrain Ground Tiles** (`abundant_grass`, `scarce_grass`, `dirt`, `beach`, `rock_cliff`, `hill_*`, `sea_*`) | Legacy terrain atlas (`terrain/terrain.lua`) | **Bucket 2** / Shader | Stylized Nature provides zero flat terrain textures or cliff walls. Keep procedural/seamless PBR terrain tiles (or add CC0 seamless PBR ground textures from AmbientCG/Poly Haven during the 3D transition). |
| **Cobblestone Roads (`road_rockpath_*`, 10 sprites)** | **Rendered & packed** in `quaternius_atlas.png`, **0 Lua references** | Ready to wire | Wire into `terrain/terrain.lua` / road overlay renderer with zero new art needed. |
| **Faction Banners (`banner_1`, `banner_2`, 2 sprites)** | **Rendered & packed** (with `MI_Banner` team mask), **0 Lua references** | Ready to wire | Wire as stronghold/rally/keep banners once team-color shader remapping uses `team_mask.png`. |
| **Unused Packed Environment Variants (`env_dead_1`, `env_dead_5`, `env_pine_1_winter`, `env_rock_desert_1`)** | **Rendered & packed**, **0 Lua references** | Ready to wire | Expose `env_dead_1`/`5` in deadwood variation pools; hold `env_pine_1_winter` & `env_rock_desert_1` for biome/seasonal map support. |
| **Calibration Prefabs (`house_cottage_4x4`, `pine_1`, `rockpath_square_wide`)** | **Rendered & packed** (4 sprites), **0 Lua references** | Cleanup candidate | Phase 2/3 test fixtures; can be excluded from `pack_atlas.py` in a future cleanup once specs migrate to production prefabs (frees ~15 KB of atlas area). |
| **Remaining Legacy UI Action-Bar Icons (`57` `*_ab.png` files)** | Legacy icons in `assets/ui/` (fortifications, defenses, siege, fear/good decor, category emblems) | Follow-on | Automatically render via `blender_render_prefab.py` (`render_icon=true`) as each corresponding Bucket 1/2 domain is adapted; preserve category emblems (`house_ab.png`, `castle_ab.png`, `hammer_ab.png`, etc.). |

---

## 4. Future 3D-Engine & Git-Tracking Readiness Findings

From `scripts/quaternius/validate_glbs.py` (run across all `155` exported prefab `.glb`s + `33` derived kitbash/stump `.glb`s):

1. **Texture Deduplication Before Tracking `.glb`s in Git:**
   - Raw embedded `.glb`s currently total **`3,747.6 MB`** (`3,664.7 MB` embedded PNGs + **`66.0 MB` raw geometry**).
   - SHA-256 deduplication shows only **`54` unique PNGs (`116.2 MB`)** — a **`31.5×` duplication factor**!
   - **Recommendation:** Before committing `.glb`s to git (or LFS per `docs/GIT_LFS_EVALUATION.md`), export with **external shared texture URIs** (e.g., `assets/prefabs/textures/`) and optionally downscale 2K → 1K / KTX2 for runtime streaming, reducing the full 155-prefab 3D library from **3.75 GB to ~182 MB** (uncompressed) without losing geometry fidelity.
2. **Backface-Cull Optimization (`doubleSided`):**
   - `151 / 155` prefab `.glb`s (`925` solid opaque materials) carry Blender glTF I/O's default `doubleSided: true` flag.
   - Deep numpy triangle-winding validation confirmed **`0` solid non-foliage `.glb`s** have >5% inverted winding (the 32 flagged entries are strictly Stylized Nature `alphaMode=MASK` foliage cards and grass blades with artist-authored outward spherical shading normals).
   - **Recommendation:** Run a lightweight glTF post-pass setting `doubleSided: false` on opaque non-foliage materials when preparing final 3D engine assets to enable hardware backface culling cleanly.
3. **Material Slot Deduplication (`.001` Suffixes):**
   - `66 / 155` prefab `.glb`s contain Blender-deduped material names (e.g., `MI_Trim_Furniture.005`, `MI_Trim_Metal.006`) caused by importing multiple Fantasy Props / kitbash `.glb`s sharing identical base material names.
   - **Recommendation:** Deduplicate canonical materials by `(sk_pack, sk_base_name)` inside the future `.glb` externalization/optimization pass to minimize 3D draw calls and state switches.
4. **Pre-Existing Gameplay Note (from Phase 6):**
   - `Armoury:enterHover` / `exitHover` iterate `_G.BuildingManager:getPlayerBuildings(Armoury)` and `exitHover(true)` returns early if *any* armoury has `v.hover == true` (harmless for single-armoury testing; revisit when wiring hover cutaways across multiple armouries).

---

## 5. Recommended Next-Step Priority Order (Post-Plan)

1. **Immediate Zero-Art Wins:** Wire packed `road_rockpath_*` tiles, `banner_1`/`banner_2` team-mask props, and `env_dead_1`/`5` variants; strip unused Phase 2 calibration fixtures if desired.
2. **Bucket 1 Fast Batch (No External Packs Needed):** Author `OrchardTree`, `WheatFarm` `stage_0..4` + `hay`, `HopsFarm` trellis stages, wooden fortifications (`WoodenWall`, `WalkableWoodenWall`, `WoodenStairs`, `WoodenTower`, `WoodenDefenseTower`, `WoodenPerimeterTower`, `WoodenKeep`, `WoodenGate*`), `Drawbridge*`, `BoilingOilPot`, `KillingPits`, `PitchDitch`, `Moat`/`Pond` basins, and compatible fear props (`ChoppingBlock`, `Stake`, `Stocks`, `Gallows`, `Gibbet` using unused `Cage_Small.gltf`).
3. **Bucket 2 Pack Selection (Human Pick):** Approve CC0 companion packs for **Stone Castles/Fortresses**, **Rigged Humanoid Characters** (civilians, workers, soldiers, knights), **Rigged Animals/Wildlife**, and **Articulated Siege Engines**.
4. **Bucket 3 Express Sign-Off (Human Gate):** Review and approve/decline bespoke modeling or generation for `Rack`/`StretchingRack`, `DuckingStool`, `HeadOnStick` (if organic head vs CC0 skull), and `Statue`/`StatueNordic`.
5. **3D Transition Asset Pass:** Run glTF texture externalization (`3.75 GB -> ~182 MB`), `doubleSided: false` on solid opaque materials, and `.001` material deduplication before committing `.glb`s to Git/LFS.
