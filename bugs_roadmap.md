# Stone Kingdoms Continued — Bugs & Tech-Debt Roadmap

- **Repository:** `leocura/stone-kingdoms-continued`
- **Base Commit:** `2fe130b` (*aff CI*)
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

- [ ] **COR-01 — Depth buffer clear mismatch (`0` vs `lequal`) between `postshader.lua` and `DualGridRenderer.lua`**
  - `shaders/postshader.lua:41-44`, `states/game.lua:276-286`, `terrain/DualGridRenderer.lua:284`, `terrain/TerrainConfig.lua:65`: Clear depth to `1.0` when `lequal` depth testing is active.
- [ ] **COR-04 — GLSL `int <= float` loop comparison in blur shaders**
  - `shaders/blurh.glsl:7`, `shaders/blurv.glsl:7`: Change `extern float steps` to `extern int steps = 2;` or cast `float(i) <= steps`.
- [ ] **ARC-02 — Three coexisting terrain rendering pipelines with divergent depth conventions**
  - `terrain/terrain.lua`, `terrain/TerrainRenderer.lua` + `TerrainBake.lua`, and `terrain/DualGridRenderer.lua` + `TerrainGrid.lua`: Unify terrain interface/depth contract and retire superseded renderers once Dual-Grid reaches parity.
- [ ] **PRF-02 — Dual-Grid fragment cost (`raymarchTerrace` + `gl_FragDepth`) and pre-parallax UV derivatives**
  - `shaders/dual_grid_terrain.glsl:375-432, 633-634, 646-648`: Profile integrated-GPU fill-rate, evaluate tile min/max height culling or depth pre-pass, and fix post-parallax UV derivatives.
- [ ] **PRF-03 — Per-frame shader uniform tables, closures, and `pcall` churn**
  - `terrain/DualGridRenderer.lua:213-280`, `terrain/TerrainRenderer.lua:1266-1282`, `shaders/postshader.lua:128-144`: Cache static uniforms behind dirty flags, reuse tables, and validate uniform presence once at load.
- [ ] **PRF-04 — `ControlMap` full-texture fallback on edge chunks and 0-based non-FFI table**
  - `terrain/ControlMap.lua:64-68, 183-190`: Use sub-region `replacePixels` for edge chunks and 1-based indexing in the non-FFI fallback.

## Controllers, Economy & Core Gameplay

- [ ] **COR-08 — Core controller logic bugs (`MissionController`, `TimeController`, `DestructionController`, `ArrowController`)**
  - `MissionController.lua:12-15, 33-34, 197, 214, 231-232, 249-250`: Reset `goldFromTax`/`goldFromTrade` in `initialize()` and fix `>=` off-by-one target checks.
  - `TimeController.lua:128-132, 207`: Call `self:setMonth(month)` in `setCurrentDate()` and preserve timer overshoot.
  - `DestructionController.lua:341, 403-419`: Change `and` to `or` in drag-demolition check and deduplicate multi-tile structure removal/refunds.
  - `ArrowController.lua:406-408, 432, 513-516, 674, 684`: Clamp `getVerticalSpriteIndex()` to `1..9`, fix `self._hsp` typo, guard `nil` factions in `isHostileFaction`, and bound/re-register knockback.
- [ ] **COR-09 — Medium controller, entity, and state edge cases**
  - `ReligionController.lua:88, 93, 120-125` (`0/0` NaN, skipped `isBuildingBlessable`, deserialize duplication), `AleController.lua:86` (`0/0` NaN), `PopularityController.lua:13` (`moodFactor` vs `moodFoodFactor`).
  - `JobController.lua:42-48, 60-61` (forward `table.remove`, negative `requestedWorkers`), `objects/objects.lua:175-177, 189, 197-199, 268, 834-836`.
  - Non-square map Y-axis bugs in `misc.lua:32, 42-44`, `objects/State.lua:390, 413`, `objects/objects.lua:403`, `objects/buildings.lua:167, 169, 202, 204`.
  - Non-atomic stock removal / deserialize list clearing in `StockpileController.lua:74-91`, `FoodController.lua:64-110, 123-139`, `WeaponController.lua:53-70, 98-116`.
  - Edge cases in `Unit.lua:152-153, 163, 194, 251-254, 295-298, 529`, `BuildController.lua:196, 206-207, 484, 505-514`, `TaxController.lua:98, 104, 116-145`, `RationController.lua:13, 481, 485`, `PathController.lua:132, 140, 153-166`, `BuildingManager.lua:191-192`, `SaveManager.lua:128-145, 250-269`, `LanguageController.lua:90-97`, and `terrain/terrain.lua:1308-1425`.
- [ ] **COR-10 — Startup, config, and minor runtime defects**
  - `states/splash_screen.lua:74` (LÖVE 0.10 `255` color range), `states/game.lua:74` (`"map_Fernhaven"` vs `"map_fernhaven"` Linux casing), `main.lua:97-101, 177` (`love.quit` recursion & FPS zero-division), `conf.lua:25-47` (`_G.arg` mutation), `config_file.lua:94-115` (`"soud.*"` typos & unvalidated `master`), `SmokeLoop.lua:41-43` (ignores `dt`).
- [ ] **PRF-01 — `O(N²)` combatant scan and per-hit `pcall(require, ...)` in `Soldier.lua`**
  - `objects/Units/Soldier.lua:69, 191, 286-317, 519`: Add spatial chunk bucketing for hostile scans, hoist `SiegeEngine` require, and reuse sound lookup tables.
- [ ] **PRF-05 — Hot-path table/RNG/quad allocations and inner-loop `pcall`s**
  - `objects/Units/Unit.lua:518-521, 563-566`, `terrain/terrain.lua:917, 953-960`, `terrain/TerrainRenderer.lua:278-287`, `terrain/TerrainBake.lua:83-88`.

## Security, Serialization & Saves

- [ ] **SEC-01 — Arbitrary metatable deserialization in `libraries/bitser.lua`**
  - `libraries/bitser.lua:32, 351-355`: Default `includeMetatables = false` (or enforce class allowlist) and consume skipped metatable payloads cleanly so stream framing stays aligned.
- [ ] **SEC-02 — Pre-check LZ4 decompression bomb in `libraries/bitser.lua`**
  - `libraries/bitser.lua:478-484`: Enforce compressed/frame size bounds before calling `love.data.decompress`.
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

- [x] **ARC-01 — Global `_G` singleton coupling (~2,154 references) and load-time snapshots** *(Tackled in `arc01_game_context_and_snapshot_cleanup.patch` on base `2fe130b`)*
  - Introduced `objects/GameContext.lua` with an explicit service registry, Strangler Fig `_G` mirror/override compatibility (`mirrorGlobals = true`) plus strict isolated mode (`mirrorGlobals = false, fallbackToGlobals = false`), lifecycle `reset()`, and an authoritative ordered `CONTROLLER_MANIFEST`.
  - Unified controller bootstrapping in `states/game.lua` and `states/test.lua` through `GameContext:bootstrapControllers()`.
  - Migrated `objects/Controllers/PopularityController.lua` to `GameContext` injection (`initialize(ctx)` / `bindContext(ctx)`), removing its crashy load-time `_G.TaxController` dereference and preserving bound `ctx` across re-initializations.
  - Eliminated load-time `_G` snapshots in `misc.lua` (`IsoX`/`IsoY`/`tileWidth`/`tileHeight`), `objects/objects.lua` (live-resolving `chunk`/`active` via metatable + dynamic dimensions + nil-safe `_G.state` guard), `objects/Object.lua`, `objects/Controllers/BuildController.lua`, `objects/Controllers/DebugView.lua`, and `objects/Controllers/HighlightView.lua`.
  - Added 11 regression specs in `spec/game_context_spec.lua` (registered in `spec/objects_spec.lua`, 850 passing specs total) and expanded `.github/workflows/ci.yml` `luacheck` gate to 106 clean files (0 warnings / 0 errors).
- [ ] **ARC-03 — Eager GPU/audio resource allocation at `require` time**
  - `ArrowController.lua:7-13`, `shaders/postshader.lua:26-28`, `sounds/music.lua:14-56`: Lazy-load images, canvases, and audio streams on first use or explicit `init()`.
- [ ] **ARC-04 — Blind `pairs(data)` deserialization in legacy controllers**
  - `TimeController.lua:49-51`, `TaxController.lua:60-62`, `PopularityController.lua:39-41`, `RationController.lua:138-140`, `BuildController.lua:100-102`: Extract and apply a shared schema-validated deserialization helper.
- [ ] **ARC-05 — Hardcoded 76-line Alias exclusion chain and silent shader uniform `pcall`s**
  - `objects/Object.lua:223-299`, `objects/objects.lua:621-699`, `states/game.lua:38, 56`: Replace class-name chain with `class.IS_ALIAS = true` and log uniform errors once per name.
- [ ] **MNT-02 — 1,072 unchecked `luacheck` warnings across 412 non-vendored files**
  - `.luacheckrc`, `.editorconfig:14`: Align `max_line_length = 200` and enforce undefined-global/shadow checks (`11x`/`12x`/`14x`) repo-wide in CI.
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
