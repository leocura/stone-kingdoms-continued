# Task 3: Enemy Raid / Siege Loop, Destructible Buildings, and Win/Defeat Conditions

You are working in the `stone-kingdoms-continued` LÖVE2D (Lua) repository. Build a lightweight, data-driven enemy invasion/raid loop, make structures damageable and destructible in combat, and make the player's Lord a real combatant with a proper defeat condition so castles and armies can be playtested under real siege pressure.

## Context & Existing Scaffolding
- `objects/Structure.lua`: Structures already initialize `self.health` and define `static.DESTRUCTIBLE = true`, but have no `takeDamage()` method.
- `objects/Controllers/DestructionController.lua`: Already handles multi-tile cleanup, terrain restoration, shadow/heightmap reset, `BuildingManager:remove`, and `buildingwreck_01` SFX via `destroyAtLocation(gx, gy, force, targetAlias, noRefund)`.
- `objects/Units/Lord.lua`: Currently wanders around the keep/village with no health, no combat capability, and no defeat trigger. `objects/Animations/Lord.lua` already has animations, and `sounds/fx/lorddie_01.ogg` and `sounds/fx/battlehorn.ogg` already exist.
- `objects/Controllers/MissionController.lua` & `saves/Missions/mission1.lua`–`mission5.lua`: Currently track passive resource/building quotas and a year timer; no enemy waves or combat defeat conditions.
- `objects/Enums/Events.lua`: Event bus enum (`OnMissionCompleted` exists; no `OnMissionFailed`, `OnWaveSpawned`, or `OnStructureDamaged`).
- `states/game.lua`: Main update loop (lines 153–164) updates all controllers when `not _G.BuildController.start`.
- Assumes Task 1's `faction` / `Soldier` combat API (`Soldier:takeDamage`, `Soldier:attackTarget`, `Factions.ENEMY`). If Task 1 is not yet merged, code defensively against `Soldier` by exposing a clean interface (`faction`, `takeDamage`, `attackTarget`) or defining minimal fallbacks cleanly.

## Requirements

### 1. Damageable & Destructible Structures
- In `objects/Structure.lua`:
  - Initialize `self.maxHealth = self.health or 100` (ensure buildings with explicit `self.health` set `self.maxHealth` consistently).
  - Add `Structure:takeDamage(amount, attacker)`:
    - Always delegate alias hits to `self.parent` if `self.parent` exists (`local target = self.parent or self`).
    - Ignore if `not target.class.DESTRUCTIBLE` or `target.health <= 0` or `target.toBeDeleted`.
    - Subtract `amount` from `target.health`, emit `Events.OnStructureDamaged`, and play hit SFX (`woodhit_01` / `mason_chip1` depending on type, throttled).
    - When `target.health <= 0`: call `_G.DestructionController:destroyAtLocation(target.gx, target.gy, false, false, true)` (`noRefund = true` so enemy destruction does not refund resources to the player!).
- Allow `Soldier` (enemy raiders) to attack blocking `Structure`s (gates, walls, towers, production buildings) when a path to their primary target (Keep/Lord) is blocked or when ordered to attack a structure.

### 2. Lord as Combatant & Defeat Condition
- Update `objects/Units/Lord.lua`:
  - Give the Lord `faction = Factions.PLAYER`, `maxHealth = 400`, `health = 400`, and melee defense capability (either inherit combat mixins or respond to adjacent hostile soldiers with melee strikes and `Lord:takeDamage(amount, attacker)`).
  - When `Lord.health <= 0`: play `lorddie_01` SFX, mark Lord dead, emit `Events.OnLordDied` and `Events.OnMissionFailed` (`"lord_died"`), and trigger the defeat state in `MissionController` (displaying `"DEFEATED! Your Lord has fallen."` and stopping further waves).
  - Persist `health` and `maxHealth` in `Lord:serialize()` / `Lord:load()`.

### 3. Lightweight `WaveController` (Invasion / Raid Spawner)
- Create `objects/Controllers/WaveController.lua` and register `_G.WaveController` in `states/game.lua` (updated inside `if not _G.BuildController.start` and serialized/deserialized in `SaveManager.lua`):
  - Data-driven wave schedule: list of waves `{ triggerTime = <seconds> (or triggerMonth/Year), spawnEdge = "north"|"south"|"east"|"west" (or explicit {gx, gy}), units = { { type = "Spearman", count = 5 }, { type = "Archer", count = 3 } }, message = "A raiding party approaches!" }`.
  - When a wave triggers:
    - Resolve a walkable spawn cluster near the requested map edge (or map signpost) using a small floodfill so units never spawn inside water/cliffs/buildings.
    - Spawn each unit with `faction = Factions.ENEMY`, play `battlehorn` SFX, and emit `Events.OnWaveSpawned`.
    - Register spawned raiders in `self.activeRaiders`.
  - **Raider AI loop** (updated every `1.0s` per active raider):
    - If the raider is already fighting a target, let `Soldier` combat handle it.
    - Otherwise, pick a target in priority order: (1) closest player soldier within aggro range, (2) the player's `Lord`, (3) the player's Keep (`SaxonHall`/`WoodenKeep`/`Keep`/`Fortress`/`Stronghold`), (4) nearest player building.
    - Request a path to the target. If `PathController` reports no path (e.g., castle is walled off and gate is closed), find the nearest destructible blocking `StoneGate`/`WoodenGate`/`WoodenWall`/`StoneWall` along the line to the Keep and order the raider to move adjacent and attack that structure until a breach opens, then re-path to the Lord/Keep!
  - Support a **victory condition** for wave-based missions: if a mission sets `winOnAllWavesCleared = true` and all waves have spawned and `#self.activeRaiders == 0`, mark victory in `MissionController`.
  - Add a **sandbox/debug trigger** (e.g., a keybind or console command `spawnRaid()` in `WaveController`) so developers and players in Freebuild can immediately trigger a test raid without waiting for a timer.
- Update `objects/Controllers/MissionController.lua`:
  - Read optional `mission.waves` from `saves/Missions/*.lua` and load them into `_G.WaveController:setWaves(mission.waves)`.
  - Add an optional `waves` block to at least one mission (or add a new `saves/Missions/mission_raid_test.lua` / wave config) so raids work out of the box.
  - Add `Events.OnStructureDamaged`, `Events.OnLordDied`, `Events.OnWaveSpawned`, `Events.OnMissionFailed` to `objects/Enums/Events.lua`.

## Guardrails & Non-Goals
- Do NOT build a full AI economic castle-builder or skirmish AI lord in this task.
- Do NOT add siege engines (catapults, battering rams, trebuchets) yet—focus on infantry/archer raids and wall/gate breaching.
- Ensure `DestructionController` refunds are strictly disabled (`noRefund = true`) when buildings are destroyed by combat damage.

## Tests & Verification
- Add `spec/raids_and_destruction_spec.lua` and register `require("spec.raids_and_destruction_spec")` in `spec/objects_spec.lua`.
- Cover with Busted tests:
  1. `Structure:takeDamage` delegates alias damage to parent, reduces HP, and invokes destruction with `noRefund = true` at `0` HP without refunding player gold/resources.
  2. `Lord:takeDamage` reaching `0` HP emits `Events.OnLordDied` and triggers defeat state.
  3. `WaveController` triggers scheduled waves at the right `gameTime`, spawns the exact unit counts with `Factions.ENEMY`, and tracks `activeRaiders` cleanup when raiders die.
  4. Blocked-path fallback: when no path exists to Keep, raider AI selects the nearest blocking gate/wall as attack target.
  5. `WaveController` serialize/deserialize preserves remaining waves and timers.
- Ensure `luacheck` passes cleanly and all existing specs pass.