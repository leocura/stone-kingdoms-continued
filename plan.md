# Stone Kingdoms — P1 & P2 Work Plan

Source: [stone_kingdoms_review_and_roadmap.md](file:///home/leocura/Projects/stone-kingdoms/stone_kingdoms_review_and_roadmap.md)

**Scope:** Remaining roadmap items — **P1 (`P1-1` through `P1-5`)** and **P2 (Audio, High-Priority TODOs, and Optional Content/Immersion)**.
**Precondition:** All **P0 (`P0-1` through `P0-5`)** items are already completed in the working tree (currently **uncommitted**; consider committing the P0 baseline before starting Phase 1).
**Structure:** 8 self-contained implementation phases (each sized for a single fresh chat context).

---

## Current State

- **Completed baseline (P0 — uncommitted in working tree):**
  - `P0-5`: Fixed test-shim setup ordering in `spec/woodcutter_spec.lua` and `spec/orchard_spec.lua` (+ `OrchardFarmer.lua` animation pause fix).
  - `P0-1`: Fixed 11/12 broken unit animation tables, `Blacksmith.lua` `bs_pour4` audio ref, and 3 broken worker/tree quad files (`BirchTree.lua`, `DairyFarmer.lua`, `Pitcher.lua`); added `spec/animation_integrity_spec.lua`.
  - `P0-2`: Replaced `CLOSED_SHADOW = 0.65` placeholder tinting in `StoneGate.lua`, `StoneGateBig.lua`, `WoodenGate.lua`, and `WoodenGateBig.lua` with real portcullis/door overlays (`body_gate`, `wood_door`, `assets/tiles/generated/large_portcullis_closed.png`).
  - `P0-3`: Added `objects/Animations/Knight.lua` and `objects/Units/Knight.lua`, wired `Stable.lua` horse breeding/tracking, ungated Stables and Knight recruitment atomically.
  - `P0-4`: Added structure damage/burning states (`Structure.lua`) and rubble/smoke/destroyed-tower VFX (`DestructionController.lua`) using `building_fire_loop_1.png`, `building_fire_loop_2.png`, and atlas rubble/destroyed families.
- **Verified baseline metrics (post-P0):**
  - **Headless Busted suite:** `443 successes, 0 failures, 0 errors, 0 pending` (`7.35s`).
  - **Asset audit (`python3 scripts/audit_assets.py`):**
    - Atlas quads: `38,181` unique (`1,036` families: `515` wired, `5` partial, `516` unused).
    - Unit animation tables: `13/13` valid, `0` broken quad refs.
    - Standalone images: `620` total (`589` wired, `31` unused) | UI: `449` (`426` wired, `23` unused).
    - Audio: FX `266/761` wired (`495` unused) | Speech `34/84` wired (`50` unused) | Music `31` tracks (`5` unregistered disk files).
    - Issues: `0` broken anim tables, `0` broken quad refs, `0` broken image refs, `0` broken audio refs, `0` placeholder fallbacks.
  - **Tools available:** `/usr/bin/love`, `/usr/bin/luacheck`, `/home/leocura/.local/bin/busted`, `/usr/bin/python3`.
- **Key codebase discoveries for P1/P2:**
  - `WEAPON.leatherArmor` is already wired in `objects/Enums/Weapon.lua`, `objects/Enums/goodsPrices.lua`, `objects/Structures/Armoury.lua`, `states/ui/armoury/armoury_ui.lua`, `states/ui/market/market_trade.lua`, and `states/ui/barracks/units_recruitment.lua` (Maceman & Crossbowman).
  - `EngineersGuild.lua` (`siege_building (1)`), `TunnelersGuild.lua` (`siege_building (2)`), `Engineer.lua`, `Digger.lua`, and `Ladderman.lua` already exist and are wired into `states/ui/construction/level_2_castle.lua`.
  - `PitchRig.lua` and `Pitcher.lua` already exist and `PitchRig` is wired in `states/ui/construction/level_2_resource.lua`.
  - `shaders/main.glsl` + `objects/objects.lua:40-54,553` + `objects/Object.lua:140-145` + `objects/Units/Soldier.lua:103-106` + `objects/Units/Lord.lua:26-28` **already** implement a partial `colortables/` palette pipeline; `colortables/` already contains folders for `BatteringRam`, `Catapult`, `Mangonel`, `Shield`, `SiegeTower`, `Tanner`, `Tent`, `Trebuchet`, `Tunnelor`, `Engineer`, `Ladderman`, `Lord`, etc. (note: `Knight` is not yet in `colortables/`).
  - Missing UI icons to account for: `tanner_ab.png`, siege icons for Ballista / Mangonel / Portable Shield (4 already exist in `assets/ui/siege/`), defense icons for Moat / Pitch Ditch / Boiling Oil / Drawbridge / Killing Pits, and icons for any P2 extra fear/good buildings.
- **Test runner note:** Run headless Busted via fused `.love` with `SDL_VIDEODRIVER=dummy`, `SDL_AUDIODRIVER=dummy`, `XDG_DATA_HOME=/tmp/sk_xdg_data`, and LuaRocks paths under `/tmp/sk-deps/root/usr/...`.
- **Next action:** Commit P0 changes (recommended), review this plan, then start **Phase 1** in a new chat.

---

## Implementation Guardrails (Apply to Every Phase)

1. Check `docs/ASSET_LIBRARY.md` and `docs/asset_manifest.json` before referencing quads or creating new art.
2. Preserve save-file backward compatibility: default any new serialized field safely in `load`/`deserialize` when absent from legacy saves.
3. Register every new multi-tile `*Alias` class in the alias exclusion list in `objects/Object.lua` (lines 245–282) so `spec/buildings_serialization_spec.lua` passes.
4. Keep resource mutations atomic: verify all prerequisites (peasants, gold, weapons, hides/cows, horses, storage slots) before deducting any single resource.
5. Combat/siege destruction never refunds: always pass `noRefund = true` when invoking `DestructionController:destroyAtLocation`.
6. **Per-phase verification gate:** run `luacheck` on all modified/new Lua files (`0` errors, `0` new warnings), run the full headless LÖVE2D Busted suite (`0` failures), and run `python3 scripts/audit_assets.py` whenever assets, quads, or sounds change.

---

## Phase 1: Tanner Production Chain (`P1-4`)

**Goal:** Close the `WEAPON.leatherArmor` economy loop (Cows/Dairy -> Tanner -> Armoury) using existing atlas assets.

### Tasks

- [ ] **Inspect Dairy/Armoury/Workshop conventions**
  - Read `objects/Structures/DairyFarm.lua`, `objects/Units/Cow.lua`, `objects/Structures/Fletcher.lua`, and `objects/Units/Fletcher.lua` (or `Armourer.lua`) to mirror exact worker/delivery/armoury-deposit patterns.
- [ ] **Add Tanner animation/unit & workshop structure**
  - Validate exact quad names and frame counts for `body_tanner_*` (8 families), `tanner_workshop` (1 family), and `anim_tanner_1/2/3` (3 families) against `docs/asset_manifest.json` / `objects/object_quads.lua`.
  - Add `objects/Units/Tanner.lua` (and `objects/Animations/Tanner.lua` if following animation-table convention).
  - Add `objects/Structures/TannerWorkshop.lua` producing `WEAPON.leatherArmor` and depositing into `Armoury`, using `colortables/Tanner` where appropriate.
  - Exclude `TannerWorkshopAlias` (or matching alias name) in `objects/Object.lua`.
- [ ] **Wire construction menu, metadata, and localization**
  - Register `TannerWorkshop` in `objects/buildings.lua` and locale strings (check `SID.buildings.*`).
  - Add/generate `assets/ui/tanner_ab.png` (or check if an existing UI asset is intended) and wire the build button in `states/ui/construction/level_2_shield.lua` (slot 6, alongside Armoury/Fletcher/Poleturner/Blacksmith/Armorer).
- [ ] **Tests & verification**
  - Add unit + serialization + leather-armor delivery tests (in `spec/economy_and_popularity_spec.lua` and/or `spec/buildings_serialization_spec.lua`).
  - Run `luacheck`, full headless Busted suite, and `python3 scripts/audit_assets.py`.

---

## Phase 2: Generalized Projectile System (`P1-2`)

**Goal:** Generalize `objects/Controllers/ArrowController.lua` into a multi-projectile system ready for Siege Equipment (Phase 3) and Flaming Arrows / Pitch Defense (Phase 4), without breaking existing arrow callers.

### Tasks

- [ ] **Audit `body_missile_*` atlas families & arrow callers**
  - Inspect exact quad names/frame counts across the 55 `body_missile_*` families in `docs/asset_manifest.json`.
  - Grep all callers of `ArrowController` / `shootArrow` to preserve full backward compatibility.
- [ ] **Generalize `objects/Controllers/ArrowController.lua`**
  - Introduce projectile types (e.g., `arrow`, `crossbow_bolt`, `flaming_arrow`, `boulder`, `ballista_bolt`, `diseased_cow`) with configurable speed, gravity/arc, sprite renderer (`assets/projectiles/arrows/` or `body_missile_*` quads), shadow, damage, and splash radius.
  - Implement AoE impact damage and fire/poison/knockback hooks (passing `noRefund = true` when damaging structures via `DestructionController`).
  - Fix `ArrowController.lua:144` (`print("not in range") -- TODO: handle this better`) by returning `nil, "out_of_range"` cleanly.
  - Keep `shootArrow`, `getRangedDamageMultiplier`, and `modifyDamageForTile` backward-compatible.
- [ ] **Wire Crossbowman bolt visuals**
  - Switch `Crossbowman` to launch `crossbow_bolt` projectiles while preserving range/cooldown/crenellation behavior.
- [ ] **Tests & verification**
  - Extend `spec/combat_spec.lua` with tests for projectile types, AoE splash radius, out-of-range return handling, flaming arrow hook, and backward-compatible `shootArrow` calls.
  - Run `luacheck`, full headless Busted suite, and `python3 scripts/audit_assets.py`.

---

## Phase 3: Siege Equipment & Siege-Breach AI (`P1-1`)

**Goal:** Wire operable siege engines (Catapult, Trebuchet, Ballista, Mangonel, Battering Ram, Siege Tower, Portable Shield) manned by `Engineer`s, plus `WaveController` siege-breach AI.

### Tasks

- [ ] **Audit siege atlas families & guild wiring**
  - Verify exact quad names/frame counts for `body_catapult_*` (5 families), `body_trebuchet_*` (4), `body_ballista_*` (5), `body_mangonel_*` (4), `body_ram_*` (5), `body_tower_*` (6), `body_shield_*` (3), `body_brazier`, and `body_tent`.
  - Read the rest of `objects/Structures/EngineersGuild.lua` and `objects/Units/Engineer.lua` to see how engineers spawn and wait.
- [ ] **Add siege engine classes, animations, and stats**
  - Create siege unit/engine Lua classes (subclassing `Soldier` or a shared `SiegeEngine` base) for `Catapult`, `Trebuchet`, `Ballista`, `Mangonel`, `BatteringRam`, `SiegeTower`, and `PortableShield`.
  - Register stats in `objects/Combat/UnitStats.lua` (health, armor, structure damage multiplier, range, crew requirement, projectile type from Phase 2).
  - Support crew assignment by `Engineer`s (atomic resource + engineer checks), `serialize`/`load` with safe defaults, and `colortables/{Catapult,Trebuchet,Mangonel,BatteringRam,SiegeTower,Shield}`.
- [ ] **Wire Siege Camp construction & UI**
  - Reuse existing `assets/ui/siege/siege_{catapult,ram,tower,trebuchet}_ab.png`; generate/add icons for Ballista, Mangonel, Portable Shield (and Siege Camp if separate from `EngineersGuild`).
  - Wire build/recruit buttons from `EngineersGuild` (or a new siege UI panel) with atomic gold/wood/engineer checks.
- [ ] **Extend `objects/Controllers/WaveController.lua` for siege-breach AI**
  - Allow enemy waves to spawn siege engines alongside infantry.
  - Direct siege engines to attack walls/gates/towers (prioritizing `BLOCKING_STRUCTURE_NAMES` when no breach exists), always invoking destruction with `noRefund = true`.
- [ ] **Tests & verification**
  - Add specs covering siege engine instantiation, engineer crewing, projectile firing, wall/gate breach damage with `noRefund = true`, serialization, and `WaveController` siege wave spawning.
  - Run `luacheck`, full headless Busted suite, and `python3 scripts/audit_assets.py`.

---

## Phase 4: Castle Defenses — Boiling Oil, Moat & Pitch Ditch (`P1-3`)

**Goal:** Add water/fire/trap barriers around castles using ready-made atlas and generated tile assets.

### Tasks

- [ ] **Audit defense assets & existing pitch/digger code**
  - Verify `anim_boiled_oil_*` (4 families), `oil_drop_type_1/2` (2), `pitch_tank` (1), `anim_killing_pits` (1), `drawbridge*` (3), `assets/tiles/generated/moat_trench_tile.png`, and `assets/tiles/generated/pitch_ditch_tile.png`.
  - Check `objects/Structures/PitchRig.lua`, `objects/Units/Pitcher.lua`, and `objects/Units/Digger.lua`.
- [ ] **Implement Moat & Drawbridge**
  - Add moat trench terrain/tile state (walkability blocking + `moat_trench_tile.png` rendering) and `Digger` digging/filling action.
  - Add `Drawbridge` structure (using `drawbridge*` quads, open/closed toggle updating pathfinding walkability, alias excluded in `objects/Object.lua`, backward-compatible `serialize`/`load`).
- [ ] **Implement Pitch Ditch & Ignition**
  - Add pitch ditch placement/tile state (`pitch_ditch_tile.png`, consuming pitch resource atomically).
  - Add ignition flame loop (reusing `building_fire_loop_1.png` / `building_fire_loop_2.png` and flaming arrow trigger from Phase 2) dealing fire damage over time to units standing on ignited tiles.
- [ ] **Implement Boiling Oil & Killing Pits**
  - Add boiling oil pot/cauldron (`pitch_tank`, `anim_boiled_oil_*`, `oil_drop_type_1/2`) manned by `Engineer` on towers/gatehouses, pouring AoE damage below gates/walls.
  - Add `KillingPits` trap (`anim_killing_pits`) damaging hostile units crossing the tile.
  - Add construction UI buttons/icons (generating missing icons as needed) and register in `objects/buildings.lua`.
- [ ] **Tests & verification**
  - Extend `spec/fortifications_spec.lua` (and/or add a dedicated defense spec) covering moat pathfinding blocking, drawbridge toggle, pitch ditch ignition + DoT, boiling oil cooldown/AoE, killing pits, and save/load defaults.
  - Run `luacheck`, full headless Busted suite, and `python3 scripts/audit_assets.py`.

---

## Phase 5: AI Lords, Faction Palettes & Banner Tinting (`P1-5`)

**Goal:** Expand the existing `colortables/` shader pipeline to cover all troops/banners/keeps/siege engines and add AI Lord identity/diplomacy UI hooks.

### Tasks

- [ ] **Audit existing palette pipeline & missing color tables**
  - Review `shaders/main.glsl`, `objects/objects.lua:40-54,553`, `objects/Object.lua:140-145`, `objects/Enums/Factions.lua`, and `objects/Units/Soldier.lua:103-106`.
  - Identify units/structures missing `colortables/` entries (e.g., `Knight`, banners `flag_type_1..4`, keeps) and add safe fallback handling so missing palette keys never crash `usePallete`.
- [ ] **Wire faction banners & keep/troop tinting**
  - Render animated `flag_type_1..4` banners tinted by faction palette on keeps, barracks, and towers.
  - Ensure all military units (including `Knight` and Phase 3 siege engines) and enemy structures preserve `palleteNumber`/`faction` across `serialize`/`load`.
- [ ] **Add AI Lord identity & diplomacy hooks**
  - Define AI Lord profiles (name, faction color/palette, crest, personality/wave template, taunt/diplomacy lines) in a clean config/module.
  - Wire minimal diplomacy/taunt notification UI (frame/portrait placeholder or generated portraits) triggered on raid waves, breaches, and victory/defeat events via `_G.bus`.
- [ ] **Tests & verification**
  - Add specs covering safe palette fallback, faction tint persistence across save/load, banner rendering state, and AI Lord profile event hooks.
  - Run `luacheck`, full headless Busted suite, and `python3 scripts/audit_assets.py`.

---

## Phase 6: Audio Wiring & Missing Unit Voice Sets (`P2` Audio)

**Goal:** Unlock unused SFX and localized speech already in the repo (`495` unused FX keys, `50` unused speech keys across 7 locales) and fill missing unit voice sets.

### Tasks

- [ ] **Audit unwired FX & speech keys**
  - Query `docs/asset_manifest.json` (`audio.fx_entries`, `audio.speech_entries`) to group high-value unused SFX (UI clicks, construction, combat hits, horse/siege, ambience) and advisor/scribe speech triggers (low food/popularity/gold, raid warnings, victory/defeat, building placement).
- [ ] **Wire UI, economy, and combat SFX + speech**
  - Wire market/action-bar button click & hover SFX (resolving `states/ui/market/market_trade.lua:734,766` and `states/ui/ActionBarButton.lua:23,302`).
  - Wire advisor/scribe speech via `objects/Controllers/ScribeController.lua` and `sounds/speech.lua` on key `_G.bus` events.
- [ ] **Add unit voice sets for remaining military units**
  - Configure Move/Selected/Inaccessible voice sets (matching existing 6 military units, using real keys from `sounds/speech.lua` / `sounds/fx.lua` with clean fallbacks) for `Knight`, `Engineer`, `Ladderman`, `Digger`, `Monk`, and `Lord`.
- [ ] **Tests & verification**
  - Verify `python3 scripts/audit_assets.py` reports **0** broken audio refs and higher wired counts for both FX and Speech.
  - Run `luacheck` and full headless Busted suite.

---

## Phase 7: High-Priority In-Code TODOs & Codebase Debt (`P2` Debt)

**Goal:** Clear the verified high-impact in-code TODOs from `stone_kingdoms_review_and_roadmap.md` without risking regressions.

### Tasks

- [ ] **Map & SaveManager correctness**
  - `objects/Map.lua:15,105,116` & `objects/State.lua:55`: guard water (`line 105`) and cliffs (`line 116`) before marking tiles walkable; audit dynamic map/collision sizing feasibility.
  - `objects/Controllers/SaveManager.lua:44,206`: fix multi-map save compatibility and add save-list pagination.
- [ ] **Economy & worker bug/debt TODOs**
  - `objects/Units/Woodcutter.lua:310`: replace `-- TODO: Fix magic numbers CRITICAL` with named constants/computed bounds.
  - `objects/Structures/Quarry.lua:752`: fix sleeping dropping three peasants.
  - `objects/Structures/WoodcutterHut.lua:508,549`: fix diagonal checks.
  - `objects/Structures/Stockpile.lua:383`: check if node list is free before assigning.
  - `objects/Units/Healer.lua:216`: add walkability check when choosing wander target.
- [ ] **Lord ambient behaviors**
  - `objects/Units/Lord.lua:260,278,297,303,307`: keep-radius wandering, keep-door idle, "Giving orders" to newly recruited soldiers, and "Visit fortification" on towers/gatehouses.
- [ ] **UI polish TODOs**
  - `states/ui/market/market_trade.lua:337,340,731,763,809,858`: hover/down button states.
  - `states/ui/base.lua:8`: update layout on window resize.
  - `states/ui/economic/window.lua:47,86` & `states/ui/freebuild/window.lua:76`: run missions on different maps and load map descriptions/images from metadata.
- [ ] **Tests & verification**
  - Add targeted regression assertions for every behavior changed (especially `Quarry` sleep, `Map` walkability, `SaveManager` multi-map/pagination, `Woodcutter` bounds).
  - Run `luacheck` and full headless Busted suite.

---

## Phase 8 (Optional): Extra Fear/Good Buildings, Wildlife & Immersion (`P2` Content)

**Goal:** Optional polish pass adding extra atmospheric buildings, wildlife, civilians, and screen/weather overlays using already-packed atlas families.

### Tasks

- [ ] **Extra Fear / Good buildings**
  - Wire atlas families (`anim_dungeon`, `anim_rack`, `anim_stake`, `anim_stocks`, `anim_ducking_stool`, `chopping_block_anim`, `graveyard`, `head_on_stick`, `stretching_rack`, `statue_nordic`, `statues`, `shrines`, `well`) with new Lua structure classes, alias exclusions in `objects/Object.lua`, dedicated `assets/ui/*_ab.png` icons, and popularity/fear modifier hooks.
- [ ] **Wildlife & ambient townsfolk**
  - Wire unused `body_wolf_*` (9 families), `body_dog_*` (8), `body_seagull_*` (32), `crow_fly_*` (17), and ambient civilians (`body_boy`, `body_girl`, `body_lady`, `body_man`, `body_mother`, `body_trader`) with lightweight wander behaviors.
- [ ] **Victory/defeat banners & weather/biome ambience**
  - Add victory/defeat heraldic banners, campaign map art, and optional weather/biome ambience overlays (toggleable/performance-safe).
- [ ] **Tests & verification**
  - Extend `spec/buildings_serialization_spec.lua` and `spec/animation_integrity_spec.lua` for all new structures/units.
  - Run `luacheck`, full headless Busted suite, and `python3 scripts/audit_assets.py`.

---

## Important File Paths

- **Roadmap & asset docs:**
  - `stone_kingdoms_review_and_roadmap.md`
  - `docs/ASSET_LIBRARY.md`
  - `docs/asset_manifest.json`
  - `scripts/audit_assets.py`
  - `objects/object_quads.lua`
  - `objects/quad_offset.lua`
- **Core shared files:**
  - `objects/Object.lua` (alias exclusion list at lines 245–282; palette loading at lines 140–145)
  - `objects/objects.lua` (`colortables` loading at lines 40–54, shader upload at line 553)
  - `objects/Structure.lua`
  - `objects/buildings.lua`
  - `objects/Combat/UnitStats.lua`
  - `objects/Enums/Weapon.lua`
  - `objects/Enums/Factions.lua`
  - `objects/Controllers/ArrowController.lua`
  - `objects/Controllers/WaveController.lua`
  - `objects/Controllers/DestructionController.lua`
  - `objects/Controllers/SaveManager.lua`
  - `objects/Controllers/ScribeController.lua`
  - `objects/Map.lua`
  - `objects/State.lua`
  - `shaders/main.glsl`
  - `colortables/`
  - `sounds/fx.lua`, `sounds/speech.lua`
- **Existing assets ready for P1:**
  - `assets/projectiles/arrows/` (144 frames)
  - `assets/ui/siege/siege_{catapult,ram,tower,trebuchet}_ab.png`
  - `assets/tiles/generated/moat_trench_tile.png`
  - `assets/tiles/generated/pitch_ditch_tile.png`
  - `assets/tiles/generated/building_fire_loop_1.png`, `building_fire_loop_2.png`
- **UI & guilds/units referenced across phases:**
  - `objects/Structures/EngineersGuild.lua`, `TunnelersGuild.lua`, `PitchRig.lua`, `Armoury.lua`, `DairyFarm.lua`
  - `objects/Units/Engineer.lua`, `Digger.lua`, `Ladderman.lua`, `Pitcher.lua`, `Lord.lua`, `Healer.lua`, `Woodcutter.lua`, `Knight.lua`
  - `states/ui/construction/level_2_shield.lua`, `level_2_castle.lua`, `level_2_resource.lua`
  - `states/ui/barracks/units_recruitment.lua`
  - `states/ui/market/market_trade.lua`, `states/ui/ActionBarButton.lua`, `states/ui/base.lua`
  - `states/ui/economic/window.lua`, `states/ui/freebuild/window.lua`
- **Specs:**
  - `spec/animation_integrity_spec.lua`
  - `spec/buildings_serialization_spec.lua`
  - `spec/combat_spec.lua`
  - `spec/economy_and_popularity_spec.lua`
  - `spec/fortifications_spec.lua`
  - `spec/raids_and_destruction_spec.lua`
