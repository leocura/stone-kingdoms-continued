# Task 1: Core Combat, Factions, and Unit Controls

You are working in the `stone-kingdoms-continued` LÖVE2D (Lua) repository. Implement the core military combat loop, faction system, unit death/cleanup, and wired unit controls so recruited soldiers function as real RTS combatants instead of movement-only placeholders.

## Context & Existing Scaffolding
- `objects/Units/Soldier.lua`: Currently only handles walking to barracks/guild and right-click waypoints. No combat states, stances, target acquisition, or death handling.
- `objects/Units/Archer.lua`: Contains a temporary projectile test hack (`Archer:findDeer()`, `getClosestAvailableEnemyArchers()`, `if love.keyboard.isDown(",") then self:usePallete(3)`), and `Archer:damage()` clamps health at `10` so units cannot die.
- `objects/Units/Swordsman.lua`, `Spearman.lua`, `Maceman.lua`, `Pikeman.lua`, `Crossbowman.lua`, `Monk.lua`, `Engineer.lua`, `Ladderman.lua`, `Digger.lua`: Subclasses of `Soldier`.
- `objects/Animations/*.lua`: Already define 8-directional `*_attack_1_*`, `*_attack_2_*`, `*_idle_*`, `*_walk_*`, and `*_die` animation frames for soldiers.
- `objects/Controllers/ArrowController.lua`: Already implements parabolic 3D arrow physics, Bresenham LOS, and `shootArrow(originUnit, targetGX, targetGY, onHit)`.
- `objects/Controllers/Commander.lua`: Handles box selection (`selectUnitsInArea`), right-click move (`mousereleased` button 2), and healthbar rendering (`HEALTHBARS.REGULAR[math.ceil(unit.health / 10)]` — note: must be scaled by `unit.health / unit.maxHealth` once units have varied max HP).
- `states/ui/units/units_control.lua`: Already renders stance buttons (`idleIconButton`, `defendIconButton`, `agrIconButton`) and command buttons (`disbandIconButton`, `stopIconButton`, `patrolIconButton`, `attackIconButton`), but stances only toggle local UI flags and command `OnClick` handlers are empty stubs (`--`).
- `objects/Enums/Events.lua`: Event bus enum (`_G.bus.emit`).
- `colortables/`: Contains `ColorTable1.png`–`ColorTable10.png` per unit type for faction tinting via `unit:usePallete(paletteIndex)`.

## Requirements

### 1. Factions & Centralized Unit Stats
- Create `objects/Enums/Factions.lua` (or `objects/Combat/UnitStats.lua` + `Factions.lua`) defining:
  - Faction constants (`PLAYER = 1`, `ENEMY = 2`, `NEUTRAL = 0`) and their default palette index (`PLAYER -> 2`, `ENEMY -> 3` or configurable).
  - Helper `isHostile(unitA, unitB)` returning `true` when both have non-neutral, differing factions and are alive (`health > 0`, `not toBeDeleted`).
  - A data-driven `UnitStats` table keyed by unit class name (`Archer`, `Crossbowman`, `Spearman`, `Maceman`, `Pikeman`, `Swordsman`, `Monk`, `Engineer`, `Ladderman`, `Digger`, `Lord`) specifying:
    - `maxHealth`, `meleeDamage`, `rangedDamage` (0 for melee-only), `armor` (flat or percentage reduction), `attackRange` (in tiles; `1`–`1.5` for melee, e.g. `14`–`18` for archers/crossbowmen), `aggroRange`, `attackCooldown` (seconds), `moveSpeed`, `isRanged` (boolean).
- In `Soldier:initialize(gx, gy, type, faction)`:
  - Accept optional `faction` (default `Factions.PLAYER`) and apply its palette via `self:usePallete(...)`.
  - Initialize `self.maxHealth`, `self.health`, `self.stance = "defensive"` (`"stand_ground"` / `"defensive"` / `"aggressive"`), `self.target = nil`, `self.attackTimer = 0`, `self.patrolOrigin = nil`, `self.patrolDestination = nil`, `self.homeGX = nil`, `self.homeGY = nil`.
  - Allow spawning enemy soldiers without requiring `_G.selectedRecruitLocation` (if `faction ~= Factions.PLAYER` or no recruit location is passed, start in `"Idle"` at `(gx, gy)` instead of throwing `"Unknown barracks type"`).

### 2. Target Acquisition, Melee & Ranged Combat, and Death
- Remove the test hack from `objects/Units/Archer.lua` (`findDeer`, `getClosestAvailableEnemyArchers`, the `","` key palette switch, and the `health < 10` clamp).
- Implement unified combat logic in `Soldier.lua` (with subclasses overriding only animation keys / SFX hooks if needed):
  - **Target scanning** (throttled every `0.25`–`0.4s` to avoid per-frame O(N²) stalls): scan `_G.state.activeEntities` (or a lightweight combatant registry maintained on spawn/death) for the closest living hostile `Soldier` (or `Lord`, or hostile `Structure` if explicitly targeted) within range determined by stance:
    - `"stand_ground"` (UI Idle): never chases; ranged units still fire at hostiles within `attackRange`, melee units only fight adjacent enemies.
    - `"defensive"`: engages enemies within `aggroRange` (e.g., 6–8 tiles of `homeGX/homeGY`), returns to anchor when threat clears.
    - `"aggressive"`: pursues visible hostiles within a larger aggro radius (e.g., 14–16 tiles).
  - **Melee engagement**: pathfind to an adjacent walkable tile of `self.target`, face target, play directional `attack_1` / `attack_2` animation and melee SFX, and apply `target:takeDamage(damage, self)` on cooldown.
  - **Ranged engagement** (`Archer`, `Crossbowman`): when `target` is within `attackRange` (and outside melee-only minimum if desired, else switch to melee if adjacent), stop moving, face target, play shoot/attack animation, and fire via `_G.ArrowController:shootArrow(self, tx, ty, onHitCallback)` with a safe guard in `onHitCallback` checking that `target` is still alive (`target.health > 0 and not target.toBeDeleted`).
  - **Damage & Death**: implement `Soldier:takeDamage(amount, attacker)`:
    - Apply armor mitigation (minimum 1 damage).
    - If `self.health <= 0`: set `self.state = "Dying"`, clear path, clear `self.target`, decrement `_G.soldiers` (only for player soldiers), remove from `Commander.selectedUnits` / `Commander.selectedUnitsByType`, play `*_die` animation and death SFX, and call `Unit.die(self)` / mark `self.toBeDeleted = true` when the death animation finishes.
    - Guard against double-death and dangling target references on other units.

### 3. Commander & `units_control.lua` Wiring
- In `objects/Controllers/Commander.lua`:
  - Only allow box-selecting units belonging to `Factions.PLAYER`.
  - Fix healthbar indexing to `math.max(1, math.min(11, math.ceil((unit.health / unit.maxHealth) * 10) + 1))` (verify 1..11 bounds against `HEALTHBARS.REGULAR`) and skip dead/`toBeDeleted` units.
  - On right-click (`button == 2`): if the clicked tile contains a hostile `Soldier`, `Lord`, or attackable enemy `Structure`, issue `unit:attackTarget(enemy)` to all selected units instead of a plain move order; otherwise issue move order and clear manual targets (updating `homeGX, homeGY`).
  - Add helper methods on `Commander`: `setStance(stance)`, `stopSelected()`, `disbandSelected()`, `beginAttackMoveMode()` / `issueAttackMove(gx, gy)`, `beginPatrolMode()` / `issuePatrol(gx, gy)`.
- In `states/ui/units/units_control.lua`:
  - Wire `idleIconButton` (`"stand_ground"`), `defendIconButton` (`"defensive"`), and `agrIconButton` (`"aggressive"`) to `Commander:setStance(...)`, and sync button highlight state on `Events.OnUnitsSelected` based on selected units' current stance.
  - Wire `stopIconButton` -> `Commander:stopSelected()`, `disbandIconButton` -> `Commander:disbandSelected()` (kills/removes unit cleanly and updates selection/UI), `patrolIconButton` -> patrol target click mode, `attackIconButton` -> attack-move click mode.
  - Add `Events.OnUnitKilled` to `objects/Enums/Events.lua` and emit it on death.

### 4. Serialization Compatibility
- Update `Soldier:serialize()` / `Soldier:load()` (and subclass `serialize`/`load` where needed) to persist `faction`, `health`, `maxHealth`, `stance`, and `homeGX`/`homeGY`. Clear transient combat targets safely on load.

## Guardrails & Non-Goals
- Do NOT implement enemy wave spawning or AI castle building (handled in Task 3).
- Do NOT modify wall/tower walkability (handled in Task 2).
- Keep all existing economy/worker units unaffected.

## Tests & Verification
- Add `spec/combat_spec.lua` and register `require("spec.combat_spec")` in `spec/objects_spec.lua`.
- Cover with Busted tests:
  1. Faction hostility rules (`PLAYER` vs `ENEMY`, same-faction non-hostile, neutral non-hostile).
  2. Damage calculation with armor mitigation and lethal damage triggering death cleanup (health <= 0, no double-death, removed from `Commander.selectedUnits`, `_G.soldiers` decremented only for player units).
  3. Stance behavior (`stand_ground` does not chase; `defensive` / `aggressive` acquire targets within their respective ranges).
  4. `Commander:setStance`, `stopSelected`, and `disbandSelected` state transitions.
  5. Serialization round-trip of `faction`, `health`, `maxHealth`, and `stance`.
- Ensure `luacheck` passes with no new warnings and all existing specs in `spec/` remain green.