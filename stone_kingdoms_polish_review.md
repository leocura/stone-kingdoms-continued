# Stone Kingdoms Continued — Full-Repo Review & Polish Pass

- **Repository:** `leocura/stone-kingdoms-continued`
- **Branch / Commit:** `main` (`5244674`)
- **Date:** 2026-12-23

Overall, the `Phase 0` + `WS-1`–`WS-6` refactor landed cleanly in structure, and all 8 GLSL/Lua shader uniform pairs match 1:1 (zero missing or extra uniforms across 90 uniforms). However, a full-repo pass across `main` (`5244674`) turned up **several concrete bugs where refactor wiring stopped one step short**—plus a batch of **pre-existing bugs in untouched files** (including an active failing test in the headless suite, an infinite loop, a missing method crash, and chunk-boundary corruption).

## 1. Critical Bugs & Active Regressions

1. **`[Refactor]` Lazy-loaded SFX is defeated at startup — `sounds/fx_volume.lua:1-768`, `main.lua:82`, `sounds/fx.lua:1-10`**
   - **What breaks:** `main.lua:82` requires `sounds/fx_volume.lua`, which immediately indexes all 754 `_G.fx[key]:setVolumeLimits(...)` entries. That eagerly instantiates every audio source during `love.load()`, negating WS-6's lazy loader, and will crash startup with `attempt to index a nil value` if any `.ogg` fails to load.
   - **Fix:** Store volume limits declaratively in `fx_volume.lua` and apply `setVolumeLimits(...)` inside `sounds/fx.lua`'s `__index` loader when a source is created (guarded by `if source then`). Also add `if not sfx then return end` at the top of `playSfx` and `playInterfaceSfx` in `global.lua:264, 287`.

2. **`[Refactor]` Occupied rally spots permanently leak on load — `objects/Mixins/RallySpotMixin.lua:187`**
   - **What breaks:** `serializeRallySpots` (line 164) serializes occupants via `_G.state:serializeObject(val)`, producing `{ _ref = obj.id, info = ... }` (no `.id` field). `loadRallySpots` checks `if type(val) == "table" and val.id then`, so every occupied spot skips dereferencing and stores the raw stub table. `isOccupantStale` then sees `nil` on every health/state field and returns `false`, permanently locking the spot.
   - **Fix:** Check `val._ref or val.id` on line 187 and guard the dereferenced object against `nil` before storing it.

3. **`[Refactor]` Poison status effects drop on save/load and skip Lord / uncrewed siege engines**
   - **`objects/Units/Soldier.lua:864, 988-1067`:** `Soldier:serialize`/`load` never persist `poisoned`, `poisonTimer`, `poisonDps`, `poisonTickAccum`, or `poisonSource`, so reloading silently cures poisoned troops.
   - **`objects/Units/Lord.lua:516-589`:** `ArrowController` applies poison fields to `Lord`, but `Lord:update` never calls `StatusEffects.tick(self, dt)`.
   - **`objects/Units/SiegeEngine.lua:503-519`:** `if not self:isCrewed() then return end` (line 512) exits before `Soldier.update`, freezing DoT ticks indefinitely while unmanned.
   - **Fix:** Serialize/restore all 5 poison fields in `Soldier` (and `Lord` if not inherited), call `StatusEffects.tick(self, dt)` in `Lord:update`, and tick status effects before the `isCrewed()` early return in `SiegeEngine:update`.

4. **`[Refactor]` & `[Pre-existing]` Escape routing gaps & frame-polling bleed — `states/game.lua:500-513`, `states/ui/settings/settings.lua:153-157`, `states/ui/main_menu/load_game.lua:155-159`**
   - **What breaks:** `states/game.lua:500-513` omits `STATE_BARRACKS`, `STATE_GUILDS`, `STATE_HOUSE`, `STATE_SETTINGS`, and `STATE_MAIN_MENU_LOAD_SAVE` from the Escape allowlist, so pressing Escape there falls through to `loveframes.TogglePause()`. Meanwhile, `settings.lua:153-157` and `load_game.lua:155-159` poll `love.keyboard.isDown("escape")` inside `closeWindowButton.Update`, causing multi-frame Escape bleed back into the pause/main menu.
   - **Fix:** Remove `isDown("escape")` polling from both `Update` hooks and route all 5 missing states explicitly in `states/game.lua` (and `start_menu.lua`).

5. **`[Pre-existing]` Active failing test in headless Busted suite — `spec/dual_grid_phase3_spec.lua:106-137`**
   - **What breaks:** Running `SDL_AUDIODRIVER=dummy SDL_VIDEODRIVER=dummy love . --test` exits with `1008 successes, 1 failure`: `quad_water_sand_dirt_grass corner tr aa=0.005 expected 3 got 1`. At `(0.96, 0.04)` with `warp = 0.8` and `aa = 0.005`, `TerrainTestFixtures.evaluateBlend` lets warp overpower the corner lock.
   - **Fix:** Inspect the baked SDF value for `quad_water_sand_dirt_grass` at `(119, 4)` and tighten `edgeEnv` corner attenuation in `TerrainTestFixtures.evaluateBlend` (and `shaders/dual_grid_terrain.glsl:790-791`) or fix the SDF corner ramp.

6. **`[Pre-existing]` Unchecked FFI pointer cast can segfault — `terrain/ControlMap.lua:181-183`**
   - **What breaks:** `ffi.cast(..., staging:getFFIPointer())` has no `pcall` or `nil` check; if `getFFIPointer()` returns `nil`, writing `stagePtr[sOff]` (lines 202–210) segfaults instead of falling back to `staging:setPixel`.
   - **Fix:** Wrap `getFFIPointer` in `pcall` and check `rawPtr ~= nil` before casting.

7. **`[Pre-existing]` Depth test left enabled into fullscreen post-processing — `shaders/postshader.lua:134-178, 209-243`**
   - **What breaks:** `objects.draw()` enables depth testing/writing (`objects/objects.lua:669`), and `addTiltshift`, `draw`, and `applyPostGrade` never call `love.graphics.setDepthMode()`. Fullscreen quads drawn against `LOVE_POSTSHADER_BUFFER_RENDER` (which has a depth attachment) can be clipped by the prior frame's depth buffer.
   - **Fix:** Reset `love.graphics.setDepthMode()` (or wrap in `push("all")` / `pop()`) in those three passes.

8. **`[Pre-existing]` Loaded orchards point all 8 trees at the class table — `objects/Structures/Orchard.lua:221-236`**
   - **What breaks:** Inside `Orchard.static:deserialize(data)`, lines 222–236 assign `obj.treeN.parent = self`, where `self` is the `Orchard` class rather than the deserialized `obj`.
   - **Fix:** Change `= self` to `= obj` on lines 222–236.

9. **`[Pre-existing]` Alias objects on chunk boundaries corrupt adjacent chunk meshes — `objects/Object.lua:122-135, 161-168`**
   - **What breaks:** `Object:renderAlias` allocates `newVert` from chunk `(cx, cy)` computed at `(gx - 1, gy - 1)`, then writes into `_G.state.objectMesh[self.cx][self.cy]` (line 133) and later frees `self.vertId` from `(self.cx, self.cy)` in `destroy()`. On chunk borders (`gx % 64 == 0` or `gy % 64 == 0`), vertex IDs cross-contaminate chunks.
   - **Fix:** Store `self.vertCx, self.vertCy = cx, cy` on allocation, use `objectMesh[cx][cy]` on line 133, and free from `(self.vertCx or self.cx, self.vertCy or self.cy)` in `destroy()`.

10. **`[Pre-existing]` Missing `return`, wrong argument type, and herd crash/hang**
    - **`objects/Units/Unit.lua:347-364` (`Unit:pathfind`):** Sets `self.pathState = "No path"` and calls `noPathCallback`, then falls through without `return` and still queries `_G.finder:getPath(...)`.
    - **`objects/Units/Peasant.lua:108` (`Peasant:initialize`):** Passes Lua's built-in `type` function instead of `"Peasant"` to `Unit.initialize(self, gx, gy, type)`.
    - **`objects/Structures/HopsFarm.lua:465-470` (`HopsFarm:join`):** Calls `worker:die()` when `self.health == -1` instead of `worker:quitJob()` (unlike `WheatFarm` and `Orchard`).
    - **`objects/Herds/RabbitHerds.lua:30-41, 101-110`:** `respawnHerd` calls non-existent `self:spawnRabbit(...)` (nil call crash), and `moveHerd`'s `repeat ... until getWalkable == 0` has no iteration cap or bounds clamp (hard hang if enclosed by walls/water).

## 2. High-Priority Polish & Incomplete Refactor Wiring

### Refactor Loose Ends

- **Live resize & relayout hooks never fire (`main.lua:87-95`, `states/ui/base.lua:22-43`):** `love.resize` calls `uiBase.updateDimensions(width, height)` instead of `uiBase.onResize(width, height)`, and `registerRelayout` has zero callers outside `spec/ws3_ui_input_router_spec.lua`. Wire `onResize` in `love.resize` and register HUD/window callbacks (or trim the unused API).
- **Ledger scroll & `1x`/`5x`/`10x` trade toggle partially wired (`states/ui/ledger/ledger_overlay.lua:369-386, 712-717, 779-838`):** `scrollOffset` updates on mouse wheel, but `draw()` never applies `setScissor` or `translate(0, -scrollOffset)`. Meanwhile, `buildTradeSnapshot` still hardcodes `+ 5` / `>= 5` instead of `LedgerOverlay.tradeQuantity`, and `drawTradeBody` (line 713) omits the `capOk` check.
- **Sound config debounce never flushes on quit (`states/ui/settings/window_sound.lua:9-33, 38-78`, `main.lua:98-108`):** `flushSoundConfig` is module-local, `flushSoundConfig(false)` is never invoked anywhere, and `love.quit()` never flushes pending volume changes. Slider updates also only rescale `_G.CURRENT_MUSIC`, leaving active looping SFX/ambience unadjusted.
- **Pause menu exit confirmation stays stuck (`states/ui/pause/menu.lua:56-66, 122-137`):** `loveframes.TogglePause()` never calls `frMenu.cancelExitConfirm()`, so clicking Exit once and resuming leaves the button stuck on `"Confirm Exit?"` next time you pause.
- **`StructureStats` coverage & health drift (`objects/Combat/StructureStats.lua:4-62`):** Only 6 structures use `StructureStats`. `SquareTower`, `PerimeterTower`, `WoodenTower`, `WoodenPerimeterTower`, `WoodenDefenseTower`, `StoneGateBig`, and `WoodenGateBig` are missing, and defense structures hardcode drifting HP (`BoilingOilPot.lua:54-55` uses `80` vs `120` in `StructureStats`; `KillingPits.lua:35-36` uses `40` vs `50`; `PitchDitch.lua:37-38` hardcodes `50`).
- **Water fast-path creates shoreline seam (`shaders/dual_grid_terrain.glsl:705-712` vs `903-909`):** Water multiplies by raw `Texel(u_shadowLightmap, lmUv).r` and returns early before `u_shadowTint`, `u_seasonTint`, `u_biomeTint`, and `u_saturation` are applied.
- **`SaveManager` rollback & Windows atomicity (`objects/Controllers/SaveManager.lua:215-238, 320-338`):**
  - `SaveManager:load` destroys `_G.state` (line 324) *before* verifying the save file exists or parses cleanly.
  - On Windows, `os.rename` fails when `dst` exists and falls back to non-atomic overwrite, and state vs. metadata commits aren't rolled back together if metadata fails.
- **`State:destroy` misses three stateful singletons (`objects/State.lua:217-303`):** `ArrowController` (`fireImpactHooks`, `poisonImpactHooks`, `landingEffects`), `WallController` (`clicked`, `lastFinalGX/Y`, `buildingCount`), and `HighlightView` (`lastStructure` strong ref) survive across reload/new game.
- **`LedgerController` capacity & listener loose ends (`objects/Controllers/LedgerController.lua:105-141, 153-173`):** `recalculateCapacities` skips resetting capacities to `0` when all stockpiles/granaries are destroyed (`if spSlots > 0`); `notifyBalanceChange` is never called by any mutation method; `syncPhysicalSpoilage` subtracts `whole` from `_spoilagePhysicalAccum` before clamping to available physical stock.
- **`Baker` / `Bakery` economy wiring (`objects/Units/Baker.lua:254-267`, `objects/Structures/Bakery.lua:353-388`):** `ProductionChains.bakeBread` is called with `allowLegacyFallback = false` (silently drifting if physical flour lacks a ledger balance), and `workplace.preserveMode == "hardtack"` is checked in `Baker.lua` but never initialized, toggled, or serialized in `Bakery.lua`.
- **`JobController:makeWorker` overwrites quit state (`objects/Controllers/JobController.lua:106-114`):** If `workplace.health == -1`, `join` calls `worker:quitJob()`, then line 112 unconditionally sets `worker.state = "Go to workplace"` with `self.workers` already decremented.
- **`MissionController` save/load & starting weapons (`objects/Controllers/MissionController.lua:153-155, 448-497`):** `serialize`/`deserialize` drop `missionName`, `timeLimit`, `NoTimeLimit`, `goals`, `saved`, and `missionNumber`; `setWeapons()` never retries if no armoury exists at mission start.

### Pre-Existing Codebase Issues

- **Graphics apply ignores config & HiDPI (`states/ui/settings/window_graphics.lua:70-71, 294-326`, `shaders/postshader.lua:96-110, 144`):** `window_graphics.lua` hardcodes `resizable = true`, ignores `config.video.fullscreenType`, skips `love.postshader.refreshScreenSize()`, and never refreshes `resolutions` when switching displays. `postshader.lua:144` sends `love.graphics.getWidth()/getHeight()` instead of canvas pixel dimensions (skewing HiDPI blur), and `postshader.release()` doesn't release shaders, LUTs, or `UniformCache` instances.
- **GLSL ES / older GLSL 1.20 portability (`shaders/blurh.glsl:1-7`, `shaders/blurv.glsl:1-7`):** Non-constant loop bound `float(i) <= steps` and inline uniform initializers (`extern vec2 screen = ...`) fail on strict ANGLE/GLES/Mesa drivers. Use a constant loop ceiling + `break` (like `shadow_raymarch.glsl:61-62`) and drop inline initializers.
- **`TaxController` emits post-mutation `autoTax` values (`objects/Controllers/TaxController.lua:94-99, 147-183`):** Collects gold using the old rate, mutates `taxLevel`/`goldFactor`/`moodFactor`, and *then* emits `Events.OnTaxCollected` with the new values. `setTaxLevel` also never updates `self.taxOption`.
- **`PathController` accepts stale async paths (`objects/Controllers/PathController.lua:24, 127-153`):** `invalidateCache()` increments `cacheGeneration`, but `update()` never checks it on incoming worker-thread results, caching pre-invalidation paths as valid.
- **`BuildController:build` ignores `buildGx`/`buildGy` (`objects/Controllers/BuildController.lua:535-632`):** Computes `buildGx = gx or self.gx` on lines 539–540, then uses raw `gx`/`gy` on 13 subsequent lines (nil-arithmetic crash if called without coords). `purchaseBuilding` (line 522) also skips `Events.OnGoldChanged`.
- **UI/widget leaks:** `ActionBar:updatePopulationCount` (`states/ui/ActionBar.lua:382-385`) registers a `_G.bus.on(Events.OnPopulationChange, print)` listener on *every call* in debug mode; `widgets.lua:189-191` (`addButton`) creates an orphan `rowBackground` image at `(0, 0)` on every button.
- **Unit/structure edge cases:**
  - `Commander.lua:29`: `WaypointFloat:draw` uses `love.timer.getDelta()` instead of `_G.dt`, so waypoint animations run while paused.
  - `Commander.lua:387-394`: `gotoUserWaypoint` callback sets `v.state = "Going to waypoint"` without checking `Factions.isAlive(v)`.
  - `Unit.lua:56-63, 203`: `Unit:die` isn't re-entry guarded and doesn't clamp `population >= 0`; `Unit:animate` line 203 skips nil-checking `quad` before `getViewport()`.
  - `Ox.lua:206-257`: unguarded `an[anData.animationIdentifier]` in `Ox:load`, unguarded `self.workplace.quantity` in `Ox:update`, and silent stone loss when stockpile is full.
  - `BoilingOilPot.lua:121-208, 297-301` & `PitchDitch.lua:117-217`: `BoilingOilPot` never initializes/persists `self.faction` or relinks `eng.assignedOilPot` on load; `PitchDitch:load` doesn't restore walkability (`setWalkable(..., 0)`) or `ignitedBy`.
  - `DualGridRenderer.lua:60-77, 364-389`: `clear()` sets `self.shader = nil` without calling `self.shader:release()`; `loadSdfAtlas()` leaves `rawData` (`FileData`) unreleased.
  - `spec/love-mocks.lua:182-184`: `getWidth()` returns `1080` and `getHeight()` returns `1920` (swapped vs. `getDimensions()`).

## 3. Medium Loose Ends & Edge Cases

- **`[Refactor]` `states/game.lua:419-465`:** When `LedgerOverlay` is visible, key repeats and keys `4`–`0` still leak to `ActionBar:keypressed`; game-speed hotkeys still fire while `_G.paused`; lines 462–465 duplicate the Escape check from lines 419–422.
- **`[Refactor]` `objects/Structures/Orchard.lua:273-337`:** Unlike `WheatFarm` and `HopsFarm`, `Orchard:work` never checks `SeasonCalendar.isGrowingSeason(...)`, allowing year-round winter apple harvests.
- **`[Refactor]` `sounds/music_playlist.lua:21, 53-66`:** `states/game.lua:234` calls `playlist()` without `dt` (freezing crossfades while paused); line 62 sets `fadingStartVolume = targetVolume` instead of `_G.CURRENT_MUSIC:getVolume()`; line 65 clears `shuffledMoods[mood] = nil` on every transition, defeating non-reshuffling.
- **`[Refactor]` `objects/Controllers/BuildController.lua:118-127`:** `deserialize` doesn't reset `onBuildCallback`, `lastBuilding`, or `firstTerrainHeight`.
- **`[Refactor]` Legacy `TerrainRenderer` leftovers:** `objects/State.lua:250-251` and `terrain/terrain.lua:1155-1156` still reference `_G.TerrainRenderer`, and `shaders/postshader.lua:195` still requires deprecated `assets.tiles.terrain_v2_manifest` for seasonal LUT paths.
- **`[Pre-existing]` Serialization & validation hardening:**
  - `objects/State.lua:414, 455, 709` use `_G.state` instead of `self`; lines 670–680 assign `load.resources`/`food`/`weapons` without merging defaults for newly added keys.
  - `FoodController.lua:167-173` and `WeaponController.lua:124-137` lack type/enum validation in `deserialize`.
  - `RationController.lua:357-379` (`setRationLevel`) doesn't validate `RATION_LEVELS[level]` (unlike `setTierRationLevel`).
  - `Soldier.lua:206, 926-943, 1040-1046`: throws hard `error()` if `_G.selectedRecruitLocation` is nil/full; `Soldier:load` discards patrol/attack-move destinations and combat timers.
  - `HopsFarm.lua:82-88, 502-514`: `HopsFarmPlant:reset` skips resetting `hopsMatureCounter` and `startedGrowing`.
  - `Baker.lua:180-208`: permanently sticks if `foodpile`/`stockpile` `nodeList` is empty.
  - `config_file.lua:13-43, 87-115` & `conf.lua:17, 80`: `defaultConfig.video` lacks `resizable`; `conf.lua:80` hardcodes `fullscreentype = "desktop"`; `config:new` doesn't validate numeric/boolean video fields.
  - `states/ui/settings/window_interface.lua:7, 18, 130, 146-154`: leaks globals `indexOf` and `xboffset`, crashes if `currentLang` isn't found in `translations`, and passes nil `button.back` as parent on line 130.
  - `states/ui/settings/widgets.lua:154, 161`: slider value ignores `min` and prints unrounded float noise (`14.000000000000002%`).
  - `terrain/TerrainTestFixtures.lua:137-202`: accumulates all 4 biomes instead of mirroring the shader's top-2 pruning (`dual_grid_terrain.glsl:770-850`).
  - `terrain/ControlMap.lua:225-227`: silent `pcall` swallows `replacePixels` GPU upload errors.
  - `misc.lua:5-11, 53-100, 137-142, 214-217`: bare globals `ScreenToIsoX/Y`, duplicate `arrayRemove`/`removeFromProjectilesArray`, unguarded nil returns in `update()`/`draw()`.
  - `shaders/postshader.lua:119`: allocates a fresh `{ canvas, depth = true }` table every frame in `setBuffer`.

## 4. Cleanup, CI & Repo Hygiene

- **CI `luacheck` gap (`.github/workflows/ci.yml`):** The explicit `luacheck` file list omits all 7 new refactor specs (`spec/phase0_*` and `spec/ws1_*`–`spec/ws6_*`) as well as `states/ui/settings/*` (where `window_graphics.lua:43` currently has an unused loop variable `i`). Full repo `luacheck` still has 2,861 warnings outside the gated list (including 90 in `spec/love-mocks.lua`), and `.luacheckrc`'s `allow_defined = true` masks accidental global definitions like `ScreenToIsoX`, `indexOf`, and `xboffset`.
- **Stale docs & root clutter:**
  - `docs/TERRAIN_RENDERER.md` still describes the removed Pass C9 `TerrainRenderer` / `terrain.glsl` workflow.
  - `README.md` lists Git LFS as prerequisite #1, contradicting `docs/GIT_LFS_EVALUATION.md`.
  - `CHANGELOG.md` stops at `0.6.1`.
  - `stone_kingdoms_continued_code_review.md` (54 KB) sits in the repo root rather than `archive/roadmaps/`.
  - `https.dll` (Windows PE32+ binary for optional Sentry HTTPS) and debug-only `lurker.lua`/`lume.lua` are currently bundled into the CI `.love` package.
- **Minor dead code:** `Commander.lua:47` (`self = nil`), `Baker.lua:189-193` (unreachable branch), `SaveManager.lua:161-182` (`delete` doesn't clear `savefileChunkSize`), `window_hotkeys.lua` (empty stub), `ActionBar.lua:366-374` (no negative-gold branch), and inline default-value comment drift in `shaders/dual_grid_terrain.glsl:48, 51-52`.

## Recommended Polish Pass Order

1. **Immediate correctness & test greenness (1–2 hrs):** Fix `spec/dual_grid_phase3_spec.lua:124`, `RallySpotMixin.lua:187`, `sounds/fx_volume.lua` + `global.lua` nil guards, `Orchard.lua:221-236`, `Object.lua:122-168`, `Unit.lua:347`, `Peasant.lua:108`, `HopsFarm.lua:468`, `RabbitHerds.lua:38, 101`, and `ControlMap.lua:181`.
2. **Finish WS-1/WS-2/WS-3/WS-4/WS-6 wiring (2–3 hrs):** Wire `love.resize` → `uiBase.onResize`, Ledger scroll scissor/translate + `tradeQuantity`, Escape allowlist + remove `isDown("escape")` polling, `cancelExitConfirm`, `flushSoundConfig` on quit, `StructureStats` parity, `StatusEffects` persistence + `Lord`/`SiegeEngine` ticks, water `u_shadowTint`/atmosphere parity, `State:destroy` remaining singletons, and `SaveManager` pre-validation.
3. **Hardening & hygiene (1–2 hrs):** `postshader.lua` depth-mode reset + HiDPI + `release()`, GLSL loop bounds in `blurh`/`blurv`, `PathController` generation check, `TaxController` `autoTax` event timing, `BuildController:build` `buildGx`/`buildGy`, CI `luacheck` list update, and root/docs cleanup.
