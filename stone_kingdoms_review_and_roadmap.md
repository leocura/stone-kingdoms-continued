### P0 — Immediate Bug Fixes & High-Value Wiring (Recommended Next Sprint / Task 5)

#### P0-1: Fix Broken Unit Animation Quad Mappings & Invalid Asset/Audio Refs
- **Problem:** `docs/ASSET_LIBRARY.md` §2 and §7 detect **11 of 12** `objects/Animations/*.lua` tables referencing missing atlas quad names or out-of-range frame indices (only `Lord.lua` is valid), plus 4 broken non-animation references:
  - **Broken unit animations:** `Archer.lua`, `Crossbowman.lua`, `Digger.lua`, `Engineer.lua`, `Ladderman.lua`, `Maceman.lua`, `Monk.lua`, `Peasant.lua`, `Pikeman.lua`, `Spearman.lua`, `Swordsman.lua`.
    - Examples: `Pikeman.lua` / `Spearman.lua` reference `*_attack_1`, `*_attack_2`, `*_die`, whereas the atlas defines `*_attack_high/medium/low` and `*_die_arrow/spear/sword`; `Engineer.lua` references `body_archer_walk_pitch` and frame 16 of an 8-frame `body_siege_engineer_idle_1`; `Peasant.lua` references frames 6–14 of 5-frame `body_peasant_idle_3_*`.
  - **Broken audio reference (1):** `objects/Structures/Blacksmith.lua` calls missing `_G.fx["bs_pour4"]` (only `bs_pour3` exists in `sounds/fx.lua`).
  - **Broken environment/worker quad refs (3 files, 8 calls):**
    - `objects/Environment/BirchTree.lua` (`tree_birch_medium`, `tree_birch_medium_falling`, `tree_birch_very_small`, `tree_birch_very_small_falling`)
    - `objects/Units/DairyFarmer.lua` (`body_farmer_actual_cheese_e (1..10)`)
    - `objects/Units/Pitcher.lua` (`body_pitch_worker_idle (1..21)`)
- **Agent Action:** Cross-reference `docs/asset_manifest.json` / `objects/object_quads.lua` to remap every broken quad name and frame range cleanly; fix `bs_pour4` in `Blacksmith.lua`.
- **Acceptance Criteria:** `python3 scripts/audit_assets.py` reports **12/12 valid** unit animation tables, **0** broken quad references, and **0** broken audio references. Add a regression spec validating animation/quad lookup integrity.

#### P0-2: Wire Closed-Gate Portcullis & Wooden Door Visuals
- **Problem:** `StoneGate.lua`, `StoneGateBig.lua`, `WoodenGate.lua`, and `WoodenGateBig.lua` currently use `CLOSED_SHADOW = 0.65` darkening as a placeholder when closed.
- **Ready Assets:**
  - Atlas: `body_gate` (6 frames × 2 dirs, offsets already in `objects/quad_offset.lua`), `wood_door` (`east`/`south`), `doors_bits`.
  - Generated standalone tile: `assets/tiles/generated/large_portcullis_closed.png`.
- **Agent Action:** Render actual closed portcullis/door overlays on gate toggle (respecting `east`/`south` orientation and `isOpen` state) and remove the `CLOSED_SHADOW` darkening hack. Keep `fortifications_spec.lua` green and add assertions for closed-state visual/overlay switching.

#### P0-3: Implement & Ungate Knights and Stables
- **Problem:** `Stable` (`objects/Structures/Stable.lua`) and the `Knight` recruitment button are currently gated with `"Coming soon"` tooltips because `Knight` unit/animation Lua files do not exist.
- **Ready Assets:** Atlas has 13 `body_knight_*` families (1,072 quads), `body_horse`, and `anim_stables_horse` (37 frames). UI already has `stable_ab.png` and `barracks/knight_*.png`.
- **Agent Action:**
  1. Add `objects/Animations/Knight.lua` (validating all quads against `object_quads.lua`).
  2. Add `objects/Units/Knight.lua` (subclassing `Soldier`, registering stats in `UnitStats`).
  3. Wire `objects/Structures/Stable.lua` to breed/track horses (e.g., up to 4 horses per Stable) with full `serialize`/`deserialize`.
  4. Ungate `stableButton` in `states/ui/construction/level_2_castle.lua`, `Stable.specialRequirements` in `objects/buildings.lua`, and `Knight` recruitment in `states/ui/barracks/units_recruitment.lua` (requiring horse + sword + metal armor + gold atomically).
  5. Update `spec/economy_and_popularity_spec.lua` (replacing the `"Coming soon"` gate assertion with full Stable horse-tracking and Knight recruitment tests).

#### P0-4: Wire Building Damage, Burning & Rubble States
- **Problem:** Damaged structures have no visual fire/smoke or destroyed-rubble/ruins states.
- **Ready Assets:**
  - Atlas: `stone_rubble_*` (41 quads), `ruins_1x1/2x2/3x3` (37 quads), `smoke_30_loop` (16), `smoke_30_puff` (16), `rock_chips` (16), `wood_chips` (16), `tile_destroyed_stone` (32), `tile_land3_destroyed_wall` (9), `diagonal_walls_damaged` (28), and 5 destroyed tower sprites (`large_wooden_tower_destroyed`, `medium_wooden_tower_destroyed`, `stone_lookout_tower_destroyed`, `wood_tower_destroyed`, `wood_and_stone_lookout_destroyed`).
  - Generated tiles: `assets/tiles/generated/building_fire_loop_1.png`, `assets/tiles/generated/building_fire_loop_2.png`.
- **Agent Action:** Render damage/fire overlays when a `Structure`'s health drops below threshold (e.g., `< 50%`), spawn rubble/smoke VFX on destruction in `DestructionController`, and wire destroyed-tower/wall sprites where appropriate.

#### P0-5: Fix Pre-Existing Test-Shim Failures (`woodcutter_spec`, `orchard_spec`)
- **Problem:** 10 tests fail under the headless LÖVE2D runner due to `setup()` replacing `_G.state` after nested `describe("serialization")` sets `_G.state.rawObjectIds`.
- **Agent Action:** Fix setup/state lifecycle ordering in `spec/woodcutter_spec.lua` and `spec/orchard_spec.lua` so the entire headless suite runs at **0 failures**.

---

### P1 — Next Major Milestone (Siege, Castle Defenses, AI & Economy Depth)

| Package | Scope | Ready Assets Already in Repo | Missing Assets / Prerequisites |
|---|---|---|---|
| **P1-1: Siege Equipment** | Wire Siege Camp construction and operable siege engines (Catapult, Trebuchet, Ballista, Mangonel, Battering Ram, Siege Tower, Portable Shield) manned by `Engineer`s | Atlas: `siege_building`, `body_catapult_*` (712), `body_trebuchet_*` (576), `body_ballista_*` (344), `body_mangonel_*` (488), `body_ram_*` (210), `body_tower_*` (89), `body_shield_*` (137), `body_brazier`, `body_tent`. Generated UI icons: `assets/ui/siege/siege_{catapult,ram,tower,trebuchet}_ab.png` | UI icons for Ballista, Mangonel, Portable Shield, and Siege Camp (if needed); siege-unit Lua classes & `WaveController` siege-breach AI |
| **P1-2: Non-Arrow Projectiles** | Generalize `ArrowController` into a projectile system supporting crossbow bolts, flaming arrows, catapult boulders, ballista bolts, and diseased cows | Atlas: `body_missile_*` (55 families, 496 quads); `assets/projectiles/arrows/` (144 frames) | Projectile physics/AoE impact logic for boulders and fire |
| **P1-3: Boiling Oil, Moat & Pitch Ditch** | Add defensive traps and water/fire barriers around castles | Atlas: `anim_boiled_oil_*` (138 quads), `oil_drop_type_1/2` (32), `pitch_tank`, `anim_killing_pits` (32), `drawbridge*` (40). Generated tiles: `assets/tiles/generated/moat_trench_tile.png`, `assets/tiles/generated/pitch_ditch_tile.png` | Burning pitch-ditch flame loop; moat digging (`Digger` integration) and drawbridge open/close pathfinding |
| **P1-4: Tanner Production Chain** | Complete the leather-armor economy loop (Cows/Dairy -> Tanner -> `WEAPON.leatherArmor`) | Atlas: `body_tanner_*` (8 families, 536 quads), `tanner_workshop` (18), `anim_tanner_1/2/3` (76 frames) | `Tanner` unit & `TannerWorkshop` structure Lua classes + construction menu button |
| **P1-5: AI Lords & Team-Color Shaders** | Add enemy AI Lord identity/diplomacy UI and full faction color tinting for enemy troops, banners (`flag_type_1..4`), and keeps | `colortables/` (500 color tables at repo root); `shaders/` | AI Lord portraits, diplomacy/taunt frames, faction coat-of-arms crests; shader/palette pipeline wiring |

---

### P2 — Polish, Immersion & Codebase Debt

#### Unwired Audio & Visual Immersion
- **Audio Library (`sounds/`):** 498 of 761 registered SFX keys and 50 of 83 scribe/advisor speech keys (already localized across `deu, eng, fra, ita, pol, por, rus`) are unused and ready to trigger with zero new recording.
- **Missing Unit Voice Sets:** `Knight`, `Engineer`, `Ladderman`, `Digger`, `Monk`, and `Lord` lack Move/Selected/Inaccessible voice sets (6 other military units already have them).
- **Extra Fear / Good Buildings:** Atlas already contains `anim_dungeon`, `anim_rack`, `anim_stake`, `anim_stocks`, `anim_ducking_stool`, `chopping_block_anim`, `graveyard`, `head_on_stick`, `stretching_rack`, `statue_nordic`, `statues`, `shrines`, and `well`—each needs a dedicated `assets/ui/*_ab.png` icon and Lua structure class.
- **Wildlife & Ambient Townsfolk:** Atlas has unused `body_wolf_*` (832 quads), `body_dog_*` (481), `body_seagull_*` (144), `crow_fly_*` (208), and civilians (`body_boy`, `body_girl`, `body_lady`, `body_man`, `body_mother`, `body_trader`).
- **Screens & Weather:** Victory/defeat heraldic banners, campaign map art, and weather/biome ambience overlays.

#### High-Priority In-Code TODOs (51 Total Across Codebase)
- `objects/Controllers/SaveManager.lua:44, 206` — multi-map save compatibility (`won't work with more than one map`) and save-list pagination.
- `objects/Map.lua:15, 105, 116` & `objects/State.lua:55` — dynamic map/collision sizing; check water (`line 105`) and cliffs (`line 116`) before marking tiles walkable.
- `objects/Units/Woodcutter.lua:310` — flagged `-- TODO: Fix magic numbers CRITICAL`.
- `objects/Structures/Quarry.lua:752` — sleeping drops three peasants (`-- TODO: sleeping will get rid of three peasants`).
- `objects/Structures/WoodcutterHut.lua:508, 549` — diagonal checks (`-- TODO: fix diagonals`).
- `objects/Structures/Stockpile.lua:383` — check if node list is free before assigning.
- `objects/Units/Lord.lua:260, 278, 297, 303, 307` — keep-radius wandering, keep-door idle, "Giving orders" to new soldiers, and "Visit fortification" on towers/gatehouses.
- `objects/Units/Healer.lua:216` — walkability check when choosing wander target.
- `objects/Controllers/ArrowController.lua:144` — replace `print("not in range")` with proper handling.
- `states/ui/market/market_trade.lua:299–858` — hover/down button states and click SFX; `states/ui/ActionBarButton.lua:23, 302` — submenu hover sounds; `states/ui/base.lua:8` — update layout on window resize.
- `states/ui/economic/window.lua:47, 86` & `states/ui/freebuild/window.lua:76` — run missions on different maps and load map descriptions/images from metadata.

---

## 4. Agent Implementation Guardrails

1. **Always check `docs/ASSET_LIBRARY.md` and `docs/asset_manifest.json` before creating new art or referencing quads** — 54.3% of atlas sprite families (563 of 1,036) are already packed and unused.
2. **Preserve save-file backward compatibility:** Any new field added to `Map`, `Structure`, `Soldier`, `Lord`, or controllers must default safely in `deserialize`/`load` when absent from legacy saves.
3. **Register structure aliases in `objects/Object.lua`:** New multi-tile structures with `*Alias` classes must be added to the alias exclusion list in `objects/Object.lua` so `buildings_serialization_spec.lua` passes.
4. **Keep resource mutations atomic:** Verify all prerequisites (peasants, gold, weapons, horses, storage slots) before deducting any single resource.
5. **Combat destruction never refunds:** Always pass `noRefund = true` when invoking `DestructionController:destroyAtLocation` from combat/siege damage.
6. **Verification gate per PR/task:** Run `luacheck` on all modified/new Lua files (0 new warnings/errors), run the full headless LÖVE2D Busted suite, and run `python3 scripts/audit_assets.py` whenever assets, quads, or sounds are touched.
