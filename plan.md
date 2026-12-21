# Task 3 Plan: Enemy Raid / Siege Loop, Destructible Buildings, and Win/Defeat Conditions

Note: Task 1 (`Factions`, `UnitStats`, `Soldier` combat API, `Lord` health/death foundation) is already merged in this repository.

## Phase 1: Destructible Structures, Lord Combatant, Events & Mission Defeat
- [x] Add `OnStructureDamaged`, `OnLordDied`, `OnWaveSpawned`, and `OnMissionFailed` to `objects/Enums/Events.lua`.
- [x] In `objects/Structure.lua`, initialize `faction`, `health`, `maxHealth`, and `lastHitSfxTime`; add `Structure:takeDamage(amount, attacker)` with alias delegation, `DESTRUCTIBLE`/alive guards, `Events.OnStructureDamaged` emission, throttled hit SFX (`woodhit_01` / `mason_chip1`), and `DestructionController:destroyAtLocation(..., false, false, true)` (`noRefund = true`) at `0` HP. Persist `faction`, `health`, `maxHealth` in `Structure:serialize()` / `Structure:load()`.
- [x] Ensure `objects/Controllers/DestructionController.lua` guards optional SFX safely when `_G.playSfx` / `_G.fx` is absent, and verify `noRefund = true` skips all gold/resource refunds.
- [x] Update `objects/Units/Soldier.lua` so `attackTarget` delegates structure aliases to `parent` and `isValidTarget` rejects `DESTRUCTIBLE == false` structures while allowing destructible hostile structures.
- [x] Update `objects/Combat/UnitStats.lua` (`Lord.maxHealth = 400`) and `objects/Units/Lord.lua` to add melee defense against adjacent hostile units, emit `Events.OnLordDied` and `Events.OnMissionFailed` (`"lord_died"`) on player Lord death, and keep `health`/`maxHealth` persisted in `serialize()`/`load()`.
- [x] Update `objects/Controllers/MissionController.lua` to handle `OnMissionFailed` (`"DEFEATED! Your Lord has fallen."`), stop `_G.WaveController` on defeat, support `winOnAllWavesCleared` / optional `mission.waves` loading, and safely handle non-numeric mission names.
- [x] Run verification script and `luacheck` on modified files.

## Phase 2: WaveController, Mission Config, Tests & Verification
- [x] Create `objects/Controllers/WaveController.lua` with data-driven wave schedule, floodfill walkable edge spawn cluster resolution, `Factions.ENEMY` spawning, `battlehorn` SFX, `Events.OnWaveSpawned`, `activeRaiders` tracking/cleanup, 1.0s raider AI loop (priority: nearby player soldier -> Lord -> Keep -> nearest player building, plus blocked-path fallback to nearest blocking gate/wall), `winOnAllWavesCleared` check, `stop()`, `spawnRaid()` debug trigger, and `serialize()`/`deserialize()`.
- [x] Wire `_G.WaveController` into `states/game.lua` (init, update inside `if not _G.BuildController.start`, console command `spawnRaid`) and `objects/State.lua` (destroy/initialize, serialize/deserialize), plus `states/test.lua`.
- [x] Add `saves/Missions/mission_raid_test.lua` (dedicated raid defense mission with `winOnAllWavesCleared = true` and 2 scheduled waves so existing economic missions `mission1`-`mission5` remain unchanged).
- [x] Create `spec/raids_and_destruction_spec.lua` and register it in `spec/objects_spec.lua`, covering all 5 required test areas in `task3.md`.
- [x] Run Busted-compatible headless LÖVE2D test suite and `luacheck` cleanly.

## Current State
- **Phase 1 and Phase 2 complete.** All Task 3 implementation items are finished and verified.
- **Key implementation decisions:**
  - `WaveController` serializes/deserializes inside `objects/State.lua` (which `SaveManager:save()` / `SaveManager:load()` delegate to), matching all other controllers.
  - Added a dedicated `saves/Missions/mission_raid_test.lua` with `winOnAllWavesCleared = true` and 2 waves so existing economic missions `mission1`–`mission5` are untouched.
  - `WaveController:findPlayerKeep()` guards against unregistered class names in `BuildingManager.buildings` (e.g., `"Stronghold"`), and `BLOCKING_STRUCTURE_NAMES` includes all wooden/stone gate orientation variants.
  - `WaveController:findBlockingStructure()` traces from the raider to the nearest tile on the target's footprint (falling back to `BuildingManager` near the line segment) and resolves structure aliases via `obj.parent`.
  - `WaveController:update()` collects due waves in forward order before spawning, and `TimeController.month` (numeric) is used instead of `TimeController:getCurrentMonth()` (localized string).
  - Registered console command `spawnRaid` in `states/game.lua` and wired `_G.WaveController` in `states/test.lua`.
- **Verification run:**
  - `luacheck` on all 7 Phase 2 files: 0 errors, 0 new warnings (`WaveController.lua`, `State.lua`, `mission_raid_test.lua`, and `raids_and_destruction_spec.lua` each report `OK`; `game.lua`, `test.lua`, and `objects_spec.lua` have only pre-existing warnings).
  - Headless LÖVE2D runner executing `spec/raids_and_destruction_spec.lua`, `spec/combat_spec.lua`, `spec/fortifications_spec.lua`, and an end-to-end `mission_raid_test` flow: **36 passed, 0 failed**.
- **Environment note:** `love . --test` still cannot invoke `busted/runner.lua` directly in this sandbox because `pl.path` (Penlight) is not installed in the system Lua paths; the specs themselves run cleanly under a lightweight `busted`/`luassert` shim in headless LÖVE2D.

## Important File Paths
- `task3.md`
- `objects/Enums/Events.lua`
- `objects/Structure.lua`
- `objects/Controllers/DestructionController.lua`
- `objects/Units/Soldier.lua`
- `objects/Combat/UnitStats.lua`
- `objects/Units/Lord.lua`
- `objects/Controllers/MissionController.lua`
- `objects/Controllers/WaveController.lua`
- `states/game.lua`
- `states/test.lua`
- `objects/State.lua`
- `saves/Missions/mission_raid_test.lua`
- `spec/raids_and_destruction_spec.lua`
- `spec/objects_spec.lua`
