# Terrain Renderer Architecture (Pass C9)

This document records the packed atlas layout, `TerrainBake` channel schema, shader uniform contracts, and debug harness for the Pass C9 painterly-isometric terrain renderer in `stone-kingdoms-continued`.

## 1. Packed Atlas & Asset Layout (`scripts/build_terrain_atlas.py`)

Running `python3 scripts/build_terrain_atlas.py` deterministically packs all legacy 32×16 tiles and Pass C9 256×256 painterly material sheets from `assets/tiles/terrain_v2_sources/` in `< 2s`.

| File | Dimensions | Channel Layout | Purpose |
| ---- | ---------- | -------------- | ------- |
| `assets/tiles/terrain_v2_atlas.png` | `1024×1024` RGBA8 | `y=0..255`: 32×16 legacy biome, water, transition, cliff, and slope tiles (`1 px` gutter). `y=256..767`: seven `256×256` Pass C9 materials (`RGB` = albedo, `A` = micro-height for seamless materials or native alpha for resource cutouts). | Primary terrain mesh texture (`tex`). |
| `assets/tiles/terrain_v2_detail_atlas.png` | `1024×512` RGBA8 | `RG` = tangent-space detail normal XY (`0.5 + 0.5 * n.xy`), `B` = roughness / snow-ice sparkle mask, `A` = cavity AO (seamless) or micro-height (resource cutouts). | World-space & slope-aligned detail normal perturbation (`u_detailAtlas`). |
| `assets/tiles/terrain_v2_sprite_contact_ao.png` | `64×64` RGBA8 | Soft elliptical radial contact AO falloff. | Grounded sprite contact shadow reference. |
| `assets/tiles/terrain_v2_macro_cloud.png` | `256×256` RGBA8 | Seamless periodic low-frequency value noise. | World-space `±8%` cloud/albedo variation (`u_cloudTex`) synced across terrain and sprites. |
| `assets/tiles/terrain_v2_lut_{winter,spring,summer,autumn}.png` | `256×16` RGBA8 | `16×16×16` horizontal 3D strip LUTs. | Seasonal color grading in `shaders/post_grade.glsl`. |

### Material Cell Coordinates (`assets/tiles/terrain_v2_manifest.lua`)

| Material | `terrain_v2_atlas.png` Origin | `terrain_v2_detail_atlas.png` Origin | Type |
| -------- | ----------------------------- | ------------------------------------ | ---- |
| `snow_wind_ripples` | `(0, 256)` | `(0, 0)` | Seamless (`A` = micro-height) |
| `slate_cliff_rock` | `(256, 256)` | `(256, 0)` | Seamless (`A` = micro-height) |
| `talus_scree_rubble` | `(512, 256)` | `(512, 0)` | Seamless (`A` = micro-height) |
| `basin_ice_floor` | `(768, 256)` | `(768, 0)` | Seamless (`A` = micro-height) |
| `temperate_turf_soil` | `(0, 512)` | `(0, 256)` | Seamless (`A` = micro-height) |
| `ore_iron_cluster` | `(256, 512)` | `(256, 256)` | Native-alpha cutout (`detail.A` = micro-height) |
| `stone_boulder_cluster` | `(512, 512)` | `(512, 256)` | Native-alpha cutout (`detail.A` = micro-height) |

## 2. Baked Spatial Texture Schema (`terrain/TerrainBake.lua`)

`TerrainBake` precomputes global lighting and shoreline cues once on map load into a single `RGBA8` texture (`u_bakeTex`, linear filter, clamp wrap), with a dirty-rect rebake API `TerrainBake:updateRegion(map, minX, minY, maxX, maxY)` padded by `SHADOW_PADDING = 16` tiles.

| Channel | Name | Range / Semantics |
| ------- | ---- | ----------------- |
| **R** | Directional Horizon Shadow | `0.0` = full shadow, `1.0` = sunlit. 16-step heightmap raymarch toward `SUN_DIR = (0.78, -0.62, 0.65)`. |
| **G** | Curvature / Laplacian Cavity AO | `0.5` = flat, `< 0.5` = concave gully / cliff toe, `> 0.5` = convex ridge (3×3 + 5×5 neighborhood average). |
| **B** | Basin / Shoreline SDF | `0.0` = deep basin, `0.5` = shoreline, `1.0` = inland (2-pass Chamfer distance transform). |
| **A** | Smoothed Macro Slope / Talus | `0.0..1.0` 3×3 low-pass filtered slope magnitude for jitter-free scree/talus transitions. |

## 3. Shader Uniform & Attribute Contracts

### `shaders/terrain.glsl` (3 Extra Samplers `<= 4` Budget)

- **Per-Instance Vertex Attributes (12 custom + 3 LÖVE defaults = 15 `<= 16`):**
  `InstancePosition` (vec3), `UVOffset` (vec2), `ImageDim` (vec2), `QuadDim` (vec2), `ImageShade` (float), `MaskUVOffset` (vec2), `TileMeta` (vec3), `CornerHeights` (vec4), `CornerShades` (vec4), `CornerSlopes` (vec4), `TileGridPos` (vec4: `gx, gy, crestOrResource, talusMask`), `CliffNormalXY` (vec4: contour-smoothed 8-neighbor normals).
- **Uniforms:**
  - Atmosphere & season: `u_time`, `u_biomeTint`, `u_saturation`, `u_seasonTint`, `u_snowAmount`, `u_droughtAmount`, `u_shadowTint`
  - Pass C9 samplers & flags: `u_detailAtlas`, `u_bakeTex`, `u_cloudTex`, `u_mapSize`, `u_hasBake`, `u_hasDetail`, `u_hasCloud`
  - Debug harness: `u_debugMode` (`0` = final, `1` = normals, `2` = horizon shadow, `3` = curvature AO, `4` = shore SDF, `5` = height-lerp material weights)

### Sprite Grounding & Post-Process Passes

- **`shaders/sprite_grounding.glsl`**: Instanced pre-pass in `objects/objects.lua` projecting directional skewed shadows (`u_sunSkew`, `u_shadowTint`, `u_shadowAlpha`) aligned to `TerrainBake.SUN_DIR` without writing to the depth buffer.
- **`shaders/main.glsl`**: Applies 2–4 px vertical foot tint (`u_snowAmount`, `u_groundFootTint`) and synced world-space cloud variation (`u_cloudTex`, `u_time`).
- **`shaders/post_grade.glsl`**: Offscreen world canvas pass (`love.postshader.applyPostGrade`) executed *before* HUD/UI rendering, combining ACES filmic tone-mapping (`u_exposure`), seasonal 3D strip LUT (`u_lutTex`, `u_lutStrength`), and far-top atmospheric haze (`u_hazeColor`, `u_hazeStrength`).

## 4. Debug Controls & Verification Bookmarks

- **Keybind:** Press `F7` in-game to cycle `u_debugMode` (`0..5`).
- **Console Commands:**
  - `setTerrainDebugMode <0..5>`
  - `gotoTerrainBookmark <1..4>` (deterministic `saves/map_fernhaven.bin` camera bookmarks: `1` plateau junction, `2` resource patch, `3` basin + cliff base, `4` pine/snow slope).
- **Gameplay Invariance:** `CLIFF_DROP_THRESHOLD = 8`, walkability, pathfinding, building placement validation, and `saves/*.bin` heightmap formats remain untouched.
