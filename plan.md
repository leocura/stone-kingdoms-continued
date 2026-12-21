# Task 4 Plan: Close Half-Wired Economy & Popularity Loops

> Note: All sections of `task4.md` are now complete. `Stable` and the unimplemented `Knight` button are cleanly gated with disabled `"Coming soon"` tooltips (the minimal, zero-dead-end option specified in Section 4 since `Knight.lua` / knight animations do not exist).

## Phase 1: Armoury/Barracks Fixes, Fear Factor Buildings & Popularity Modifiers
- [x] Fix `states/ui/armoury/armoury_ui.lua`: remove hardcoded `"0" -- TODO ARMOUR DOESNT EXIST` and bind `currentStockArmor` to `_G.state.weapons[WEAPON.shield]` (metal armor) with market trade wired identically to the other 7 items.
- [x] Refactor `states/ui/barracks/units_recruitment.lua`: extract `UNIT_COSTS` single source of truth, change strict `>` gold checks to `>=`, fix Pikeman to require and consume `WEAPON.pike` + `WEAPON.shield` in both click handler and UI indicator, ensure recruitment is atomic (check peasants, gold, and all required weapons before consuming anything), and expose `group.UNIT_COSTS` / `group.tryRecruit`.
- [x] Add `objects/Structures/Gallows.lua` and `objects/Structures/Gibbet.lua` using existing `anim_gallows (1..20)` and `anim_gibbet (1..17)` quads with `WIDTH`, `LENGTH`, `HEIGHT`, `DESTRUCTIBLE = true`, and `serialize`/`deserialize`.
- [x] Register `Gallows` and `Gibbet` in `objects/buildings.lua`, add strings (`gallows`, `gibbet`) in `locale/source/strings.yaml`, and add construction buttons in `states/ui/construction/level_3_positive_buildings.lua` (slots 7–8).
- [x] Add `BuildingManager:getCountOfNegativeBuildings()` in `objects/Controllers/BuildingManager.lua`.
- [x] Update `objects/Controllers/PopularityController.lua`: compute `fearFactor` clamped to `[-5, +5]`, apply to popularity rate, store `effects.fearFactor` (keeping `effects.positiveBuildings` in sync for compatibility), update `states/ui/ActionBar.lua` tooltip, and expose `getProductivityMultiplier()` and `getCombatStrengthMultiplier()`.
- [x] Hook `getCombatStrengthMultiplier()` into `objects/Units/Soldier.lua` for player soldiers (melee and ranged) and hook `getProductivityMultiplier()` into production structures via a shared `Structure:animateProduction(dt, forceUpdate)` helper.
- [x] Run `luacheck` and quick verification smoke tests for Phase 1 changes.

## Phase 2: RationController, Unreachable Storage Warnings, Healer & Tests
- [x] Fix `objects/Controllers/RationController.lua` to track food types actually eaten via `_G.foodpile:take(foodType, 1)` during a recent ration window, update `consumedFoodsMood` only when `ateFood == true`, drop `consumedFoodsMood` to `0` when starving (`ateFood == false`), and persist in `serialize`/`deserialize`.
- [x] Add `OnStorageUnreachable` to `objects/Enums/Events.lua` and update `objects/Structure.lua:findExitPointTo` to emit a throttled warning (event + optional warning tooltip) when `"Stockpile"`, `"Granary"`, or `"Armoury"` is missing or unreachable.
- [x] Give `objects/Units/Healer.lua` periodic healing (`+5 HP` every `3s` within `4` tiles) for injured nearby player `Soldier`s and `Lord` while wandering/active.
- [x] Add `spec/economy_and_popularity_spec.lua`, register it in `spec/objects_spec.lua`, covering Armoury/Barracks, Fear Factor buildings/multipliers/combat/production hooks, RationController variety & starvation, unreachable storage warning throttling, and Healer healing.
- [x] Gate `Stable` (`states/ui/construction/level_2_castle.lua` + `objects/buildings.lua`) and the `Knight` button (`states/ui/barracks/units_recruitment.lua`) behind disabled `"Coming soon"` tooltips so players cannot spend resources on a no-op building or unfinished unit.
- [x] Run headless LÖVE2D test suite and `luacheck` on all modified/new files.

## Current State
- **All of Task 4 is complete.** Phases 1 and 2, plus `Stable` and `Knight` gating from Section 4 of `task4.md`, are implemented and verified.
- **Stable & Knight gating:**
  - `states/ui/construction/level_2_castle.lua`: initialized `stableButton` disabled with a no-op click handler and `"Coming soon — Stables and Knights are not yet implemented."` tooltip, and re-applies `stableButton:disable()` + tooltip inside `displayTooltips()` after `disableUnavailableButtons` so keep-tier unlocks cannot re-enable it.
  - `objects/buildings.lua`: `Stable.specialRequirements` returns `false` so placement is also blocked outside the button UI (`Stable:new` serialization still passes).
  - `states/ui/barracks/units_recruitment.lua`: added a `"Coming soon — Knights and Stables are not yet implemented."` tooltip on `knightIconButton` and appended `" (Coming soon)"` to its hover/down `currentName` label; `canRecruit("Knight")` and `tryRecruit("Knight")` remain `false`.
  - `spec/economy_and_popularity_spec.lua`: added assertion verifying `buildings.Stable:specialRequirements(10, 10)` returns `false`.
- **Phase 2 implementation details:**
  - `objects/Controllers/RationController.lua`: removed `FoodController:foodsConsumed()` granary-presence coupling; sorts `integerToFoodType` for deterministic round-robin; tracks last `RECENT_FOOD_WINDOW = 4` food types actually taken via `_G.foodpile:take(foodType, 1)` in `recentConsumedFoods`; adds `getConsumedFoodVarietyCount()`; resets `recentConsumedFoods`, `consumedFoodsMood`, and `previousConsumedFoods` to empty/`0` when starving (`ateFood == false`); persists `recentConsumedFoods` in `serialize`/`deserialize` with backward-compatible defaults.
  - `objects/Enums/Events.lua`: added `OnStorageUnreachable = 28`.
  - `objects/Structure.lua`: added `Structure:emitStorageUnreachable(storageType, reason)` with a `10s` per-storage-type throttle stored on `_G.state._storageWarningTimes`, emitting `Events.OnStorageUnreachable` and calling `warningTooltip:ShowTooltip(...)` (guarded via `package.loaded["states.ui.warning_tooltip"]` + `pcall`); wired into `findExitPointTo` for missing (`nodeList` empty) and unreachable (path callback empty/nil) `"Stockpile"`, `"Granary"`, and `"Armoury"`.
  - `objects/Units/Healer.lua`: added `Healer:healNearbyUnits(dt)` (`HEAL_RADIUS = 4`, `HEAL_AMOUNT = 5`, `HEAL_INTERVAL = 3`) healing injured living `Factions.PLAYER` combatants (`Soldier`s and `Lord`) up to `maxHealth` while active/wandering (skipped in `"Working in workplace"` and `"Find a job"`); passes `dt` through `animate`/`update` and persists `healTimer`.
  - **Bug fixes caught by full headless suite:**
    - `objects/Object.lua`: added `GallowsAlias` and `GibbetAlias` to the alias exclusion list (fixes `Gallows`/`Gibbet` deserialization in `buildings_serialization_spec.lua`).
    - `objects/Controllers/PopularityController.lua`: changed `self.fearFactor = self.fearFactor or 0` to `self.fearFactor = data.fearFactor or 0` so legacy saves without `fearFactor` reset cleanly to `0` instead of retaining stale state.
  - `spec/economy_and_popularity_spec.lua`: added and registered in `spec/objects_spec.lua`, covering Barracks `UNIT_COSTS` / exact-gold / Pikeman `pike`+`shield` / atomic rollback / Knight gating, Armoury `WEAPON.shield` binding, `Gallows`/`Gibbet` creation & counting & serialization, `PopularityController` clamping/multipliers/update/deserialize defaults, `Soldier:getEffectiveDamage` and `Structure:animateProduction`, `RationController` variety/decay/starvation/serialization, `findExitPointTo` missing/unreachable throttled warnings, and `Healer` periodic healing/state gating/serialization.
- **Verification run:**
  - `luacheck`: `PopularityController.lua`, `Events.lua`, and `spec/economy_and_popularity_spec.lua` report `OK` (0 warnings, 0 errors); `Object.lua`, `RationController.lua`, `Structure.lua`, `Healer.lua`, and `spec/objects_spec.lua` have 0 errors and only pre-existing warnings.
  - Full headless LÖVE2D suite (`love /tmp/sk_test_wrap --test` with `busted`/`luassert` shim executing top-level `describe` blocks eagerly): **422 passed, 10 failed** — every test in `economy_and_popularity_spec`, `buildings_serialization_spec` (including `Gallows` & `Gibbet`), `combat_spec`, `fortifications_spec`, `raids_and_destruction_spec`, `storage_controllers_spec`, `market_trade_spec`, `house_upgrade_spec`, `eventbus_spec`, and `objects_spec` passed. The 10 failures are pre-existing shim-ordering artifacts in `spec/woodcutter_spec.lua` (4) and `spec/orchard_spec.lua` (6) where `setup()` replaces `_G.state` after nested `describe("serialization")` sets `_G.state.rawObjectIds`.
- **Open item:**
  - None — every item in `task4.md` and `plan.md` is complete.

## Important File Paths
- `task4.md`
- `states/ui/armoury/armoury_ui.lua`
- `states/ui/barracks/units_recruitment.lua`
- `states/ui/construction/level_2_castle.lua`
- `objects/Structures/Gallows.lua` (new)
- `objects/Structures/Gibbet.lua` (new)
- `objects/buildings.lua`
- `locale/source/strings.yaml`
- `states/ui/construction/level_3_positive_buildings.lua`
- `objects/Controllers/BuildingManager.lua`
- `objects/Controllers/PopularityController.lua`
- `states/ui/ActionBar.lua`
- `objects/Units/Soldier.lua`
- `objects/Structure.lua`
- `objects/Object.lua`
- `objects/Controllers/RationController.lua`
- `objects/Units/Healer.lua`
- `objects/Enums/Events.lua`
- `spec/economy_and_popularity_spec.lua` (new)
- `spec/objects_spec.lua`
