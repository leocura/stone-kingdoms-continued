# Terrain Renderer Architecture (Dual-Grid Terrain Pipeline)

This document records the active Dual-Grid terrain rendering pipeline (`TerrainPipeline` + `DualGridRenderer` + `dual_grid_terrain.glsl`), GPU data textures, shader uniform contracts, and debug controls in `stone-kingdoms-continued`.

> **Deprecation note:** The earlier Pass C9 `TerrainRenderer` / `terrain.glsl` / `terrain_v2_manifest.lua` workflow is retained only as a deprecated fallback behind `TerrainPipeline`. All active development targets the Dual-Grid pipeline below.

## 1. Pipeline Facade & Depth Contract (`terrain/TerrainPipeline.lua`)

`TerrainPipeline` consolidates terrain rendering behind a single interface and hardware depth contract:

| Pipeline | Status | Modules | Depth Mode | Depth Clear |
| -------- | ------ | ------- | ---------- | ----------- |
| `dual_grid` | **Primary** | `TerrainGrid`, `ControlMap`, `DualGridMesh`, `ShadowLightmap`, `DualGridRenderer`, `shaders/dual_grid_terrain.glsl` | `lequal` | `1.0` |
| `terrain_v2` | Deprecated fallback | `TerrainRenderer`, `TerrainBake`, `shaders/terrain.glsl` | `greater` | `0.0` |
| `legacy` | Deprecated fallback | `terrain/terrain.lua` tilemap batches | `greater` | `0.0` |

## 2. GPU Data Textures & Chunk Streaming

- **`terrain/TerrainGrid.lua`**: Authoritative per-tile biome, fixed-point elevation, slope radius, and tile flags with 32×32 dirty-chunk tracking.
- **`terrain/ControlMap.lua`**: Packs dirty 32×32 chunks into an `rgba16` (or `rgba8` fallback) GPU control texture using guarded FFI pointer writes (with `setPixel` fallback) and `replacePixels` partial uploads.
- **`terrain/DualGridMesh.lua`**: Renders visible terrain chunks using the dual-grid quad mesh aligned to `_G.IsoX`, `_G.IsoY`, and hardware depth writing (`Config.DEPTH_MODE`).
- **`terrain/ShadowLightmap.lua`**: Precomputes and updates directional horizon shadows via `shaders/shadow_raymarch.glsl`, consumed by both land and water shading in `dual_grid_terrain.glsl`.
- **SDF Transition Atlas (`DualGridRenderer:loadSdfAtlas`)**: Loads the baked signed-distance transition atlas for smooth top-2 biome blending (`TerrainTestFixtures.evaluateBlend` mirrors the shader's corner warp and top-2 biome pruning for headless verification).

## 3. Shader Uniform & Post-Processing Contracts

### `shaders/dual_grid_terrain.glsl`

- **Atmosphere & Season Uniforms**: `u_time`, `u_biomeTint`, `u_saturation`, `u_seasonTint`, `u_snowAmount`, `u_droughtAmount`, `u_shadowTint` (applied uniformly to both land and the water fast-path via shared `applyAtmosphereTint` and `applyShadowLightmap` helpers).
- **Geometry & Blending Uniforms**: `u_wRamp` (`0.50`), `u_cliffLipHeight` (`0.22`), `u_cliffAoHeight` (`0.38`), `u_controlMap`, `u_shadowLightmap`, `u_sdfAtlas`, `u_terrainArray`, `u_debugView`.

### Sprite Grounding & Post-Process Passes

- **`shaders/sprite_grounding.glsl`**: Instanced pre-pass in `objects/objects.lua` projecting directional skewed shadows (`u_sunSkew`, `u_shadowTint`, `u_shadowAlpha`) without writing to the depth buffer.
- **`shaders/main.glsl`**: Applies grounded foot tinting (`u_snowAmount`, `u_groundFootTint`) and synced world-space cloud variation (`u_cloudTex`, `u_time`).
- **`shaders/postshader.lua` + `shaders/post_grade.glsl` + `shaders/blurh.glsl` / `shaders/blurv.glsl`**: Offscreen world canvas pass executed *before* HUD/UI rendering with explicit depth-mode reset (`love.graphics.setDepthMode()`), HiDPI pixel-dimension blur sizing, GLSL ES-portable constant-bound blur loops, ACES filmic tone-mapping (`u_exposure`), seasonal 3D strip LUTs (`assets/tiles/terrain_v2_lut_{winter,spring,summer,autumn}.png`), and far-top atmospheric haze.

## 4. Debug Controls & Gameplay Invariance

- **Keybind:** Press `F7` in-game to cycle terrain debug views.
- **Console Commands:** `setTerrainDebugMode <0..5>` and `gotoTerrainBookmark <1..4>`.
- **Gameplay Invariance:** `CLIFF_DROP_THRESHOLD = 8`, walkability, pathfinding, building placement validation, and `saves/*.bin` formats remain decoupled from visual rendering changes.
