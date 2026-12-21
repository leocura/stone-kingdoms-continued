# Task 4: Close Half-Wired Economy & Popularity Loops (Armoury, Fear Factor, Rations, Stubbed Buildings)

You are working in the `stone-kingdoms-continued` LÖVE2D (Lua) repository. Close the remaining dead ends and balance bugs in the existing Stronghold economic/popularity loop, and back them with Busted unit tests following the pattern of recent commits (`0334c7e`, `810a8a5`).

## Context & Existing Scaffolding
- `states/ui/armoury/armoury_ui.lua`: Line 133 hardcodes `currentStockArmor` to `"0" -- TODO ARMOUR DOESNT EXIST`, even though `objects/Enums/Weapon.lua` defines `WEAPON.shield = "shield"` (metal armor crafted by `objects/Structures/Armorer.lua` and stored in `objects/Structures/Armoury.lua`).
- `states/ui/barracks/units_recruitment.lua`:
  - Line 577 (Pikeman click handler) checks and consumes `WEAPON.leatherArmor`, while line 775 (Pikeman UI availability indicator) checks `WEAPON.shield` (mismatch!).
  - Lines 357, 408, 463, 520, 577, 634 all check `_G.state.gold > cost` (strict `>`) instead of `>=`, preventing recruitment when the player has exact gold.
- `objects/Controllers/PopularityController.lua` & `objects/Controllers/BuildingManager.lua`: Only track `positiveBuildings` (gardens, ponds, maypole) for `+0..+5` popularity. There are no negative/Fear Factor buildings (even though `anim_gallows (1..20)` and `anim_gibbet (1..17)` quads already exist in `objects/object_quads.lua`) and no productivity/combat modifier from Fear Factor.
- `objects/Controllers/RationController.lua`: Line 163 has `-- TODO: Change it to only add a food variety bonus after having ate actual foods.` Currently updates `consumedFoodsMood` even when no food was actually eaten.
- `objects/Structures/Apothecary.lua` & `objects/Units/Healer.lua`: Healer walks around doing nothing (no healing effect).
- `objects/Structures/Stable.lua`: 117-line decorative shell that produces no horses and has no Knight recruitment wired.
- `objects/Structure.lua`: Lines 196, 205, 214 have `TODO: Stockpile/Granary/Armoury is unreachable` where `findExitPointTo` silently calls `foundCallback(false)` without alerting the player.

## Requirements

### 1. Fix Armoury & Barracks Recruitment Inconsistencies
- In `states/ui/armoury/armoury_ui.lua`:
  - Bind `currentStockArmor` to `_G.state.weapons[WEAPON.shield]` (metal armor) and wire its click/hover handler to trade `WEAPON.shield` at the market just like the other 7 weapons/armors, removing the hardcoded `"0"` and `-- TODO ARMOUR DOESNT EXIST`.
- In `states/ui/barracks/units_recruitment.lua`:
  - Change all gold affordability checks (`> 12`, `> 8`, `> 20`, `> 40`) to `>=` and extract a single `UNIT_COSTS` table so button highlights, tooltips, and click handlers share one source of truth.
  - Fix the Pikeman mismatch: require and consume `WEAPON.pike` + `WEAPON.shield` (metal armor) consistently in both the click handler (line 577) and UI highlight check (line 775).
  - Ensure recruitment is atomic: verify peasants, gold, and all required weapons exist before taking any weapon or deducting gold.

### 2. Implement Stronghold Fear Factor (Good vs. Bad)
- Add 2–3 negative (Fear) buildings using existing sprite quads in `objects/object_quads.lua` (e.g., `Gallows` using `anim_gallows`, `Gibbet` using `anim_gibbet`):
  - Create `objects/Structures/Gallows.lua` and `objects/Structures/Gibbet.lua` (following `Maypole.lua` / `SmallGarden.lua` patterns, with `serialize`/`deserialize`, `WIDTH`, `LENGTH`, `HEIGHT`, `DESTRUCTIBLE = true`).
  - Register them in `objects/buildings.lua` and add them to the town/good-bad construction submenu (`states/ui/construction/level_3_positive_buildings.lua` or a paired Fear submenu).
- Add `BuildingManager:getCountOfNegativeBuildings()` mirroring `getCountOfPositiveBuildings()`.
- Update `objects/Controllers/PopularityController.lua`:
  - Compute `fearFactor` clamped to `[-5, +5]` from `positiveBuildings - negativeBuildings` (keeping Stronghold's scaling with population or net count).
  - Apply `fearFactor` directly to popularity rate (`+5` max from Good Things, `-5` max from Bad Things).
  - Expose two clean multipliers on `PopularityController`:
    - `getProductivityMultiplier()`: Good (`+1..+5`) reduces worker speed/output slightly (`0.95..0.75`), Bad (`-1..-5`) boosts worker productivity (`1.10..1.50`), `0` = `1.0` — hook this into worker production timers/work cycles (or a shared helper used by workshops/farms).
    - `getCombatStrengthMultiplier()`: Good (`+1..+5`) boosts player soldier damage (`1.05..1.25`), Bad (`-1..-5`) reduces it (`0.95..0.75`), `0` = `1.0` — ready for `Soldier` combat (Task 1) to read.

### 3. Fix `RationController` Food Variety & Unreachable Storage Feedback
- In `objects/Controllers/RationController.lua`:
  - Track which food types were actually consumed in the recent ration window (e.g., set of `foodType` keys actually taken via `_G.foodpile:take(foodType, 1)` during the last N ration cycles, or only update `consumedFoodsMood` when `ateFood == true` based on actually eaten food types rather than mere granary presence).
  - When `ateFood == false` (granary empty), ensure `consumedFoodsMood` drops to `0` (no phantom variety bonus while starving).
- In `objects/Structure.lua`:
  - When `findExitPointTo` cannot reach `"Stockpile"`, `"Granary"`, or `"Armoury"`, emit a throttled warning (via `Events` or `ScribeController` / warning tooltip) instead of failing silently.

### 4. Clean Up Stubbed Buildings (`Apothecary`, `Stable`)
- **Apothecary / Healer**: Give `objects/Units/Healer.lua` a real, simple effect when wandering—periodically heal injured nearby player `Soldier`s (and `Lord`) within a small tile radius (e.g., `+5 HP` every `3s` within 4 tiles) so the Apothecary has genuine gameplay value immediately.
- **Stable**: Either cleanly gate `Stable` (and the unimplemented Knight button in `units_recruitment.lua`) behind a visible disabled tooltip ("Coming soon" / locked) so players cannot spend resources on a no-op building, OR make `Stable` track up to 4 horses as a resource for future Knight recruitment. Choose the minimal, zero-dead-end approach (gating with clear UI feedback is preferred unless Knight sprites/animations are already complete).

## Guardrails & Non-Goals
- Do NOT introduce new resource types, plagues/fire disasters, or cavalry/mounted combat in this task.
- Keep `PopularityController` and `RationController` serialization backward-compatible with existing save files (default missing fields cleanly in `deserialize`).

## Tests & Verification
- Add `spec/economy_loops_spec.lua` and register `require("spec.economy_loops_spec")` in `spec/objects_spec.lua`.
- Cover with Busted tests:
  1. Recruitment rules: exact-gold (`==`) succeeds, Pikeman consumes `pike` + `shield` (not `leatherArmor`), and failed recruitment never partially deducts weapons or gold.
  2. `PopularityController` Fear Factor: net positive/negative building counts clamp to `[-5, +5]`, adjust popularity rate correctly, and produce the expected `getProductivityMultiplier()` and `getCombatStrengthMultiplier()` values.
  3. `RationController`: food variety bonus only applies for food types actually consumed (`ateFood == true`) and resets to `0` when granary is empty.
  4. `Healer` passive heal restores HP up to `maxHealth` for nearby injured player units and ignores full-HP or hostile units.
- Ensure `luacheck` passes cleanly and all existing specs in `spec/` remain green.
