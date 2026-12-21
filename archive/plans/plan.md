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
- **Completed Phase 1 (`P1-4`: Tanner Production Chain — uncommitted):**
  - Added `objects/Units/Tanner.lua` using `body_tanner_walk_*` (16f), `body_tanner_walk_leather_armor_*` (16f), `body_tanner_idle_1` (16f), and `colortables/Tanner` (`usePallete(2)`).
  - Added `objects/Structures/TannerWorkshop.lua` (`tanner_workshop (18)` / `(9)`, 3-stage `LeatherCrafting` using `anim_tanner_1/2/3` and existing `tan_cut*`, `tan_lilcut*`, `tan_dnbrush*`, `tan_upbrush*` SFX) producing `WEAPON.leatherArmor` and delivering to `Armoury`.
  - Closed the `DairyFarm` -> `Tanner` -> `Armoury` loop: added `DairyFarm:hasAvailableCow()` and `DairyFarm:takeCow()` (safely resetting milking and reactivating `cowBreed` when `< 3` cows), plus `Cow:die()` override so livestock slaughter does not decrement `_G.state.population`.
  - Fixed a latent stack-overflow bug in `Structure:animateProduction` (`objects/Structure.lua:213`): changed `self:animate(...)` to `Structure.animate(self, ...)` so all 17 production structures calling `Structure.animateProduction` no longer recurse infinitely.
  - Wired `Tanner` in `objects/Controllers/JobController.lua`, `TannerWorkshopAlias` in `objects/Object.lua`, `TannerWorkshop` in `objects/buildings.lua` (cost: 10 wood, 100 gold; requires 1 `Armoury`), `tanner` strings in `locale/source/strings.yaml`, and composed `assets/ui/tanner_ab.png` (from `tanner_workshop (9)` + `assets/ui/armoury/leatherIconNormal.png`) wired into slot 6 (tier 2) of `states/ui/construction/level_2_shield.lua`.
  - Added unit/chain/serialization tests in `spec/economy_and_popularity_spec.lua` and `spec/animation_integrity_spec.lua` (`spec/buildings_serialization_spec.lua` automatically covers `TannerWorkshop` placement, destruction, and `State` round-trip).
  - Key decision: Kept Tanner worker animations inline in `objects/Units/Tanner.lua` (matching `Armourer`, `Fletcher`, `Poleturner`, `DairyFarmer`), required an `Armoury` to build `TannerWorkshop` (matching other armor/weapon workshops), and gated leather production at runtime on `DairyFarm` cow availability (`Waiting for COW` idle polling).
- **Completed Phase 2 (`P1-2`: Generalized Projectile System — uncommitted):**
  - Audited all 55 `body_missile_*` atlas families (exact 1:1 directional & offset parity with `assets/projectiles/arrows/` verified via pixel bbox checks): `body_missile_arrow_1..16` (9f each), `body_missile_2_arrow_1..16` (9f each, 100x100 pivot `(50,50)`), `body_missile_fire_arrow_1..16` (9f each), `body_missile_stone_{big,medium,small}` (8f each) + `body_missile_stone_shadow` (16f), and `body_missile_cow_{flying,landing,shadow}` (12f/5f/7f).
  - Generalized `objects/Controllers/ArrowController.lua` with `PROJECTILE_TYPES` (`arrow`, `crossbow_bolt`, `flaming_arrow`, `ballista_bolt`, `boulder`, `boulder_medium`, `boulder_small`, `diseased_cow`), configurable speed/gravity/arc/damage/splashRadius/structureDamageMultiplier/fire/poison/knockback, three renderers (`arrow_images`, `atlas_directional`, `atlas_spin`), altitude-scaled shadows, and brief landing effect overlays (e.g. `body_missile_cow_landing`).
  - Implemented `ArrowController:shootProjectile(type, originUnit, targetGX, targetGY, optionsOrOnHit)` with AoE splash falloff (100% epicenter to 50% rim), hostile-faction filtering, safe tile knockback, poison metadata (`poisoned`/`poisonTimer`/`poisonDps`), `registerFireImpactHook`/`registerPoisonImpactHook`/`clearImpactHooks` (ready for Phase 4 Pitch Ditch ignition), and structure destruction passing `noRefund = true` (avoiding double `destroyAtLocation` when `target.takeDamage` already runs).
  - Removed the `print("not in range") -- TODO: handle this better` in `ArrowController.lua:144`: out-of-range shots now return `nil, "out_of_range"` and zero-distance shots return `nil, "too_close"`.
  - Kept `shootArrow`, `getRangedDamageMultiplier`, and `modifyDamageForTile` 100% backward-compatible and preserved all 144 standalone `assets/projectiles/arrows/` sprites for default `arrow` projectiles.
  - Wired `Crossbowman.static.PROJECTILE_TYPE = "crossbow_bolt"` in `objects/Units/Crossbowman.lua` and updated `Soldier:performRangedAttack` in `objects/Units/Soldier.lua` to dispatch `shootProjectile` for non-`"arrow"` types (falling back cleanly to `shootArrow` if a mock controller only defines `shootArrow`), preserving Crossbowman range, cooldown, and crenellation damage reduction.
  - Extended `spec/combat_spec.lua` with 5 test blocks covering all 55 missile atlas families, `out_of_range`/`too_close` returns, `shootArrow` compatibility + Crossbowman `crossbow_bolt` firing, boulder AoE splash with `noRefund = true` (verified single destroy call), and flaming arrow / diseased cow / ballista bolt hooks.
  - Key decision: Kept `arrow` on `assets/projectiles/arrows/` so none of the 144 standalone PNGs become unused, mapped `crossbow_bolt` to `body_missile_arrow_1..16` (faster, flatter trajectory), `ballista_bolt` to `body_missile_2_arrow_1..16`, `flaming_arrow` to `body_missile_fire_arrow_1..16`, `boulder`/`boulder_medium`/`boulder_small` to `body_missile_stone_*`, and `diseased_cow` to `body_missile_cow_*`.
- **Completed Phase 3 (`P1-1`: Siege Equipment & Siege-Breach AI — uncommitted):**
  - Audited all siege atlas families in `objects/object_quads.lua` (`body_catapult_*` 5 families, `body_trebuchet_*` 4, `body_ballista_*` 5, `body_mangonel_*` 4, `body_ram_*` 5 incl. unnumbered `body_ram_destroyed`, `body_tower_*` 6 incl. 4-dir `body_tower_top_door_open`, `body_shield_*` 3 incl. unnumbered `body_shield_destroyed`, `body_brazier` 8f, `body_tent` 3f).
  - Created 7 animation modules under `objects/Animations/` (`Catapult`, `Trebuchet`, `Ballista`, `Mangonel`, `BatteringRam`, `SiegeTower`, `PortableShield`).
  - Created shared base class `objects/Units/SiegeEngine.lua` (subclassing `Soldier`) plus all 7 concrete unit classes under `objects/Units/`:
    - Engineer crewing (`assignEngineer`, `releaseCrew`, `pruneCrew`, `isCrewed`, auto-release on death; uncrewed engines cannot move or attack).
    - Atomic guild construction `SiegeEngine.buildFromGuild(engineType, gx, gy, options)` validating gold, wood, and available player `Engineer`s before deducting any resource or assigning crew (respects `_G.JobController.unlimitedWorkers`).
    - Safe `serialize`/`load` with defaults for legacy saves, `CAMP_QUADS` referencing `body_brazier` and `body_tent`, `SiegeTower:deployBridge()`/`retractBridge()`, and `PortableShield` ranged cover helper (`SiegeEngine.getRangedProtectionAt`) wired into `Soldier:performRangedAttack`.
    - Palette loading: mapped `PortableShield` to `colortables/Shield` in `objects/objects.lua` and `PortableShield.static.PALETTE_CLASS = "Shield"`; `Catapult`, `Trebuchet`, `Mangonel`, `BatteringRam`, `SiegeTower` auto-load their matching `colortables/` folders; `Ballista` safely skips missing palette table.
    - Ranged siege attacks use `ArrowController:shootProjectile` with splash deduplication in `onHit` (single hit and single `DestructionController:destroyAtLocation(..., noRefund = true)` call).
  - Registered full siege stats (`maxHealth`, `armor`, `attackRange`, `attackCooldown`, `moveSpeed`, `crewRequired`, `structureDamageMultiplier`, `projectileType`, `goldCost`, `woodCost`, `isSiege`, `isMobile`, `canAttack`, `shieldCover`, `rangedDamageReduction`, `shieldRadius`) in `objects/Combat/UnitStats.lua`.
  - Generated 3 missing siege UI icons directly from atlas frames (`assets/ui/siege/siege_ballista_ab.png`, `assets/ui/siege/siege_mangonel_ab.png`, `assets/ui/siege/siege_shield_ab.png`) alongside existing `siege_{catapult,ram,tower,trebuchet}_ab.png`, and wired all 7 build buttons + hover cost tooltips + `group.buildSiegeEngine` into `states/ui/guilds/guild_ui.lua`.
  - Extended `objects/Controllers/WaveController.lua` to spawn siege engines pre-crewed (`preCrewed = true`), prioritize breaching walls/gates/towers (`findNearestBreachTarget`), allow immobile engines (`Trebuchet`, `Mangonel`) to target without pathfinding, and escort with non-attacking `PortableShield`s.
  - Added `spec/siege_spec.lua` (registered in `spec/objects_spec.lua`) and extended `spec/animation_integrity_spec.lua` to validate all 20 animation modules and 18 soldier/siege classes.
  - Key decisions: Temporarily clear `_G.selectedRecruitLocation` during `SiegeEngine:initialize` so freshly built engines stay at spawn coords instead of routing to guild spots; keep `Trebuchet`/`Mangonel` emplaced (`isMobile = false`); pre-crew enemy wave siege engines so waves breach immediately without needing extra Engineer entities.
- **Completed Phase 4 (`P1-3`: Castle Defenses — Boiling Oil, Moat & Pitch Ditch — uncommitted):**
  - Audited and wired all Phase 4 defense atlas families and generated tile assets: `anim_boiled_oil_fill` (32f), `anim_boiled_oil_fire` (16f), `anim_boiled_oil_ladder` (29f), `anim_boiled_oil_pot` (61f), `oil_drop_type_1` (16f), `oil_drop_type_2` (16f), `pitch_tank` (1f), `anim_killing_pits` (32f), `drawbridge` (4f) + `drawbridge_{east,south}` (8f) + `drawbridge_{north,west}` (6f) + `drawbridge_chain` (4f) + `drawbridge_moats` (4f), plus `assets/tiles/generated/{moat_trench_tile,pitch_ditch_tile,building_fire_loop_1,building_fire_loop_2}.png`.
  - Added central coordinator `objects/Controllers/DefenseController.lua` managing moat, pitch ditch, boiling oil pot, killing pit, and drawbridge registries, tile/fire/oil-drop rendering, per-tick updates, and automatic `ArrowController:registerFireImpactHook` wiring (cleared cleanly on `State:destroy()`).
  - Added `objects/Structures/Moat.lua` (1x1 trench blocking walkability, rendered with `moat_trench_tile.png`, `fill()`, `serialize`/`load`) and extended `objects/Units/Digger.lua` with `digMoat(gx, gy)` and `fillMoat(gx, gy)` using `moatdig1..4` SFX.
  - Added `objects/Structures/Drawbridge.lua` (3x3, toggleable `isLowered` walkability + `drawbridge_east/south` quads + `drawbridge_lowered/raised` SFX, legacy save default `isLowered = true`) plus `DrawbridgeEast.lua` and `DrawbridgeSouth.lua` thin subclasses; excluded `DrawbridgeAlias` in `objects/Object.lua`.
  - Added `objects/Structures/PitchDitch.lua` (1x1 walkable trap costing `1 tar`, `ignite()`/`extinguish()`, flaming-arrow impact hook + neighbor fire spread after `0.25s` delay, `0.5s`-tick fire DoT sparing elevated wall defenders at `walkingHeight > 0`, `spent` burnout after `12s`, `ignite_pitch`/`fireout1` SFX, `serialize`/`load`).
  - Added `objects/Structures/BoilingOilPot.lua` (1x1, manned by `Engineer` via `assignEngineer`/`releaseEngineer`/`isCrewed`, range/cooldown/charge enforcement, AoE splash damage with falloff sparing allies & elevated defenders, `oil_drop_type_1/2` falling VFX, automatic pitch-ditch ignition, `oildump_1..4`/`ignite_oil` SFX, `serialize`/`load`).
  - Added `objects/Structures/KillingPits.lua` (1x1 walkable concealed spike trap using `anim_killing_pits`, triggers once on hostile ground units, spares allies & elevated defenders, `pit_scoop1` SFX, `serialize`/`load`).
  - Generated 6 UI icons in `assets/ui/defenses/` (`moat_ab.png`, `drawbridge_east_ab.png`, `drawbridge_south_ab.png`, `pitch_ditch_ab.png`, `boiling_oil_ab.png`, `killing_pits_ab.png`), registered all 6 buildings in `objects/buildings.lua` and `locale/source/strings.yaml`, and wired a new **Castle Defenses** submenu (`states/ui/construction/level_3_defenses.lua`) into slot 9 of `states/ui/construction/level_2_castle.lua`.
  - Wired `DefenseController` into `states/game.lua` (`initialize`, `update`, `draw`) and `objects/State.lua` (`destroy` cleanup).
  - Added `spec/defenses_spec.lua` (registered in `spec/objects_spec.lua`); `spec/buildings_serialization_spec.lua` automatically covers placement, destruction, and `State` round-trip for all 6 new structures.
- **Completed Phase 5 (`P1-5`: AI Lords, Faction Palettes & Banner Tinting — uncommitted):**
  - Audited palette pipeline (`shaders/main.glsl`, `objects/objects.lua`, `objects/Object.lua`, `objects/Enums/Factions.lua`, `objects/Units/Soldier.lua`, `objects/Units/SiegeEngine.lua`, `objects/Units/Lord.lua`), `colortables/` (49 folders), and pixel encoding of `Knight`, `Ballista`, `Digger`, and `flag_type_1..4` / `anim_flag_small`.
    - Verified `body_ballista_*` is 100% colortable-indexed (`B==0`) and mapped `Ballista.static.PALETTE_CLASS = "Catapult"` (reusing `colortables/Catapult` without double-loading into the GPU VolumeImage).
    - Verified `colortables/Tunnelor/` already existed and mapped `Digger` -> `Tunnelor` in both `objects/objects.lua` and `Digger.static.PALETTE_CLASS = "Tunnelor"`.
    - Verified `body_knight_*` mixes `B==0` and `B!=0` RGB pixels, so `Knight` safely falls back to `pallete = 0` instead of scrambling RGB pixels through a mismatched colortable.
  - Hardened `Object:usePallete(number, classNameOverride)` (`objects/Object.lua`) to never throw `error("pallete number not found")`: resolves `classNameOverride` / `class.PALETTE_CLASS` / `class.name`, safely sets `pallete = 0` and returns `false` when missing, and returns `true` when applied.
  - Extended `objects/Enums/Factions.lua` with `Factions.getColor(faction)` and `Factions.getName(faction)` (Player royal blue, Enemy crimson, Neutral stone/gold).
  - Updated `Soldier:applyFactionPalette(faction)` to respect `class.PALETTE_CLASS` and updated `Lord.lua` with `applyFactionPalette`, `lordProfileId`/`lordPalette` fields, and palette re-application on `load` when `palleteNumber` is absent.
  - Added `objects/Controllers/BannerController.lua` wiring all 5 animated flag quad families (`flag_type_1`, `flag_type_2`, `flag_type_3`, `flag_type_4`, `anim_flag_small`, 32f each) across keeps, barracks, and towers with a GLSL blue-cloth tinting shader (preserving black poles and white trim, falling back to `love.graphics.setColor` if shaders are unavailable).
  - Added `objects/Controllers/AILordProfiles.lua` defining 4 AI Lord profiles (`baron_rickard` / palette 3 crimson wolf, `lady_seraphina` / palette 6 plum viper, `duke_aldric` / palette 5 ochre boar, `lord_malcor` / palette 7 obsidian crow) with wave templates, personalities, and `raid`/`breach`/`taunt`/`victory`/`defeat` dialogue lines, plus 4 generated heraldic crest portraits in `assets/ui/lords/`.
  - Added `objects/Controllers/DiplomacyController.lua` subscribing via `_G.bus` to `Events.OnWaveSpawned`, `Events.OnWallBreached`, `Events.OnMissionCompleted`, `Events.OnMissionFailed`, and `Events.OnLordDied` (new events `OnWallBreached = 29` and `OnDiplomacyMessage = 30` in `objects/Enums/Events.lua`), with throttled breach alerts, auto-fading heraldic toast UI, and safe `serialize`/`deserialize` defaults for legacy saves.
  - Wired `Events.OnWallBreached` emission into `objects/Controllers/DestructionController.lua` (on `noRefund = true` destruction of walls/gates/towers), `wave.lordId` + lord palette tagging into `objects/Controllers/WaveController.lua`, and `BannerController`/`DiplomacyController` lifecycle into `states/game.lua` and `objects/State.lua`.
  - Added `spec/factions_and_diplomacy_spec.lua` (12 tests, registered in `spec/objects_spec.lua`).
  - Key decision: Kept `BannerController` using literal `32` frame counts in `_G.indexQuads(...)` so `audit_assets.py` tracks all 5 flag families as wired; avoided double-loading `colortables/Catapult` by setting `Ballista.static.PALETTE_CLASS = "Catapult"` without adding a duplicate loader branch in `objects/objects.lua`.
- **Completed Phase 6 (`P2` Audio: Audio Wiring & Missing Unit Voice Sets — uncommitted):**
  - Audited `docs/asset_manifest.json` (`audio.fx_entries`: 305/761 wired, 456 unused across UI/Construction/Gates/Ambience/Combat/Economy; `audio.speech_entries`: 34/84 wired, 50 unused across 7 locales; `0` unregistered disk files/clips).
  - Hardened `_G.playSpeech` in `global.lua` to return `false` safely when a speech key is missing instead of crashing.
  - Upgraded `objects/Controllers/ScribeController.lua` (fixed copy-pasted class name `"StockpileController"` -> `"ScribeController"`): added `initialize()`, `clear()`, `subscribe()`/`unsubscribe()`, cooldown-throttled `playAdvisorSpeech`/`playAdvisorSfx`, `onResourceNeeded` (`Resource_Need_{Wood,Stone,Gold,Iron,Pitch}_1..5`), `onFoodLow` (`Food_Warning1..5` + low-food polling in `update`), `onStorageFull` (`granary_full`/`stockpile_full`/`armory_full`), and `_G.bus` subscriptions for `OnPopulationChange` (`Pop_Emigrate`/`Pop_Immigrate`), `OnWaveSpawned` (`drumhorn`), `OnWallBreached`, `OnMissionCompleted` (`cheer2`), `OnMissionFailed`, and `OnStorageUnreachable` (`not_enough_workers`). Cleared cleanly in `objects/State.lua`.
  - Wired UI SFX:
    - `states/ui/ActionBarButton.lua`: added `MenuSlide` (`menusl_1..3`) and `Click` (`clickglove`, `shieldclick`, `button4 22k`) groups, `setHoverSound`/`setClickSound`, safe playback in `press()` and `onMouseEnter()`.
    - `states/ui/market/market_trade.lua`: resolved `-- TODO add sound` on `IncButton`/`DecButton` (`menusl_1`/`menusl_2`), added hover SFX (`shieldrollover`, `menusl_3`), and triggered `ScribeController:onResourceNeeded("gold")` when buying with insufficient gold.
    - `states/ui/guilds/guild_ui.lua`: added `shieldrollover` hover and `clickglove` click SFX on siege build buttons.
  - Wired combat, siege, and destruction SFX:
    - `objects/Controllers/ArrowController.lua`: launch SFX for `arrow` (`bowtwang 22k`, `arrowswish1/2 22k`), `flaming_arrow` (`flamearrow_01..04`), `boulder` (`tr_fire1..3`), `boulder_medium` (`ca_fire1..3`), `boulder_small` (`ma_fire1..3`), `crossbow_bolt` (`cbow_04/05`), and `diseased_cow` landing SFX (`cowhitsdust`, `cowsplat_01`).
    - `objects/Controllers/DestructionController.lua`: tower collapse (`towersmash_01..03`) and wall collapse (`walldrop_01..04`) SFX with `buildingwreck_01` fallback.
    - `objects/Units/Cow.lua`: `cow_slaughter` SFX on `die()`.
    - `objects/Units/{Catapult,Trebuchet,Mangonel,Ballista}.lua` & `SiegeTower.lua`: replaced generic `bighit_*` attack sounds with `ca_fire1..3`/`tr_fire1..3`/`ma_fire1..3`, added `LOAD_SOUNDS` (`ca_load1..3`/`tr_load1..2`/`ma_load1..3`/`baliscrank_01..03`), and added `ladder_04` on `SiegeTower:deployBridge()`.
    - `objects/Controllers/BuildController.lua`: routed `resourceRequestSound` through `ScribeController:onResourceNeeded` for cooldown throttling.
  - Added complete unit voice sets (`SELECTED_SOUNDS`, `MOVE_SOUNDS`, `MOVE_INACCESSIBLE_SOUND`) for all 6 remaining military units: `Knight` (+ `CHARGE_SOUNDS` `armycharge1/2`/`whinny_m_01`/`whinny_s_02`, `MOUNT_MOVE_SFX` `trot_mult_01/02`/`trot_sing_01`, `swclang1..3`/`swhit1/3`), `Engineer`, `Ladderman` (+ `LADDER_SOUNDS` `ladder_01..03`, `ladderbreak_01/02`), `Digger` (+ `TUNNEL_SOUNDS` `tunnel1..4`), `Monk`, and `Lord` (+ `onClick()`, `ATTACK_SOUNDS` `swclang4/5`/`swhit8/9/11/15`, `DEATH_SOUNDS` `lorddie_01`).
  - Updated `scripts/audit_assets.py` to recognize real `playAdvisorSpeech`/`playAdvisorSfx`, `FOOD_WARNINGS`, `RESOURCE_SPEECH_KEYS`, `fullSpeech`, and `onStorageFull` references (mirroring existing `soldierType .. "_Ready"` / `Food_` / `Taxes_Rate` tracking).
  - Added `spec/audio_spec.lua` (13 tests, registered in `spec/objects_spec.lua`) covering all 6 unit voice sets, Knight/siege SFX, `Lord:onClick()`, and `ScribeController` event/cooldown/fallback behavior.
  - Key decision: Kept `objects/buildings.lua` placement rules unchanged (did not invent fake valley-floor/mountain restrictions just to play unused placement speech clips) and routed advisor speech through cooldown-throttled `ScribeController` methods.
- **Completed Phase 7 (`P2` Debt: High-Priority In-Code TODOs & Codebase Debt — uncommitted):**
  - **Map & SaveManager correctness:**
    - `objects/Map.lua`: fixed `getMapHeightInTiles()` to use `_G.chunksHigh * _G.chunkHeight` (with safe fallbacks), added dynamic `resize(widthInTiles, heightInTiles)` reallocating `collisionMap` and `walkingHeightmap` while preserving overlapping tiles, added `getTerrainHeightAt(gx, gy)` and `isCliffAt(gx, gy)` (matching `Terrain:tileShouldBeCliff`'s cutoff of `8`), guarded `setWalkableWater(gx, gy)` to reject non-water tiles (returns `false`), and updated `removeWater(gx, gy)` to clear water flags per tile and keep cliff tiles unwalkable. Cleared stale collision TODO in `objects/State.lua`.
    - `objects/Controllers/SaveManager.lua`: added multi-map tracking (`self.maps`, `getMaps()`, `getMapMetadata(name)`, `registerMapMetadata(metadata)` preferring `"map_Fernhaven"` as `defaultMap`), reset lists on `getSaveFiles()` to prevent duplicates, and added full save-list pagination (`ITEMS_PER_PAGE = 8`, `getSaveEntries()` skipping map entries instead of aborting the loop, `getPageCount()`, `setPage()`, `nextPage()`, `prevPage()`, `registerPaginationControls()`). Wired `<` / page / `>` pagination controls into `states/ui/main_menu/load_game.lua`.
  - **Economy & worker bug/debt TODOs:**
    - `objects/Units/Woodcutter.lua`: replaced hardcoded `2047` bounds in `checkTrees` with dynamic `map:getMapWidthInTiles()` / `map:getMapHeightInTiles()` bounds.
    - `objects/Structures/Quarry.lua`: added `findWalkableExitTile()` and fixed `leave(true)` (sleeping) to move the worker to a walkable exit tile and call `quitJob()` instead of `leaveVillage(true)`, preventing permanent loss of peasants (keeping `leaveVillage(true)` when `sleepInsteadOfLeaving` is false).
    - `objects/Structures/WoodcutterHut.lua`: tightened `isInBounds(gx, gy)` to `< maxW`/`< maxH` using dynamic map dimensions, fixed and re-enabled all 4 diagonal neighbor checks in `findNearestTreesViaFloodfill()` via `NEIGHBOR_OFFSETS`, and replaced the broken shared `libraries.queue` usage (`#stack` was always `0` because `queue` has no `__len`) with a clean local BFS queue.
    - `objects/Structures/Stockpile.lua`: extracted `registerNode()` used by both `initialize()` and `load()` to prevent duplicate `_G.stockpile.nodeList` entries.
    - `objects/Units/Healer.lua`: added `findWalkableTileAround(structure)` checking front tile then full building perimeter before requesting a path, removing unreachable buildings gracefully.
  - **Lord ambient behaviors (`objects/Units/Lord.lua`):**
    - Replaced per-call directional branching with `DIRECTION_SUFFIX` lookup table.
    - Updated `getRandomWaypoint(radius, anchor)` to sample full-radius `[-r, +r]` offsets and validate via `map:isWalkable`.
    - Implemented keep-anchored `Wander`, keep-door `Going to keep` (using `findWalkableTileNear`), `"Find recruit"` (`findUnorderedRecruit()` marking `orderedByLord = true` once per friendly unit), and `"Visit fortification"` (`findRandomFortification()` across towers and gatehouses).
  - **UI polish TODOs:**
    - `states/ui/market/market_trade.lua`: added `applyButtonDownTint`/`resetButtonTint` press/release visual states alongside hover images for `backButton`, `IncButton`, `DecButton`, `marketBuyButton`, and `marketSellButton`.
    - `states/ui/base.lua` & `main.lua`: added `updateDimensions(screenWidth, screenHeight)` and wired it into `love.resize(width, height)`.
    - `states/ui/economic/MissionListButton.lua` & `states/ui/economic/window.lua`: passed mission `map`/`chunksWide`/`chunksHigh` (with `SaveManager:getMapMetadata` fallback) through `buttonStart` so missions can launch on different maps.
    - `states/ui/freebuild/window.lua`: added `buildMapEntry(fallback)` loading title/description/preview/dimensions from `SaveManager:getMapMetadata` when present, falling back to `SID.freebuild.*` and `saves/*_preview.png`.
  - **Verification:**
    - Added `spec/phase7_debt_spec.lua` (13 regression tests, registered in `spec/objects_spec.lua`) covering Map water/cliff/resize, SaveManager multi-map/pagination, Woodcutter dynamic bounds, Quarry sleep vs leave, WoodcutterHut diagonal BFS, Stockpile duplicate suppression, Healer perimeter fallback, Lord recruit/waypoint behaviors, and UI resize.
    - Key bug caught by test: `libraries/queue.lua` lacks `__len` and shares `_queue` on its prototype, so `WoodcutterHut:findNearestTreesViaFloodfill()` had only worked accidentally with `or maxTiles > 0`; replacing it with a local table queue fixed it cleanly.
- **Completed Phase 8 (`P2` Content: Extra Fear/Good Buildings, Wildlife & Immersion — uncommitted):**
  - **Extra Fear & Good buildings (13 new structures):**
    - Fear (negative) buildings under `objects/Structures/`: `Dungeon.lua` (`anim_dungeon`, 13f, 2x2), `Rack.lua` (`anim_rack`, 21f, 2x2), `Stake.lua` (`anim_stake`, 20f, 1x1), `Stocks.lua` (`anim_stocks`, 7f, 1x1), `DuckingStool.lua` (`anim_ducking_stool`, 10f, 2x2), `ChoppingBlock.lua` (`chopping_block_anim`, 21f, 1x1), `StretchingRack.lua` (`stretching_rack`, static 1q, 2x2), `HeadOnStick.lua` (`head_on_stick` 1..7, 1x1), `Graveyard.lua` (`graveyard` 1..7, 2x2).
    - Good (positive) buildings under `objects/Structures/`: `StatueNordic.lua` (`statue_nordic` 1..4, 2x2), `Statue.lua` (`statues` 1..3, 2x2), `Shrine.lua` (`shrines` 1..2, 2x2), `Well.lua` (`well`, static 1q, 2x2).
    - Added all 9 new `*Alias` exclusions (`DuckingStoolAlias`, `DungeonAlias`, `GraveyardAlias`, `RackAlias`, `ShrineAlias`, `StatueAlias`, `StatueNordicAlias`, `StretchingRackAlias`, `WellAlias`) in `objects/Object.lua`.
    - Wired all 9 fear + 4 good classes into `objects/Controllers/BuildingManager.lua` (`getCountOfNegativeBuildings` / `getCountOfPositiveBuildings`), `objects/buildings.lua`, and `locale/source/strings.yaml`.
    - Extracted 15 UI icons directly from `assets/tiles/stronghold_assets_packed_v12-hd.png` into `assets/ui/decor/*_ab.png`, and added two new construction submenus (`states/ui/construction/level_3_fear_buildings.lua` and `states/ui/construction/level_3_good_buildings.lua`) linked from slots 7 and 8 of `states/ui/construction/level_2_house.lua`.
  - **Wildlife & ambient townsfolk (11 new unit modules):**
    - Added `objects/Units/Wolf.lua` (9 families incl. `body_wolf_attack` 28f), `objects/Units/Dog.lua` (8 families), `objects/Units/Seagull.lua` (`body_seagull_1..16` 8f + `body_seagull_shadow_1..16`), and `objects/Units/Crow.lua` (`crow_fly_1..16` 12f + `crow_fly_idle` 16f, saving/restoring `perchTimer` across serialization).
    - Added shared `objects/Units/AmbientCivilian.lua` base + 6 thin subclasses: `TownBoy`, `TownGirl`, `TownLady`, `TownMother`, `TownTrader`, and `TownMan` (with `body_man_burning_run` / `body_man_burning_dying` fire state + `body_peasant_*` calm idle/walk), mapped to existing `colortables/{Boy,Girl,Lady,Mother,Trader,Peasant}` in `objects/objects.lua`. None decrement `_G.state.population` on death.
  - **Victory/defeat banners, campaign map art & weather/biome ambience:**
    - Generated heraldic banners `assets/ui/banners/victory_banner.png` and `assets/ui/banners/defeat_banner.png` and parchment campaign map `assets/ui/campaign_map.png`.
    - Added `objects/Controllers/AmbienceController.lua` managing bounded ambient bird flocks (`Seagull`/`Crow`), toggleable weather modes (`clear`, `rain`, `snow`, `fog`, `autumn`) and biome presets (`temperate`, `coastal`, `highland`, `winter`, `autumn`) with bounded particle pools, and Victory/Defeat heraldic banners subscribed to `Events.OnMissionCompleted` / `Events.OnMissionFailed` with safe `serialize`/`deserialize` defaults.
    - Wired `AmbienceController` into `states/game.lua` (plus `setWeather` / `toggleWeather` console commands) and `objects/State.lua`, and placed `assets/ui/campaign_map.png` below the mission description in `states/ui/economic/window.lua` (avoiding overlap with `frDescription` and `frStart`).
  - **Verification:**
    - Added `spec/phase8_content_spec.lua` (registered in `spec/objects_spec.lua`) and extended `spec/animation_integrity_spec.lua` for all 10 new wildlife/civilian classes; `spec/buildings_serialization_spec.lua` automatically verified placement, destruction, and `bitser` round-trip for all 13 new structures.
    - Key bug caught by test: `Crow:deserialize` called `setPerched(true)` with `perchTimer = 0`, causing immediate unperching during `update(0)`; fixed by defaulting `perchTimer = 3.0` and persisting it in `serialize`/`deserialize`.
- **Verified metrics (post-Phase 8 — all phases complete):**
  - **Headless Busted suite:** `593 successes, 0 failures, 0 errors, 0 pending` (`10.25s`, `+58` new tests).
  - **Luacheck:** `0` errors / `0` new warnings across all 32 Phase 8 Lua files.
  - **Asset audit:**
    - Atlas quads: `38,181` unique (`1,036` families: **`651` wired (+25)**, `5` partial, `380` unused; note `audit_assets.py` does not expand dynamic `"_" .. i` loops for `body_seagull_*`/`crow_fly_*`).
    - Unit animation tables: `20/20` valid, `0` broken quad refs.
    - Standalone images: `652` total (**`627` wired (+18)**, `25` unused) | UI: `481` (**`462` wired (+18)**, `19` unused).
    - Audio: FX **`375/761` wired** (`0` unreg disk) | Speech **`71/84` wired** (`0` unreg clips) | Music `31` tracks.
    - Issues: `0` broken anim tables, `0` broken quad refs, `0` broken image refs, `0` broken audio refs, `0` placeholder fallbacks.
- **Next action:** All phases (P0 + Phases 1–8) are complete in the working tree! Ready to review and commit the completed roadmap baseline (or start a fresh follow-up task).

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

- [x] **Inspect Dairy/Armoury/Workshop conventions**
  - Read `objects/Structures/DairyFarm.lua`, `objects/Units/Cow.lua`, `objects/Structures/Fletcher.lua`, and `objects/Units/Fletcher.lua` (or `Armourer.lua`) to mirror exact worker/delivery/armoury-deposit patterns.
- [x] **Add Tanner animation/unit & workshop structure**
  - Validate exact quad names and frame counts for `body_tanner_*` (8 families), `tanner_workshop` (1 family), and `anim_tanner_1/2/3` (3 families) against `docs/asset_manifest.json` / `objects/object_quads.lua`.
  - Add `objects/Units/Tanner.lua` (and `objects/Animations/Tanner.lua` if following animation-table convention).
  - Add `objects/Structures/TannerWorkshop.lua` producing `WEAPON.leatherArmor` and depositing into `Armoury`, using `colortables/Tanner` where appropriate.
  - Exclude `TannerWorkshopAlias` (or matching alias name) in `objects/Object.lua`.
- [x] **Wire construction menu, metadata, and localization**
  - Register `TannerWorkshop` in `objects/buildings.lua` and locale strings (check `SID.buildings.*`).
  - Add/generate `assets/ui/tanner_ab.png` (or check if an existing UI asset is intended) and wire the build button in `states/ui/construction/level_2_shield.lua` (slot 6, alongside Armoury/Fletcher/Poleturner/Blacksmith/Armorer).
- [x] **Tests & verification**
  - Add unit + serialization + leather-armor delivery tests (in `spec/economy_and_popularity_spec.lua` and/or `spec/buildings_serialization_spec.lua`).
  - Run `luacheck`, full headless Busted suite, and `python3 scripts/audit_assets.py`.

---

## Phase 2: Generalized Projectile System (`P1-2`)

**Goal:** Generalize `objects/Controllers/ArrowController.lua` into a multi-projectile system ready for Siege Equipment (Phase 3) and Flaming Arrows / Pitch Defense (Phase 4), without breaking existing arrow callers.

### Tasks

- [x] **Audit `body_missile_*` atlas families & arrow callers**
  - Inspect exact quad names/frame counts across the 55 `body_missile_*` families in `docs/asset_manifest.json`.
  - Grep all callers of `ArrowController` / `shootArrow` to preserve full backward compatibility.
- [x] **Generalize `objects/Controllers/ArrowController.lua`**
  - Introduce projectile types (e.g., `arrow`, `crossbow_bolt`, `flaming_arrow`, `boulder`, `ballista_bolt`, `diseased_cow`) with configurable speed, gravity/arc, sprite renderer (`assets/projectiles/arrows/` or `body_missile_*` quads), shadow, damage, and splash radius.
  - Implement AoE impact damage and fire/poison/knockback hooks (passing `noRefund = true` when damaging structures via `DestructionController`).
  - Fix `ArrowController.lua:144` (`print("not in range") -- TODO: handle this better`) by returning `nil, "out_of_range"` cleanly.
  - Keep `shootArrow`, `getRangedDamageMultiplier`, and `modifyDamageForTile` backward-compatible.
- [x] **Wire Crossbowman bolt visuals**
  - Switch `Crossbowman` to launch `crossbow_bolt` projectiles while preserving range/cooldown/crenellation behavior.
- [x] **Tests & verification**
  - Extend `spec/combat_spec.lua` with tests for projectile types, AoE splash radius, out-of-range return handling, flaming arrow hook, and backward-compatible `shootArrow` calls.
  - Run `luacheck`, full headless Busted suite, and `python3 scripts/audit_assets.py`.

---

## Phase 3: Siege Equipment & Siege-Breach AI (`P1-1`)

**Goal:** Wire operable siege engines (Catapult, Trebuchet, Ballista, Mangonel, Battering Ram, Siege Tower, Portable Shield) manned by `Engineer`s, plus `WaveController` siege-breach AI.

### Tasks

- [x] **Audit siege atlas families & guild wiring**
  - Verify exact quad names/frame counts for `body_catapult_*` (5 families), `body_trebuchet_*` (4), `body_ballista_*` (5), `body_mangonel_*` (4), `body_ram_*` (5), `body_tower_*` (6), `body_shield_*` (3), `body_brazier`, and `body_tent`.
  - Read the rest of `objects/Structures/EngineersGuild.lua` and `objects/Units/Engineer.lua` to see how engineers spawn and wait.
- [x] **Add siege engine classes, animations, and stats**
  - Create siege unit/engine Lua classes (subclassing `Soldier` or a shared `SiegeEngine` base) for `Catapult`, `Trebuchet`, `Ballista`, `Mangonel`, `BatteringRam`, `SiegeTower`, and `PortableShield`.
  - Register stats in `objects/Combat/UnitStats.lua` (health, armor, structure damage multiplier, range, crew requirement, projectile type from Phase 2).
  - Support crew assignment by `Engineer`s (atomic resource + engineer checks), `serialize`/`load` with safe defaults, and `colortables/{Catapult,Trebuchet,Mangonel,BatteringRam,SiegeTower,Shield}`.
- [x] **Wire Siege Camp construction & UI**
  - Reuse existing `assets/ui/siege/siege_{catapult,ram,tower,trebuchet}_ab.png`; generate/add icons for Ballista, Mangonel, Portable Shield (and Siege Camp if separate from `EngineersGuild`).
  - Wire build/recruit buttons from `EngineersGuild` (or a new siege UI panel) with atomic gold/wood/engineer checks.
- [x] **Extend `objects/Controllers/WaveController.lua` for siege-breach AI**
  - Allow enemy waves to spawn siege engines alongside infantry.
  - Direct siege engines to attack walls/gates/towers (prioritizing `BLOCKING_STRUCTURE_NAMES` when no breach exists), always invoking destruction with `noRefund = true`.
- [x] **Tests & verification**
  - Add specs covering siege engine instantiation, engineer crewing, projectile firing, wall/gate breach damage with `noRefund = true`, serialization, and `WaveController` siege wave spawning.
  - Run `luacheck`, full headless Busted suite, and `python3 scripts/audit_assets.py`.

---

## Phase 4: Castle Defenses — Boiling Oil, Moat & Pitch Ditch (`P1-3`)

**Goal:** Add water/fire/trap barriers around castles using ready-made atlas and generated tile assets.

### Tasks

- [x] **Audit defense assets & existing pitch/digger code**
  - Verify `anim_boiled_oil_*` (4 families), `oil_drop_type_1/2` (2), `pitch_tank` (1), `anim_killing_pits` (1), `drawbridge*` (3), `assets/tiles/generated/moat_trench_tile.png`, and `assets/tiles/generated/pitch_ditch_tile.png`.
  - Check `objects/Structures/PitchRig.lua`, `objects/Units/Pitcher.lua`, and `objects/Units/Digger.lua`.
- [x] **Implement Moat & Drawbridge**
  - Add moat trench terrain/tile state (walkability blocking + `moat_trench_tile.png` rendering) and `Digger` digging/filling action.
  - Add `Drawbridge` structure (using `drawbridge*` quads, open/closed toggle updating pathfinding walkability, alias excluded in `objects/Object.lua`, backward-compatible `serialize`/`load`).
- [x] **Implement Pitch Ditch & Ignition**
  - Add pitch ditch placement/tile state (`pitch_ditch_tile.png`, consuming pitch resource atomically).
  - Add ignition flame loop (reusing `building_fire_loop_1.png` / `building_fire_loop_2.png` and flaming arrow trigger from Phase 2) dealing fire damage over time to units standing on ignited tiles.
- [x] **Implement Boiling Oil & Killing Pits**
  - Add boiling oil pot/cauldron (`pitch_tank`, `anim_boiled_oil_*`, `oil_drop_type_1/2`) manned by `Engineer` on towers/gatehouses, pouring AoE damage below gates/walls.
  - Add `KillingPits` trap (`anim_killing_pits`) damaging hostile units crossing the tile.
  - Add construction UI buttons/icons (generating missing icons as needed) and register in `objects/buildings.lua`.
- [x] **Tests & verification**
  - Extend `spec/fortifications_spec.lua` (and/or add a dedicated defense spec) covering moat pathfinding blocking, drawbridge toggle, pitch ditch ignition + DoT, boiling oil cooldown/AoE, killing pits, and save/load defaults.
  - Run `luacheck`, full headless Busted suite, and `python3 scripts/audit_assets.py`.

---

## Phase 5: AI Lords, Faction Palettes & Banner Tinting (`P1-5`)

**Goal:** Expand the existing `colortables/` shader pipeline to cover all troops/banners/keeps/siege engines and add AI Lord identity/diplomacy UI hooks.

### Tasks

- [x] **Audit existing palette pipeline & missing color tables**
  - Review `shaders/main.glsl`, `objects/objects.lua:40-54,553`, `objects/Object.lua:140-145`, `objects/Enums/Factions.lua`, and `objects/Units/Soldier.lua:103-106`.
  - Identify units/structures missing `colortables/` entries (e.g., `Knight`, banners `flag_type_1..4`, keeps) and add safe fallback handling so missing palette keys never crash `usePallete`.
- [x] **Wire faction banners & keep/troop tinting**
  - Render animated `flag_type_1..4` banners tinted by faction palette on keeps, barracks, and towers.
  - Ensure all military units (including `Knight` and Phase 3 siege engines) and enemy structures preserve `palleteNumber`/`faction` across `serialize`/`load`.
- [x] **Add AI Lord identity & diplomacy hooks**
  - Define AI Lord profiles (name, faction color/palette, crest, personality/wave template, taunt/diplomacy lines) in a clean config/module.
  - Wire minimal diplomacy/taunt notification UI (frame/portrait placeholder or generated portraits) triggered on raid waves, breaches, and victory/defeat events via `_G.bus`.
- [x] **Tests & verification**
  - Add specs covering safe palette fallback, faction tint persistence across save/load, banner rendering state, and AI Lord profile event hooks.
  - Run `luacheck`, full headless Busted suite, and `python3 scripts/audit_assets.py`.

---

## Phase 6: Audio Wiring & Missing Unit Voice Sets (`P2` Audio)

**Goal:** Unlock unused SFX and localized speech already in the repo (`495` unused FX keys, `50` unused speech keys across 7 locales) and fill missing unit voice sets.

### Tasks

- [x] **Audit unwired FX & speech keys**
  - Query `docs/asset_manifest.json` (`audio.fx_entries`, `audio.speech_entries`) to group high-value unused SFX (UI clicks, construction, combat hits, horse/siege, ambience) and advisor/scribe speech triggers (low food/popularity/gold, raid warnings, victory/defeat, building placement).
- [x] **Wire UI, economy, and combat SFX + speech**
  - Wire market/action-bar button click & hover SFX (resolving `states/ui/market/market_trade.lua:734,766` and `states/ui/ActionBarButton.lua:23,302`).
  - Wire advisor/scribe speech via `objects/Controllers/ScribeController.lua` and `sounds/speech.lua` on key `_G.bus` events.
- [x] **Add unit voice sets for remaining military units**
  - Configure Move/Selected/Inaccessible voice sets (matching existing 6 military units, using real keys from `sounds/speech.lua` / `sounds/fx.lua` with clean fallbacks) for `Knight`, `Engineer`, `Ladderman`, `Digger`, `Monk`, and `Lord`.
- [x] **Tests & verification**
  - Verify `python3 scripts/audit_assets.py` reports **0** broken audio refs and higher wired counts for both FX and Speech.
  - Run `luacheck` and full headless Busted suite.

---

## Phase 7: High-Priority In-Code TODOs & Codebase Debt (`P2` Debt)

**Goal:** Clear the verified high-impact in-code TODOs from `stone_kingdoms_review_and_roadmap.md` without risking regressions.

### Tasks

- [x] **Map & SaveManager correctness**
  - `objects/Map.lua:15,105,116` & `objects/State.lua:55`: guard water (`line 105`) and cliffs (`line 116`) before marking tiles walkable; audit dynamic map/collision sizing feasibility.
  - `objects/Controllers/SaveManager.lua:44,206`: fix multi-map save compatibility and add save-list pagination.
- [x] **Economy & worker bug/debt TODOs**
  - `objects/Units/Woodcutter.lua:310`: replace `-- TODO: Fix magic numbers CRITICAL` with named constants/computed bounds.
  - `objects/Structures/Quarry.lua:752`: fix sleeping dropping three peasants.
  - `objects/Structures/WoodcutterHut.lua:508,549`: fix diagonal checks.
  - `objects/Structures/Stockpile.lua:383`: check if node list is free before assigning.
  - `objects/Units/Healer.lua:216`: add walkability check when choosing wander target.
- [x] **Lord ambient behaviors**
  - `objects/Units/Lord.lua:260,278,297,303,307`: keep-radius wandering, keep-door idle, "Giving orders" to newly recruited soldiers, and "Visit fortification" on towers/gatehouses.
- [x] **UI polish TODOs**
  - `states/ui/market/market_trade.lua:337,340,731,763,809,858`: hover/down button states.
  - `states/ui/base.lua:8`: update layout on window resize.
  - `states/ui/economic/window.lua:47,86` & `states/ui/freebuild/window.lua:76`: run missions on different maps and load map descriptions/images from metadata.
- [x] **Tests & verification**
  - Add targeted regression assertions for every behavior changed (especially `Quarry` sleep, `Map` walkability, `SaveManager` multi-map/pagination, `Woodcutter` bounds).
  - Run `luacheck` and full headless Busted suite.

---

## Phase 8 (Optional): Extra Fear/Good Buildings, Wildlife & Immersion (`P2` Content)

**Goal:** Optional polish pass adding extra atmospheric buildings, wildlife, civilians, and screen/weather overlays using already-packed atlas families.

### Tasks

- [x] **Extra Fear / Good buildings**
  - Wire atlas families (`anim_dungeon`, `anim_rack`, `anim_stake`, `anim_stocks`, `anim_ducking_stool`, `chopping_block_anim`, `graveyard`, `head_on_stick`, `stretching_rack`, `statue_nordic`, `statues`, `shrines`, `well`) with new Lua structure classes, alias exclusions in `objects/Object.lua`, dedicated `assets/ui/*_ab.png` icons, and popularity/fear modifier hooks.
- [x] **Wildlife & ambient townsfolk**
  - Wire unused `body_wolf_*` (9 families), `body_dog_*` (8), `body_seagull_*` (32), `crow_fly_*` (17), and ambient civilians (`body_boy`, `body_girl`, `body_lady`, `body_man`, `body_mother`, `body_trader`) with lightweight wander behaviors.
- [x] **Victory/defeat banners & weather/biome ambience**
  - Add victory/defeat heraldic banners, campaign map art, and optional weather/biome ambience overlays (toggleable/performance-safe).
- [x] **Tests & verification**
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
  - `objects/Units/Tanner.lua`, `objects/Structures/TannerWorkshop.lua`, `objects/Units/Cow.lua`, `assets/ui/tanner_ab.png`, `locale/source/strings.yaml`, `objects/Controllers/JobController.lua` (Phase 1)
  - `objects/Controllers/ArrowController.lua`, `objects/Units/Crossbowman.lua`, `objects/Units/Soldier.lua`, `spec/combat_spec.lua` (Phase 2)
  - `objects/Units/SiegeEngine.lua`, `objects/Units/{Catapult,Trebuchet,Ballista,Mangonel,BatteringRam,SiegeTower,PortableShield}.lua`, `objects/Animations/{Catapult,Trebuchet,Ballista,Mangonel,BatteringRam,SiegeTower,PortableShield}.lua`, `states/ui/guilds/guild_ui.lua`, `assets/ui/siege/siege_{ballista,mangonel,shield}_ab.png`, `spec/siege_spec.lua` (Phase 3)
  - `objects/Controllers/DefenseController.lua`, `objects/Structures/{Moat,Drawbridge,DrawbridgeEast,DrawbridgeSouth,PitchDitch,BoilingOilPot,KillingPits}.lua`, `states/ui/construction/level_3_defenses.lua`, `assets/ui/defenses/{moat,drawbridge_east,drawbridge_south,pitch_ditch,boiling_oil,killing_pits}_ab.png`, `spec/defenses_spec.lua` (Phase 4)
  - `objects/Controllers/{AILordProfiles,BannerController,DiplomacyController}.lua`, `objects/Enums/{Events,Factions}.lua`, `objects/Units/{Ballista,Digger,Lord,Soldier}.lua`, `assets/ui/lords/lord_{baron_rickard,lady_seraphina,duke_aldric,lord_malcor}.png`, `spec/factions_and_diplomacy_spec.lua` (Phase 5)
  - `global.lua`, `objects/Controllers/{ScribeController,ArrowController,DestructionController,BuildController}.lua`, `objects/Units/{Cow,Catapult,Trebuchet,Mangonel,Ballista,SiegeTower,Knight,Engineer,Ladderman,Digger,Monk,Lord}.lua`, `states/ui/{ActionBarButton.lua,market/market_trade.lua,guilds/guild_ui.lua}`, `scripts/audit_assets.py`, `spec/audio_spec.lua` (Phase 6)
  - `main.lua`, `objects/{Map.lua,State.lua}`, `objects/Controllers/SaveManager.lua`, `objects/Structures/{Quarry,WoodcutterHut,Stockpile}.lua`, `objects/Units/{Woodcutter,Healer,Lord}.lua`, `states/ui/{base.lua,main_menu/load_game.lua,market/market_trade.lua,economic/MissionListButton.lua,economic/window.lua,freebuild/window.lua}`, `spec/{phase7_debt_spec.lua,objects_spec.lua}` (Phase 7)
  - `objects/Structures/{Dungeon,Rack,Stake,Stocks,DuckingStool,ChoppingBlock,StretchingRack,HeadOnStick,Graveyard,StatueNordic,Statue,Shrine,Well}.lua`, `objects/Units/{Wolf,Dog,Seagull,Crow,AmbientCivilian,TownBoy,TownGirl,TownLady,TownMother,TownTrader,TownMan}.lua`, `objects/Controllers/{AmbienceController,BuildingManager}.lua`, `states/ui/construction/{level_2_house,level_3_fear_buildings,level_3_good_buildings}.lua`, `assets/ui/decor/*_ab.png`, `assets/ui/banners/{victory_banner,defeat_banner}.png`, `assets/ui/campaign_map.png`, `spec/{phase8_content_spec.lua,animation_integrity_spec.lua,objects_spec.lua}` (Phase 8)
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
