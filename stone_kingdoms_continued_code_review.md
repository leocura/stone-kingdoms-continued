# Codebase Review: `leocura/stone-kingdoms-continued`

- **Repository:** `github.com/leocura/stone-kingdoms-continued`
- **Commit Reviewed:** `ee59776` (*Dual-Grid + SDF terrain revamp (Phases 1-6)*)
- **Date:** 2026-12-22
- **Review Scope:** Full 7-axis principal engineering & security review (dynamic test/lint execution + static audit)

## 1. Executive Summary

- **HEAD `ee59776` fails its own CI test suite**: Running the exact GitHub Actions command (`SDL_AUDIODRIVER=dummy xvfb-run -a love . --test --verbose`) yields **776 successes and 3 failures** (exit `3`), all in `spec/orchard_spec.lua`. Running under `SDL_VIDEODRIVER=dummy` aborts on teardown with `SIGABRT: double free or corruption (!prev)` (exit `134`).
- **Critical rendering regression in the new Dual-Grid terrain pipeline**: `shaders/postshader.lua:44` clears the offscreen depth buffer to `0`, while `terrain/DualGridRenderer.lua:284` renders with `lequal` depth testing (`Config.DEPTH_MODE = "lequal"`). Whenever `postshader.setBuffer("render")` is active (`paused`, `scaleX >= 2.1`, or `usePostGrade`), any terrain/sprite fragment with `gl_FragDepth > 0` fails the depth test.
- **Confirmed gameplay-corrupting defects in core structures and units**: `Stockpile`, `Granary`, and `Armoury` call `table.remove` without re-indexing `.key` on subsequent piles; five military/guild structures (`Barracks`, `StoneBarracks`, `Cathedral`, `EngineersGuild`, `TunnelersGuild`) check `isWalkable(xx, yy)` in local `(0..9, 0..9)` map coordinates and can recurse infinitely; `QuarryPuller` overwrites its own animation key (`ANIM_PULLER_PART2 = "puller_part1"`); and `WheatFarmer`/`HopsFarmer` multiply diagonal speed by `1.414` instead of dividing.
- **Untrusted save/map deserialization has high-severity security and DoS gaps**: `libraries/bitser.lua` deserializes arbitrary metatables by default (`includeMetatables = true`) and decompresses LZ4 payloads *before* enforcing `MAX_DECOMPRESSED_SIZE` (256 MiB decompression bomb). `SaveManager:copy()` omits both `pcall` and the FFI type validator, breaking crash-backup copies of real maps.
- **Sharp quality divide between newer fork code and legacy upstream code**: Newer subsystems (`LedgerController.lua`, `FeudalLevyController.lua`, `FiefTradeNetwork.lua`) use explicit schema validation and finite-number checks, and `global.lua`/`ErrorHandler.lua` avoid hardcoded Sentry secrets and gate `lurker.update()` behind `_G.debugMode`. Legacy controllers still rely on ~2,154 `_G` references, blind `pairs(data)` deserialization, non-atomic inventory mutations, and unguarded `nil`/zero divisions.
- **Static analysis and CI gates have major blind spots**: GitHub Actions runs `luacheck` on only **19 files** (`0` warnings), while the rest of the repo (`412` non-vendored files) has **1,072 warnings** (including 82 undefined variables and 67 undefined global fields). `.gitlab-ci.yml` is severely drifted, uses deprecated `apt-key`, installs unpinned packages, and destructively deletes required directories/files during its test job.
- **Supply-chain, licensing, and repo-hygiene liabilities**: An unused **GPL-3.0+** library (`libraries/lua-star.lua`) sits inside an **Apache-2.0** repo; two obsolete LÖVE `0.10.2` `.deb` packages are committed alongside a LÖVE `11.4` codebase; `https.dll` and unstripped `libraries/linux/https.so` lack source/provenance manifests and default to unverified TLS in `libraries/raven/senders/luasocket.lua`; and already-applied patches (`pass_c9_2_object_vertid_fix.patch`, `archive/patches/*`) remain tracked in git.
- **Architecture and maintainability debt is compounding**: Three terrain renderers (`terrain/terrain.lua`, `TerrainRenderer.lua` + `TerrainBake.lua`, and `DualGridRenderer.lua` + `TerrainGrid.lua`) coexist simultaneously, and `objects/Structures/` (97 files) and `objects/Units/` (63 files) carry heavy copy-paste duplication (e.g., 341 `:serialize` methods, identical copy-paste bugs across sibling classes).

## 2. Coverage & Limitations

**Repository inspected**: `github.com/leocura/stone-kingdoms-continued` at `HEAD` `ee59776` (*Dual-Grid + SDF terrain revamp (Phases 1-6)*), cloned with `--depth=50` (550 `.lua` files, 9 `.glsl` shaders, 5 `.py` scripts, 34 `.yaml` locales, 7 `.patch` files, plus binary/media assets).

- **Executed dynamically**:
  - `SDL_AUDIODRIVER=dummy timeout 90 xvfb-run -a love . --test --verbose` (LÖVE `11.4`, vendored `busted 2.0.rc12-0`)
  - `SDL_AUDIODRIVER=dummy SDL_VIDEODRIVER=dummy timeout 60 love . --test`
  - `luacheck` on both the 19-file CI subset and full repo (`--exclude-files 'busted/*' 'libraries/*'`)
  - `git apply --check` / `--reverse --check` on all 7 `.patch` files; `file`, `sha256sum`, `readelf`, `dpkg-deb` on vendored binaries/DEBs.
- **Read in full**:
  - Root: `main.lua`, `conf.lua`, `config_file.lua`, `global.lua`, `misc.lua`, `lurker.lua`, `.luacheckrc`, `.editorconfig`, `.gitignore`, `.gitattributes`, `.github/workflows/ci.yml`, `.gitlab-ci.yml`, `README.md`, `LICENSE`, `ATTRIBUTION.md`, `appstream/io.gitlab.stone_kingdoms.StoneKingdoms.metainfo.xml`, `scripts/requirements.txt`.
  - Core & Controllers (26 files): `objects/State.lua`, `objects/Object.lua`, `objects/objects.lua`, `SaveManager.lua`, `ErrorHandler.lua`, `PathController.lua`, `JobController.lua`, `TimeController.lua`, `MissionController.lua`, `StockpileController.lua`, `FoodController.lua`, `WeaponController.lua`, `PopularityController.lua`, `TaxController.lua`, `RationController.lua`, `ReligionController.lua`, `AleController.lua`, `KeybindManager.lua`, `LanguageController.lua`, `BuildController.lua`, `DestructionController.lua`, `WaveController.lua`, `BuildingManager.lua`, `LedgerController.lua`, `DiplomacyController.lua`, `ArrowController.lua`.
  - Economy, Combat, States, Libraries: `FeudalLevyController.lua`, `FiefTradeNetwork.lua`, `UnitStats.lua`, `saves/Missions/mission1.lua`, `states/game.lua`, `states/start_menu.lua`, `states/splash_screen.lua`, `libraries/bitser.lua`, `libraries/raven/senders/luasocket.lua`, `libraries/jprof.lua`.
  - Terrain & Shaders: all 13 active Lua modules in `terrain/` and all 10 files in `shaders/`.
  - Entities & Scripts: `objects/Structure.lua`, `Keep.lua`, `Market.lua`, `Barracks.lua`, `Stockpile.lua`, `Granary.lua`, `DairyFarm.lua`, `Unit.lua`, `Worker.lua`, `Tree.lua`, `DeerHerds.lua`, `SmokeLoop.lua`, `sounds/music.lua`, `sounds/speech.lua`, `scripts/bake_sdf_atlas.py`, `bake_terrain_array.py`, `slice_generated_sprites.py`, `build_terrain_atlas.py`.
- **Programmatically swept & sampled** (regex/structural scans across 100% of files, partial manual reads):
  - All 97 `objects/Structures/` files, 63 `objects/Units/` files, 13 `objects/Environment/` files, 45 `spec/` files, and 133 core/controller/state files for security primitives, nil/bounds hazards, `table.remove` mutations, `isWalkable`, `pcall`, `_G` usage, and duplication.
  - Partially read: `objects/buildings.lua` (1–250/1,816), `Quarry.lua` (1–800/975), `Mine.lua` (1–800/875), `Soldier.lua` (1–800/999), `WheatFarmer.lua` (1–800/1,193), `HopsFarmer.lua` (1–800/825), `scripts/audit_assets.py` (1–800/1,941).
- **Skipped / not executed (limitations)**:
  - Generated/data tables (`terrain/Maps/Fernhaven.lua` 80,458 lines, `objects/object_quads.lua` 38,471 lines, `objects/quad_offset.lua` 34,473 lines) were inspected only for structure/headers.
  - 15 secondary controllers (e.g., `Commander.lua`, `WallController.lua`, `DefenseController.lua`, `CameraController.lua`), 7 `objects/Economy/` data/chain modules, `states/ui/**` (62 files), and `saves/Missions/mission2..5.lua` were swept programmatically rather than read line-by-line.
  - **Static review only** for GPU/frame profiling, LuaJIT trace-abort dumps, `luacov` line-coverage percentages (`luacov` not installed), `valgrind`/ASan analysis of the `SDL_VIDEODRIVER=dummy` SIGABRT, `.gitlab-ci.yml` execution, and binary reverse-engineering of `https.dll` / `libraries/linux/https.so`.

## 3. Scorecard

| Axis | Score (1–5) | Risk | Top Concern |
| --- | --- | --- | --- |
| 1. Architecture & Design | 2.5 | High | ~2,154 `_G` singleton references, implicit load-order coupling, and 3 coexisting terrain renderers |
| 2. Correctness & Reliability | 2.0 | Critical | Depth-clear mismatch (`0` vs `lequal`) in DualGrid/postshader, pile `.key` corruption, local-coord `isWalkable` recursion |
| 3. Security & Privacy | 2.5 | High | `bitser` arbitrary metatable deserialization, pre-check LZ4 decompression bomb, unverified TLS in Raven/HTTPS |
| 4. Performance & Scalability | 3.0 | Medium | O(N²) combatant scanning, per-frame shader uniform/closure/`pcall` churn, 24-step raymarch + `gl_FragDepth` early-Z disable |
| 5. Maintainability & Code Quality | 2.5 | Medium | Heavy copy-paste duplication across 160 structure/unit classes, 1,072 unchecked luacheck warnings, stale patches/artifacts |
| 6. Testing & Verification | 2.5 | High | CI test suite is red on HEAD (3 failures in `orchard_spec.lua`), dummy-video SIGABRT, 19-file lint subset, low critical-path coverage |
| 7. Operations & Dependencies | 2.0 | High | Unused GPL-3.0 library in Apache-2.0 repo, broken `.gitlab-ci.yml`, obsolete LÖVE 0.10.2 `.deb`s, unprovenanced `https.dll`/`https.so` |

## 4. Top 10 Prioritized Findings

| ID | Severity | Axis | Evidence | Impact | Recommended Fix |
| --- | --- | --- | --- | --- | --- |
| **COR-01** | Critical | Correctness | `shaders/postshader.lua:44`, `states/game.lua:276-283`, `terrain/DualGridRenderer.lua:284`, `terrain/TerrainConfig.lua:65` | Depth buffer cleared to `0` while DualGrid renders with `lequal`; fragments with `gl_FragDepth > 0` fail depth test whenever postshader is active | Clear depth to `1.0` when `lequal` depth mode is active (parameterize `postshader.setBuffer`) and unify depth convention |
| **SEC-01** | High | Security | `libraries/bitser.lua:32, 351-355` | Crafted save/map files can attach arbitrary metatables to deserialized tables; disabling `includeMetatables` desyncs stream framing | Disable arbitrary metatable deserialization by default (or allowlist classes) and consume/discard skipped tag payloads |
| **SEC-02** | High | Security | `libraries/bitser.lua:478-484` | `love.data.decompress` runs *before* `MAX_DECOMPRESSED_SIZE` check, allowing a small crafted LZ4 save to exhaust memory (DoS) | Validate compressed bounds and enforce streaming/header length limits before decompressing |
| **COR-02** | High | Correctness | `objects/Structures/Stockpile.lua:367`, `Granary.lua:273`, `Armoury.lua:197, 287` | `table.remove` shifts array elements without decrementing `.key` on subsequent piles, corrupting later removals and inventory counts | Re-index `.key` for `i = k, #list` after removal, or switch to swap-remove / hash-set keyed by pile reference |
| **COR-03** | High | Correctness | `objects/Structures/Barracks.lua:92, 108, 126-127` (+ `StoneBarracks`, `Cathedral`, `EngineersGuild`, `TunnelersGuild`) | Walkability checked at map origin `(0..9, 0..9)` instead of `(self.gx+xx, self.gy+yy)`; unbounded recursion stack-overflows if origin is blocked | Pass `(self.gx + xx, self.gy + yy)` and add a non-recursive fallback/cap in `getNextFreeSpot` |
| **TST-01** | High | Testing | `spec/orchard_spec.lua:89, 100, 118` (CI run: 776 pass / 3 fail, exit `3`) | GitHub Actions CI is red on HEAD; `orchard_spec.lua:93-97` also exits its loop immediately when `farm.state == 0` | Fix OrchardFarmer state transition / test assertions so `xvfb-run -a love . --test` passes cleanly |
| **OPS-01** | High | Operations | `libraries/lua-star.lua:1-10` vs `LICENSE` (Apache-2.0) | Vendored GPL-3.0+ file in an Apache-2.0 repo creates licensing/distribution compliance risk (0 references in codebase) | Delete unused `libraries/lua-star.lua` and update `ATTRIBUTION.md` for all remaining vendored libraries |
| **OPS-02** | High | Operations | `.gitlab-ci.yml:20-56` vs `.github/workflows/ci.yml:16-39` | `.gitlab-ci.yml` uses removed `apt-key`, unpinned `luarocks`/`makelove`, and `rm -r`s required repo files during tests; badges still point to GitLab | Consolidate on GitHub Actions (or repair/remove `.gitlab-ci.yml`), pin tool versions, and update metadata links |
| **COR-04** | High | Correctness | `shaders/blurh.glsl:7`, `shaders/blurv.glsl:7` | `for (int i = 1; i <= steps; i++)` compares `int` to `extern float steps`, failing compilation on strict GLSL ES / OpenGL 3+ / macOS drivers | Change `steps` to `extern int steps = 2;` or cast `float(i) <= steps` |
| **COR-05** | High | Correctness | `objects/Controllers/MissionController.lua:12-15, 197, 214, 232, 250`; `TimeController.lua:128-132`; `DestructionController.lua:341, 403-419`; `ArrowController.lua:513-516, 674, 684` | Multiple confirmed core-controller defects: cross-mission gold leak + off-by-one mission targets, stale numeric month, broken axis-aligned drag-demolition + duplicate refunds, unclamped arrow sprite index crash + `self._hsp` typo | Fix each controller defect in a single targeted stabilization pass with regression specs |

## 5. Findings by Axis

### Axis 1: Architecture & Design

- **ARC-01 | High | Confidence: High | OPPORTUNITY**
  - **Evidence**: Static sweep counted **2,154 `_G` references** across 133 core/controller/state files. `states/game.lua:41-73` initializes ~25 global singletons in an implicit order; `objects/objects.lua:959` snapshots `_G.state.object[press.cx][press.cy]` at module load time; `misc.lua:1` caches `_G.IsoX`/`_G.IsoY` at require time; `objects/Controllers/PopularityController.lua:14` dereferences `_G.TaxController` inside `initialize()`.
  - **Impact**: Hidden coupling and fragile initialization order make unit testing, state resets between missions/loads, and hot-reload prone to stale references and nil globals.
  - **Recommendation**: Introduce an explicit game context table passed into controller `initialize(ctx)` methods and eliminate load-time global snapshots.
  - **Effort**: L

- **ARC-02 | Medium | Confidence: High | OPPORTUNITY**
  - **Evidence**: Three terrain rendering pipelines coexist simultaneously: legacy tilemap `terrain/terrain.lua` (1,464 lines), `terrain/TerrainRenderer.lua` (1,391 lines) + `TerrainBake.lua` (544 lines) + `shaders/terrain.glsl` (537 lines), and the new `terrain/DualGridRenderer.lua` (323 lines) + `TerrainGrid.lua` (1,227 lines) + `shaders/dual_grid_terrain.glsl` (856 lines), toggled via `_G.USE_DUAL_GRID_TERRAIN` and `_G.USE_NEW_TERRAIN_RENDERER` (`states/game.lua:274-286`). They also use conflicting depth conventions (`greater`/`gequal` vs `lequal`).
  - **Impact**: Divergent depth/shader contracts (directly causing COR-01), doubled maintenance surface, and unclear ownership of terrain state.
  - **Recommendation**: Define a single terrain renderer interface and depth convention, and deprecate/remove superseded pipelines once Dual-Grid reaches parity.
  - **Effort**: L

- **ARC-03 | Medium | Confidence: High | RISK**
  - **Evidence**: `objects/Controllers/ArrowController.lua:7-13` eagerly calls `love.graphics.newImage(...)` 144 times (16×9) at `require` time even though atlas sprites exist (`loadMissileQuads()` at lines `17-88`). Similarly, `shaders/postshader.lua:26-28` eagerly allocates 3 full-screen canvases at `require` time (unless `_G.testMode`), and `sounds/music.lua:14-56` opens 29 audio stream handles at `require` time.
  - **Impact**: Requiring gameplay modules fails or leaks resources in headless/test environments and inflates startup GPU/FD usage.
  - **Recommendation**: Lazy-load textures, canvases, and audio streams on first use or explicit `init()`.
  - **Effort**: S

- **ARC-04 | Medium | Confidence: High | OPPORTUNITY**
  - **Evidence**: Newer controllers (`objects/Controllers/LedgerController.lua:519-559`, `objects/Economy/FeudalLevyController.lua:225-264`, `objects/Economy/FiefTradeNetwork.lua:325-366`) enforce strict schema/type/finite-number deserialization, whereas legacy controllers (`TimeController.lua:49-51`, `TaxController.lua:60-62`, `PopularityController.lua:39-41`, `RationController.lua:138-140`, `BuildController.lua:100-102`) use blind `for k, v in pairs(data) do self[k] = v end`.
  - **Impact**: Uneven reliability and security guarantees across save/load paths.
  - **Recommendation**: Extract a shared schema-validated deserialization helper and migrate legacy controllers onto it.
  - **Effort**: M

- **ARC-05 | Medium | Confidence: High | RISK**
  - **Evidence**: `objects/Object.lua:223-299` maintains a 76-line hardcoded `if data.className ~= ...Alias` exclusion chain; `objects/objects.lua:621-699` wraps shader uniform sends in bare `pcall` that silently discards errors; `states/game.lua:38, 56` uses `love.filesystem.load(...)()` with varargs instead of `require`.
  - **Impact**: Adding any new alias class silently breaks serialization until manually appended to `Object.lua`; silent `pcall` masks shader regressions.
  - **Recommendation**: Replace the class-name chain with a class flag (`class.IS_ALIAS = true`) and log shader uniform send errors once per uniform name.
  - **Effort**: S

### Axis 2: Correctness & Reliability

- **COR-01 | Critical | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `shaders/postshader.lua:41-44` binds `{ LOVE_POSTSHADER_BUFFER_RENDER, depth = true }` and calls `love.graphics.clear(r, g, b, a, false, 0)`. `states/game.lua:276-286` calls `love.postshader.setBuffer("render")` and immediately calls `_G.DualGridRenderer:draw(...)`, which sets `love.graphics.setDepthMode(Config.DEPTH_MODE, true)` (`terrain/DualGridRenderer.lua:284`) with `Config.DEPTH_MODE = "lequal"` (`terrain/TerrainConfig.lua:65`). `shaders/dual_grid_terrain.glsl:333-338, 646-648`, `shaders/main.glsl:60`, and `shaders/sprite_grounding.glsl:70` output `lequal` depths in `[0, 1]`.
  - **Impact**: Any fragment with `gl_FragDepth > 0` fails the `lequal` test against the `0`-cleared depth buffer whenever `paused`, `scaleX >= 2.1`, or `usePostGrade` is active.
  - **Recommendation**: Clear depth to `1.0` when `lequal` mode is active (pass depth clear value to `postshader.setBuffer`) and standardize all renderers on one depth convention.
  - **Effort**: S

- **COR-02 | High | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `objects/Structures/Stockpile.lua:367` (`table.remove(_G.stockpile.resources[pile.type], pile.key)`), `objects/Structures/Granary.lua:273` (`table.remove(_G.foodpile.food[pile.type], pile.key)`), and `objects/Structures/Armoury.lua:197, 287` (`table.remove(_G.weaponpile.weapons[pile.type], pile.key)`).
  - **Impact**: Removing any non-last pile shifts subsequent entries down by 1 without updating their `.key`, causing future removals to delete the wrong pile or silently no-op and desyncing resource/food/weapon ledgers.
  - **Recommendation**: Update `.key` on shifted elements (`for i = k, #list do list[i].key = i end`) or use swap-remove updating the swapped element's `.key`.
  - **Effort**: S

- **COR-03 | High | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `objects/Structures/Barracks.lua:92, 108` calls `_G.state.map:isWalkable(xx, yy)` (missing `self.gx +` / `self.gy +`), immediately above `_G.terrainSetTileAt(self.gx + xx, self.gy + yy, ...)`. Lines `126-127` call `self:freeAllSpots(); return self:getNextFreeSpot(soldier)` with no recursion guard. Identical `isWalkable(xx, yy)` bug occurs in `Cathedral.lua:99, 110`, `EngineersGuild.lua:92, 101`, `StoneBarracks.lua:92, 108`, and `TunnelersGuild.lua:92, 101`.
  - **Impact**: Spawn walkability checks `(0..9, 0..9)` at the map corner instead of the building's tiles; units spawn on blocked tiles or stack-overflow if `(0..9, 0..9)` has no walkable tiles.
  - **Recommendation**: Pass `(self.gx + xx, self.gy + yy)` in all 10 locations and guard `getNextFreeSpot` against infinite recursion.
  - **Effort**: S

- **COR-04 | High | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `shaders/blurh.glsl:7` and `shaders/blurv.glsl:7` declare `extern float steps = 2.0;` and loop `for(int i = 1; i <= steps; i++)`.
  - **Impact**: GLSL `int <= float` fails shader compilation on strict GLSL ES, OpenGL 3+, and macOS drivers.
  - **Recommendation**: Change `steps` to `extern int steps = 2;` or compare `float(i) <= steps`.
  - **Effort**: S

- **COR-05 | High | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `objects/Structures/Quarry.lua:34-35` sets both `ANIM_PULLER_PART1 = "puller_part1"` and `ANIM_PULLER_PART2 = "puller_part1"`, overwriting `an[ANIM_PULLER_PART1]` (`:59-60`) and making the `ANIM_PULLER_PART2` branch in `QuarryPuller.static:deserialize` (`:462-466`) unreachable. Additionally, `Quarry:destroy()` (`:717-721`) loops `0..4` while creation (`:613-614, 655-673`) spans `0..5` (leaking row/col 5 aliases), and `QuarryStack.static:deserialize` (`:562-563`) omits the `-16` / `+5*16-8` offsets from `:480-481`.
  - **Impact**: Broken QuarryPuller animations/deserialization, orphaned aliases on demolish, and shifted stone stacks after save/load.
  - **Recommendation**: Fix `ANIM_PULLER_PART2 = "puller_part2"`, loop `0..5` in `Quarry:destroy()`, and share offset constants.
  - **Effort**: S

- **COR-06 | High | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `objects/Units/HopsFarmer.lua:474, 642, 655, 710` and `objects/Units/WheatFarmer.lua:645, 813, 826, 881, 1003, 1046` set `self.diagonalWalkSpeed = self.straightWalkSpeed * 1.414` (contradicting `Unit.lua:23-24`, where `2400` vs `1500` ≈ `2400 / 1.414`). Both files also double-assign `self.gy` instead of `self.gx`/`self.gy` (`WheatFarmer.lua:482-483`, `HopsFarmer.lua:351-352`) and assign `GATHER_WALK_HOE_NORTHEAST` instead of `GATHER_HOE_NORTHEAST` (`WheatFarmer.lua:696`, `HopsFarmer.lua:525`).
  - **Impact**: Farmers move at 2× cardinal speed diagonally after hoeing/seeding and never update `self.gx` in `anchorWorkPosition()`.
  - **Recommendation**: Divide by `math.sqrt(2)`, fix `self.gx` assignment, and correct the Northeast animation constant.
  - **Effort**: S

- **COR-07 | High | Confidence: High | RISK**
  - **Evidence**: `objects/Herds/DeerHerds.lua:124-133` runs `repeat targetX = herd.gx + math.random(-30, 30); targetY = herd.gy + math.random(-30, 30) until _G.state.map:getWalkable(targetX, targetY) == 0` with no iteration limit.
  - **Impact**: Main-thread hang if a herd is stranded on unwalkable terrain or near map edges with no walkable tile in `[-30, 30]`.
  - **Recommendation**: Cap attempts (e.g., 50 iterations) and leave the herd in place if none is found.
  - **Effort**: S

- **COR-08 | High | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: Core controller logic bugs:
    - `objects/Controllers/MissionController.lua:12-15, 33-34, 231, 249`: `goldFromTax`/`goldFromTrade` are module-level locals never reset in `initialize()`; lines `197, 214, 232, 250` check `taskValue >= current` (requiring `target + 1`, unlike building goals at `:268`).
    - `objects/Controllers/TimeController.lua:128-132, 207`: `setCurrentDate(month, year)` omits `self:setMonth(month)` (leaving numeric `self.month` stale); `self.timer = 0` drops overshoot.
    - `objects/Controllers/DestructionController.lua:341, 403-419`: `if self.prevGX ~= gx and self.prevGY ~= gy` uses `and` instead of `or` (breaking horizontal/vertical drag-demolition); per-tile refund loop calls `BuildingManager:remove(structure)` repeatedly and truncates odd resource refunds while giving fractional gold.
    - `objects/Controllers/ArrowController.lua:513-516, 674, 684, 406-408, 432`: `getVerticalSpriteIndex()` does not clamp to `1..9`; typo `self._hsp` instead of `self.hsp`; `isHostileFaction` returns `true` when either faction is `nil`; `applyDefaultKnockback` lacks upper map bounds and skips chunk re-registration.
  - **Impact**: Broken mission progression, seasonal desync, broken drag-demolish and duplicate refunds, and potential nil-texture crashes or unintended friendly fire in combat.
  - **Recommendation**: Fix each condition, clamp sprite/knockback indices, deduplicate multi-tile demolition targets, and add unit tests for each controller.
  - **Effort**: M

- **COR-09 | Medium | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: Additional confirmed defects in economy, entity, and core state modules:
    - **NaN / wrong field**: `ReligionController.lua:93` (`0/0` when `numberOfBuildingsToBless == 0`; `:88` skips `isBuildingBlessable`); `AleController.lua:86` (`0/0` when `population == 0`); `PopularityController.lua:13` reads `RationController.moodFactor` instead of `moodFoodFactor`.
    - **Loop/queue corruption**: `JobController.lua:42-48` (`table.remove` inside forward `for` loop without `break`; `:60-61` allows negative `requestedWorkers`); `objects/objects.lua:175-177, 189, 197-199, 268, 834-836` (`ipairs` destroy mutating table, `y > 64` off-by-one, double destroy, unguarded `unregisterAnimatedEntity`).
    - **Non-square map breakage**: `misc.lua:32, 42-44`, `objects/State.lua:390, 413`, `objects/objects.lua:403`, `objects/buildings.lua:167, 169, 202, 204` use `chunksWide`/`chunkWidth` for Y/`cy` axes.
    - **Non-atomic stock removal & deserialize duplication**: `StockpileController.lua:74-91`, `FoodController.lua:64-110, 123-139`, `WeaponController.lua:53-70, 98-116`, `ReligionController.lua:120-125` mutate piles before confirming aggregate availability and append without clearing lists on deserialize.
    - **Unit & Building edge cases**: `Unit.lua:152-153` (always-false `previousFx/Fy` check), `:251-254, 295-298` (stale `startx/starty` after rescue), `:163, 194, 529` (unguarded `walkingHeightmap` index); `BuildController.lua:505-514` (duplicate `onBuildCallback`), `:196, 206-207` (`heightmap` indexed before bounds check at `:331`), `:484` (hardcoded `< 512` / `> 0`); `TaxController.lua:98, 104, 116-145` (population vs workers mismatch; `autoTax` deadband at `50..51`); `RationController.lua:13, 481, 485` (un-reset `curFood`, `love.timer.getDelta()` ignores pause); `PathController.lua:132, 140, 153-166` (callbacks not cleared on `invalidateCache`, raw mutable cached path returned); `BuildingManager.lua:191-192` (`math.random(1, 0)` on empty list); `SaveManager.lua:128-145, 250-269` (mutates `newGame = false` before verifying save exists); `LanguageController.lua:90-97` (`error()` instead of `ENG` fallback); `terrain/terrain.lua:1308-1425` (`for I = 0, 9` with undeclared globals `offsetX`/`offsetY`).
  - **Impact**: Compounding gameplay glitches, `NaN` propagation into popularity, crashes on edge coordinates or empty collections, and broken non-square maps.
  - **Recommendation**: Batch these into a controller & entity hardening pass with targeted unit specs.
  - **Effort**: M

- **COR-10 | Low | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `states/splash_screen.lua:74` uses LÖVE 0.10 color range `setColor(255, 255, 255, skAlpha)` in LÖVE 11.4 (`0..1`); `states/game.lua:74` uses `"map_Fernhaven"` while `State.lua:560-563` lowercases to `"map_fernhaven"` (case-sensitive Linux mismatch); `main.lua:97-101` calls `love.event.quit("quit", 0)` inside `love.quit()` and `:177` can divide by zero in FPS calc; `conf.lua:25-47` mutates `_G.arg` during `ipairs`; `config_file.lua:94-115` leaves `config.sound.master` unvalidated with `"soud.*"` typos; `Stockpile.lua:198-199` creates a duplicate alias; `Granary.lua:382-394` omits nil guard in `exitHover`; `SmokeLoop.lua:41-43` ignores `dt` and calls `love.timer.getDelta()`.
  - **Impact**: Minor startup/UI edge-case bugs and Linux case-sensitivity mismatch on default map load.
  - **Recommendation**: Fix color range, map name casing, `love.quit` recursion, and config/arg validation.
  - **Effort**: S

### Axis 3: Security & Privacy

- **SEC-01 | High | Confidence: High | RISK**
  - **Evidence**: `libraries/bitser.lua:32, 351-355` sets `includeMetatables = true` by default; tag `253` executes `setmetatable(v, deserialize_value(seen))` on deserialized tables. When `includeMetatables` is `false`, the metatable payload is never consumed from the stream, corrupting framing for all subsequent reads.
  - **Impact**: Untrusted/shared save or map files can attach arbitrary metatables (method/property hijacking or unexpected metamethod triggers).
  - **Recommendation**: Default `includeMetatables = false` (or enforce an allowlist of registered class metatables) and consume/discard skipped metatable payloads cleanly.
  - **Effort**: M

- **SEC-02 | High | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `libraries/bitser.lua:478-484` executes `love.data.decompress("data", "lz4", serializedData)` *before* checking `serializedData:getSize() > MAX_DECOMPRESSED_SIZE` (256 MiB).
  - **Impact**: A tiny crafted LZ4-compressed save/map file can exhaust RAM and crash the process (decompression bomb / DoS) before the size guard runs.
  - **Recommendation**: Enforce compressed size bounds and streaming/frame-size validation before calling `love.data.decompress`.
  - **Effort**: M

- **SEC-03 | Medium | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `libraries/bitser.lua:348-349, 364-384, 387` — tag `242` invokes `class_deserialize_registry[classname](instance, class)` without checking for `nil`; table deserialization runs `v[key] = deserialize_value(seen)` without `nil`/`NaN` key guards; tag `243` indexes `seen[deserialize_value(seen) + 1]` without type/bounds checks. Also `objects/Controllers/MissionController.lua:321` calls `bitser.loadLoveFile(path)` (`CampaignData.bin`) without `pcall` or schema validation.
  - **Impact**: Malformed or tampered save/campaign files deterministically crash the game.
  - **Recommendation**: Add type, `nil`, `NaN`, and bounds checks to all `bitser` tag handlers and wrap `CampaignData.bin` loading in `pcall` + schema validation.
  - **Effort**: S

- **SEC-04 | Medium | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `objects/Controllers/SaveManager.lua:230` calls `bitser.loadLoveFile(originalSavename, isCompressed)` without `pcall` and without `bitser.setFFITypeValidator` (unlike `objects/State.lua:539-553`, which properly sets `isSafeMapGridCtype`). `objects/Controllers/ErrorHandler.lua:29` relies on `SaveManager:copy()` for crash backups.
  - **Impact**: Copying any save/map containing FFI grid cdata fails (and crash-backup silently fails inside `ErrorHandler`'s outer `pcall`).
  - **Recommendation**: Copy save files as raw bytes via `love.filesystem.read`/`write` rather than round-tripping through `bitser`.
  - **Effort**: S

- **SEC-05 | Medium | Confidence: High | RISK**
  - **Evidence**: `objects/Controllers/MissionController.lua:83` (`require("saves.Missions." .. name)`), `objects/Controllers/WaveController.lua:246` (`pcall(require, "objects.Units." .. tostring(unitType))`), and `objects/Controllers/LanguageController.lua:55` (`folder .. "/" .. string.lower(langCode) .. ".yaml"`). Also blind `pairs(data)` deserialization in 5 legacy controllers (see ARC-04).
  - **Impact**: Dynamic module/path concatenation creates path-traversal or unintended module-loading risk if values arrive from untrusted saves, mods, or CLI arguments.
  - **Recommendation**: Validate module and locale names against strict allowlists (`^[a-zA-Z0-9_]+$` / fixed locale table).
  - **Effort**: S

- **SEC-06 | Medium | Confidence: High | RISK**
  - **Evidence**: `libraries/raven/senders/luasocket.lua:18-28, 44-64, 78-97` loads `https.dll` / `libraries/linux/https.so` when Sentry is enabled, but `mt:send` omits `verify_ssl` and `cafile` in `opts` (its own docstring notes `verify_ssl` defaults to `false`). Note: positively, `global.lua:36-46` has **no hardcoded DSN** and `config.general.enableSentry` defaults to `false`.
  - **Impact**: If Sentry is enabled, crash telemetry can be intercepted via MITM due to disabled TLS verification.
  - **Recommendation**: Pass `verify_ssl = true` with a verified CA bundle and audit/pin the native `https` binary provenance.
  - **Effort**: S

- **SEC-07 | Low | Confidence: High | RISK**
  - **Evidence**: `_G.ffi = require("ffi")` is exposed globally (`global.lua:20`); `lurker.init()` runs unconditionally at `require("lurker")` (`main.lua:11`, `lurker.lua:72, 259`, though `lurker.update()` is properly gated by `_G.debugMode`); dev console (`states/game.lua:417-420`), `lldebugger` (`states/start_menu.lua:8-17`), and cheat helpers (`addGold`, `freeBuildings`, `unlimitedWorkers`) ship active; `lume.lua:673-674` defines `lume.dostring` via `load`/`loadstring` (currently unused in controllers/states). `global.lua:22-23` calls `prof.connect()` unconditionally (currently benign only because `_G.PROF_CAPTURE = false` makes it a no-op in `libraries/jprof.lua:208-218`).
  - **Impact**: Larger runtime attack surface and unnecessary startup directory scan by `lurker.init()`.
  - **Recommendation**: Gate `lurker` require/init, `prof.connect()`, dev console, and debuggers behind a build/debug flag; keep `ffi` local to modules that require it.
  - **Effort**: S

### Axis 4: Performance & Scalability

- **PRF-01 | Medium | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `objects/Units/Soldier.lua:286-317` linearly scans all `_G.state.combatants` (or `activeEntities`) per soldier every `0.3s` (`O(N²)`). Line `519` executes `pcall(require, "objects.Units.SiegeEngine")` inside every projectile `onHit` callback. Lines `69, 191` allocate a new `valid = {}` table per sound play and concatenate strings on direction changes.
  - **Impact**: CPU frame-time spikes in large battles and unnecessary `pcall`/`require` overhead on every arrow hit.
  - **Recommendation**: Add chunk-grid spatial bucketing for hostile scans, hoist `SiegeEngine` require once at module scope, and reuse lookup tables.
  - **Effort**: M

- **PRF-02 | Medium | Confidence: High | RISK**
  - **Evidence**: `shaders/dual_grid_terrain.glsl:646-648` writes `gl_FragDepth` (disabling hardware early-Z); `raymarchTerrace` (`:375-432`) runs up to 24 `evalHeightOnly` + 5 binary-search iterations + 1 gradient evaluation per pixel when elevation varies; `uvDx = dFdx(baseUv); uvDy = dFdy(baseUv)` (`:633-634`) are computed *before* `raymarchTerrace` shifts `p = hitP`.
  - **Impact**: High GPU fragment cost on high-DPI/integrated GPUs and mipmap/anisotropy distortion on steep cliffs.
  - **Recommendation**: Profile fill-rate on integrated GPUs, consider tile min/max height culling or a depth pre-pass, and evaluate derivatives after parallax shift (or clamp LOD bias on steep slopes).
  - **Effort**: M–L

- **PRF-03 | Medium | Confidence: High | RISK**
  - **Evidence**: `terrain/DualGridRenderer.lua:213-280` sends ~35 uniforms per frame, allocates `{ self.mapW, self.mapH }` (`:215`), and wraps sends in `pcall` (`:275, :278`). `terrain/TerrainRenderer.lua:1266-1282` and `shaders/postshader.lua:128-144` allocate a fresh `sendSafe` closure and vector table every frame with per-uniform `pcall`.
  - **Impact**: Steady LuaJIT GC churn and JIT trace aborts inside `love.draw`.
  - **Recommendation**: Cache static uniforms behind dirty flags, reuse pre-allocated tables, and validate uniform presence once at shader load.
  - **Effort**: S

- **PRF-04 | Medium | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `terrain/ControlMap.lua:183-190` falls back to uploading the entire map texture (`replacePixels(self.imageData)`) whenever an edited edge chunk has `subW ~= CHUNK_SIZE or subH ~= CHUNK_SIZE`; non-FFI fallback (`:64-68`) uses 0-based Lua tables (hash-part lookups).
  - **Impact**: Frame stalls during map-edge terrain edits and slower non-FFI path.
  - **Recommendation**: Pass explicit `(0, 0, ox, oy)` sub-region arguments to `replacePixels` (or keep a clamped edge `ImageData`) and use 1-based indexing in the non-FFI fallback.
  - **Effort**: S

- **PRF-05 | Medium | Confidence: High | OPPORTUNITY**
  - **Evidence**: `objects/Units/Unit.lua:518-521, 563-566` allocates 4 fresh 1-element tables (`locationsCx`, `locationsCy`, etc.) every time any unit crosses a tile/chunk boundary. Legacy `terrain/terrain.lua:917, 953-960` allocates a new `love.math.newRandomGenerator` and `newQuad` per tile inside `refreshTile`. `terrain/TerrainRenderer.lua:278-287` and `TerrainBake.lua:83-88` call `pcall(_G.getWaterAt, gx, gy)` inside inner tile loops.
  - **Impact**: Linear GC allocation pressure scaling with active unit count and slow terrain rebuilds.
  - **Recommendation**: Reuse existing tables (or scalar fields) in `Unit:updatePosition`, reuse RNG/quad caches in `terrain.lua`, and hoist `_G.getWaterAt` checks outside loops.
  - **Effort**: S

### Axis 5: Maintainability & Code Quality

- **MNT-01 | Medium | Confidence: High | OPPORTUNITY**
  - **Evidence**: Programmatic sweep across 97 `objects/Structures/` and 63 `objects/Units/` files found **341 `:serialize(` methods** (230 in Structures, 111 in Units), **67 `require()` calls inside function bodies**, and **13 duplicate `require()` modules** in Structures. `WheatFarmer.lua` (1,193 lines) and `HopsFarmer.lua` (825 lines) duplicate nearly identical state machines (even retaining `AN.WALKING_WHEAT_*` names in `HopsFarmer`), which directly caused identical bugs to propagate across sibling classes (COR-02, COR-03, COR-06).
  - **Impact**: High bug-propagation rate and steep maintenance cost for every entity change.
  - **Recommendation**: Extract shared base classes/mixins for rally-spot buildings, storage-pile structures, and crop farmers.
  - **Effort**: L

- **MNT-02 | Medium | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: Full-repo `luacheck` (excluding `busted/*` and `libraries/*`) produces **1,072 warnings across 412 files** (542 line-too-long `>120` vs `.editorconfig:14`'s `max_line_length = 200`, 161 unused arguments, 89 unused variables, 82 undefined variables, 67 undefined global fields, 42 variable/upvalue shadows).
  - **Impact**: Real defects (typos, unintended globals like `offsetX`/`offsetY` in `terrain.lua` or `getSoundSource` in `sounds/speech.lua:3`) are buried in lint noise.
  - **Recommendation**: Align `.luacheckrc` `max_line_length = 200` with `.editorconfig`, enforce undefined-global/shadow checks (`11x`/`12x`/`14x`) repo-wide in CI, and ratchet down remaining warnings.
  - **Effort**: M

- **MNT-03 | Low | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**:
    - `pass_c9_2_object_vertid_fix.patch` in repo root is already applied (`git apply --reverse --check` exits `0`, matches commit `268d1bc`).
    - `.gitignore:49` ignores `archive/patches/`, yet all 6 patch files (`160 KB`) remain tracked in git (`fix_guild_ui_load_order.patch` is already applied; the other 5 fail both apply and reverse).
    - `csk.yaml` (`17,958 B`, Slovak locale) sits in repo root with 0 code references; 19 files in `locale/` are identical `16,648 B` placeholders.
    - Unused vendored libraries: `libraries/MessagePack.lua`, `libraries/patchy/`, `libraries/lua-star.lua` (0 references outside `libraries/`/`busted/`).
    - Docs drift: `README.md:58` links to `LICENSE.md` (actual file: `LICENSE`); `README.md:48` links to `gitlab.com/kaylemaster/stone-kingdoms` while badges/AppStream point to `gitlab.com/stone-kingdoms/stone-kingdoms`.
  - **Impact**: Confuses contributors about active patches, translations, and repository ownership.
  - **Recommendation**: Remove already-applied/stale patches, untrack `archive/patches/`, remove unused libraries, resolve `csk.yaml`, and fix README links.
  - **Effort**: S

### Axis 6: Testing & Verification

- **TST-01 | High | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: Running the exact CI command `SDL_AUDIODRIVER=dummy timeout 90 xvfb-run -a love . --test --verbose` exited `3` with **776 successes, 3 failures, 0 errors, 0 pending** (9.59s):
    1. `spec/orchard_spec.lua:89`: expected `'Going to apple tree'`, got `'Go to workplace'`.
    2. `spec/orchard_spec.lua:100`: `went to 2nd apple tree` expected `true`, got `nil` (because `farm.state` starts at `0`, causing `repeat ... until farm.state == 0` at `:93-97` to exit on iteration 1).
    3. `spec/orchard_spec.lua:118`: expected `'Go to workplace'`, got `'Going to workplace'`.
  - **Impact**: Main CI test gate is broken on HEAD, blocking automated regression detection.
  - **Recommendation**: Verify `OrchardFarmer` transitions (`objects/Units/OrchardFarmer.lua:185-250`) and fix `spec/orchard_spec.lua` assertions and loop termination condition.
  - **Effort**: S

- **TST-02 | Medium | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: Running `SDL_AUDIODRIVER=dummy SDL_VIDEODRIVER=dummy timeout 60 love . --test` completes all specs (same 3 failures) and aborts on exit with **`double free or corruption (!prev)`** (exit `134`, SIGABRT). Under `xvfb-run`, exit is clean (`3`).
  - **Impact**: Native memory-safety hazard during teardown under dummy video driver (likely FFI `calloc`/`free` ownership or SDL cleanup on exit) that breaks headless non-Xvfb test runs.
  - **Recommendation**: Run under `valgrind`/ASan to isolate the double-free (audit `libraries/pathfinding_thread.lua` FFI allocations and `states/test.lua:74` exit sequence).
  - **Effort**: M

- **TST-03 | Medium | Confidence: High | RISK**
  - **Evidence**: `.github/workflows/ci.yml:28-39` lints only **19 files** out of 412 non-vendored Lua files (0 warnings on those 19 vs 1,072 warnings repo-wide). Critical-path spec coverage has sharp gaps across the 43 `*_spec.lua` files: `UnitManager` (0 specs), `PathController` (1), `TerrainBake` (1), `KeybindManager` (1), `SaveManager` (2). `states/test.lua:55` uses a fixed `love.timer.sleep(0.4)` waiting on background threads.
  - **Impact**: Regressions in pathfinding, save/load round-trips, unit management, and newly edited legacy files can merge undetected; fixed `sleep(0.4)` invites CI flakiness under load.
  - **Recommendation**: Expand CI `luacheck` beyond the 19-file allowlist, add round-trip `SaveManager`/`PathController`/`UnitManager` specs, and replace `sleep(0.4)` with bounded thread-ready polling.
  - **Effort**: L

### Axis 7: Operations & Dependencies

- **OPS-01 | High | Confidence: High | RISK**
  - **Evidence**: Repo is licensed **Apache-2.0** (`LICENSE`, `README.md:58`, `appstream/io.gitlab.stone_kingdoms.StoneKingdoms.metainfo.xml:5`), but `libraries/lua-star.lua:1-10` is **GNU GPL v3 or later** (with 0 references in the codebase). Furthermore, `ATTRIBUTION.md` omits most vendored Lua libraries (`anim8`, `bitser`, `console`, `gamestate`, `inifile`, `inspect`, `jprof`, `json`, `jumper`, `lily`, `lume`, `lurker`, `middleclass`, `raven`, `busted`, etc.).
  - **Impact**: License incompatibility risk for downstream packaging/distribution (e.g., Flathub) and incomplete third-party attribution.
  - **Recommendation**: Delete unused `libraries/lua-star.lua` and add a complete third-party notices list to `ATTRIBUTION.md`.
  - **Effort**: S

- **OPS-02 | High | Confidence: High | CONFIRMED DEFECT**
  - **Evidence**: `.gitlab-ci.yml:20-56` uses removed `apt-key adv`, installs unpinned `luarocks` packages and `pip install makelove`, **destructively runs `rm -r`** on `busted`, `spec/`, `libraries/*`, `objects/object_quads.lua`, `objects/quad_offset.lua`, `terrain/Maps/Fernhaven.lua`, and `sounds/fx_volume.lua`, and invokes `./testbuild` without `xvfb-run` or `SDL_AUDIODRIVER=dummy`. Meanwhile `.github/workflows/ci.yml:16-39` runs only tests + 19-file `luacheck` with no packaging/release jobs.
  - **Impact**: Broken GitLab pipeline, no automated reproducible builds/packaging in GitHub Actions, and unpinned build toolchain.
  - **Recommendation**: Retire or repair `.gitlab-ci.yml`, consolidate CI/CD onto GitHub Actions with pinned dependency versions, and add build/packaging verification.
  - **Effort**: M

- **OPS-03 | Medium | Confidence: High | RISK**
  - **Evidence**: `conf.lua:53` targets **LÖVE `11.4`**, yet `libraries/love/` commits two obsolete **LÖVE `0.10.2`** amd64 `.deb` files (`~887 KB`). Root `https.dll` (`64,512 B`, PE32+ x86-64) and `libraries/linux/https.so` (`80,144 B`, ELF64 x86-64, unstripped) have no build script, source reference, or checksum manifest, are tracked despite `.gitignore:5,8`, and are absent for macOS/ARM64 (`libraries/raven/senders/luasocket.lua:17-28`). `scripts/requirements.txt:4-5` leaves `numpy` and `Pillow` unpinned; `.gitattributes` omits `*.so`, `*.dll`, `*.ttf`, `*.otf`, `*.ogg`, `*.jpg`.
  - **Impact**: Supply-chain opacity on native TLS binaries, dead `0.10.2` packaging bloat, non-reproducible Python asset scripts, and broken HTTPS crash reporting on macOS/ARM64.
  - **Recommendation**: Delete `libraries/love/*.deb`, document/pin provenance (or CI-build from source) for `https.dll`/`https.so`, pin `scripts/requirements.txt`, and complete `.gitattributes`.
  - **Effort**: M

- **OPS-04 | Info | Confidence: High | RISK**
  - **Evidence**: Shallow `--depth=50` checkout totals ~690 MB+ on disk (`.git` 335M, `sounds` 213M, `assets` 114M, `saves/map_fernhaven.bin` 16M, `docs/asset_manifest.json` 1.35M), with no Git LFS configuration. Recent commits include non-descriptive messages (`c8`, `hmmmm`, `fixxx3`, `uau`, `clean`). Positively, `ErrorHandler.lua` gates Sentry properly and has crash-backup logic (once `SaveManager:copy()` is fixed), though local crash log writing when Sentry is disabled is missing.
  - **Impact**: Slow clones/CI runs and difficult `git bisect`; limited local crash diagnostics for offline users.
  - **Recommendation**: Evaluate Git LFS for large binary assets, write local crash logs to the LÖVE save directory when Sentry is off, and standardize commit messages.
  - **Effort**: M

## 6. Cross-Cutting Themes

1. **Two codebases in one repo (modernized fork vs. legacy upstream)**: Newer modules (`LedgerController`, `FeudalLevyController`, `FiefTradeNetwork`, `State.lua` FFI validator, `DualGridRenderer` specs) show strong engineering discipline, while legacy upstream controllers, structures, and units retain global coupling, blind deserialization, copy-paste bugs, and untested paths.
2. **Coexisting pipelines without unified contracts**: Keeping three terrain renderers alive simultaneously caused a direct depth-buffer convention clash (`0` clear vs `lequal`) between `postshader.lua` and `DualGridRenderer.lua`.
3. **Copy-paste inheritance multiplies bugs**: Because structures and units duplicate hundreds of lines instead of sharing base behaviors, single mistakes replicated across 3 storage buildings (`.key` corruption), 5 military/guild buildings (`isWalkable(xx, yy)`), and 2 crop farmers (`* 1.414` diagonal speed, `self.gy` double-assignment).
4. **Verification gates lag behind active development**: CI only lints 19 files, `orchard_spec.lua` is red on HEAD, and `.gitlab-ci.yml` has drifted far out of sync with the actual GitHub fork workflow.

## 7. Prioritized Remediation Roadmap

### Now (Immediate — Fix Breakages, Data Corruption & Security/Compliance Blockers)
1. **Fix DualGrid depth clear mismatch (`COR-01`)**: Clear depth to `1.0` in `shaders/postshader.lua` when `lequal` depth mode is active; fix `int <= float` in `shaders/blurh.glsl` & `blurv.glsl` (`COR-04`).
2. **Restore green CI (`TST-01`)**: Fix the 3 failing assertions/loop condition in `spec/orchard_spec.lua`.
3. **Fix high-impact gameplay defects (`COR-02`, `COR-03`, `COR-05`, `COR-06`, `COR-07`, `COR-08`)**: Re-index `.key` in `Stockpile`/`Granary`/`Armoury`; add `self.gx +`/`self.gy +` and recursion guard in the 5 military/guild structures; fix `QuarryPuller` `ANIM_PULLER_PART2` and `Quarry:destroy()`; fix farmer diagonal speed & `self.gx`; cap `DeerHerds` loop; patch `MissionController`, `TimeController`, `DestructionController`, and `ArrowController`.
4. **Harden `bitser` and `SaveManager:copy()` (`SEC-01`, `SEC-02`, `SEC-03`, `SEC-04`)**: Enforce size bounds before LZ4 decompression, restrict/disable arbitrary metatable deserialization, guard tag handlers, and make `SaveManager:copy()` perform raw byte copy.
5. **Remove GPL-3.0 mismatch & stale root patch (`OPS-01`, `MNT-03`)**: Delete unused `libraries/lua-star.lua`, `libraries/love/*.deb`, `pass_c9_2_object_vertid_fix.patch`, and untrack `archive/patches/*`.

### Next (Short-Term — Stabilize CI, Security Boundaries & Hot Paths)
1. **Consolidate CI/CD & expand `luacheck` (`OPS-02`, `MNT-02`, `TST-03`)**: Retire/fix `.gitlab-ci.yml`, align `.luacheckrc` `max_line_length = 200` with `.editorconfig`, enable undefined-global/shadow lint checks repo-wide, and add `SaveManager`/`PathController`/`UnitManager` specs.
2. **Investigate dummy-video SIGABRT (`TST-02`)**: Trace `double free or corruption (!prev)` under `SDL_VIDEODRIVER=dummy` with `valgrind`/ASan.
3. **Close remaining security & serialization gaps (`SEC-05`, `SEC-06`, `SEC-07`, `ARC-04`)**: Allowlist dynamic `require`/locale inputs, enable `verify_ssl = true` in `raven/senders/luasocket.lua`, document/pin `https.dll`/`https.so` provenance, gate `lurker`/`prof.connect()` behind debug mode, and migrate legacy controllers off blind `pairs(data)` deserialization.
4. **Fix medium controller/entity defects & hot-path churn (`COR-09`, `PRF-01`, `PRF-03`, `PRF-04`, `PRF-05`)**: Add spatial bucketing to `Soldier:findNearestHostile`, hoist `SiegeEngine` require, cache static shader uniforms without per-frame closures/`pcall`, fix `ControlMap` edge-chunk uploads, and eliminate `Unit:updatePosition` table churn.

### Later (Medium-Term — Structural Simplification & Scalability)
1. **Retire legacy terrain renderers (`ARC-02`)**: Complete Dual-Grid parity and remove `terrain/terrain.lua` / `TerrainRenderer.lua` legacy paths.
2. **Profile and optimize Dual-Grid GPU fill-rate (`PRF-02`)**: Benchmark `raymarchTerrace` + `gl_FragDepth` on integrated GPUs and fix post-parallax UV derivatives.
3. **Decouple `_G` singletons & deduplicate entity classes (`ARC-01`, `MNT-01`)**: Introduce an explicit game context container and extract shared mixins for rally-spot buildings, storage structures, and crop farmers.
4. **Packaging & asset ops (`OPS-03`, `OPS-04`)**: Pin `scripts/requirements.txt`, complete `ATTRIBUTION.md` and `.gitattributes`, add local crash log files, and evaluate Git LFS for large binary assets.

## 8. Open Questions / Missing Context

1. **Distribution & licensing target**: Is `leocura/stone-kingdoms-continued` intended to remain private, or will it be publicly distributed (e.g., GitHub Releases / Flathub) under Apache-2.0? (Determines urgency of `ATTRIBUTION.md`, `https.dll`/`https.so` provenance, and macOS/ARM64 support.)
2. **Save/map trust model**: Are players expected to load community-shared `.bin` maps/saves? (If yes, `SEC-01`/`SEC-02`/`SEC-03` move from Risk to Critical exploit priority.)
3. **Target LÖVE & GPU baseline**: Is LÖVE `11.4` the strict minimum, and are macOS / integrated-GPU / GLSL ES platforms in scope? (Affects `COR-04`, `PRF-02`, and `https` binary coverage.)
4. **Legacy terrain deprecation timeline**: Are `terrain/terrain.lua` and `TerrainRenderer.lua` still required as runtime fallbacks, or can they be removed once Dual-Grid is stabilized?
5. **CI platform**: Is GitHub Actions now the sole authoritative CI, making `.gitlab-ci.yml` safe to delete?

## 9. Appendix

### Reviewed Manifests & Key Files
- **CI / Config / Metadata**: `.github/workflows/ci.yml`, `.gitlab-ci.yml`, `.luacheckrc`, `.editorconfig`, `.gitignore`, `.gitattributes`, `conf.lua`, `config_file.lua`, `crowdin.yml`, `scripts/requirements.txt`, `appstream/io.gitlab.stone_kingdoms.StoneKingdoms.metainfo.xml`, `LICENSE`, `ATTRIBUTION.md`, `README.md`.
- **Entry & Core**: `main.lua`, `global.lua`, `misc.lua`, `lurker.lua`, `objects/State.lua`, `objects/Object.lua`, `objects/objects.lua`, `states/game.lua`, `states/start_menu.lua`, `states/splash_screen.lua`, `states/test.lua`.
- **Terrain & Shaders**: All 13 active Lua modules in `terrain/` and all 10 files in `shaders/`.
- **Controllers, Economy, Combat, Entities**: 23 controllers in `objects/Controllers/`, `FeudalLevyController.lua`, `FiefTradeNetwork.lua`, `UnitStats.lua`, `Structure.lua`, `Keep.lua`, `Market.lua`, `Barracks.lua`, `Stockpile.lua`, `Granary.lua`, `DairyFarm.lua`, `Quarry.lua`, `Mine.lua`, `Unit.lua`, `Worker.lua`, `Soldier.lua`, `WheatFarmer.lua`, `HopsFarmer.lua`, `Tree.lua`, `DeerHerds.lua`, `SmokeLoop.lua`, `sounds/music.lua`, `sounds/speech.lua`.
- **Vendored / Patches / Scripts**: `libraries/bitser.lua`, `libraries/raven/senders/luasocket.lua`, `libraries/jprof.lua`, `libraries/lua-star.lua`, `libraries/love/*.deb`, `https.dll`, `libraries/linux/https.so`, `pass_c9_2_object_vertid_fix.patch`, `archive/patches/*.patch`, all 5 scripts in `scripts/`.

### Commands Run vs. Not Run
- **Run**:
  - `SDL_AUDIODRIVER=dummy timeout 90 xvfb-run -a love . --test --verbose` → exit `3` (`776 successes / 3 failures / 0 errors / 0 pending` in `9.5947s`).
  - `SDL_AUDIODRIVER=dummy SDL_VIDEODRIVER=dummy timeout 60 love . --test` → exit `134` (`double free or corruption (!prev)` on exit).
  - `luacheck` on 19-file CI subset → exit `0` (`0 warnings / 0 errors`).
  - `luacheck --no-color . --exclude-files 'busted/*' 'libraries/*'` → exit `1` (`1,072 warnings / 0 errors` in 412 files).
  - `git apply --check` / `--reverse --check` on all 7 `.patch` files; `file`, `sha256sum`, `readelf`, `dpkg-deb` on binaries/DEBs.
- **Not run (static review only)**:
  - Live interactive gameplay / GPU frame-time profiling / LuaJIT `-jv` trace-abort dumps.
  - `luacov` line-coverage measurement (`luacov`/`luarocks` unavailable).
  - `valgrind` / ASan memory profiling on the `SDL_VIDEODRIVER=dummy` teardown abort.
  - `.gitlab-ci.yml` execution or `makelove` packaging builds.
  - Binary disassembly of `https.dll` / `libraries/linux/https.so`.

### Explicit Assumptions
- **Assumption 1**: LÖVE `11.4` (`conf.lua:53`) is the intended runtime version; `0.10.x` APIs (`setColor(255,...)`) and `0.10.2` `.deb` packages are treated as stale.
- **Assumption 2**: Save files (`.bin`) and map files are treated as potentially untrusted inputs because RTS players commonly share maps and saves; if strictly single-user local-only, `SEC-01`–`SEC-03` remain reliability defects rather than remote exploits.
- **Assumption 3**: `Apache-2.0` (`LICENSE`) is the intended license for the repository.
