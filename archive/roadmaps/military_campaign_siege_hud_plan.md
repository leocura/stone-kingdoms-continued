# Stone Kingdoms — First-Class Military Campaign, Siege HUD & Raider Skirmish Plan

## Overview & Locked Architecture Decisions

Turn Stone Kingdoms' existing-but-hidden combat, raid, destructible fortification, castle trap, and AI Lord systems (`WaveController`, `AILordProfiles`, `DiplomacyController`, `DefenseController`, `DestructionController`, `MissionController`) into a complete, first-class gameplay loop reachable directly from the Main Menu without touching the developer console.

### Locked Design & Balancing Decisions

1. **7 Single-Concern Implementation Phases:**
   - Each phase touches a bounded set of `3–6` core files with explicit function signatures, event payloads, `bitser` serialization schemas, UI frame coordinates, out-of-scope rules, and a dedicated Busted spec file so each phase fits comfortably in a single fresh chat context without scope creep.
2. **Main Menu & Entry Flow (`Unified Campaign Tabs + Freebuild Raiders`):**
   - Keep the 5-button Main Menu flag banner (`states/ui/main_menu/menu.lua`) unchanged (`Freebuild`, `Campaign`, `Load`, `Options`, `Exit`).
   - Upgrade the Campaign window (`states/ui/economic/window.lua`) with **Economic | Military** tabs backed by isolated progress files (`CampaignData.bin` vs. `MilitaryCampaignData.bin`) and a **Rival Lord Dossier** panel in the Military tab.
   - Upgrade the Freebuild window (`states/ui/freebuild/window.lua`) with **Rival Raiders** (`Peaceful`, `Baron Rickard`, `Lady Seraphina`, `Duke Aldric`, `Lord Malcor`, `All Rival Lords (Rotating)`) and **Raid Intensity** (`Light`, `Standard`, `Relentless`) selectors.
3. **Progression & Tier Alignment (`EngineersGuild` Tier 4 → Tier 3):**
   - In `states/ui/construction/level_2_castle.lua`, `BoilingOilPot` and `PitchDitch` already unlock at **Tier 3 (`Keep`)**, whereas `EngineersGuild` (required to train `Engineer` units to man oil pots and build counter-siege engines) was gated at **Tier 4 (`Fortress`)**.
   - Move `EngineersGuild` to **Tier 3 (`Keep`, 50 Wood + 100 Stone)** so players can field Engineers and oil/siege defenses in Mission 4, keeping **Tier 4 (`Fortress`, 200 Stone + `SquareTower`/`RoundTower`/`StoneGateBig`)** as Mission 5's capstone milestone.
4. **Wave Pacing & Pathfinding-Safe Raider Caps (`1x` Speed, `30s = 1 In-Game Month`):**
   - **Military Campaign:** `120s–180s` (`4–6` months) initial peacetime after Keep/Stockpile/Granary placement before Wave 1, and `90s–135s` (`3–4.5` months) between subsequent waves.
   - **Freebuild Raiders:**
     - `Light`: `240s` initial peacetime (`8` months), `180s` recurring interval (`6` months), max `14` units/wave.
     - `Standard`: `150s` initial peacetime (`5` months), `120s` recurring interval (`4` months), max `20` units/wave.
     - `Relentless`: `90s` initial peacetime (`3` months), `75s` recurring interval (`2.5` months), max `28` units/wave.
   - Wave timers advance **only while `_G.BuildController.start == false`** (post-Granary placement) so map inspection before placing starter buildings never consumes peacetime.
5. **Tactical Siege HUD & 25-Second Directional Scout Warnings:**
   - Replace the raw `misc.lua` top-right `goalsList` text print (which currently collides with `DiplomacyController`'s `360×84` toast at `y = 16`) with `states/ui/siege/siege_hud_overlay.lua` anchored at `y = 112`.
   - `25s` before each wave (`SCOUT_LEAD_TIME = 25.0`), fire `Events.OnWaveApproaching` once with directional edge metadata (`NORTH`/`EAST`/`SOUTH`/`WEST`), Scribe alert + horn cue, AI Lord taunt toast, directional HUD banner, and click / `Space` (`EVENT.CenterViewToRaid`) camera snap.
6. **Hybrid Stronghold Objectives & Interactive Battle Summary Modal:**
   - `military1`–`military2` are pure wave-survival missions; `military3`–`military5` pair wave survival with Stronghold castle/economy goals (`Keep` / `Fortress` tier upgrades, Bread stockpiling, Gold accumulation, `EngineersGuild` construction). Defeat triggers on **Lord death** (`lord_died`) or **year deadline** (`time_limit`).
   - On Victory or Defeat, auto-pause simulation (`_G.paused = true`) and display an interactive Battle Summary modal (`states/ui/siege/battle_summary_overlay.lua`) showing the AI Lord's portrait & closing quote, battle/realm telemetry, and context-aware actions (`Next Mission`, `Keep Playing (Sandbox)`, `Retry Mission`, `Load Save`, `Main Menu`).

---

## Cross-Phase Invariants & Audited Pitfalls

Every phase must preserve these invariants:

1. **Pre-Placement `gameTime` Drift vs. Unit-Test `gameTime` Compatibility:**
   - `objects/objects.lua:969` increments `_G.state.gameTime` even while `_G.BuildController.start == true`, whereas `states/game.lua:161` gates `WaveController:update(dt)` behind `if not _G.BuildController.start`.
   - `WaveController` must accumulate `self.missionElapsed = (self.missionElapsed or 0) + dt` inside `WaveController:update(dt)` and compute `effectiveTime` so existing unit tests that set `_G.state.gameTime = 30` directly (without advancing `dt` by 30s) still pass unchanged:
     - On `setWaves()`, set `self.missionElapsed = 0` and `self.startGameTime = nil`.
     - On `WaveController:update(dt)`, if `self.startGameTime == nil`, set `self.startGameTime = (_G.state and _G.state.gameTime) or 0` **only when `(_G.BuildController and _G.BuildController.start) == true` or `self._anchorOnFirstTick == true`**; specifically: record `self.baseGameTime = (_G.state and _G.state.gameTime) or 0` inside `setWaves()`, and whenever `_G.BuildController and _G.BuildController.start` transitions from `true` to `false` (or while `start == true` hasn't finished), reset `self.baseGameTime = (_G.state and _G.state.gameTime) or 0`. Then `effectiveTime = math.max(self.missionElapsed, ((_G.state and _G.state.gameTime) or 0) - (self.baseGameTime or 0))`.
     - Result: In real gameplay (`BuildController.start == true` for 45s while placing Keep/Stockpile/Granary), `baseGameTime` updates to `45s` on the first post-placement tick so `effectiveTime` starts at `0s`! In headless unit tests (`BuildController.start` is `false`/unset, `_G.state.gameTime` set from `0` to `30`), `baseGameTime` is `0`, so `effectiveTime == 30`!
2. **Valid `lockedBuildings` Button IDs (Do NOT Use Structure Class Names Blindly):**
   - `states/ui/construction/level_1.lua:132` (`disableUnavailableButtons`) matches `MissionController:getLockedBuildings()` against `buttonList` keys in `level_2_*.lua`, **not** `Structure.name`:
     - `level_2_castle.lua` keys: `"castle"`, `"woodenBuildings"`, `"stoneBuildings"`, `"defenses"`, `"woodenbarracks"`, `"stoneBarracks"`, `"engineersGuild"`, `"tunnelersGuild"`, `"stable"`.
     - `level_2_resource.lua` keys: `"stockpile"`, `"woodcutter"`, `"quarry"`, `"ox"`, `"ironMine"`, `"pitchRig"`, `"market"`.
     - `level_2_shield.lua` keys: `"armoury"`, `"fletcherWorkshop"`, `"poleturnerWorkshop"`, `"blacksmithWorkshop"`, `"armorerWorkshop"`, `"tannerWorkshop"`.
   - Every mission's `lockedBuildings` array must exclusively use these exact `buttonList` keys.
3. **Keep Upgrade `BuildingManager` Registration & Non-Forced `OnBuildingDestroyed`:**
   - `BuildController:upgradeKeep(level)` destroys the previous Keep using `DestructionController:destroyAtLocation(..., true, nil, true)` (`force = true`, `noRefund = true`) and spawns `WoodenKeep` / `Keep` / `Fortress` without calling `_G.BuildingManager:add(...)`.
   - Always call `_G.BuildingManager:add(upgradedKeep)` in `upgradeKeep`, and emit `Events.OnBuildingDestroyed(structure, noRefund)` in `DestructionController:destroyAtLocation` **only when `not force`**, so Keep upgrades never increment `structuresLost`.
4. **Headless Test & Lint Gates (Required at the End of Every Phase):**
   - Headless Busted: `HOME=/tmp/love_data XDG_DATA_HOME=/tmp/love_data XDG_RUNTIME_DIR=/tmp/love_rt love . --test` → `0 failures, 0 errors`.
   - CI `luacheck`: `luacheck . --exclude-files 'busted/*' 'libraries/*' --only 11 12 13 14 41 42 43` → `0 warnings, 0 errors`.
   - Strict `luacheck` on all newly created `.lua` files → `0 warnings, 0 errors`.

---

## Implementation Phases

### Phase 1: Post-Placement Wave Clock, 25s Scout Telegraphing & Advisor/Lord Alert Hooks

**Goal:** Give `WaveController` an accurate post-placement clock, a 25-second advance directional scout warning event (`Events.OnWaveApproaching`), a structured HUD query API (`getHudStatus()`), and audio/toast reactions in `ScribeController` and `DiplomacyController`, with full `bitser` save/load parity.

**Files in Scope:**
- `objects/Enums/Events.lua`
- `objects/Controllers/WaveController.lua`
- `objects/Controllers/ScribeController.lua`
- `objects/Controllers/DiplomacyController.lua`
- `spec/military_wave_telegraph_spec.lua` (new)
- `spec/objects_spec.lua` (register new spec)

**Explicitly Out of Scope:** Endless Freebuild wave generation (Phase 6), `MissionController` campaign tracks/stats (Phase 2), on-screen HUD rendering (Phase 3).

**Technical Specifications:**
1. **`Events.lua`:**
   - Append `OnWaveApproaching = 33` (keep all existing enum values `1..32` and snake_case aliases untouched).
2. **`WaveController.lua`:**
   - Constants: `WaveController.static.SCOUT_LEAD_TIME = 25.0` (seconds) and `MONTH_SECONDS = 30.0`.
   - Post-placement clock fields initialized in `initialize()` and reset in `setWaves(waves)`:
     - `self.missionElapsed = 0`
     - `self.baseGameTime = (_G.state and _G.state.gameTime) or 0`
     - `self.awaitingPlacement = (_G.BuildController and _G.BuildController.start) == true`
     - `self.approachingInfo = nil` (latest scouted-but-unspawned wave summary)
     - `self.lastSpawnedInfo = nil` (`{ direction, anchorGX, anchorGY, lordId, waveIndex, totalWaves, message, spawnedAtElapsed }`)
   - In `WaveController:update(dt)`:
     - If `_G.BuildController and _G.BuildController.start` is `true`, keep `self.awaitingPlacement = true`, sync `self.baseGameTime = (_G.state and _G.state.gameTime) or 0`, and `return`.
     - On the first tick where `self.awaitingPlacement` flips from `true` to `false`, set `self.awaitingPlacement = false` and `self.baseGameTime = (_G.state and _G.state.gameTime) or 0`.
     - Advance `self.missionElapsed = (self.missionElapsed or 0) + dt` and compute `effectiveTime = math.max(self.missionElapsed, ((_G.state and _G.state.gameTime) or 0) - (self.baseGameTime or 0))`.
   - Direction helper `WaveController:describeSpawnDirection(spawnEdge)`:
     - For string edges `"north"`, `"south"`, `"east"`, `"west"`, return that lowercase string (default `"north"`).
     - For coordinate tables `{ gx, gy }`, compare normalized distance to the 4 map borders (`mapW`, `mapH`) and return the closest cardinal edge (`"north"`, `"south"`, `"east"`, `"west"`).
   - Remaining-time helper `WaveController:getWaveEtaSeconds(wave, effectiveTime, currentMonth, currentYear, monthTimer)`:
     - If `wave.triggerTime ~= nil`: return `math.max(0, wave.triggerTime - effectiveTime)`.
     - If `wave.triggerYear ~= nil` or `wave.triggerMonth ~= nil`: convert target `(year, month)` minus current `(currentYear, currentMonth)` into months × `30.0` minus `(monthTimer or 0)`.
   - Scout warning check in `WaveController:update(dt)` (before spawning due waves):
     - Assigning 1-based `wave.waveIndex` (`1..self.totalWaves`) inside `setWaves(waves)` when absent.
     - For each pending wave where `not wave._scouted`: if `0 < eta` and `eta <= SCOUT_LEAD_TIME`, mark `wave._scouted = true`, resolve `anchorGX, anchorGY = self:resolveSpawnAnchor(wave.spawnEdge)`, build `info = { direction = self:describeSpawnDirection(wave.spawnEdge), anchorGX = anchorGX, anchorGY = anchorGY, lordId = wave.lordId, leadSeconds = eta, waveIndex = wave.waveIndex, totalWaves = self.totalWaves, message = wave.scoutMessage or wave.message }`, set `self.approachingInfo = info`, and emit `_G.bus.emit(Events.OnWaveApproaching, wave, info)`.
   - Update `spawnWave(wave)` to clear `self.approachingInfo` if it matches `wave.waveIndex`, populate `self.lastSpawnedInfo` (`direction`, `anchorGX`, `anchorGY`, `lordId`, `waveIndex = self.spawnedWavesCount`, `totalWaves = self.totalWaves`, `message`, `spawnedAtElapsed = self.missionElapsed`), and keep `Events.OnWaveSpawned` emission intact.
   - Add `WaveController:getHudStatus()` returning:
     ```lua
     {
         totalWaves = self.totalWaves,
         spawnedWavesCount = self.spawnedWavesCount,
         pendingWavesCount = #self.waves,
         activeRaiderCount = self:getActiveRaiderCount(),
         nextWaveEta = <lowest eta across self.waves or nil>,
         nextWaveDirection = <direction of soonest wave or nil>,
         nextWaveLordId = <lordId of soonest wave or nil>,
         approaching = self.approachingInfo, -- live-updated leadSeconds
         lastSpawned = self.lastSpawnedInfo,
         isEndless = false, -- extended in Phase 6
         stopped = self.stopped,
     }
     ```
   - Extend `WaveController:serialize()` / `deserialize(data)` to persist `missionElapsed`, `baseGameTime`, `awaitingPlacement`, `approachingInfo`, `lastSpawnedInfo`, and per-wave `waveIndex` + `_scouted` flags (defaulting safely when loading legacy saves without those keys).
3. **`ScribeController.lua` & `DiplomacyController.lua`:**
   - In `ScribeController:subscribe()`, add `Events.OnWaveApproaching` listener (stored in `self.eventHandles` for clean `unsubscribe()`): call `selfRef:triggerUnhappyEvent()` and `selfRef:playAdvisorSfx("drumhorn", "wave_scout_horn", 15)`.
   - In `DiplomacyController:subscribe()`, add `Events.OnWaveApproaching` listener (stored in `self.eventHandles`): if `info and info.lordId` is valid, `setActiveLord(info.lordId)` and call `selfRef:showMessage(profile.id, "taunt", nil, 5.5, false)` so the rival lord taunts as scouts spot their approaching banner without overwriting an active breach/raid toast.

**Phase 1 Tasks:**
- [x] Add `OnWaveApproaching = 33` to `objects/Enums/Events.lua`.
- [x] Implement post-placement clock (`missionElapsed` / `baseGameTime` / `awaitingPlacement`), `describeSpawnDirection`, `getWaveEtaSeconds`, 25s `OnWaveApproaching` emission, `getHudStatus()`, and `bitser` persistence in `objects/Controllers/WaveController.lua`.
- [x] Subscribe `ScribeController` and `DiplomacyController` to `Events.OnWaveApproaching` with proper `unsubscribe()` cleanup.
- [x] Create `spec/military_wave_telegraph_spec.lua` (and register in `spec/objects_spec.lua`) testing: (a) 45s of `BuildController.start == true` pre-placement `gameTime` does not consume `triggerTime`, (b) direct `_G.state.gameTime` mutation in legacy tests still triggers waves at the exact timestamp, (c) `OnWaveApproaching` fires exactly once at `T - 25s` with accurate cardinal direction & anchor coordinates and survives `serialize`/`deserialize` without double-firing, and (d) Scribe + Diplomacy hooks fire and clean up.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 2: Campaign Track Isolation, Tier Goals, Keep Upgrade Fix & Battle Telemetry

**Goal:** Partition Economic (`CampaignData.bin`) vs. Military (`MilitaryCampaignData.bin`) campaign state, support `"tier"` goals and structured HUD objective queries in `MissionController`, fix `BuildController:upgradeKeep` registration & `EngineersGuild` Tier 3 unlock, emit non-forced `Events.OnBuildingDestroyed`, and record serializable `battleStats` telemetry.

**Files in Scope:**
- `objects/Controllers/MissionController.lua`
- `objects/Controllers/BuildController.lua`
- `objects/Controllers/DestructionController.lua`
- `states/ui/construction/level_2_castle.lua`
- `states/ui/economic/window.lua` (listener guard only; full tab UI is Phase 5)
- `spec/military_mission_telemetry_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** Authoring `military1..5.lua` files (Phase 4), Campaign window tab UI (Phase 5), Battle Summary modal rendering (Phase 7).

**Technical Specifications:**
1. **Campaign Track Partitioning (`MissionController.lua` & `states/ui/economic/window.lua`):**
   - Constants:
     - `ECONOMIC_CAMPAIGN_PATH = "CampaignData.bin"`
     - `MILITARY_CAMPAIGN_PATH = "MilitaryCampaignData.bin"`
   - Add ` ALLOWED_MISSIONS` entries: `military1 = true, military2 = true, military3 = true, military4 = true, military5 = true`.
   - Static helper `MissionController.parseMissionId(name)`:
     - Match `"^mission(%d+)$"` → returns `"economic", tonumber(idx), ECONOMIC_CAMPAIGN_PATH, 5` (only when `1 <= idx <= 5`).
     - Match `"^military(%d+)$"` → returns `"military", tonumber(idx), MILITARY_CAMPAIGN_PATH, 5` (only when `1 <= idx <= 5`).
     - Otherwise (e.g. `"mission_raid_test"`, `nil`, custom saves) → returns `"custom", nil, nil, 0`.
   - Update victory save logic in `MissionController:Display()`:
     - Resolve `track, idx, savePath, maxMissions = MissionController.parseMissionId(self.missionName)`.
     - Only write `savePath` when `savePath ~= nil`: load existing completions via `self:loadCampaignData(savePath)`, set `completed[1] = true`, and if `idx < maxMissions`, set `completed[idx + 1] = true`, then `bitser.dumpLoveFile(savePath, { currentMission = self.missionName, missionsCompleted = completed }, true)`.
     - Always still emit `_G.bus.emit(Events.OnMissionCompleted, self.missionName)` once when `self.saved` transitions to `true`.
   - Add `MissionController:getUnlockedMissions(track)` (`track == "military"` reads `MilitaryCampaignData.bin`, `"economic"` reads `CampaignData.bin`, always guaranteeing slot `[1] = true`).
   - In `states/ui/economic/window.lua:94`, update the `Events.OnMissionCompleted` listener to check `type(name) == "string"` and `name:match("^mission([1-4])$")` before unlocking `mapList[idx + 1]`, preventing nil/out-of-bounds crashes or cross-track unlocks when `"military1"` completes.
2. **`"tier"` Goal Type & `MissionController:getStructuredGoals()`:**
   - Support `value.resourceType == "tier"` in `MissionController:Display()`:
     - `currentTier = (_G.state and _G.state.tier) or 1`
     - `value.taskDone = currentTier >= (value.taskValue or 1)`
     - Append `value.taskText .. (value.taskDone and "Done" or (tostring(currentTier) .. " / " .. tostring(value.taskValue)))` to `self.goalsList`.
   - Add `MissionController:getStructuredGoals()` returning a deterministic array sorted by goal key (`Quest1`, `Quest2`, ...):
     ```lua
     {
         {
             key = "Quest1",
             resourceType = value.resourceType,
             taskResource = value.taskResource,
             label = value.taskText,
             current = <number>,
             target = value.taskValue,
             done = value.taskDone == true,
         },
         ...
     }
     ```
3. **Keep Upgrade Fix & `EngineersGuild` Tier 3 Realignment:**
   - In `BuildController:upgradeKeep(level)`: capture `local built = WoodenKeep:new(...)` / `Keep:new(...)` / `Fortress:new(...)` and register `_G.BuildingManager:add(built)` on all 3 upgrade branches (`level == 2, 3, 4`).
   - In `states/ui/construction/level_2_castle.lua:97`: change `EngineersGuild` entry from `tier = 4` to `tier = 3` (leaving `TunnelersGuild`, `SquareTower`, `RoundTower`, `StoneGateBig*` at `tier = 4`).
4. **Non-Forced `Events.OnBuildingDestroyed` & `MissionController.battleStats`:**
   - In `DestructionController:destroyAtLocation(gx, gy, force, targetAlias, noRefund)`: after `_G.BuildingManager:remove(structure)` (non-alias branch), if `not force` and `_G.bus and _G.bus.emit`, emit `_G.bus.emit(Events.OnBuildingDestroyed, structure, noRefund == true)`.
   - In `MissionController`: maintain `self.battleStats`:
     ```lua
     {
         raidersSlain = 0,
         troopsLost = 0,
         structuresLost = 0,
         wallsBreached = 0,
         wavesSpawned = 0,
         elapsedSeconds = 0,
         continuedSandbox = false,
     }
     ```
   - Reset `self.battleStats` in `initialize()` and `setMissionState()`.
   - Subscribe once on `MissionController` instance:
     - `Events.OnUnitKilled(victim, _killer)`: if `victim and victim.faction == Factions.ENEMY`, increment `raidersSlain`; elseif `victim and victim.faction == Factions.PLAYER`, increment `troopsLost`.
     - `Events.OnBuildingDestroyed(_structure, noRefund)`: if `noRefund == true` (destroyed by combat/damage, not manual player demolish refund), increment `structuresLost`.
     - `Events.OnWallBreached(_structure)`: increment `wallsBreached`.
     - `Events.OnWaveSpawned()`: increment `wavesSpawned`.
   - Sync `self.battleStats.elapsedSeconds = (_G.WaveController and _G.WaveController.missionElapsed) or (_G.state and _G.state.gameTime) or 0` in `MissionController:Display()` while mission is active (`not self.youWin and not self.youLose`).
   - Persist `battleStats` in `MissionController:serialize()` and restore in `MissionController:deserialize(data)` (with safe zero defaults for legacy saves; if `data.youWin == true` and `data.battleStats == nil`, set `continuedSandbox = true`).

**Phase 2 Tasks:**
- [x] Implement `MissionController.parseMissionId`, `MilitaryCampaignData.bin` isolation, `getUnlockedMissions(track)`, `"tier"` goal evaluation, `getStructuredGoals()`, and `battleStats` event tracking + serialization in `objects/Controllers/MissionController.lua`.
- [x] Guard `Events.OnMissionCompleted` in `states/ui/economic/window.lua` against `nil` and non-`mission1..4` names.
- [x] Register upgraded Keeps (`WoodenKeep`, `Keep`, `Fortress`) in `_G.BuildingManager:add(...)` inside `objects/Controllers/BuildController.lua` and move `EngineersGuild` to `tier = 3` in `states/ui/construction/level_2_castle.lua`.
- [x] Emit `Events.OnBuildingDestroyed(structure, noRefund == true)` when `not force` in `objects/Controllers/DestructionController.lua`.
- [x] Create `spec/military_mission_telemetry_spec.lua` (registered in `spec/objects_spec.lua`) testing: (a) completing `"military1"` writes `MilitaryCampaignData.bin` without touching `CampaignData.bin` or `economic/window.lua`, (b) `"tier"` goals and `BuildingManager:count("Keep")` succeed after `BuildController:upgradeKeep(3)`, (c) `upgradeKeep` does **not** increment `battleStats.structuresLost`, whereas enemy `noRefund` wall/building destruction and unit kills accurately increment `structuresLost`, `wallsBreached`, `raidersSlain`, and `troopsLost`, and (d) `battleStats` round-trips through `bitser`.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 3: Tactical Siege & Objective HUD Overlay + Directional Snap-Camera

**Goal:** Build a crisp, non-overlapping native LÖVE HUD overlay (`states/ui/siege/siege_hud_overlay.lua`) displaying mission objectives, wave progress, next-wave countdown, active raiders, and 25s directional scout warnings with click-and-hotkey (`Space`) camera snapping to the raid edge.

**Files in Scope:**
- `states/ui/siege/siege_hud_overlay.lua` (new)
- `objects/Enums/KeyEvents.lua`
- `objects/Controllers/KeybindManager.lua`
- `objects/GameContext.lua`
- `states/game.lua`
- `misc.lua`
- `locale/source/strings.yaml`
- `spec/siege_hud_overlay_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** Post-match Victory/Defeat modal (Phase 7), Campaign/Freebuild menus (Phases 5–6).

**Technical Specifications:**
1. **Keybind Registration (`KeyEvents.lua` & `KeybindManager.lua`):**
   - Add `CenterViewToRaid = "CenterViewToRaid"` to `objects/Enums/KeyEvents.lua`.
   - Add `EVENT.CenterViewToRaid` to `EVENT_PRIORITY` (right after `EVENT.CenterViewToGranary`) and `[EVENT.CenterViewToRaid] = { "space" }` in `buildDefaultKeybinds()` in `objects/Controllers/KeybindManager.lua` (existing `keybind_manager_spec.lua` auto-validates `EVENT[key] ~= nil` and backfills missing keys in `keybinds.json`).
2. **Layout & Visual Hierarchy (`states/ui/siege/siege_hud_overlay.lua`):**
   - Follow `states/ui/ledger/ledger_overlay.lua` conventions: plain Lua module table, `if _G.testMode then return end` in `draw()`, deterministic layout math separated into `SiegeHudOverlay.buildViewModel()` + `SiegeHudOverlay.computeLayout(screenW, screenH, vm)` so headless Busted tests can assert exact pixel rects, strings, and hitboxes without calling `love.graphics`!
   - **Exact Coordinates (Zero Overlap with `DiplomacyController`):**
     - `DiplomacyController` draws at `x = screenW - 376, y = 16, w = 360, h = 84` (`bottom = 100`).
     - `SiegeHudOverlay` anchors top-right with `panelW = 310`, `marginRight = 16`, `x = screenW - panelW - 16`, `y = 112` (guaranteeing at least `12 px` vertical clearance below `DiplomacyController` at all resolutions).
   - **Visibility Rule (`shouldDisplay(vm)`):**
     - Return `false` (draw nothing) in Peaceful Freebuild when `#vm.goals == 0`, `vm.totalWaves == 0`, `not vm.isEndless`, `vm.activeRaiderCount == 0`, `not vm.youWin`, and `not vm.youLose`.
     - Otherwise render a dark parchment/charcoal card (`rgba(0.08, 0.07, 0.06, 0.86)`) with gold/stone trim (`1.5 px` border) and a `[–]` / `[+]` collapse toggle hitbox (`22×22 px`) in its header.
   - **Card Sections (when expanded):**
     - *Header:* Mission title (or `"Siege Watch"` in Freebuild Raiders) + collapse button.
     - *Wave & Raider Bar (shown when `totalWaves > 0` or `isEndless` or `activeRaiderCount > 0`):*
       - Finite missions: `"Wave X / Y"` (where `X = math.min(totalWaves, spawnedWavesCount + (activeRaiderCount > 0 and 0 or 1))` or `"All Waves Cleared"`).
       - Endless Freebuild: `"Raider Wave #N"`.
       - Next wave ETA: `"Next assault: MM:SS (East)"` when `nextWaveEta ~= nil`.
       - Active raiders pill (crimson accent when `activeRaiderCount > 0`): `"Raiders active: N"`.
     - *Directional Alert Banner (shown during the 25s `approaching` window and for `10.0s` after `lastSpawned`):*
       - Tinted in the rival AI Lord's heraldic color (`AILordProfiles.getProfile(lordId).color` or crimson default).
       - Approaching text: `"Scouts: <Lord Name> from the <DIRECTION>! (<Ns>)"`.
       - Arrived text (first 10s after spawn): `"RAID: <Lord Name> attacking from the <DIRECTION>!"`.
       - Clickable `[Snap Camera (Space)]` button hitbox (`alertSnapHitbox`) that calls `SiegeHudOverlay.snapCameraToRaid()`.
     - *Objectives List (shown when `#vm.goals > 0` or `not NoTimeLimit`):*
       - Each row from `MissionController:getStructuredGoals()` renders `[✓]` (green) or `[ ]` (warm ivory) + `label` + `current / target`.
       - Deadline row when `timeLimit > 0 and not NoTimeLimit`: `"Time Remaining: N yr"`.
   - **Camera Snap Logic (`SiegeHudOverlay.snapCameraToRaid()`):**
     - Target priority: (1) `approaching` (`anchorGX, anchorGY`), (2) first alive unit in `WaveController.activeRaiders` (`raider.gx, raider.gy`), (3) `lastSpawned` (`anchorGX, anchorGY`).
     - If a target `(gx, gy)` exists and `_G.state` + `_G.IsoToScreenX` exist, set `_G.state.viewXview = _G.IsoToScreenX(gx, gy)` and `_G.state.viewYview = _G.IsoToScreenY(gx, gy)` and return `true, gx, gy`; otherwise return `false`.
3. **Engine Wiring (`GameContext.lua`, `states/game.lua`, `misc.lua`, `strings.yaml`):**
   - Register `SiegeHudOverlay` (`globalKey = "SiegeHudOverlay"`, `mode = "game"`) in `objects/GameContext.lua`.
   - In `states/game.lua`: call `_G.SiegeHudOverlay.draw()` right after `_G.DiplomacyController:draw()`; check `_G.SiegeHudOverlay.mousepressed(x, y, button)` right after `LedgerOverlay.mousepressed` in `game:mousepressed`; handle `elseif event == EVENT.CenterViewToRaid then _G.SiegeHudOverlay.snapCameraToRaid()` in `game:keypressed`.
   - In `misc.lua:206`: only draw raw `_G.MissionController.goalsList` if `not (_G.SiegeHudOverlay and _G.SiegeHudOverlay.isActive and _G.SiegeHudOverlay.isActive())`.
   - Add `ui.siege.*` strings to `locale/source/strings.yaml`.

**Phase 3 Tasks:**
- [x] Add `ui.siege` localized strings to `locale/source/strings.yaml`.
- [x] Add `EVENT.CenterViewToRaid` (`"space"`) to `objects/Enums/KeyEvents.lua` and `objects/Controllers/KeybindManager.lua`.
- [x] Implement `states/ui/siege/siege_hud_overlay.lua` (`buildViewModel`, `computeLayout`, `isActive`, `draw`, `mousepressed`, `snapCameraToRaid`, collapse toggle) and register it in `objects/GameContext.lua`.
- [x] Wire draw, mouse click, and `CenterViewToRaid` key handling in `states/game.lua` and suppress duplicate `goalsList` printing in `misc.lua`.
- [x] Create `spec/siege_hud_overlay_spec.lua` (registered in `spec/objects_spec.lua`) testing: (a) hidden in Peaceful Freebuild, visible in Economic/Military/Raider games, (b) `computeLayout(1280, 720)` and `(1920, 1080)` never overlap `DiplomacyController`'s `(screenW - 376, 16, 360, 84)` rect, (c) collapse button toggles compact height, and (d) clicking `alertSnapHitbox` or triggering `snapCameraToRaid()` centers `_G.state.viewXview / viewYview` on approaching/active raiders.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 4: Authored 5-Mission Military Campaign (`military1`..`military5`)

**Goal:** Author 5 escalating, play-balanced Military Campaign missions (`saves/Missions/military1.lua`..`military5.lua`) with localized titles & briefings in `locale/source/strings.yaml`, showcasing all 4 `AILordProfiles`, siege warfare, castle defenses, and Stronghold economic-vs-military tradeoffs.

**Files in Scope:**
- `saves/Missions/military1.lua` (new)
- `saves/Missions/military2.lua` (new)
- `saves/Missions/military3.lua` (new)
- `saves/Missions/military4.lua` (new)
- `saves/Missions/military5.lua` (new)
- `locale/source/strings.yaml`
- `spec/military_campaign_missions_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** UI menu tabs (Phase 5) — all 5 missions must already be loadable via `MissionController:setMissionState("military1".."military5")` and thoroughly validated headlessly in this phase.

**Exact Mission Specifications (All on `map = "map_Fernhaven"`, `8×8` chunks):**

1. **`military1.lua` — `SID.military1.name`: "Wolf at the Palisade" (`Baron Rickard`)**
   - *Theme:* Frontier timber defense against Baron Rickard's raiding vanguard.
   - *Start State:* `startDate = { month = 3, year = 1020 }`, `timeLimit = 0`, `winOnAllWavesCleared = true`, `startPopularity = 60`, `startGold = 800`, `startResources = { wood = 120, stone = 15, wheat = 0, flour = 0, hop = 0, iron = 0, tar = 0, ale = 0 }`, `startFood = { bread = 40, apples = 20, cheese = 0, meat = 0 }`, `startWeapon = { bow = 6, spear = 6 }` (auto-deposited as soon as player places `Armoury`).
   - *Locks:* `lockedBuildings = { "stoneBuildings", "quarry", "ox", "ironMine", "pitchRig", "engineersGuild", "tunnelersGuild", "stable" }`.
   - *Goals:* `{}` (pure wave survival).
   - *Waves (3):*
     - **Wave 1 (`triggerTime = 135`, `"north"`, `lordId = "baron_rickard"`):** `4 Spearman, 2 Archer` — *"Baron Rickard's scouts emerge from the northern woods!"*
     - **Wave 2 (`triggerTime = 240`, `"west"`, `lordId = "baron_rickard"`):** `5 Spearman, 4 Archer` — *"Wolf-clan raiders press toward your western palisade!"*
     - **Wave 3 (`triggerTime = 360`, `"north"`, `lordId = "baron_rickard"`):** `6 Spearman, 5 Archer, 2 Maceman, 1 BatteringRam` — *"Baron Rickard brings a battering ram against your gates!"*

2. **`military2.lua` — `SID.military2.name`: "Arrows in the Mist" (`Lady Seraphina`)**
   - *Theme:* Counter-skirmish & moat/sally defense against The Viper's mobile ranged screens.
   - *Start State:* `startDate = { month = 4, year = 1022 }`, `timeLimit = 0`, `winOnAllWavesCleared = true`, `startPopularity = 55`, `startGold = 1000`, `startResources = { wood = 100, stone = 30, iron = 0, tar = 0, wheat = 10, flour = 0, hop = 0, ale = 0 }`, `startFood = { bread = 35, cheese = 15, apples = 15, meat = 0 }`, `startWeapon = { bow = 8, crossbow = 4, mace = 4, leatherArmor = 8 }`.
   - *Locks:* `lockedBuildings = { "stoneBuildings", "engineersGuild", "tunnelersGuild", "stable" }`.
   - *Goals:* `{}` (pure wave survival).
   - *Waves (4):*
     - **Wave 1 (`triggerTime = 120`, `"east"`, `lordId = "lady_seraphina"`):** `4 Archer, 2 Crossbowman`
     - **Wave 2 (`triggerTime = 225`, `"north"`, `lordId = "lady_seraphina"`):** `4 Crossbowman, 3 Spearman, 1 PortableShield, 2 Ladderman`
     - **Wave 3 (`triggerTime = 330`, `"east"`, `lordId = "lady_seraphina"`):** `5 Crossbowman, 4 Archer, 2 PortableShield, 2 Digger`
     - **Wave 4 (`triggerTime = 450`, `"north"`, `lordId = "lady_seraphina"`):** `6 Crossbowman, 5 Archer, 3 PortableShield, 4 Pikeman`

3. **`military3.lua` — `SID.military3.name`: "Anvil of the Boar" (`Duke Aldric`)**
   - *Theme:* First hybrid Stronghold siege — quarry stone to raise a `Keep` (`tier >= 3`, costing `50 Wood + 100 Stone`) and bake bread while repelling Duke Aldric's armored maces and catapults.
   - *Start State:* `startDate = { month = 2, year = 1025 }`, `timeLimit = 8`, `winOnAllWavesCleared = true`, `startPopularity = 55`, `startGold = 1200`, `startResources = { wood = 130, stone = 45, iron = 10, wheat = 20, flour = 10, hop = 0, tar = 0, ale = 0 }`, `startFood = { bread = 25, meat = 15, apples = 0, cheese = 0 }`, `startWeapon = { bow = 6, crossbow = 4, spear = 6, mace = 4, leatherArmor = 4 }`.
   - *Locks:* `lockedBuildings = { "tunnelersGuild" }`.
   - *Hybrid Goals:*
     - `Quest1`: `{ taskText = "Upgrade to Stone Keep (Tier): ", taskValue = 3, taskResource = "tier", taskDone = false, resourceType = "tier" }`
     - `Quest2`: `{ taskText = "Stockpile Bread: ", taskValue = 40, taskResource = FOOD.bread, taskDone = false, resourceType = "food" }`
   - *Waves (4):*
     - **Wave 1 (`triggerTime = 150`, `"west"`, `lordId = "duke_aldric"`):** `5 Spearman, 3 Maceman, 3 Archer`
     - **Wave 2 (`triggerTime = 270`, `"south"`, `lordId = "duke_aldric"`):** `5 Maceman, 4 Crossbowman, 1 BatteringRam`
     - **Wave 3 (`triggerTime = 390`, `"west"`, `lordId = "duke_aldric"`):** `6 Maceman, 3 Swordsman, 4 Archer, 1 Catapult`
     - **Wave 4 (`triggerTime = 525`, `"south"`, `lordId = "duke_aldric"`):** `6 Maceman, 4 Swordsman, 4 Crossbowman, 1 BatteringRam, 2 Catapult`

4. **`military4.lua` — `SID.military4.name`: "Shadow of the Crow" (`Lord Malcor`)**
   - *Theme:* Ruthless siege bombardment & fire-trap warfare. Tight starting gold (`400`), tar & stone access, requiring `EngineersGuild` (now Tier 3!) + wartime tax/trade economy (`1,500 Gold`) under Trebuchet & SiegeTower fire.
   - *Start State:* `startDate = { month = 8, year = 1028 }`, `timeLimit = 10`, `winOnAllWavesCleared = true`, `startPopularity = 50`, `startGold = 400`, `startResources = { wood = 140, stone = 110, iron = 20, tar = 16, wheat = 15, flour = 10, hop = 10, ale = 10 }`, `startFood = { bread = 35, cheese = 20, meat = 0, apples = 0 }`, `startWeapon = { bow = 8, crossbow = 6, pike = 6, shield = 6, leatherArmor = 6 }`.
   - *Locks:* `lockedBuildings = {}`.
   - *Hybrid Goals:*
     - `Quest1`: `{ taskText = "Build: ", taskValue = 1, taskResource = "EngineersGuild", taskDone = false, resourceType = "buildings" }`
     - `Quest2`: `{ taskText = "Treasury Gold: ", taskValue = 1500, taskResource = "gold", taskDone = false, resourceType = "gold" }`
   - *Waves (5):*
     - **Wave 1 (`triggerTime = 150`, `"south"`, `lordId = "lord_malcor"`):** `5 Pikeman, 4 Crossbowman`
     - **Wave 2 (`triggerTime = 260`, `"east"`, `lordId = "lord_malcor"`):** `5 Pikeman, 5 Crossbowman, 1 Mangonel`
     - **Wave 3 (`triggerTime = 375`, `"south"`, `lordId = "lord_malcor"`):** `6 Pikeman, 4 Swordsman, 4 Crossbowman, 1 Trebuchet`
     - **Wave 4 (`triggerTime = 495`, `"west"`, `lordId = "lord_malcor"`):** `6 Swordsman, 6 Crossbowman, 1 SiegeTower, 1 BatteringRam`
     - **Wave 5 (`triggerTime = 630`, `"south"`, `lordId = "lord_malcor"`):** `6 Pikeman, 5 Swordsman, 6 Crossbowman, 2 Trebuchet, 1 SiegeTower`

5. **`military5.lua` — `SID.military5.name`: "War of the Four Banners" (4-Lord Coalition Finale)**
   - *Theme:* Grand Stronghold finale — all 4 Rival Lords assault from all 4 cardinal directions while you raise a mighty `Fortress` (`tier >= 4`, `200 Stone` atop Stone Keep).
   - *Start State:* `startDate = { month = 1, year = 1032 }`, `timeLimit = 12`, `winOnAllWavesCleared = true`, `startPopularity = 60`, `startGold = 1800`, `startResources = { wood = 160, stone = 130, iron = 30, tar = 20, wheat = 25, flour = 15, hop = 15, ale = 15 }`, `startFood = { bread = 50, cheese = 25, meat = 25, apples = 25 }`, `startWeapon = { bow = 10, crossbow = 8, spear = 8, pike = 6, sword = 6, shield = 12, leatherArmor = 8 }`.
   - *Locks:* `lockedBuildings = {}`, `rivalLords = { "baron_rickard", "lady_seraphina", "duke_aldric", "lord_malcor" }` (metadata field read by Phase 5 Dossier UI).
   - *Hybrid Goals:*
     - `Quest1`: `{ taskText = "Upgrade to Fortress (Tier): ", taskValue = 4, taskResource = "tier", taskDone = false, resourceType = "tier" }`
   - *Waves (6 — capped `<= 24` units/wave for smooth multi-prong pathfinding):*
     - **Wave 1 (`triggerTime = 165`, `"north"`, `lordId = "baron_rickard"`):** `6 Spearman, 5 Archer, 3 Maceman, 1 BatteringRam` (15)
     - **Wave 2 (`triggerTime = 270`, `"east"`, `lordId = "lady_seraphina"`):** `6 Crossbowman, 5 Archer, 2 PortableShield, 3 Digger` (16)
     - **Wave 3 (`triggerTime = 380`, `"west"`, `lordId = "duke_aldric"`):** `6 Maceman, 4 Swordsman, 4 Crossbowman, 2 Catapult` (16)
     - **Wave 4 (`triggerTime = 495`, `"south"`, `lordId = "lord_malcor"`):** `6 Pikeman, 5 Swordsman, 5 Crossbowman, 2 Trebuchet` (18)
     - **Wave 5 (`triggerTime = 600`, `"north"`, `lordId = "baron_rickard"`):** `5 Maceman, 4 Knight, 6 Archer, 1 BatteringRam, 1 Catapult` (17 — Northern/Eastern pincer part 1)
     - **Wave 6 (`triggerTime = 635`, `"south"`, `lordId = "lord_malcor"`):** `6 Pikeman, 5 Swordsman, 4 Knight, 5 Crossbowman, 2 Trebuchet, 1 SiegeTower` (23 — Southern/Coalition climax arriving 35s after Wave 5!)

**Phase 4 Tasks:**
- [x] Add `military1`..`military5` localized names and rich Stronghold-style mission briefings in `locale/source/strings.yaml`.
- [x] Author `saves/Missions/military1.lua` through `saves/Missions/military5.lua` matching the exact resource, lock, goal, and wave tables above (including primary `lordId` / `rivalLords` metadata for UI consumption).
- [x] Create `spec/military_campaign_missions_spec.lua` (registered in `spec/objects_spec.lua`) validating across all 5 missions: (a) `MissionController:setMissionState("military"..i)` succeeds, (b) every wave `units` entry passes `WaveController.isValidUnitType` and `count > 0` with per-wave total `<= 28`, (c) every `lordId` resolves in `AILordProfiles.getProfile`, (d) `triggerTime` strictly increases across waves with `Wave 1 >= 120s`, (e) every `lockedBuildings` entry belongs to the audited `level_2_*.lua` `buttonList` whitelist, and (f) completing all waves + hybrid goals marks `youWin == true` and unlocks `military(i+1)` in `MilitaryCampaignData.bin`.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 5: Unified Campaign Picker (`Economic | Military` Tabs & Rival Lord Dossier UI)

**Goal:** Upgrade the Campaign Mission Picker (`states/ui/economic/`) into a dual-tab **Economic | Military** Campaign window with live unlock persistence and a **Rival Lord Dossier** panel (portrait, heraldic border, title, wave count, objectives) when browsing Military missions.

**Files in Scope:**
- `states/ui/economic/frames.lua`
- `states/ui/economic/MissionListButton.lua`
- `states/ui/economic/window.lua`
- `locale/source/strings.yaml`
- `spec/campaign_tabs_ui_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** Freebuild UI changes (Phase 6), Battle Summary modal (Phase 7). Keep `states.STATE_ECONOMIC_MISSION_PICKER` enum ID (`16`) unchanged so `main_menu/menu.lua`, `start_menu.lua`, and `states/game.lua` `Escape` transitions continue working seamlessly.

**Technical Specifications:**
1. **Exact Scaled Frame Rectangles (`states/ui/economic/frames.lua`):**
   - Existing `frWindow` uses `assets/ui/economic_missions/window.png`: `frList` is `(x + 19*s, y + 86*s, 253*s, 347*s)`, `frTitle` is `(x + 290*s, y + 64*s)`, `frDescription` is `(x + 332*s, y + 160*s, 588*s, 120*s)`, `frStart` is `(x + 829*s, y + 635*s, 120*s, 45*s)`.
   - Add new frame definitions in `states/ui/economic/frames.lua`:
     - `frTabEconomic = { x = frWindow.x + 19 * scale, y = frWindow.y + 34 * scale, width = 122 * scale, height = 40 * scale }`
     - `frTabMilitary = { x = frWindow.x + 149 * scale, y = frWindow.y + 34 * scale, width = 122 * scale, height = 40 * scale }`
     - `frDossier = { x = frDescription.x, y = frDescription.y + frDescription.height + 24 * scale, width = frDescription.width, height = (frStart.y - 20 * scale) - (frDescription.y + frDescription.height + 24 * scale) }` (occupies the exact lower-right region where `campaign_map.png` sits in the Economic tab).
2. **Tab Controller & Dossier View (`states/ui/economic/window.lua` & `MissionListButton.lua`):**
   - Export a clean, testable controller table from `states/ui/economic/window.lua` (keeping `frames` accessible as `controller.frames`; `states/ui/init.lua` discards the return value of `require("states.ui.economic.window")`):
     - `activeTrack`: `"economic"` (default) or `"military"`.
     - `setTrack(track)`: switches active tab button highlight, hides the inactive track's 5 `MissionListButton` items (`item:hide()`), shows the active track's 5 items (`item:show()`), hides `campaignMapElement` when `track == "military"` (showing it when `track == "economic"`), shows/updates the Rival Lord Dossier LoveFrames elements when `track == "military"`, and auto-selects the highest unlocked (or first) mission in that tab.
   - **Mission Metadata Extraction (`buildMissionEntry(mission, missionId)`):**
     - Collect `missionId` (`"mission1".."mission5"` or `"military1".."military5"`), `name`, `description`, `map`, `chunksWide`, `chunksHigh`, `waveCount = #(mission.waves or {})`, `timeLimit = mission.timeLimit or 0`, `primaryLordId`, `rivalLords` (list of unique `lordId`s across `mission.waves`), and `goalSummary` (human-readable bullet summary of `mission.goals` + `"Repel all N enemy waves"`).
   - **Rival Lord Dossier Elements (visible in `"military"` tab when a mission is selected):**
     - Portrait image(s): for single-lord missions (`military1`..`military4`), render the `96×96 * scale` AI Lord portrait (`profile.portrait`) on the left of `frDossier`; for multi-lord `military5`, render all 4 AI Lord portraits in a `2×2` `46×46 * scale` coalition grid.
     - Dossier text block to the right of the portrait(s):
       - **Adversary:** `"Baron Rickard — The Iron Wolf"` (or `"The Four Rival Lords (Coalition Siege)"` for `military5`), colored with the lord's heraldic tint.
       - **Assault Strength:** `"3 Waves • No Time Limit"` (or `"5 Waves • Time Limit: 10 Years"`).
       - **Victory Objectives:** Concise bullet list (`"• Repel all enemy waves and protect your Lord"`, plus any hybrid goals like `"• Upgrade to Stone Keep (Tier 3)"`, `"• Stockpile 40 Bread"`).
   - **Live Unlock Refresh:**
     - Load initial unlock states via `MissionController:getUnlockedMissions("economic")` and `MissionController:getUnlockedMissions("military")`.
     - Remove the buggy per-button `_G.bus.on(Events.OnMissionCompleted, list.OnClick)` subscription in `MissionListButton.lua:64` (which previously caused all buttons to auto-click whenever any mission completed) and handle `Events.OnMissionCompleted(missionName)` centrally in `states/ui/economic/window.lua` to unlock `idx + 1` in the matching track (`economicItems` or `militaryItems`) via `MissionListButton:setUnlocked(true)`.

**Phase 5 Tasks:**
- [x] Add `ui.campaign.*` localized strings (`economicTab`, `militaryTab`, `adversaryLabel`, `coalitionTitle`, `wavesFormat`, `noTimeLimit`, `timeLimitYears`, `surviveWavesGoal`) to `locale/source/strings.yaml`.
- [x] Add `frTabEconomic`, `frTabMilitary`, and `frDossier` layout frames to `states/ui/economic/frames.lua`.
- [x] Remove the per-button `Events.OnMissionCompleted` auto-click listener in `states/ui/economic/MissionListButton.lua` and add `MissionListButton:setUnlocked(unlocked)`.
- [x] Upgrade `states/ui/economic/window.lua` with `Economic | Military` tab buttons, separate 5-item lists for `mission1..5` and `military1..5`, Rival Lord Dossier rendering (single portrait + `2×2` coalition portraits), and track-isolated `OnMissionCompleted` unlock handling.
- [x] Create `spec/campaign_tabs_ui_spec.lua` (registered in `spec/objects_spec.lua`) testing: (a) switching between `"economic"` and `"military"` tabs toggles list visibility, map vs. dossier visibility, and `buttonStart.missionNumber` (`"mission1"` vs `"military1"`), (b) `MilitaryCampaignData.bin` unlocks only Military buttons while `CampaignData.bin` unlocks only Economic buttons, and (c) dossier metadata resolves portraits and wave counts for all 5 Military missions (including 4-lord coalition on `military5`).
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 6: Endless Raider Generator & Freebuild Rival Raiders Mode

**Goal:** Add pathfinding-safe endless Raider wave generation to `WaveController` and expose **Rival Raiders** (`Peaceful` / 4 individual AI Lords / `Rotating Lords`) + **Intensity** (`Light` / `Standard` / `Relentless`) in the Freebuild window with full `State` save/load persistence.

**Files in Scope:**
- `objects/Controllers/WaveController.lua`
- `states/ui/freebuild/frames.lua`
- `states/ui/freebuild/window.lua`
- `objects/State.lua`
- `states/game.lua`
- `locale/source/strings.yaml`
- `spec/freebuild_raiders_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** Post-battle summary modal UI (Phase 7).

**Technical Specifications:**
1. **Endless Raider Generator (`WaveController.lua`):**
   - Preset table `WaveController.static.ENDLESS_INTENSITIES`:
     - `light`: `{ graceSeconds = 240, intervalSeconds = 180, unitScale = 0.85, maxUnits = 14, siegeStartWave = 4 }`
     - `standard`: `{ graceSeconds = 150, intervalSeconds = 120, unitScale = 1.00, maxUnits = 20, siegeStartWave = 3 }`
     - `relentless`: `{ graceSeconds = 90, intervalSeconds = 75, unitScale = 1.25, maxUnits = 28, siegeStartWave = 2 }`
   - Method `WaveController:configureEndlessRaids(config)`:
     - If `not config or not config.enabled or config.lordMode == "peaceful"`, clear `self.endlessConfig = nil` and return `false`.
     - Validate `lordMode` (`"baron_rickard"`, `"lady_seraphina"`, `"duke_aldric"`, `"lord_malcor"`, or `"rotating"`) and `intensity` (`"light"`, `"standard"`, `"relentless"`, default `"standard"`).
     - Store `self.endlessConfig = { enabled = true, lordMode = lordMode, intensity = intensity, generatedCount = 0, lastTriggerTime = 0 }`, reset wave queues (`self.waves = {}`, `self.totalWaves = 0`, `self.spawnedWavesCount = 0`), and immediately enqueue Wave #1 via `self:enqueueNextEndlessWave()`.
   - Deterministic wave synthesizer `WaveController:buildEndlessWave(waveNumber)`:
     - Resolve `lordId`: fixed `lordMode` if specific lord, else `PROFILE_ORDER[((waveNumber - 1) % 4) + 1]`.
     - Resolve `spawnEdge`: rotate deterministically from the lord's preferred `waveTemplate.spawnEdge` across `{"north", "east", "south", "west"}` as `waveNumber` advances so higher waves test multiple castle approaches.
     - Scale composition from the lord's `waveTemplate.units` (`(1 + 0.18 * (waveNumber - 1)) * preset.unitScale`), gating siege units (`isSiege`) until `waveNumber >= preset.siegeStartWave` (capping siege engines at `1` for waves `< 5`, `2` for waves `5..8`, `3` for waves `9+`), and clamping total unit count across all specs to `<= preset.maxUnits` (`<= 28` hard ceiling).
     - Set `triggerTime = (waveNumber == 1) and preset.graceSeconds or (self.endlessConfig.lastTriggerTime + preset.intervalSeconds)`.
   - In `WaveController:update(dt)`: whenever `self.endlessConfig and self.endlessConfig.enabled and #self.waves == 0 and not self.stopped`, call `self:enqueueNextEndlessWave()` so the next wave's ETA and 25s scout warning seamlessly appear on `SiegeHudOverlay` (`getHudStatus().isEndless = true`).
   - `WaveController:allWavesCleared()` must return `false` whenever `self.endlessConfig and self.endlessConfig.enabled` is true (endless Freebuild never auto-wins; it runs indefinitely unless the player's Lord falls).
   - Persist `self.endlessConfig` in `WaveController:serialize()` / `deserialize(data)`.
2. **Freebuild UI Controls (`states/ui/freebuild/frames.lua` & `window.lua`):**
   - In `states/ui/freebuild/frames.lua`, `frMapPreview` ends at `y = frWindow.y + 471 * scale`, and `frDescription` starts at `y = frWindow.y + 537 * scale`. Use that empty `66 * scale` band (`y = 477 * scale .. 531 * scale`):
     - `frRaidLord = { x = frWindow.x + 286 * scale, y = frWindow.y + 480 * scale, width = 390 * scale, height = 44 * scale }`
     - `frRaidIntensity = { x = frWindow.x + 688 * scale, y = frWindow.y + 480 * scale, width = 282 * scale, height = 44 * scale }`
   - In `states/ui/freebuild/window.lua`:
     - Add two `StoneKingdoms`-skinned cycle buttons (`raidLordButton` and `raidIntensityButton`) in `STATE_FREE_BUILD_WINDOW`:
       - Clicking `raidLordButton` cycles: `Rival Raiders: Peaceful` → `Raiders: Baron Rickard` → `Raiders: Lady Seraphina` → `Raiders: Duke Aldric` → `Raiders: Lord Malcor` → `Raiders: All Lords (Rotating)`.
       - Clicking `raidIntensityButton` cycles: `Intensity: Light` → `Intensity: Standard` → `Intensity: Relentless` (disabled when `Peaceful` is selected).
     - On `buttonStart.OnClick`: set `_G.state.freebuildRaidConfig = { enabled = (lordMode ~= "peaceful"), lordMode = lordMode, intensity = intensity }` (or `nil` when peaceful).
3. **Bootstrap & Save/Load Wiring (`objects/State.lua` & `states/game.lua`):**
   - Persist `data.freebuildRaidConfig = self.freebuildRaidConfig` in `State:serialize()` and restore `self.freebuildRaidConfig = load.freebuildRaidConfig` in `State:deserialize(load)`.
   - In `states/game.lua` `delayedInit()`: when `_G.state.newGame` is true and `not _G.state.missionNr` and `_G.state.freebuildRaidConfig and _G.state.freebuildRaidConfig.enabled`, call `_G.WaveController:configureEndlessRaids(_G.state.freebuildRaidConfig)` and set initial `_G.DiplomacyController:setActiveLord(...)`.

**Phase 6 Tasks:**
- [x] Add `ui.freebuild.*` Raider & Intensity localized strings to `locale/source/strings.yaml`.
- [x] Implement `ENDLESS_INTENSITIES`, `configureEndlessRaids`, `buildEndlessWave` (with hard unit/siege caps), auto-replenishment in `update(dt)`, `isEndless` in `getHudStatus()`, `allWavesCleared()` endless guard, and `bitser` persistence in `objects/Controllers/WaveController.lua`.
- [x] Add `frRaidLord` and `frRaidIntensity` in `states/ui/freebuild/frames.lua` and wire the `StoneKingdoms` cycle buttons + `_G.state.freebuildRaidConfig` assignment in `states/ui/freebuild/window.lua`.
- [x] Persist `freebuildRaidConfig` in `objects/State.lua` and bootstrap endless raids on new Freebuild games in `states/game.lua`.
- [x] Create `spec/freebuild_raiders_spec.lua` (registered in `spec/objects_spec.lua`) testing: (a) Peaceful Freebuild spawns 0 waves, (b) `Light`/`Standard`/`Relentless` generate waves at exact `240/180`, `150/120`, and `90/75` intervals, never exceed `14 / 20 / 28` total units even at Wave #25, and rotate lords in `"rotating"` mode, (c) `allWavesCleared()` stays `false` in endless mode, and (d) full `State` serialize/deserialize preserves active endless wave counters and raiders.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 7: Interactive Victory / Defeat Battle Summary Modal & End-to-End Flow

**Goal:** Replace silent text flags and passive non-interactive banners with an auto-pausing, interactive Victory / Defeat Battle Summary modal (`states/ui/siege/battle_summary_overlay.lua`) supporting `Next Mission`, `Keep Playing (Sandbox)`, `Retry Mission`, `Load Save`, and `Main Menu`, followed by full end-to-end verification.

**Files in Scope:**
- `states/ui/siege/battle_summary_overlay.lua` (new)
- `objects/Controllers/AmbienceController.lua`
- `objects/State.lua`
- `objects/GameContext.lua`
- `states/game.lua`
- `locale/source/strings.yaml`
- `spec/battle_summary_flow_spec.lua` (new)
- `spec/objects_spec.lua`

**Technical Specifications:**
1. **Event Subscription & Pause Lifecycle (`states/ui/siege/battle_summary_overlay.lua`):**
   - Subscribe to `Events.OnMissionCompleted(missionName)` and `Events.OnMissionFailed(reason)` (with `subscribe()` / `unsubscribe()` / `reset()` called on `State:destroy()` and `GameContext` bootstrap).
   - Guard: if `_G.MissionController and _G.MissionController.battleStats and _G.MissionController.battleStats.continuedSandbox == true`, ignore subsequent `OnMissionCompleted` emissions.
   - When triggered:
     - Capture immutable snapshot `BattleSummaryOverlay.summary`:
       - `outcome`: `"victory"` or `"defeat"`
       - `reason`: `reason` (`"lord_died"`, `"time_limit"`, `"objectives_complete"`, `"waves_cleared"`)
       - `missionName`: `_G.MissionController.missionName`
       - `track`, `missionIndex`, `nextMissionName`: from `MissionController.parseMissionId(missionName)` (`nextMissionName = trackPrefix .. (missionIndex + 1)` when `missionIndex` in `1..4`, else `nil`)
       - `mapId`, `chunksWide`, `chunksHigh`, `freebuildRaidConfig`: captured from `_G.state` so **Retry Mission** works identically for Economic missions, Military missions, and Freebuild Raider skirmishes.
       - `lordProfile` & `closingQuote`: active `AILordProfiles` entry (when mission had waves or `freebuildRaidConfig` enabled) + deterministic `"defeat"` line (on player Victory) or `"victory"` line (on player Defeat).
       - `stats`: `{ wavesCleared, totalWaves, isEndless, raidersSlain, troopsLost, structuresLost, wallsBreached, treasuryGold = math.floor(_G.state.gold or 0), popularity = math.floor(_G.state.popularity or 50), elapsedSeconds }`.
     - Set `BattleSummaryOverlay.visible = true` and `_G.paused = true` (closing `LedgerOverlay` if open).
2. **`AmbienceController` Banner Coexistence (`objects/Controllers/AmbienceController.lua`):**
   - Keep `AmbienceController:showEndBanner(...)` and `AmbienceController:getEndBanner()` unchanged on `OnMissionCompleted` / `OnMissionFailed` (preserving 100% compatibility with `spec/phase8_content_spec.lua`).
   - In `AmbienceController:drawOverlay()`, skip drawing `self.endBanner` only when `_G.BattleSummaryOverlay and _G.BattleSummaryOverlay.isVisible and _G.BattleSummaryOverlay.isVisible()` so two Victory/Defeat banners never stack visually.
3. **Modal Layout & Action Handlers (`computeLayout(screenW, screenH, summary)`):**
   - Full-screen dim backdrop (`rgba(0.03, 0.03, 0.03, 0.68)`), centered `620×470` heraldic modal (`x = (screenW - 620)/2, y = (screenH - 470)/2`):
     - Top crest banner (`assets/ui/banners/victory_banner.png` or `defeat_banner.png`, aspect-fitted to `560×110`) + title & subtitle.
     - Rival Lord strip (`76 px` tall, shown when `summary.lordProfile ~= nil`): `64×64` lord portrait, heraldic border, `"Lord Malcor — The Crow"`, and closing quote.
     - 2-column Telemetry Grid (`Waves Cleared`, `Raiders Slain`, `Troops Lost`, `Structures Lost`, `Treasury Gold`, `Popularity`, `Time Elapsed` formatted `MM:SS`).
     - Bottom Action Button Row (hitboxes tested in headless Busted via `BattleSummaryOverlay.triggerAction(actionId)` and `mousepressed(x, y, 1)`):
       - `"next_mission"` (**Next Mission** — visible on Victory when `nextMissionName ~= nil`): calls `BattleSummaryOverlay.reset()`, `_G.state:destroy()`, creates fresh `State:new()`, sets `_G.state.missionNr = nextMissionName`, `_G.state.initialized = false`, and `Gamestate.switch(game, nextMapId, nextW, nextH)`.
       - `"keep_playing"` (**Keep Playing** — visible on Victory): sets `_G.MissionController.battleStats.continuedSandbox = true`, `BattleSummaryOverlay.visible = false`, `_G.AmbienceController:dismissEndBanner()`, and `_G.paused = false`.
       - `"retry"` (**Retry Mission** — always visible): tears down `_G.state:destroy()`, creates fresh `State:new()`, restores `missionNr` (or `freebuildRaidConfig` for Freebuild), and calls `Gamestate.switch(game, mapId, chunksWide, chunksHigh)`.
       - `"load_save"` (**Load Save** — always visible): hides summary overlay, keeps `_G.paused = true`, calls `loveframes.SetState(states.STATE_MAIN_MENU_LOAD_SAVE)` and `SaveManager:updateInterface(true)`.
       - `"main_menu"` (**Main Menu** — always visible): calls `BattleSummaryOverlay.reset()`, `_G.paused = false`, `_G.state:destroy()`, and `Gamestate.switch(require("states.start_menu"))`.
4. **Input Priority & Post-Victory Save Load Guard (`states/game.lua` & `State.lua`):**
   - In `states/game.lua`: draw `_G.BattleSummaryOverlay.draw()` after `LedgerOverlay.draw()`; intercept `mousepressed` at the top of `game:mousepressed` (consuming all clicks while visible so clicks never leak into paused world/ActionBar); in `game:keypressed`, pressing `Escape` while `BattleSummaryOverlay.isVisible()` triggers `"keep_playing"` on Victory and is a no-op on Defeat (never unpausing a dead-Lord world).
   - Ensure loading a saved game where `MissionController.youWin == true` sets `battleStats.continuedSandbox = true` on deserialize and does **not** pop `BattleSummaryOverlay`.

**Phase 7 Tasks:**
- [x] Add `ui.summary.*` localized strings to `locale/source/strings.yaml`.
- [x] Implement `states/ui/siege/battle_summary_overlay.lua` (`subscribe`, `reset`, `computeLayout`, `draw`, `mousepressed`, `keypressed`, `triggerAction`), register it in `objects/GameContext.lua`, and clean it up in `objects/State.lua` `destroy()`.
- [x] Update `AmbienceController:drawOverlay()` to yield `endBanner` rendering when `BattleSummaryOverlay.isVisible()`, keeping `getEndBanner()` intact.
- [x] Wire `BattleSummaryOverlay` draw, mouse capture, and `Escape` guard into `states/game.lua`.
- [x] Create `spec/battle_summary_flow_spec.lua` (registered in `spec/objects_spec.lua`) testing: (a) Military & Economic Victory auto-pauses, captures stats + AI Lord defeat quote, exposes `next_mission` for `military1..4` (and omits `next_mission` on `military5`), (b) `keep_playing` unpauses and sets `continuedSandbox = true` without re-opening on subsequent `MissionController:Display()` ticks, (c) Defeat (`lord_died` & `time_limit`) auto-pauses, omits `keep_playing`/`next_mission`, and `Escape` cannot unpause a defeated game, (d) `retry` restarts both Campaign missions and Freebuild Raider configs cleanly, and (e) loading an already-won save resumes directly in sandbox continuation without opening the modal.
- [x] Run final end-to-end verification across the entire repository (`love . --test` headless Busted suite + repo-wide CI `luacheck` + strict `luacheck` on all new/modified files).

---

## Current State

- **Archived Roadmap:**
  - Completed 7-phase Quaternius 3D-to-2D Asset Adaptation plan archived verbatim at `archive/roadmaps/quaternius_3d_to_2d_adaptation_plan.md` (`63,867` bytes).
- **Phase 1 Completed (2026-12-28):**
  - Added `Events.OnWaveApproaching = 33` in `objects/Enums/Events.lua` while keeping `1..32` and snake_case aliases untouched.
  - Upgraded `objects/Controllers/WaveController.lua` with post-placement clock tracking (`missionElapsed`, `baseGameTime`, `awaitingPlacement` via both `update(dt)` and `Events.OnBuildingPlaced` while `BuildController.start` is true), `describeSpawnDirection`, `getEffectiveTime`, `getWaveEtaSeconds`, 25s `SCOUT_LEAD_TIME` `OnWaveApproaching` emission (with live-updated `approachingInfo` and `lastSpawnedInfo`), `getHudStatus()`, and `bitser` persistence with legacy save defaults.
  - Wired `ScribeController` (`triggerUnhappyEvent` + `playAdvisorSfx("drumhorn", "wave_scout_horn", 15)`) and `DiplomacyController` (`setActiveLord` + non-replacing 5.5s `"taunt"` toast) to `Events.OnWaveApproaching` with clean `unsubscribe()` cleanup.
  - Added `spec/military_wave_telegraph_spec.lua` (registered in `spec/objects_spec.lua`) covering pre-placement clock isolation, legacy `gameTime` jumps, direction/ETA math, 25s scout emission & `bitser` round-trip, and advisor/lord alert hooks.
- **Phase 2 Completed (2026-12-28):**
  - Partitioned campaign tracks in `objects/Controllers/MissionController.lua`: added `ECONOMIC_CAMPAIGN_PATH = "CampaignData.bin"` / `MILITARY_CAMPAIGN_PATH = "MilitaryCampaignData.bin"`, `ALLOWED_MISSIONS` entries `military1`..`military5`, static `MissionController.parseMissionId(name)`, `MissionController:getUnlockedMissions(track)`, and track-isolated `Display()` completion saving (fixing slot-6 overflow on mission 5 and avoiding `.bin` writes on custom missions).
  - Added `"tier"` goal evaluation in `MissionController:Display()`, deterministic `MissionController:getStructuredGoals()`, `MissionController:subscribe()`/`unsubscribe()` telemetry listeners (`raidersSlain`, `troopsLost`, `structuresLost`, `wallsBreached`, `wavesSpawned`, `elapsedSeconds`, `continuedSandbox`), and `bitser` serialization with legacy save `continuedSandbox` migration.
  - Guarded `Events.OnMissionCompleted` in `states/ui/economic/window.lua` with `type(name) == "string"` and `name:match("^mission([1-4])$")` so `nil`, `"military1"`, `"mission_raid_test"`, and `"mission5"` cannot crash or unlock Economic slots.
  - Fixed `BuildController:upgradeKeep(level)` in `objects/Controllers/BuildController.lua` to call `_G.BuildingManager:add(built)` for `WoodenKeep`, `Keep`, and `Fortress`; moved `EngineersGuild` to `tier = 3` in `states/ui/construction/level_2_castle.lua`; and updated `DestructionController:destroyAtLocation(...)` in `objects/Controllers/DestructionController.lua` to emit `Events.OnBuildingDestroyed(structure, noRefund == true)` when `not force`.
  - Added `spec/military_mission_telemetry_spec.lua` (registered in `spec/objects_spec.lua`) covering campaign track isolation, Keep upgrades + `"tier"` / `"Keep"` goals, `EngineersGuild` tier 3, telemetry attribution, and `bitser` round-trips.
- **Phase 3 Completed (2026-12-28):**
  - Added `ui.siege` localized HUD strings (`defaultTitle`, `economicTitle`, `waveProgress`, `allWavesCleared`, `endlessWave`, `nextAssault`, `activeRaiders`, `scoutsWarning`, `raidActive`, `snapCamera`, `objectivesHeader`, `timeRemaining`, `victoryStatus`, `defeat*`) to `locale/source/strings.yaml`.
  - Registered `CenterViewToRaid = "CenterViewToRaid"` in `objects/Enums/KeyEvents.lua` and mapped `[EVENT.CenterViewToRaid] = { "space" }` right after `CenterViewToGranary` in `objects/Controllers/KeybindManager.lua`.
  - Implemented `states/ui/siege/siege_hud_overlay.lua` with pure `buildViewModel`, `shouldDisplay`, `computeLayout` (anchored at `x = screenW - 326, y = 112, w = 310` with `12 px` vertical clearance below `DiplomacyController`'s `16..100` band), `refreshLayout`, `isActive`, `[–]`/`[+]` collapse toggle (`22×22` hitbox), heraldic 25s scout / 10s arrived alert banner with `alertSnapHitbox`, prioritized `snapCameraToRaid()` (approaching anchor -> first alive raider -> `lastSpawned` anchor), `mousepressed`, and `draw()`.
  - Registered `SiegeHudOverlay` (`mode = "game"`, `globalKey = "SiegeHudOverlay"`) in `objects/GameContext.lua`, wired `draw()` / `mousepressed()` / `EVENT.CenterViewToRaid` into `states/game.lua`, and guarded raw `MissionController.goalsList` printing in `misc.lua` behind `not SiegeHudOverlay.isActive()`.
  - Added `spec/siege_hud_overlay_spec.lua` (registered in `spec/objects_spec.lua`) covering keybinds, localization, mode visibility, `1280×720` & `1920×1080` non-overlap geometry, collapse/click capture, 25s scout/10s raid banner lifecycle, camera snap priority + Space hotkey, `GameContext` manifest, `misc.lua` suppression, and mocked `draw()` smoke rendering.
- **Phase 4 Completed (2026-12-28):**
  - Added localized mission names and YAML-safe (`\n`-separated, no blank lines inside `|` blocks) briefings for `military1`..`military5` in `locale/source/strings.yaml`.
  - Authored `saves/Missions/military1.lua` (`Wolf at the Palisade`, Baron Rickard, 3 waves), `military2.lua` (`Arrows in the Mist`, Lady Seraphina, 4 waves), `military3.lua` (`Anvil of the Boar`, Duke Aldric, 4 waves + Keep Tier 3 & 40 Bread), `military4.lua` (`Shadow of the Crow`, Lord Malcor, 5 waves + EngineersGuild & 1,500 Gold), and `military5.lua` (`War of the Four Banners`, 4-lord coalition, 6 waves + Fortress Tier 4) with `map = "map_Fernhaven"`, `8×8` dimensions, `lordId` / `rivalLords` metadata, and audited `level_2_*.lua` `buttonList` lock keys.
  - Added `spec/military_campaign_missions_spec.lua` (registered in `spec/objects_spec.lua`) validating localization, mission schemas, `lockedBuildings` whitelist, unit/lord/wave timing invariants, headless wave spawning, post-placement clock isolation, starter resource/food/weapon deposition, hybrid goal gating, and `MilitaryCampaignData.bin` unlock progression across all 5 missions.
- **Phase 5 Completed (2026-12-28):**
  - Added localized `ui.campaign.*` strings (`economicTab`, `militaryTab`, `adversaryLabel`, `coalitionTitle`, `wavesFormat`, `noTimeLimit`, `timeLimitYears`, `surviveWavesGoal`) in `locale/source/strings.yaml` while preserving `economicMissions`.
  - Added `frTabEconomic`, `frTabMilitary`, and `frDossier` scaled layout rectangles to `states/ui/economic/frames.lua`.
  - Removed the per-button `Events.OnMissionCompleted` auto-click listener from `states/ui/economic/MissionListButton.lua`, normalized `unlocked` to boolean, switched scale sourcing to `states.ui.economic.frames`, and added `MissionListButton:setUnlocked(unlocked)`.
  - Upgraded `states/ui/economic/window.lua` into a unified `Economic | Military` Campaign controller (`controller.frames = frames` with `__index = frames` fallback for legacy widget callers, keeping `STATE_ECONOMIC_MISSION_PICKER = 16` unchanged): added `Economic | Military` tab buttons (`tabEconomicButton`, `tabMilitaryButton`), separate 5-item `economicItems` and `militaryItems` lists backed by `MissionController:getUnlockedMissions`, `buildMissionEntry(mission, missionId)` metadata extraction, Rival Lord Dossier panel rendering (`96×96 * scale` single portrait for `military1..4` and `2×2` `46×46 * scale` coalition portraits for `military5`, readable heraldic tint, wave/time-limit line, and victory objective bullets), `setTrack(track)` auto-selecting highest unlocked mission, `refreshUnlocks()`, and centralized track-isolated `Events.OnMissionCompleted` unlock handling. Cleaned up unused locals (`base`, `bitser`, etc.) for strict `luacheck`.
  - Added `spec/campaign_tabs_ui_spec.lua` (registered in `spec/objects_spec.lua`, lazily requiring `states.ui.economic.window` in `before_each` so earlier specs' `OnMissionCompleted` emissions stay isolated) covering localization, frame geometry, tab toggling, `MilitaryCampaignData.bin` vs `CampaignData.bin` unlock isolation, centralized `OnMissionCompleted` without auto-clicking, and all 5 Military Rival Lord Dossier views.
- **Phase 6 Completed (2026-12-28):**
  - Added localized `ui.freebuild.*` Raider and Intensity strings (`raidersPeaceful`, `raidersFormat`, `raidersRotating`, `intensityFormat`, `intensityLight`, `intensityStandard`, `intensityRelentless`) to `locale/source/strings.yaml`.
  - Implemented endless Freebuild Raider generation in `objects/Controllers/WaveController.lua`: `ENDLESS_INTENSITIES` (`light` `240/180` cap `14`, `standard` `150/120` cap `20`, `relentless` `90/75` cap `28`), `configureEndlessRaids(config)`, `buildEndlessWave(waveNumber)` (deterministic lord & cardinal edge rotation, `(1 + 0.18*(N-1))*unitScale` scaling, siege gating & `1/2/3` caps, proportional non-siege clamping <= `maxUnits`), `enqueueNextEndlessWave()`, `update(dt)` auto-replenishment, `isEndless` + `endlessWaveNumber` in `getHudStatus()`, `allWavesCleared()` endless guard (`false`), and `bitser` persistence (`endlessConfig`).
  - Added `frRaidLord` and `frRaidIntensity` layout frames in `states/ui/freebuild/frames.lua` and wired `raidLordButton` (6-mode cycle: Peaceful / 4 Rival Lords / Rotating) + `raidIntensityButton` (Light / Standard / Relentless, disabled when Peaceful) + `_G.state.freebuildRaidConfig` assignment on `buttonStart.OnClick` in `states/ui/freebuild/window.lua` (exporting a `controller` table with `__index = frames` fallback and removing unused `base`).
  - Persisted `freebuildRaidConfig` across `objects/State.lua` `initialize()`/`destroy()`/`serialize()`/`deserialize()` (guarding `newGame` map loads from clobbering selected Freebuild raid config), and added `game.bootstrapFreebuildRaids()` wired into `delayedInit()` in `states/game.lua` to configure `WaveController` and initial `DiplomacyController:setActiveLord`.
  - Added `spec/freebuild_raiders_spec.lua` (registered in `spec/objects_spec.lua`) covering localization, frame geometry, UI cycle/disable/start behavior, Peaceful 0-wave behavior, Light/Standard/Relentless timing & pre-placement clock isolation, Wave #1–#25 unit & siege caps across all lords, rotating mode & `allWavesCleared() == false`, `game.bootstrapFreebuildRaids()`, and full `State` `bitser` save/load round-trips.
- **Phase 7 Completed (2026-12-28):**
  - Added localized `ui.summary.*` strings (`victoryTitle`, `defeatTitle`, subtitle variants, 8 telemetry row labels, and 5 modal action button labels) in `locale/source/strings.yaml`.
  - Implemented `states/ui/siege/battle_summary_overlay.lua` (`subscribe`, `unsubscribe`, `reset`, `isVisible`, `getSummary`, `buildSummarySnapshot`, `computeLayout`, `refreshLayout`, `triggerAction`, `mousepressed`, `keypressed`, `draw`): auto-pauses (`_G.paused = true`) and closes `LedgerOverlay` on `OnMissionCompleted` (guarded against `battleStats.continuedSandbox == true`) and `OnMissionFailed`; captures immutable summary snapshots (`outcome`, `reason`, `track`/`missionIndex`/`nextMissionName`, `mapId`/`chunksWide`/`chunksHigh`, `freebuildRaidConfig`, rival AI Lord profile & deterministic `"defeat"`/`"victory"` quote, and 8 telemetry stats); renders a centered `620×470` heraldic modal (`560×110` aspect-fitted crest banner, `76 px` Rival Lord strip when military/raider enemies are present, `4×2` telemetry grid, and context-aware `Next Mission`, `Keep Playing`, `Retry Mission`, `Load Save`, and `Main Menu` buttons).
  - Registered `BattleSummaryOverlay` (`mode = "game"`, `globalKey = "BattleSummaryOverlay"`, `reset` + `subscribe` in `postInit`) in `objects/GameContext.lua`, updated `objects/Controllers/AmbienceController.lua` `drawOverlay()` to skip drawing `endBanner` while `BattleSummaryOverlay.isVisible()` (preserving `showEndBanner`/`getEndBanner` compatibility with `spec/phase8_content_spec.lua`), updated `objects/State.lua` (`mapId` persistence, `BattleSummaryOverlay` `reset()`/`unsubscribe()` in `destroy()`, `continuedSandbox = true` enforcement on won-save `deserialize()` plus `reset()`/`subscribe()`), and wired `states/game.lua` (`mapId` tracking in `delayedInit`, `draw`, `mousepressed`, `keypressed` with `Escape` victory-keep-playing / defeat-no-op guards, and `wheelmoved` capture).
  - Added `spec/battle_summary_flow_spec.lua` (registered in `spec/objects_spec.lua`) covering localization, `GameContext` manifest, Military & Economic Victory snapshots & layout geometry, `next_mission` gating (`military1..4` vs `military5`), `AmbienceController` banner coexistence, `keep_playing` sandbox continuation, Defeat (`lord_died` & `time_limit`) auto-pause + `Escape` safety, `retry` for Campaign and Freebuild Raider configs, `load_save` & `main_menu` transitions, full `State` `bitser` won-save & mid-battle deserialization, and mocked `draw()` rendering.
- **Final Verification Status (Complete — All 7 Phases Verified):**
  - Headless Busted (`love . --test`): **1,207 successes, 0 failures, 0 errors, 0 pending** (up from 1,195).
  - Repo-wide CI `luacheck` (`--only 11 12 13 14 41 42 43`): **0 warnings / 0 errors across 476 files**.
  - Strict `luacheck` across all 14 newly created `.lua` files (`states/ui/siege/siege_hud_overlay.lua`, `states/ui/siege/battle_summary_overlay.lua`, `saves/Missions/military1.lua`..`military5.lua`, `spec/military_wave_telegraph_spec.lua`, `spec/military_mission_telemetry_spec.lua`, `spec/siege_hud_overlay_spec.lua`, `spec/military_campaign_missions_spec.lua`, `spec/campaign_tabs_ui_spec.lua`, `spec/freebuild_raiders_spec.lua`, `spec/battle_summary_flow_spec.lua`): **0 warnings / 0 errors in 14 files**.
- **Audited Findings Baked into Phases 2–7:**
  - `CampaignData.bin` / `economic/window.lua:94` numeric-strip collision solved via `MissionController.parseMissionId` and `MilitaryCampaignData.bin` (Phase 2).
  - `BuildController:upgradeKeep` missing `BuildingManager:add`, `DestructionController` forced-destroy Keep replacement vs. combat `OnBuildingDestroyed`, and `EngineersGuild` Tier 4 → Tier 3 alignment solved cleanly (Phase 2).
  - Top-right `misc.lua:206` vs. `DiplomacyController:draw()` (`y = 16..100`) overlap solved by anchoring `SiegeHudOverlay` at `y = 112` (Phase 3).
  - Audited `lockedBuildings` `buttonList` IDs (`stoneBuildings`, `quarry`, `ox`, `ironMine`, `pitchRig`, `engineersGuild`, `tunnelersGuild`, `stable`) and Keep upgrade costs (`Keep`: 50 Wood + 100 Stone; `Fortress`: 200 Stone) verified across all 5 Military missions (Phase 4).
  - `libraries/yaml/yaml.lua` closes `|` pipe text blocks on blank lines (`\n\n` produces dedent tokens), so multi-paragraph YAML `desc: |` blocks in `locale/source/strings.yaml` must use `\n` line breaks without blank lines (verified in Phase 4).
  - Exact pixel rectangles verified for `states/ui/economic/frames.lua` (`frTabEconomic`, `frTabMilitary`, `frDossier`) and `states/ui/freebuild/frames.lua` (`frRaidLord`, `frRaidIntensity` in the `y = 477..531` band) (Phases 5–6).
  - In headless test runs, earlier specs (`spec/economy_wiring_agronomy_spec.lua:119` and `spec/polish_pass_2_spec.lua:510`) mutate `Object.deserialize = ...` instead of `Object.static.deserialize`, which via MiddleClass `_declareInstanceMethod` propagates into subclass `__instanceDict.deserialize` and shadows `Unit.static.deserialize` for subsequent specs unless cleared (`Object.deserialize = nil` when `rawget(Object.__declaredMethods, "deserialize") ~= nil`) (discovered in Phase 6).
- **Plan Status:** **Complete (All 7 Phases Completed & Verified)**.

---

## Important File Paths

- **Simulation, Raid, Telemetry & Persistence Controllers:**
  - `objects/Enums/Events.lua` — Event enum (`OnBuildingDestroyed = 13`, `OnMissionCompleted = 14`, `OnUnitKilled = 23`, `OnLordDied = 25`, `OnWaveSpawned = 26`, `OnMissionFailed = 27`, `OnWallBreached = 29`, `OnDiplomacyMessage = 30`, plus `OnWaveApproaching = 33` in Phase 1).
  - `objects/Controllers/WaveController.lua` — Post-placement clock, 25s scout warnings, HUD status query, raid AI, endless Raider generator (Phase 6), and `bitser` serialization.
  - `objects/Controllers/MissionController.lua` — `parseMissionId`, `CampaignData.bin` / `MilitaryCampaignData.bin` isolation, `"tier"` goals, `getStructuredGoals()`, and `battleStats` telemetry.
  - `objects/Controllers/AILordProfiles.lua` — `baron_rickard`, `lady_seraphina`, `duke_aldric`, and `lord_malcor` profiles, palettes, portraits (`assets/ui/lords/lord_*.png`), wave templates, and voice lines.
  - `objects/Controllers/DiplomacyController.lua` — Top-right (`360×84` at `y = 16`) rival lord heraldic toast + `OnWaveApproaching` taunt hook.
  - `objects/Controllers/ScribeController.lua` — Advisor animations and throttled horn/speech cues (`drumhorn`, `cheer2`).
  - `objects/Controllers/BuildController.lua` & `states/ui/construction/level_2_castle.lua` — Starter placement (`BuildController.start`), `upgradeKeep(level)` `BuildingManager` registration, and `EngineersGuild` Tier 3 unlock.
  - `objects/Controllers/DestructionController.lua` & `objects/Controllers/DefenseController.lua` — Non-forced `OnBuildingDestroyed`, `OnWallBreached`, castle traps (`Moat`, `PitchDitch`, `BoilingOilPot`, `KillingPits`, `Drawbridge*`).
  - `objects/Controllers/AmbienceController.lua` — Weather/season ambience and `assets/ui/banners/{victory,defeat}_banner.png` end banners.
  - `objects/State.lua`, `objects/GameContext.lua`, `objects/Controllers/SaveManager.lua`, `states/game.lua`, `misc.lua` — Bootstrap, update/draw loop, `freebuildRaidConfig` persistence, and atomic `bitser` save/load.
  - `objects/Enums/KeyEvents.lua` & `objects/Controllers/KeybindManager.lua` — `CenterViewToRaid` (`space`) hotkey registration (Phase 3).
- **Menus & In-Game Overlays:**
  - `states/ui/main_menu/menu.lua`, `states/start_menu.lua`, `states/ui/states.lua`, `states/ui/init.lua`, `states/ui/pause/menu.lua` — Main/pause menu navigation.
  - `states/ui/economic/{frames,MissionListButton,window}.lua` — Unified `Economic | Military` Campaign picker & Rival Lord Dossier UI (Phase 5).
  - `states/ui/freebuild/{frames,MapListButton,window}.lua` — Freebuild Map & Rival Raiders / Intensity picker UI (Phase 6).
  - `states/ui/siege/siege_hud_overlay.lua` — Tactical Objective, Wave Countdown & Directional Scout Alert HUD (Phase 3; modeled after `states/ui/ledger/ledger_overlay.lua`).
  - `states/ui/siege/battle_summary_overlay.lua` — Interactive Victory / Defeat Battle Summary modal (Phase 7).
- **Missions, Units & Localization:**
  - `saves/Missions/mission1.lua`..`mission5.lua` & `saves/Missions/mission_raid_test.lua` — Existing Economic & test missions.
  - `saves/Missions/military1.lua`..`military5.lua` — 5 authored Military Campaign missions (Phase 4).
  - `objects/Combat/UnitStats.lua`, `objects/buildings.lua`, `states/ui/barracks/units_recruitment.lua`, `states/ui/guilds/guild_ui.lua` — Audited unit stats, recruitment costs, and Keep upgrade costs.
  - `locale/source/strings.yaml` & `objects/Controllers/LanguageController.lua` — Base English localization strings.
- **Verification Specs (Existing & Planned):**
  - Existing: `spec/raids_and_destruction_spec.lua`, `spec/factions_and_diplomacy_spec.lua`, `spec/combat_spec.lua`, `spec/defenses_spec.lua`, `spec/fortifications_spec.lua`, `spec/keybind_manager_spec.lua`, `spec/cor08_controllers_spec.lua`.
  - Planned per phase (all registered in `spec/objects_spec.lua`):
    - Phase 1: `spec/military_wave_telegraph_spec.lua`
    - Phase 2: `spec/military_mission_telemetry_spec.lua`
    - Phase 3: `spec/siege_hud_overlay_spec.lua`
    - Phase 4: `spec/military_campaign_missions_spec.lua`
    - Phase 5: `spec/campaign_tabs_ui_spec.lua`
    - Phase 6: `spec/freebuild_raiders_spec.lua`
    - Phase 7: `spec/battle_summary_flow_spec.lua`
