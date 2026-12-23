# Stone Kingdoms Continued — Bugs & Tech-Debt Roadmap

- **Repository:** `leocura/stone-kingdoms-continued`
- **Base Commit:** `8dfab33` (*hardening*)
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
- [x] **COR-05 — `Quarry` animation overwrite, partial `destroy()`, and deserialization offset mismatch** *(Committed in `8dfab33`)*
  - Fixed `ANIM_PULLER_PART2 = "puller_part2"` in `objects/Structures/Quarry.lua` so `an[ANIM_PULLER_PART1]` (19 frames) is no longer overwritten and `QuarryPuller.static:deserialize` properly restores `pullerCallback_2`.
  - Updated `Quarry:destroy()` to remove `QuarryAlias` across the full `0..WIDTH-1` × `0..LENGTH-1` (`0..5` × `0..5`) footprint instead of `0..4`.
  - Shared `STACK_OFFSET_X` (`-5`) and `STACK_OFFSET_Y` (`-33`) between `QuarryStack:initialize` and `QuarryStack.static:deserialize` (also serializing `offsetX`/`offsetY` with legacy fallback), resolved the 2 remaining `luacheck` warnings in `Quarry.lua`, and added `objects/Structures/Quarry.lua` to the strict CI lint gate.
  - Added 3 regression specs in `spec/cor05_cor10_prf04_sec05_spec.lua`.
- [x] **COR-07 — Unbounded `repeat ... until` walkability loop in `DeerHerds`** *(Tackled in `remaining_issues_closure.patch` on base `8dfab33`)*
  - Bounded `DeerHerds:moveHerd(herd, maxAttempts)` in `objects/Herds/DeerHerds.lua` with `MAX_MOVE_ATTEMPTS = 50` and map-bounds checks, resetting `waitTimer = 0` and returning `false` when a herd is stranded so the main thread can never hang.
  - Removed unused `Bear` require and unused loop variables, added `objects/Herds/DeerHerds.lua` to the strict CI lint gate (0 warnings), and added regression specs in `spec/remaining_issues_spec.lua`.

## Rendering, Shaders & Terrain

- [x] **COR-01 — Depth buffer clear mismatch (`0` vs `lequal`) between `postshader.lua` and `DualGridRenderer.lua`** *(Committed in `53814fc`, unified with `ARC-02`)*
  - Updated `love.postshader.setBuffer(path, depthClear)` in `shaders/postshader.lua` to accept an explicit `depthClear` value and default to `TerrainPipeline:getDepthClearValue(_G.state)` (`1.0` when `lequal` / Dual-Grid is active, `0.0` for `greater` backends).
  - Updated `states/game.lua` to pass `depthContract.depthClearValue` into `love.postshader.setBuffer("render", depthContract.depthClearValue)`.
- [x] **COR-04 — GLSL `int <= float` loop comparison in blur shaders** *(Tackled in `remaining_issues_closure.patch` on base `8dfab33`)*
  - Updated `shaders/blurh.glsl` and `shaders/blurv.glsl` to compare `float(i) <= steps` and multiply offsets by `float fi = float(i)` so strict GLSL/OpenGL ES drivers do not reject implicit `int`/`float` comparisons or arithmetic.
  - Added shader source regression checks in `spec/remaining_issues_spec.lua`.
- [x] **ARC-02 — Three coexisting terrain rendering pipelines with divergent depth conventions** *(Committed in `53814fc`)*
  - Added `terrain/TerrainPipeline.lua` as the single authoritative facade and hardware depth contract unifying `"dual_grid"` (`lequal`, clear `1.0`, primary), `"terrain_v2"` (`greater`, clear `0.0`, deprecated Pass C9 fallback), and `"legacy"` (`greater`, clear `0.0`, deprecated tilemap fallback).
  - Routed `states/game.lua`, `objects/objects.lua`, `objects/State.lua`, and `objects/Environment/Iron.lua` + `Stone.lua` through `TerrainPipeline`.
  - Added `getDepthMode()` / `getDepthClearValue()` self-declaration methods to `terrain/DualGridRenderer.lua` and `terrain/TerrainRenderer.lua`, and added 7 regression specs in `spec/terrain_pipeline_spec.lua`.
- [x] **PRF-02 — Dual-Grid fragment cost (`raymarchTerrace` + `gl_FragDepth`) and pre-parallax UV derivatives** *(Committed in `d0130bf`)*
  - Added `VertexElevBounds` (`float[2]`) to `terrain/DualGridMesh.lua` with `computeChunkElevationBounds()` computing exact conservative `[minH, maxH]` over each chunk's isometric column ray footprint (plus NW/SE neighbor propagation on dirty edits and full refresh when global elevation range expands).
  - Updated `shaders/dual_grid_terrain.glsl` to intersect global elevation bounds with `v_chunkElevBounds`, giving flat chunks (`span <= 0.001`) a fast path that skips all 24 raymarch steps and 5 binary-search iterations, skipping impossible water checks when `localMinH >= u_waterHeight`, and skipping binary search when `hiH - loH <= 1e-4`.
  - Fixed post-parallax UV derivatives in `shaders/dual_grid_terrain.glsl` (`dFdx(hitUv)` / `dFdy(hitUv)` in uniform control flow right after `raymarchTerrace`, clamped to `2.5x` base derivative magnitude to avoid coarse-mip cliff silhouette halos) and verified live GLSL3 compilation in LÖVE 11.4.
  - Added 4 regression specs in `spec/prf02_prf03_arc05_spec.lua`.
- [x] **PRF-03 — Per-frame shader uniform tables, closures, and `pcall` churn** *(Committed in `d0130bf`)*
  - Added `shaders/UniformCache.lua` caching `shader:hasUniform(name)` once per uniform, skipping unchanged scalar/vector/array values, reusing pre-allocated `vec2`/`vec3` buffers (zero per-frame allocations or closures), and logging send errors once per `(shader, uniform)`.
  - Wired `UniformCache` into `terrain/DualGridRenderer.lua`, `terrain/TerrainRenderer.lua`, `shaders/postshader.lua`, and `objects/objects.lua` (eliminating per-frame `sendSafe`/`sendGround`/`sendMain` closures, vector table allocations, and per-chunk `u_chunkOrigin` table churn).
  - Added 3 regression specs in `spec/prf02_prf03_arc05_spec.lua`.
- [x] **PRF-04 — `ControlMap` full-texture fallback on edge chunks and 0-based non-FFI table** *(Committed in `8dfab33`)*
  - Replaced the full-texture `replacePixels(self.imageData)` fallback in `terrain/ControlMap.lua` with cached exact-sized edge staging `ImageData` buffers (`self.edgeStaging["<w>x<h>"]` via `getStagingForSize()`), packing directly with stride `subW` and uploading via sub-region `replacePixels(staging, 1, 1, x0, y0)` (and releasing all cached edge buffers in `clear()`).
  - Switched the non-FFI `rawBuffer` fallback to 1-based array indexing (`self.rawBase = 1`, `1..w*h*4`) with `setPixel` fallback when FFI is unavailable, and added `opts.forceLuaTable` for direct testability.
  - Added 2 regression specs in `spec/cor05_cor10_prf04_sec05_spec.lua`.

## Controllers, Economy & Core Gameplay

- [x] **COR-08 — Core controller logic bugs (`MissionController`, `TimeController`, `DestructionController`, `ArrowController`)** *(Committed in `9c2a5af`)*
  - Fixed cross-mission gold resets and off-by-one target checks in `MissionController.lua`, numeric month normalization and timer overshoot in `TimeController.lua`, axis-aligned drag-demolition and duplicate refunds in `DestructionController.lua`, and vertical sprite clamping, `self._hsp` typos, neutral faction checks, and knockback bounds in `ArrowController.lua`.
  - Added 10 regression specs in `spec/cor08_controllers_spec.lua`.
- [x] **COR-09 — Medium controller, entity, and state edge cases** *(Committed in `be6b01e`)*
  - Fixed `0/0` NaN guards in `ReligionController.lua` and `AleController.lua`, reverse-order `table.remove` in `JobController.lua`, empty-table guard in `BuildingManager.lua`, non-square map Y-axis calculations, atomic pile pre-checks in storage controllers, and edge cases in `Unit.lua`, `BuildController.lua`, `TaxController.lua`, `RationController.lua`, `PathController.lua`, `SaveManager.lua`, `LanguageController.lua`, and `terrain/terrain.lua`.
  - Added 21 regression specs in `spec/cor09_edge_cases_spec.lua`.
- [x] **COR-10 — Startup, config, and minor runtime defects** *(Committed in `8dfab33`)*
  - Fixed LÖVE 11.4 `0..1` color range (`setColor(1, 1, 1, skAlpha)`) and line-length lint in `states/splash_screen.lua`.
  - Made `"map_fernhaven"` / `"map_grasslands"` matching case-insensitive in `states/game.lua` and `objects/State.lua`.
  - Removed recursive `love.event.quit("quit", 0)` inside `love.quit()` (adding re-entrancy guard + nil-safe `state:destroy()`) and guarded zero-elapsed FPS division in `main.lua`.
  - Stopped mutating `_G.arg` mid-`ipairs` in `conf.lua` (preserving flags after `--test`, removing `--test` after the loop, and validating `--resolution`/`--fullscreen`/`--resize` arguments).
  - Validated `config.sound.master` alongside `effects`/`music`/`speech` (including NaN checks) and fixed `"soud.*"` / `"betweeen"` typos in `config_file.lua`.
  - Fixed `objects/Floats/SmokeLoop.lua:animate(dt)` to forward `dt or _G.dt` instead of `love.timer.getDelta()`.
  - Added `config_file.lua`, `states/splash_screen.lua`, and `objects/Floats/SmokeLoop.lua` to the strict CI lint gate and added 6 regression specs in `spec/cor05_cor10_prf04_sec05_spec.lua`.
- [x] **PRF-01 — `O(N²)` combatant scan and per-hit `pcall(require, ...)` in `Soldier.lua`** *(Committed in `9c2a5af`)*
  - Added `objects/CombatSpatialIndex.lua` (16×16 tile spatial buckets) and wired it into `State.lua`, `Soldier.lua`, `Lord.lua`, `Unit.lua`, `objects/objects.lua`, and `ArrowController.lua`; hoisted `SiegeEngine` require and reused scratch tables.
  - Added 5 regression specs in `spec/prf01_combat_spatial_spec.lua`.
- [x] **PRF-05 — Hot-path table/RNG/quad allocations and inner-loop `pcall`s** *(Committed in `803ef1c`)*
  - Reused `self.locationsCx`/`Cy`/`I`/`O` and `self.vertData` in-place via `resetSingleLocation()` and numeric `for` loops inside `objects/Units/Unit.lua:updatePosition()`.
  - Replaced per-tile `love.math.newRandomGenerator` and `love.graphics.newQuad` allocations in `terrain/terrain.lua` with a shared re-seeded `getSeededTileRng()` and direct reuse of existing `tileQuads` entries (also removing 3 unused local variables and updating `spec/pass_a_graphics_fixes_spec.lua` to verify the pooled seed call).
  - Eliminated inner-loop `pcall(_G.getWaterAt, gx, gy)` in `terrain/TerrainRenderer.lua` and `terrain/TerrainBake.lua` in favor of direct `map:isWaterAt(gx, gy)` + biome fallback.
  - Added 2 regression specs in `spec/arc03_prf05_sec03_sec07_spec.lua`.

## Security, Serialization & Saves

- [x] **SEC-01 — Arbitrary metatable deserialization in `libraries/bitser.lua`** *(Committed in `53814fc`)*
  - Changed default `includeMetatables` to `false` (with `isIncludingMetatables()` and `setMetatableValidator(fn)`), drained tag `253` payloads safely when disabled, added 128-level recursion depth cap (`MAX_DESERIALIZE_DEPTH`), and added 6 regression specs in `spec/bitser_security_spec.lua`.
- [x] **SEC-02 — Pre-check LZ4 decompression bomb in `libraries/bitser.lua`** *(Committed in `53814fc`)*
  - Enforced `MAX_COMPRESSED_SIZE` and pre-validated LÖVE's 4-byte little-endian uncompressed size header against `MAX_DECOMPRESSED_SIZE` before invoking `love.data.decompress`, with 5 regression specs in `spec/bitser_security_spec.lua`.
- [x] **SEC-03 — Missing nil/NaN/bounds guards in `bitser` tag handlers and unguarded `CampaignData.bin` load** *(Committed in `803ef1c`)*
  - Hardened `libraries/bitser.lua` deserialization handlers: added `validate_table_key()` (rejects `nil`/`NaN` table keys in tags `240`/`242`/`253`), `resolve_seen_ref()` (validates type/integer/NaN/bounds on small references and tag `243`), `nil`/`NaN` resource key check on tag `241`, string/registry/deserializer checks on tag `242` (preventing nil-call crashes), and `depth` propagation + `pcall` type/size validation on FFI tags `251`/`252`.
  - Added `MissionController:loadCampaignData(filePath)` in `objects/Controllers/MissionController.lua` wrapping `bitser.loadLoveFile` in `pcall` with strict schema sanitization (numeric integer keys, boolean values, safe `{}` fallback on corrupt/malformed data) and guarded `bitser.dumpLoveFile` with `pcall`.
  - Added 5 regression specs in `spec/arc03_prf05_sec03_sec07_spec.lua`.
- [x] **SEC-04 — `SaveManager:copy()` omits `pcall` and FFI type validator** *(Tackled in `remaining_issues_closure.patch` on base `8dfab33`)*
  - Refactored `SaveManager:copy()` in `objects/Controllers/SaveManager.lua` to copy `.bin` save payloads as raw bytes via `love.filesystem.read`/`love.filesystem.write` (never round-tripping untrusted save payloads through `bitser.loadLoveFile`), wrapped metadata `bitser.dumpLoveFile` in `pcall` with rollback on failure, and returned `true` or `false, err`.
  - Updated `objects/Controllers/ErrorHandler.lua` to check `SaveManager:copy()` return status, updated `spec/pass1_security_and_correctness_spec.lua`, and added regression specs in `spec/remaining_issues_spec.lua`.
- [x] **SEC-05 — Unvalidated dynamic `require` / locale paths** *(Committed in `8dfab33`)*
  - Added `MissionController.isValidMissionName(name)` with strict `^[%w_]+$` + allowlist/filesystem verification in `objects/Controllers/MissionController.lua` before `require("saves.Missions." .. name)`.
  - Added `WaveController.isValidUnitType(unitType)` with strict `^[%a][%w_]*$` + unit-class allowlist verification in `objects/Controllers/WaveController.lua` before `require("objects.Units." .. unitType)`.
  - Added `LanguageController.isValidLangCode(langCode)` with strict `^[A-Za-z]+$` + allowlist validation and `localeFolder` traversal guards (`..` / leading `/`) in `objects/Controllers/LanguageController.lua` before probing `love.filesystem.getInfo`.
  - Added 3 regression specs in `spec/cor05_cor10_prf04_sec05_spec.lua`.
- [x] **SEC-06 — Disabled TLS certificate verification in Raven HTTPS sender** *(Tackled in `remaining_issues_closure.patch` on base `8dfab33`)*
  - Enabled `verify_ssl = true` by default (`verify = "peer"`) in `libraries/raven/senders/luasocket.lua` with automatic Linux system CA bundle detection (`/etc/ssl/certs/ca-certificates.crt`, `/etc/pki/tls/certs/ca-bundle.crt`, `/etc/ssl/ca-bundle.pem`, `/etc/ssl/cert.pem`) when `cafile` is not explicitly supplied, while retaining opt-out `verify_ssl = false` and injectable `conf.factory` for unit testing.
  - Added regression specs in `spec/remaining_issues_spec.lua`.
- [x] **SEC-07 — Unnecessary global `ffi`, unconditional `lurker.init()` / `prof.connect()`, and active debug helpers** *(Committed in `803ef1c`)*
  - Removed `_G.ffi = require("ffi")` from `global.lua` and localized `local ffi = require("ffi")` inside `objects/Map.lua` (also removing an empty `else` branch so `objects/Map.lua` passes strict `luacheck`).
  - Gated `_G.prof.connect()` behind `if _G.PROF_CAPTURE` in `global.lua`, lazy-loaded `lurker` only inside `if _G.debugMode` in `main.lua`, and prevented `lurker.lua` from running `lurker.init()` directory scans on `require` when `_G.debugMode` is false.
  - Gated dev console toggles/input in `states/game.lua` and `states/start_menu.lua` plus `debug` (`lldebugger`), `addGold`, `freeBuildings`, and `unlimitedWorkers` console commands behind `_G.debugMode`.
  - Added 3 regression specs in `spec/arc03_prf05_sec03_sec07_spec.lua`.

## Architecture & Code Health

- [x] **ARC-01 — Global `_G` singleton coupling (~2,154 references) and load-time snapshots** *(Committed in `fa730f4`)*
  - Introduced `objects/GameContext.lua` with explicit service registry and `bootstrapControllers()`, migrated `PopularityController.lua`, eliminated load-time `_G` snapshots across core modules, and added 11 regression specs in `spec/game_context_spec.lua`.
- [x] **ARC-03 — Eager GPU/audio resource allocation at `require` time** *(Committed in `803ef1c`)*
  - Refactored `objects/Controllers/ArrowController.lua` to lazy-load the 144 standalone arrow images on first draw (or explicit `initResources()`), removing eager `love.graphics.newImage` calls at `require` time.
  - Refactored `shaders/postshader.lua` to lazy-allocate its 3 full-screen canvases and 3 blur/tiltshift shaders on first use (with `init()`, `isInitialized()`, `release()`, and no-op early `refreshScreenSize()`).
  - Refactored `sounds/music.lua` and `sounds/music_playlist.lua` to store track paths as plain data at `require` time and lazily open/cache streaming `Source` handles via `music.resolveSource()` on playback.
  - Added 3 regression specs in `spec/arc03_prf05_sec03_sec07_spec.lua`.
- [x] **ARC-04 — Blind `pairs(data)` deserialization in legacy controllers** *(Committed in `9c2a5af`)*
  - Extracted `objects/SchemaDeserialize.lua` and migrated `TimeController`, `TaxController`, `PopularityController`, `RationController`, and `BuildController` onto strict allowlist schemas with 7 regression specs in `spec/arc04_schema_deserialize_spec.lua`.
- [x] **ARC-05 — Hardcoded 76-line Alias exclusion chain and silent shader uniform `pcall`s** *(Committed in `d0130bf`)*
  - Tagged all 74 `*Alias` classes across `objects/` with `static.IS_ALIAS = true`, explicitly marked the 8 unserializable aliases (`FortressAlias`, `KeepAlias`, `Rock_2x2Alias`, `Rock_3x3Alias`, `Rock_4x4Alias`, `SaxonHallAlias`, `StrongholdAlias`, `WoodenKeepAlias`) with `static.unserializable = true`, and removed the 76-line hardcoded `data.className ~= "..."` exclusion chain from `objects/Object.lua`.
  - Replaced silent shader uniform `pcall`s in `objects/objects.lua` with `UniformCache` (log-once error reporting per uniform name).
  - Replaced `love.filesystem.load("objects/objects.lua")(...)` with `require("objects.objects")` in `states/game.lua` and `states/test.lua` (preserving vararg compatibility in `objects/objects.lua` and `objects/Controllers/BuildController.lua`), and added 3 regression specs in `spec/prf02_prf03_arc05_spec.lua`.
- [x] **MNT-02 — 1,072 unchecked `luacheck` warnings across 412 non-vendored files** *(Committed in `be6b01e`)*
  - Aligned `.luacheckrc` `max_line_length = 200` with `.editorconfig`, resolved all 196 `W11x`/`W12x`/`W13x`/`W14x`/`W4xx` warnings repo-wide, added the repo-wide CI enforcement step (**0 warnings / 0 errors across 437 files**), and expanded the strict 0-warning CI subset in `.github/workflows/ci.yml` to **147 files**.
- [x] **MNT-03 — Stale tracked patches, unused vendored libraries, orphan locale, and README link drift** *(Tackled in `remaining_issues_closure.patch` on base `8dfab33`)*
  - Removed all 6 stale tracked patch files under `archive/patches/*` (`pass_c9_2_object_vertid_fix.patch` was already absent on `8dfab33`) and removed the orphan `csk.yaml` locale file.
  - Audited vendored libraries: confirmed `libraries/MessagePack.lua` is actively required by `libraries/jprof.lua:23` and `libraries/patchy/` is actively required by `libraries/loveframes/skins/StoneKingdoms/skin.lua:1`, so both were retained and documented in `ATTRIBUTION.md`.
  - Fixed `README.md` CI badge URL (GitHub Actions), `main.zip` download link, `[LICENSE](LICENSE)` link, and added `[ATTRIBUTION.md](ATTRIBUTION.md)` reference.

## Testing, CI & Operations

- [x] **TST-01 — 3 failing specs in `spec/orchard_spec.lua` breaking CI on HEAD** *(Committed in `d0130bf`)*
  - Fixed `objects/Units/Unit.lua:126` (`waitingForPathTimer`) to accumulate pause-aware `_G.dt` instead of raw `love.timer.getDelta()`, which spiked with multi-second startup deltas under Xvfb and prematurely tripped the 30s pathfinding timeout (`"Going to workplace"` -> `"Go to workplace"`).
  - Updated `spec/orchard_spec.lua` to wait for pathfinding threads via `testState.waitForPathfindingThreads` in `setup()`, replaced unbounded spin loops with a bounded `stepUntil` helper that yields briefly while `"Waiting for path"`, guarded `farm.state == 1` entry before harvesting all trees, and resolved unused-local lint warnings.
  - Full CI suite (`SDL_AUDIODRIVER=dummy xvfb-run -a love . --test`) passes cleanly: **962 successes, 0 failures, 0 errors**.
- [x] **TST-02 — `SIGABRT: double free or corruption (!prev)` on teardown under `SDL_VIDEODRIVER=dummy`** *(Tackled in `remaining_issues_closure.patch` on base `8dfab33`)*
  - Root-caused the heap corruption to module-level `local toClear = {}` in `libraries/jumper/pathfinder.lua:48`: `Pathfinder:getPath()` left FFI `struct node&` references inside `toClear` until the *next* `getPath()` call, causing a use-after-free write into freed glibc heap chunks whenever `_G.nodes` was freed and reallocated between tests (e.g., `spec/fortifications_spec.lua`).
  - Moved `toClear` to per-instance `self._toClear = {}` and cleared it immediately at the end of `Pathfinder:getPath()` after `traceBackPath()` finishes; also fixed the non-square `mapw` allocation bound in `libraries/jumper/core/utils.lua:94`.
  - Hardened `libraries/pathfinding_thread.lua` (null-safe idempotent `ffi.C.free`), `objects/State.lua` (idempotent `cleanupPathfindingThreads()`), and `states/test.lua` (`busted.subscribe({ "exit" }, ...)` cleanup hook).
  - Verified with a 50-iteration LuaJIT FFI stress test, new regression specs in `spec/remaining_issues_spec.lua`, and back-to-back full suite runs under both Xvfb and `SDL_VIDEODRIVER=dummy` (**962 successes, 0 failures, 0 errors, exit 0**).
- [x] **TST-03 — Narrow 19-file CI lint subset, low critical-path spec coverage, and fixed `sleep(0.4)`** *(Committed in `2fe130b`)*
  - Replaced `love.timer.sleep(0.4)` in `states/test.lua` with bounded thread-ready polling (`test.waitForPathfindingThreads`), added 45 critical-path Busted specs across 5 suites, and expanded `.github/workflows/ci.yml` `luacheck` gate (now **147 files**).
- [x] **OPS-01 — Unused GPL-3.0+ library inside Apache-2.0 repo and incomplete `ATTRIBUTION.md`** *(Tackled in `remaining_issues_closure.patch` on base `8dfab33`)*
  - Deleted unused GPL-3.0+ `libraries/lua-star.lua` (0 references in codebase).
  - Documented all remaining vendored third-party libraries (including `MessagePack` and `patchy`) with licenses and upstream sources in `ATTRIBUTION.md`.
- [x] **OPS-02 — Broken/drifted `.gitlab-ci.yml` and missing GitHub Actions packaging jobs** *(Tackled in `remaining_issues_closure.patch` on base `8dfab33`)*
  - Removed obsolete `.gitlab-ci.yml` and consolidated CI/CD on `.github/workflows/ci.yml`.
  - Pinned runner image to `ubuntu-24.04`, added both Xvfb and `SDL_VIDEODRIVER=dummy` test runs, expanded strict `luacheck` to 147 files, and added a `package` job that builds and verifies `stone-kingdoms-continued.love` (`unzip -t` + `actions/upload-artifact@v4`).
- [x] **OPS-03 — Obsolete LÖVE 0.10.2 `.deb`s, unprovenanced `https.dll`/`https.so`, unpinned `requirements.txt`, incomplete `.gitattributes`** *(Tackled in `remaining_issues_closure.patch` on base `8dfab33`)*
  - Deleted obsolete LÖVE 0.10.2 `.deb` packages (`libraries/love/liblove0_0.10.2ppa1_amd64.deb`, `libraries/love/love_0.10.2ppa1_amd64.deb`).
  - Created `libraries/HTTPS_PROVENANCE.md` documenting provenance, binary metadata, and SHA-256 checksums for `https.dll` and `libraries/linux/https.so`.
  - Pinned `scripts/requirements.txt` (`numpy==2.1.3`, `Pillow==11.1.0`) and completed binary declarations in `.gitattributes` (removing `*.deb`).
- [x] **OPS-04 — Repo binary bloat (~690 MB shallow) and missing local crash logs when Sentry is disabled** *(Tackled in `remaining_issues_closure.patch` on base `8dfab33`)*
  - Added `ErrorHandler.formatCrashReport()` and `ErrorHandler.writeCrashLog()` in `objects/Controllers/ErrorHandler.lua` to write timestamped crash logs under `crashes/crash_<YYYY-MM-DD_HH-MM-SS>.log` even when Sentry reporting is disabled, wired into `love.errorhandler`, and added `ErrorHandler.lua` to the strict CI lint gate (0 warnings).
  - Added `docs/GIT_LFS_EVALUATION.md` documenting the measured disk footprint, Git LFS cost/benefit analysis, and concrete migration checklist for `sounds/` and `assets/`.
