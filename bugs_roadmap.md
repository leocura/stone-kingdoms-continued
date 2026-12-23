# Stone Kingdoms Continued — Bugs & Tech-Debt Roadmap

- **Repository:** `leocura/stone-kingdoms-continued`
- **Base Commit:** `9c2a5af` (*cor 8, arc 4, prf 1*)
- **Order:** Non-prioritized checklist grouped by subsystem (no priority ranking implied)
- **Status Legend:** `[x]` Tackled · `[ ]` Open

## Entity Classes & Shared Mixins

- [x] **MNT-01 — Entity class deduplication across rally-spot buildings, storage-pile structures, and crop farmers** *(Committed in `047ad77`)*
  - Extracted `objects/Mixins/RallySpotMixin.lua` and wired `Barracks`, `StoneBarracks`, `Cathedral`, `EngineersGuild`, and `TunnelersGuild`.
  - Extracted `objects/Mixins/StoragePileMixin.lua` and wired `Stockpile`, `Granary`, and `Armoury`.
  - Extracted `objects/Mixins/CropFarmerMixin.lua` and wired `WheatFarmer` and `HopsFarmer`.
  - Added 19 regression specs in `spec/entity_mixins_spec.lua` (registered in `spec/objects_spec.lua`); 0 `luacheck` warnings across all 14 files.
- [x] **COR-02 — Storage pile `.key` corruption on `table.remove` in `Stockpile`, `Granary`, and `Armoury`** *(Committed in `047ad77`)*
  - Re-indexes `.key` on shifted entries after removal (both on pile depletion and `Armoury:destroy()`), fixes `Armoury:take()` copy-pasted `1..9` loop OOB crash, restores `notFull` counters in fallback `take()`, removes duplicate `StockpileAlias`, and adds nil guard in `Granary:exitHover()`.
- [x] **COR-03 — Local-coordinate `isWalkable(xx, yy)` & unbounded `getNextFreeSpot` recursion in `Barracks`, `StoneBarracks`, `Cathedral`, `EngineersGuild`, `TunnelersGuild`** *(Committed in `047ad77`)*
  - Checks global coordinates `(self.gx + xx, self.gy + yy)`, bounds `getNextFreeSpot()` to a single re-scan returning `nil` when all spots are blocked, and serializes/restores `Cathedral.freeArmySpots`.
- [x] **COR-06 — Inverted diagonal speed (`* 1.414`), `self.gy` double-assignment, and animation typos in `WheatFarmer` and `HopsFarmer`** *(Committed in `047ad77`)*
  - Uses `straightWalkSpeed / math.sqrt(2)`, fixes `anchorWorkPosition()` to assign both `self.gx` and `self.gy`, fixes `hoeLandGetAnim()` Northeast/Southeast matching and `GATHER_HOE_NORTHEAST`, and fixes `scytheLandGetAnim()` North transition.
- [ ] **COR-05 — `Quarry` animation overwrite, partial `destroy()`, and deserialization offset mismatch**
  - `objects/Structures/Quarry.lua:34-35, 59-60, 462-466, 480-481, 562-563, 717-721`: `ANIM_PULLER_PART2 = "puller_part1"` overwrites part 1; `destroy()` loops `0..4` instead of `0..5`; `QuarryStack.static:deserialize` omits `-16` / `+5*16-8` offsets.
- [ ] **COR-07 — Unbounded `repeat ... until` walkability loop in `DeerHerds`**
  - `objects/Herds/DeerHerds.lua:124-133`: Add an iteration cap so stranded herds cannot hang the main thread.

## Rendering, Shaders & Terrain

- [x] **COR-01 — Depth buffer clear mismatch (`0` vs `lequal`) between `postshader.lua` and `DualGridRenderer.lua`** *(Tackled in `sec01_sec02_arc02_hardening.patch` on base `9c2a5af`, unified with `ARC-02`)*
  - Updated `love.postshader.setBuffer(path, depthClear)` in `shaders/postshader.lua` to accept an explicit `depthClear` value and default to `TerrainPipeline:getDepthClearValue(_G.state)` (`1.0` when `lequal` / Dual-Grid is active, `0.0` for `greater` backends).
  - Updated `states/game.lua` to pass `depthContract.depthClearValue` into `love.postshader.setBuffer("render", depthContract.depthClearValue)`.
- [ ] **COR-04 — GLSL `int <= float` loop comparison in blur shaders**
  - `shaders/blurh.glsl:7`, `shaders/blurv.glsl:7`: Change `extern float steps` to `extern int steps = 2;` or cast `float(i) <= steps`.
- [x] **ARC-02 — Three coexisting terrain rendering pipelines with divergent depth conventions** *(Tackled in `sec01_sec02_arc02_hardening.patch` on base `9c2a5af`)*
  - Added `terrain/TerrainPipeline.lua` as the single authoritative facade and hardware depth contract unifying `"dual_grid"` (`lequal`, clear `1.0`, primary), `"terrain_v2"` (`greater`, clear `0.0`, deprecated Pass C9 fallback), and `"legacy"` (`greater`, clear `0.0`, deprecated tilemap fallback).
  - Routed `states/game.lua` (update, draw, post-grade gating, `postshader.setBuffer` depth clear, `toggleTerrainRenderer`, and new `setTerrainPipeline` console command), `objects/objects.lua` (sprite/shadow depth modes, grounding shader gating, shadow lightmap lookup, billboard depth bias), `objects/State.lua` (teardown clearing both `TerrainRenderer` and `DualGridRenderer`), and `objects/Environment/Iron.lua` + `Stone.lua` (deposit rendering ownership) through `TerrainPipeline`.
  - Added `getDepthMode()` / `getDepthClearValue()` self-declaration methods to `terrain/DualGridRenderer.lua` and `terrain/TerrainRenderer.lua`, marked `TerrainRenderer.lua` and `terrain/terrain.lua` as deprecated fallback backends, updated `spec/pass_c1_terrain_renderer_spec.lua` draw-order verification, and added 7 regression specs in `spec/terrain_pipeline_spec.lua` (registered in `spec/objects_spec.lua`).
- [ ] **PRF-02 — Dual-Grid fragment cost (`raymarchTerrace` + `gl_FragDepth`) and pre-parallax UV derivatives**
  - `shaders/dual_grid_terrain.glsl:375-432, 633-634, 646-648`: Profile integrated-GPU fill-rate, evaluate tile min/max height culling or depth pre-pass, and fix post-parallax UV derivatives.
- [ ] **PRF-03 — Per-frame shader uniform tables, closures, and `pcall` churn**
  - `terrain/DualGridRenderer.lua:213-280`, `terrain/TerrainRenderer.lua:1266-1282`, `shaders/postshader.lua:128-144`: Cache static uniforms behind dirty flags, reuse tables, and validate uniform presence once at load.
- [ ] **PRF-04 — `ControlMap` full-texture fallback on edge chunks and 0-based non-FFI table**
  - `terrain/ControlMap.lua:64-68, 183-190`: Use sub-region `replacePixels` for edge chunks and 1-based indexing in the non-FFI fallback.

## Controllers, Economy & Core Gameplay

- [x] **COR-08 — Core controller logic bugs (`MissionController`, `TimeController`, `DestructionController`, `ArrowController`)** *(Committed in `9c2a5af`)*
  - `MissionController.lua`: Reset module-level `goldFromTax` and `goldFromTrade` in both `initialize()` and `setMissionState()`, nil-guarded bus event deltas, and fixed off-by-one target completion checks (`current >= taskValue`) across resource, gold, `goldTax`, and `goldTrade` goals.
  - `TimeController.lua`: Updated `setCurrentDate(month, year)` to normalize `month` and set both `self.month` and `self.currentMonth`, and preserved timer overshoot (`self.timer = math.max(0, self.timer - TIME_INTERVAL)`) across monthly ticks.
  - `DestructionController.lua`: Fixed drag-demolition check (`prevGX ~= gx or prevGY ~= gy`), deduplicated multi-tile structure `destroy()` calls, ensured `BuildingManager:remove(structure)` runs once per structure, and issued integer (`math.floor(q / 2)`) refunds once per demolition.
  - `ArrowController.lua`: Clamped `getVerticalSpriteIndex()` to `1..9` with NaN guard, fixed `self._hsp` typos to `self.hsp` with early return on impact (stopping post-impact drift), guarded `nil`/neutral factions in `isHostileFaction()`, and bounded `applyDefaultKnockback()` to upper map dimensions with chunk/spatial-index re-registration.
  - Added 10 regression specs in `spec/cor08_controllers_spec.lua` (registered in `spec/objects_spec.lua`).
- [x] **COR-09 — Medium controller, entity, and state edge cases** *(Committed in `be6b01e`)*
  - Fixed `0/0` NaN and coverage counting in `ReligionController.lua` (guards `numberOfBuildingsToBless == 0`, enforces `isBuildingBlessable` on blessed count, clears `alreadyBlessing` on `deserialize`) and `AleController.lua` (guards `population <= 0`); confirmed `PopularityController.lua` already reads `moodFoodFactor` cleanly from `fa730f4`.
  - Fixed `JobController.lua` (reverse-order `table.remove` loop, clamped `requestedWorkers >= 0`), `BuildingManager.lua` (empty-table guard before `math.random(1, keyCount)`), `objects/objects.lua` (snapshot-then-destroy in `removeObjectAt`, dynamic `chunkWidth`/`chunkHeight` bounds in `removeObjectFromClassAtGlobal`, removed duplicate `Object.destroy` and moved `Object.destroy(self)` into `objects/Environment/Tree.lua`, preserved class name in `objectFromSubclassAtGlobal` error, nil-guarded `unregisterAnimatedEntity`).
  - Fixed non-square map Y-axis calculations across `misc.lua`, `objects/State.lua`, `objects/buildings.lua`, and `objects/Units/Unit.lua` (`chunksHigh` / `chunkHeight`).
  - Hardened atomic pile-quantity pre-checks in `StockpileController.lua`, `FoodController.lua`, and `WeaponController.lua`, and cleared `self.list` on `deserialize()` in `FoodController.lua` and `WeaponController.lua`.
  - Fixed `Unit.lua` (`previousFx/Fy` comparison order, `updatePosition()` before `startx/starty` in both rescue loops, nil-guarded `walkingHeightmap`), `BuildController.lua` (bounds check before `heightmap` indexing, dynamic map dimensions in `build()`, removed duplicate `onBuildCallback`), `TaxController.lua` (`getWorkers()` bribe affordability check, closed `50..51` `autoTax` deadband), `RationController.lua` (reset `curFood` in `initialize()`, use pause-aware `_G.dt` for granary hover timers), `PathController.lua` (clear `onPathFoundCallbacks` on `invalidateCache()`, nil-guard late UUID replies, return defensive copy from `getPath()`), `SaveManager.lua` (avoid mutating `_G.state.newGame` on missing save, wrap/fallback in `getNextFreeName()`), `LanguageController.lua` (graceful `ENG` fallback in `loadLanguage()`), and `terrain/terrain.lua` (`for I = 0, 8` with local `offsetX`/`offsetY`).
  - Added 21 regression specs in `spec/cor09_edge_cases_spec.lua` (registered in `spec/objects_spec.lua`) and updated `spec/pass3_hardening_spec.lua` for `LanguageController` fallback.
- [ ] **COR-10 — Startup, config, and minor runtime defects**
  - `states/splash_screen.lua:74` (LÖVE 0.10 `255` color range), `states/game.lua:74` (`"map_Fernhaven"` vs `"map_fernhaven"` Linux casing), `main.lua:97-101, 177` (`love.quit` recursion & FPS zero-division), `conf.lua:25-47` (`_G.arg` mutation), `config_file.lua:94-115` (`"soud.*"` typos & unvalidated `master`), `SmokeLoop.lua:41-43` (ignores `dt`).
- [x] **PRF-01 — `O(N²)` combatant scan and per-hit `pcall(require, ...)` in `Soldier.lua`** *(Committed in `9c2a5af`)*
  - Added `objects/CombatSpatialIndex.lua` (16×16 tile spatial buckets with integer-packed cell keys, O(1) insert/move/swap-remove, and zero-allocation radius queries) and wired it into `objects/State.lua` (`registerCombatant`, `unregisterCombatant`, `updateCombatantPosition`), `Soldier.lua`, `Lord.lua`, `Unit.lua`, `objects/objects.lua`, and `ArrowController.lua` splash queries.
  - Replaced linear combatant scanning in `Soldier:findNearestHostile()` with localized spatial-bucket queries (auto-rebuilding on direct `_G.state.combatants` mutations for full compatibility), hoisted `SiegeEngine` lookup into a lazy-once module cache, reused a scratch array in `playSoundList()`, and memoized directional animation keys in `getDirectionalAnimation()`.
  - Added 5 regression specs in `spec/prf01_combat_spatial_spec.lua` (registered in `spec/objects_spec.lua`).
- [ ] **PRF-05 — Hot-path table/RNG/quad allocations and inner-loop `pcall`s**
  - `objects/Units/Unit.lua:518-521, 563-566`, `terrain/terrain.lua:917, 953-960`, `terrain/TerrainRenderer.lua:278-287`, `terrain/TerrainBake.lua:83-88`.

## Security, Serialization & Saves

- [x] **SEC-01 — Arbitrary metatable deserialization in `libraries/bitser.lua`** *(Tackled in `sec01_sec02_arc02_hardening.patch` on base `9c2a5af`)*
  - Changed default `includeMetatables` to `false` (added `bitser.isIncludingMetatables()` and `bitser.setMetatableValidator(fn)` allowlist hook).
  - Always drains/consumes tag `253` metatable payloads during deserialization so byte framing and `seen` back-reference indices remain aligned when metatables are disabled, without attaching arbitrary metatables; added a 128-level recursion depth cap (`MAX_DESERIALIZE_DEPTH`) to block stack-overflow payloads.
  - Preserved registered class deserialization (`bitser.registerClass` / tag `242`) and added 6 regression specs in `spec/bitser_security_spec.lua`.
- [x] **SEC-02 — Pre-check LZ4 decompression bomb in `libraries/bitser.lua`** *(Tackled in `sec01_sec02_arc02_hardening.patch` on base `9c2a5af`)*
  - Enforced `MAX_COMPRESSED_SIZE` (256 MiB default, configurable via `setMaxCompressedSize`) and pre-validated LÖVE's 4-byte little-endian uncompressed size header (`inspectLZ4UncompressedSize`) against `MAX_DECOMPRESSED_SIZE` (plus truncated `< 4`-byte and zero-length payload checks) **before** invoking `love.data.decompress("data", "lz4", serializedData)`.
  - Added 5 regression specs in `spec/bitser_security_spec.lua` verifying `love.data.decompress` is never invoked on crafted LZ4 bombs, truncated headers, zero-length headers, or oversized compressed inputs, while legitimate compressed/uncompressed round-trips succeed.
- [ ] **SEC-03 — Missing nil/NaN/bounds guards in `bitser` tag handlers and unguarded `CampaignData.bin` load**
  - `libraries/bitser.lua:348-349, 364-384, 387`, `objects/Controllers/MissionController.lua:321`: Add tag validation and wrap `CampaignData.bin` load in `pcall` + schema checks.
- [ ] **SEC-04 — `SaveManager:copy()` omits `pcall` and FFI type validator**
  - `objects/Controllers/SaveManager.lua:230`, `objects/Controllers/ErrorHandler.lua:29`: Copy save files as raw bytes via `love.filesystem.read`/`write` instead of round-tripping through `bitser`.
- [ ] **SEC-05 — Unvalidated dynamic `require` / locale paths**
  - `objects/Controllers/MissionController.lua:83`, `WaveController.lua:246`, `LanguageController.lua:55`: Validate module and locale identifiers against strict allowlists.
- [ ] **SEC-06 — Disabled TLS certificate verification in Raven HTTPS sender**
  - `libraries/raven/senders/luasocket.lua:18-28, 44-64, 78-97`: Enable `verify_ssl = true` with a verified CA bundle when Sentry is enabled.
- [ ] **SEC-07 — Unnecessary global `ffi`, unconditional `lurker.init()` / `prof.connect()`, and active debug helpers**
  - `global.lua:20-23`, `main.lua:11`, `lurker.lua:72, 259`, `states/game.lua:417-420`, `states/start_menu.lua:8-17`: Gate dev tools and `lurker`/`jprof` behind debug flags; keep `ffi` module-local.

## Architecture & Code Health

- [x] **ARC-01 — Global `_G` singleton coupling (~2,154 references) and load-time snapshots** *(Committed in `fa730f4`)*
  - Introduced `objects/GameContext.lua` with an explicit service registry, Strangler Fig `_G` mirror/override compatibility (`mirrorGlobals = true`) plus strict isolated mode (`mirrorGlobals = false, fallbackToGlobals = false`), lifecycle `reset()`, and an authoritative ordered `CONTROLLER_MANIFEST`.
  - Unified controller bootstrapping in `states/game.lua` and `states/test.lua` through `GameContext:bootstrapControllers()`.
  - Migrated `objects/Controllers/PopularityController.lua` to `GameContext` injection (`initialize(ctx)` / `bindContext(ctx)`), removing its crashy load-time `_G.TaxController` dereference and preserving bound `ctx` across re-initializations.
  - Eliminated load-time `_G` snapshots in `misc.lua`, `objects/objects.lua`, `objects/Object.lua`, `objects/Controllers/BuildController.lua`, `objects/Controllers/DebugView.lua`, and `objects/Controllers/HighlightView.lua`.
  - Added 11 regression specs in `spec/game_context_spec.lua` (registered in `spec/objects_spec.lua`) and expanded `.github/workflows/ci.yml` `luacheck` gate to 106 clean files.
- [ ] **ARC-03 — Eager GPU/audio resource allocation at `require` time**
  - `ArrowController.lua:7-13`, `shaders/postshader.lua:26-28`, `sounds/music.lua:14-56`: Lazy-load images, canvases, and audio streams on first use or explicit `init()`.
- [x] **ARC-04 — Blind `pairs(data)` deserialization in legacy controllers** *(Committed in `9c2a5af`)*
  - Extracted `objects/SchemaDeserialize.lua` with strict allowlist-only key application, finite-number checks, `min`/`max` clamping, modular wrapping (`wrapMin`/`wrapMax`), integer flooring, enum validation, and `preserveOnMissing`.
  - Migrated all 5 remaining blind `pairs(data)` controllers (`TimeController.lua`, `TaxController.lua`, `PopularityController.lua`, `RationController.lua`, and `BuildController.lua`) onto explicit schemas with non-table fallback and unknown-key rejection.
  - Added 7 regression specs in `spec/arc04_schema_deserialize_spec.lua` (registered in `spec/objects_spec.lua`) and expanded the strict 0-warning CI `luacheck` gate in `.github/workflows/ci.yml` from 115 to 127 files (now **132 files** after `sec01_sec02_arc02_hardening.patch`).
- [ ] **ARC-05 — Hardcoded 76-line Alias exclusion chain and silent shader uniform `pcall`s**
  - `objects/Object.lua:223-299`, `objects/objects.lua:621-699`, `states/game.lua:38, 56`: Replace class-name chain with `class.IS_ALIAS = true` and log uniform errors once per name.
- [x] **MNT-02 — 1,072 unchecked `luacheck` warnings across 412 non-vendored files** *(Committed in `be6b01e`)*
  - Aligned `.luacheckrc` `max_line_length = 200` with `.editorconfig:14` and declared the `math.round` global extension.
  - Audited and resolved all 196 `W11x`/`W12x`/`W13x`/`W14x` (undefined/mutated/unused globals) and `W4xx` (variable/argument/upvalue shadowing) warnings across all 424 non-vendored Lua files — including real defects like bare `dt` in `CameraController.lua`, global `_` writes in `DebugView.lua` and `Unit.lua`, bare `chunksWide`/`chunksHigh` in `terrain/terrain.lua`, bare `anim`/`class`/`indexQuads`/`IsoToScreen*`/`BuildingManager`/`objectAt*` across controllers/structures/units/UI, and shadowing across 11 `objects/Animations/*.lua`, 6 structures, `Peasant.lua`, `objects/objects.lua`, `level_2_castle.lua`, settings UI, and `terrain/terrain.lua`.
  - Added a repo-wide CI enforcement step (`luacheck . --exclude-files 'busted/*' 'libraries/*' --only 11 12 13 14 41 42 43` — **0 warnings / 0 errors across 432 files**) and expanded the strict 0-warning CI subset in `.github/workflows/ci.yml` from 106 to 115 files (now **132 files**).
- [ ] **MNT-03 — Stale tracked patches, unused vendored libraries, orphan locale, and README link drift**
  - Remove `pass_c9_2_object_vertid_fix.patch`, untrack `archive/patches/*`, remove unused `libraries/MessagePack.lua` & `libraries/patchy/`, resolve `csk.yaml`, and fix `README.md:48, 58` links.

## Testing, CI & Operations

- [ ] **TST-01 — 3 failing specs in `spec/orchard_spec.lua` breaking CI on HEAD**
  - `spec/orchard_spec.lua:89, 93-97, 100, 118`: Verify `OrchardFarmer` transitions and fix test assertions and `farm.state == 0` loop termination.
- [ ] **TST-02 — `SIGABRT: double free or corruption (!prev)` on teardown under `SDL_VIDEODRIVER=dummy`**
  - Audit `libraries/pathfinding_thread.lua` FFI allocations and `states/test.lua:74` exit sequence under `valgrind`/ASan.
- [x] **TST-03 — Narrow 19-file CI lint subset, low critical-path spec coverage, and fixed `sleep(0.4)`** *(Committed in `2fe130b`)*
  - Replaced `love.timer.sleep(0.4)` in `states/test.lua` with bounded thread-ready polling (`test.waitForPathfindingThreads`) backed by a `pathfindingReady1`/`pathfindingReady2` channel handshake in `libraries/pathfinding_thread.lua` and channel cleanup in `objects/State.lua`.
  - Added 45 critical-path Busted specs across 5 new suites (`spec/save_manager_spec.lua`, `spec/path_controller_spec.lua`, `spec/unit_lifecycle_spec.lua`, `spec/keybind_manager_spec.lua`, `spec/terrain_bake_spec.lua`), registered in `spec/objects_spec.lua`.
  - Expanded `.github/workflows/ci.yml` `luacheck` gate from 19 files to 104 clean Lua files (0 warnings / 0 errors).
- [ ] **OPS-01 — Unused GPL-3.0+ library inside Apache-2.0 repo and incomplete `ATTRIBUTION.md`**
  - Delete unused `libraries/lua-star.lua` and document all remaining vendored libraries in `ATTRIBUTION.md`.
- [ ] **OPS-02 — Broken/drifted `.gitlab-ci.yml` and missing GitHub Actions packaging jobs**
  - `.gitlab-ci.yml:20-56`, `.github/workflows/ci.yml:16-39`: Retire or repair `.gitlab-ci.yml`, pin tool versions, and consolidate CI/CD on GitHub Actions.
- [ ] **OPS-03 — Obsolete LÖVE 0.10.2 `.deb`s, unprovenanced `https.dll`/`https.so`, unpinned `requirements.txt`, incomplete `.gitattributes`**
  - Delete `libraries/love/*.deb`, document/build-pin `https.dll` and `libraries/linux/https.so`, pin `scripts/requirements.txt`, and complete `.gitattributes`.
- [ ] **OPS-04 — Repo binary bloat (~690 MB shallow) and missing local crash logs when Sentry is disabled**
  - Evaluate Git LFS for large binary assets and add local crash log writing in `ErrorHandler.lua` when Sentry is off.
