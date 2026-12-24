# Stone Kingdoms — Asset Library & Art Gap Audit

> Generated deterministically by `python3 scripts/audit_assets.py`. Exhaustive machine-readable inventory with per-file `used_in` references lives in `docs/asset_manifest.json`.

## 1. Executive Summary

| Asset Domain | Total | Wired / Active | Partial | Unused / Unwired | Notes |
|---|---:|---:|---:|---:|---|
| **Atlas Quads (Unique)** | 38,181 | 25,977 | — | 12,204 | 38,466 assignments in `objects/object_quads.lua` (285 duplicate keys); 68.0% wired |
| **Sprite Families (Grouped)** | 1,036 | 646 | 3 | 387 | 62.6% wired/partial, 37.4% unused |
| **Unit Animation Tables** | 20 | 20 valid | 0 w/ broken refs | 0 | `objects/Animations/*.lua` |
| **UI Images (`assets/ui/`)** | 481 | 463 | — | 18 | 96.3% wired |
| **All Standalone Images** | 1179 | 646 | — | 533 | UI (481) + arrows (144) + tiles (3) + other (8) + bitmap fonts (8) |
| **Fonts (`assets/fonts/*.ttf`)** | 25 | 5 | — | 20 | TrueType fonts |
| **SFX (`sounds/fx.lua`)** | 0 keys (701 disk) | 0 | — | 0 reg + 701 disk | 0.0% wired in gameplay (`fx_volume.lua` excluded); includes 60 unit voice keys |
| **Speech (`sounds/speech.lua`)** | 0 keys (137 clips × 7 langs) | 0 | — | 0 reg + 137 disk | 959 total `.ogg` files across `deu, eng, fra, ita, pol, por, rus` |
| **Music (`sounds/music.lua`)** | 0 tracks (35 disk) | 0 | — | 35 disk | Played via `sounds/music_playlist.lua` |

### Atlas Sprite Families by Category

| Category | Families | Total Quads | Wired | Partial | Unused |
|---|---:|---:|---:|---:|---:|
| **Units & Characters** | 284 | 22,507 | 158 | 3 | 123 |
| **Buildings & Economy** | 173 | 2,772 | 129 | 0 | 44 |
| **Fortifications** | 98 | 682 | 37 | 0 | 61 |
| **Siege & Military Props** | 50 | 2,800 | 42 | 0 | 8 |
| **Environment & Terrain** | 329 | 8,362 | 209 | 0 | 120 |
| **VFX & Projectiles** | 82 | 1,031 | 70 | 0 | 12 |
| **Misc / Uncategorized** | 20 | 27 | 1 | 0 | 19 |

## 2. Unit Animation Definitions (`objects/Animations/*.lua`)

| Unit Table | States | 8-Dir Coverage | Atlas Validation | Notes / Broken Quad Refs |
|---|---:|---|---|---|
| `Archer` | 6 | 5/5 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Ballista` | 5 | 5/5 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `BatteringRam` | 4 | 4/4 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Catapult` | 5 | 5/5 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Crossbowman` | 6 | 5/5 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Digger` | 6 | 5/5 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Engineer` | 8 | 7/7 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Knight` | 14 | 10/10 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Ladderman` | 4 | 3/3 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Lord` | 7 | 6/6 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Maceman` | 9 | 8/8 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Mangonel` | 4 | 4/4 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Monk` | 5 | 4/4 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Peasant` | 6 | 0/6 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Pikeman` | 6 | 5/5 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `PortableShield` | 2 | 2/2 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `SiegeTower` | 4 | 3/3 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Spearman` | 6 | 5/5 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Swordsman` | 7 | 6/6 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Trebuchet` | 4 | 4/4 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |

## 3. Atlas Sprite Inventory by Category

### 3.1 Units & Characters

| Unit / Character Group | Families | Quads | Status | Wired Families | Sample Unused Families |
|---|---:|---:|---|---|---|
| `body_archer` | 15 | 1,176 | Partial | 6/15 | `body_archer_climb`, `body_archer_die_spear`, `body_archer_die_sword` (+6) |
| `body_armourer` | 6 | 448 | Partial | 4/6 | `body_armourer_die_arrow`, `body_armourer_die_sword` |
| `body_baker` | 6 | 453 | Partial | 4/6 | `body_baker_die_arrow`, `body_baker_die_sword` |
| `body_blacksmith` | 10 | 712 | Partial | 5/10 | `body_blacksmith_attack`, `body_blacksmith_die_arrow`, `body_blacksmith_die_spear` (+2) |
| `body_boy` | 4 | 656 | Partial | 1/4 | `body_boy_run`, `body_boy_throw_rocks`, `body_boy_walk` |
| `body_brewer` | 6 | 448 | Partial | 4/6 | `body_brewer_die_arrow`, `body_brewer_die_sword` |
| `body_crossbowman` | 10 | 680 | Partial | 5/10 | `body_crossbowman_die_spear`, `body_crossbowman_die_sword`, `body_crossbowman_idle_2` (+2) |
| `body_drunkard` | 3 | 272 | Wired | 3/3 | — |
| `body_farmer` | 15 | 1,440 | Partial | 5/15 | `body_farmer_die_arrow`, `body_farmer_die_sword`, `body_farmer_earth` (+7) |
| `body_fighting_monk` | 8 | 488 | Partial | 6/8 | `body_fighting_monk_die_arrow`, `body_fighting_monk_die_spear` |
| `body_fletcher` | 7 | 576 | Partial | 5/7 | `body_fletcher_die_arrow`, `body_fletcher_die_sword` |
| `body_girl` | 4 | 656 | Partial | 1/4 | `body_girl_run`, `body_girl_throw_rocks`, `body_girl_walk` |
| `body_healer` | 4 | 304 | Partial | 2/4 | `body_healer_die_arrow`, `body_healer_die_sword` |
| `body_hunter` | 12 | 1,144 | Partial | 7/12 | `body_hunter_die_arrow`, `body_hunter_die_spear`, `body_hunter_die_sword` (+2) |
| `body_innkeeper` | 7 | 376 | Partial | 4/7 | `body_innkeeper_die_arrow`, `body_innkeeper_die_spear`, `body_innkeeper_die_sword` |
| `body_iron_miner` | 4 | 304 | Partial | 2/4 | `body_iron_miner_die_arrow`, `body_iron_miner_die_spear` |
| `body_knight` | 13 | 1,072 | Wired | 13/13 | — |
| `body_ladder_bearer` | 8 | 320 | Partial | 5/8 | `body_ladder_bearer_die_arrow`, `body_ladder_bearer_die_spear`, `body_ladder_bearer_die_sword` |
| `body_lady` | 4 | 472 | Partial | 1/4 | `body_lady_idle`, `body_lady_run`, `body_lady_walk` |
| `body_lord` | 6 | 764 | Wired | 6/6 | — |
| `body_maceman` | 13 | 952 | Partial | 10/13 | `body_maceman_die_arrow`, `body_maceman_die_arrow_spear`, `body_maceman_misc` |
| `body_man` | 2 | 312 | Unused | 0/2 | `body_man_burning_dying`, `body_man_burning_run` |
| `body_miller` | 6 | 444 | Partial | 3/6 | `body_miller_die_arrow`, `body_miller_idle`, `body_miller_sword` |
| `body_mother` | 4 | 288 | Partial | 2/4 | `body_mother_run`, `body_mother_walk` |
| `body_peasant` | 8 | 464 | Partial | 5/8 | `body_peasant_die_arrow`, `body_peasant_die_spear`, `body_peasant_die_sword` |
| `body_pitch_worker` | 5 | 296 | Partial | 3/5 | `body_pitch_worker_die_arrow`, `body_pitch_worker_die_sword` |
| `body_poleturner` | 9 | 728 | Partial | 5/9 | `body_poleturner_die_arrow`, `body_poleturner_die_spear`, `body_poleturner_die_sword` (+1) |
| `body_priest` | 5 | 320 | Partial | 3/5 | `body_priest_die_spear`, `body_priest_die_sword` |
| `body_siege_engineer` | 10 | 700 | Partial | 8/10 | `body_siege_engineer_die_arrow`, `body_siege_engineer_die_spear` |
| `body_spearman` | 1 | 64 | Unused | 0/1 | `body_spearman_attack_ladder` |
| `body_stonemason` | 5 | 440 | Partial | 2/5 | `body_stonemason_attack`, `body_stonemason_die_arrow`, `body_stonemason_die_sword` |
| `body_swordsman` | 9 | 680 | Partial | 5/9 | `body_swordsman_die_arrow`, `body_swordsman_die_spear`, `body_swordsman_sheathe` (+1) |
| `body_tanner` | 8 | 536 | Partial | 3/8 | `body_tanner_attack`, `body_tanner_die_arrow`, `body_tanner_die_spear` (+2) |
| `body_trader` | 2 | 256 | Unused | 0/2 | `body_trader_run`, `body_trader_walk` |
| `body_tunnelor` | 9 | 584 | Partial | 7/9 | `body_tunnelor_die_arrow`, `body_tunnelor_die_spear` |
| `body_woodcutter` | 11 | 1,032 | Partial | 5/11 | `body_woodcutter_chop`, `body_woodcutter_die_arrow`, `body_woodcutter_die_sword` (+3) |
| `pikemen` | 10 | 602 | Partial | 5/10 | `pikemen_attack_low`, `pikemen_die_arrow`, `pikemen_die_spear` (+2) |
| `spearman` | 15 | 1,048 | Partial | 6/15 | `spearman_attack_6framer`, `spearman_attack_low`, `spearman_climbing` (+6) |

### 3.2 Fortifications (Walls, Gates, Towers, Stairs, Battlements, Castles)

| Sprite Family | Frames / Dirs | Dimensions (px) | Offsets | Status |
|---|---|---|---|---|
| `body_gate` | 6/dir × 2d (12) | 23×23–71 | Yes | Wired |
| `diagonal_walls_damaged` | 28 | 32×50–130 | No | Wired |
| `doors_bits` | 16 | 30×66–110 | No | Wired |
| `drawbridge` | 4–8/dir × 4d (32) | 26–158×70–173 | Yes | Wired |
| `drawbridge_chain` | 4 | 75–76×54–125 | No | Wired |
| `drawbridge_moats` | 4 | 158×88–89 | No | Wired |
| `large_stone_castle` | 2 | 350×201–459 | No | Wired |
| `large_stone_gate` | 2 | 222×274 | No | Wired |
| `large_tower` | 2 | 190×218–309 | No | Wired |
| `large_wooden_gate` | 1/dir × 2d (2) | 158×229–231 | No | Wired |
| `large_wooden_tower` | 1 | 158×273 | No | Wired |
| `medium_stone_castle` | 2 | 286×171–343 | No | Wired |
| `medium_tower` | 2 | 158×172–273 | No | Wired |
| `medium_wooden_castle` | 2 | 222×139–263 | No | Wired |
| `medium_wooden_tower` | 1 | 126×238 | No | Wired |
| `round_tower` | 2 | 190×305 | No | Wired |
| `ruins_1x1` | 28 | 30×16–47 | No | Wired |
| `ruins_2x2` | 6 | 62×40–66 | No | Wired |
| `ruins_3x3` | 3 | 126×100–109 | No | Wired |
| `small_stone_castle` | 2 | 222×137–234 | No | Wired |
| `small_stone_gate` | 2 | 158×234 | No | Wired |
| `small_tower` | 2 | 126×216–238 | No | Wired |
| `small_wooden_castle` | 4 | 222×127–205 | No | Wired |
| `stone_rubble_` | 9 | 30×28–38 | No | Wired |
| `stone_rubble_1` | 16 | 30×25–38 | No | Wired |
| `stone_rubble_3` | 16 | 30×25–38 | No | Wired |
| `tile_buildings_stone_wall_crenelated_empty` | 4 | 30×117 | No | Wired |
| `tile_buildings_stone_wall_full` | 3 | 30×97 | No | Wired |
| `tile_buildings_wood_wall` | 4 | 30×112–128 | No | Wired |
| `tile_destroyed_stone` | 32 | 30×25–38 | No | Wired |
| `tile_land3_destroyed_wall` | 9 | 30×28–38 | No | Wired |
| `tile_land3_stair_stone` | 5 | 30×19–28 | No | Wired |
| `tile_land3_wood_stairs` | 5 | 30×21–32 | No | Wired |
| `wood_door` | 1/dir × 2d (2) | 30–33×59–61 | No | Wired |
| `wood_tower` | 1 | 62×99 | No | Wired |
| `wood_wall_walkable` | 1 | 30×84 | No | Wired |
| `wooden_gate` | 2 | 94×140–147 | No | Wired |
| `Halftower1-1` | 1 | 158×257 | No | Unused |
| `Halftower1-2` | 1 | 135×256 | No | Unused |
| `Halftower1-3` | 1 | 158×258 | No | Unused |
| `Halftower1-4` | 1 | 156×258 | No | Unused |
| `arc` | 1/dir × 2d (2) | 126×131–138 | No | Unused |
| `big_arc` | 1/dir × 2d (2) | 125–126×193–197 | No | Unused |
| `castle_anim_bits` | 17 | 15–58×10–60 | No | Unused |
| `castle_crowns` | 4 | 190–332×85–128 | No | Unused |
| `castle_flatties` | 6 | 30×16 | No | Unused |
| `crenulated_wall_pieces` | 27 | 30×19–46 | No | Unused |
| `diagonal_crenulated_wall_pieces` | 12 | 30×34–52 | No | Unused |
| `diagonal_walls` | 28 | 32×99–130 | No | Unused |
| `flatties_stone_shaded` | 16 | 30×17 | No | Unused |
| `gate tiny1xcf` | 1 | 94×152 | No | Unused |
| `gate tiny2xcf` | 1 | 93×152 | No | Unused |
| `gate tiny3xcf` | 1 | 80×162 | No | Unused |
| `gate tiny4xcf` | 1 | 93×160 | No | Unused |
| `gate1xcf` | 1 | 157×287 | No | Unused |
| `gate2xcf` | 1 | 156×287 | No | Unused |
| `gate3xcf` | 1 | 137×298 | No | Unused |
| `gate4xcf` | 1 | 139×297 | No | Unused |
| `gate_crowns` | 6 | 60–133×70–112 | No | Unused |
| `large_gate` | 2 | 78×107 | No | Unused |
| `large_stone_gate_fancy` | 2 | 222×274 | No | Unused |
| `large_tower_flattie` | 1 | 190×120 | No | Unused |
| `large_wooden_tower_destroyed` | 1 | 158×192 | No | Unused |
| `medium_tower_flattie` | 1 | 158×102 | No | Unused |
| `medium_wooden_tower_destroyed` | 1 | 126×182 | No | Unused |
| `round_tower_flattie` | 1 | 190×120 | No | Unused |
| `small_gate` | 2 | 78×99 | No | Unused |
| `small_stone_gate_fancy` | 2 | 158×234 | No | Unused |
| `small_tower_flattie` | 1 | 126×89 | No | Unused |
| `stone_east_gate_1` | 2 | 16×108–109 | No | Unused |
| `stone_east_gate_2` | 2 | 16×98 | No | Unused |
| `stone_flatties_tile_land` | 16 | 30×17 | No | Unused |
| `stone_lookout_tower` | 1 | 94×359 | No | Unused |
| `stone_lookout_tower_destroyed` | 1 | 94×199 | No | Unused |
| `stone_small_gate` | 2/dir × 2d (4) | 16×78–79 | No | Unused |
| `stone_south_gate_1` | 2 | 16×108–109 | No | Unused |
| `stone_south_gate_2` | 2 | 16×99 | No | Unused |
| `tile_buildings_stone_wall_crenelated_red` | 1 | 30×117 | No | Unused |
| `tile_buildings_stone_wall_empty` | 9 | 30×35–97 | No | Unused |
| `tile_buildings_stone_wall_red` | 1 | 30×97 | No | Unused |
| `tile_land3_crenelation_2` | 13 | 30×34–52 | No | Unused |
| `tile_land3_wood_wall_tips` | 8 | 30×33–48 | No | Unused |
| `tile_walls_stone` | 63 | 30×179 | No | Unused |
| `tile_walls_stone_iso` | 63 | 30×194 | No | Unused |
| `tile_walls_wood` | 9 | 30×68–80 | No | Unused |
| `tile_walls_wood_iso` | 8 | 30×95 | No | Unused |
| `tower_crowns` | 4 | 91–166×50–76 | No | Unused |
| `wall_crenelations_tile_land3` | 21 | 30×26–46 | No | Unused |
| `wood_and_stone_lookout` | 1 | 94×359 | No | Unused |
| `wood_and_stone_lookout_destroyed` | 1 | 94×104 | No | Unused |
| `wood_platform` | 1 | 30×21 | No | Unused |
| `wood_pole_large` | 1 | 15×94 | No | Unused |
| `wood_stairs` | 16 | 30×26–81 | No | Unused |
| `wood_stairs_no_base` | 4 | 30×26–32 | No | Unused |
| `wood_tower_destroyed` | 1 | 62×96 | No | Unused |
| `wood_tower_flattie` | 1 | 62×54 | No | Unused |
| `wood_wall_panel(gate)` | 2 | 51–54×86–87 | No | Unused |
| `wood_wall_top` | 8 | 30×33–48 | No | Unused |

### 3.3 Siege & Military Props

| Sprite Family | Frames / Dirs | Dimensions (px) | Offsets | Status |
|---|---|---|---|---|
| `anim_boiled_oil_fill` | 32 | 49×66 | Yes | Wired |
| `anim_boiled_oil_ladder` | 29 | 21–29×70–76 | Yes | Wired |
| `anim_boiled_oil_pot` | 61 | 53–87×48–59 | Yes | Wired |
| `anim_killing_pits` | 32 | 18–39×16–34 | Yes | Wired |
| `barracks_pole_actual` | 1 | 30×109 | No | Wired |
| `barracks_target_actual` | 1 | 30×61 | No | Wired |
| `barracks_trainer_actual` | 1 | 30×43 | No | Wired |
| `body_ballista_destroyed` | 1/dir × 8d (8) | 83–91×43–59 | Yes | Wired |
| `body_ballista_engineers` | 21/dir × 8d (168) | 22–65×42–65 | Yes | Wired |
| `body_ballista_fire` | 8/dir × 8d (64) | 73–83×62–90 | Yes | Wired |
| `body_ballista_load` | 8/dir × 8d (64) | 73–89×62–90 | Yes | Wired |
| `body_ballista_rotate` | 5/dir × 8d (40) | 75–106×62–97 | Yes | Wired |
| `body_brazier` | 8 | 22×35–37 | Yes | Wired |
| `body_catapult_destroyed` | 1/dir × 8d (8) | 80–115×46–66 | Yes | Wired |
| `body_catapult_fire` | 28/dir × 8d (224) | 58–119×54–102 | Yes | Wired |
| `body_catapult_fire_engineers` | 28/dir × 8d (224) | 27–95×41–88 | Yes | Wired |
| `body_catapult_move` | 16/dir × 8d (128) | 59–108×86–103 | Yes | Wired |
| `body_catapult_move_engineers` | 16/dir × 8d (128) | 26–86×34–66 | Yes | Wired |
| `body_mangonel_destroyed` | 1/dir × 8d (8) | 76–107×41–63 | Yes | Wired |
| `body_mangonel_fire` | 10/dir × 8d (80) | 49–106×63–129 | Yes | Wired |
| `body_mangonel_load` | 20/dir × 8d (160) | 49–92×50–82 | Yes | Wired |
| `body_mangonel_loadfire_engineers` | 30/dir × 8d (240) | 27–95×41–88 | Yes | Wired |
| `body_ram_anim` | 16/dir × 8d (128) | 36–119×45–74 | Yes | Wired |
| `body_ram_body` | 1/dir × 8d (8) | 64–107×75–102 | Yes | Wired |
| `body_ram_destroyed` | 2 | 117×69 | Yes | Wired |
| `body_ram_move` | 8/dir × 8d (64) | 60–118×52–66 | Yes | Wired |
| `body_ram_wheels` | 1/dir × 8d (8) | 61–111×43–58 | Yes | Wired |
| `body_shield_destroyed` | 1 | 92×46 | Yes | Wired |
| `body_shield_unmanned` | 1/dir × 8d (8) | 33–64×71–84 | Yes | Wired |
| `body_shield_walk` | 16/dir × 8d (128) | 30–66×74–89 | Yes | Wired |
| `body_tent` | 3 | 79×91–108 | Yes | Wired |
| `body_tower_bottom_move` | 8/dir × 8d (64) | 98–142×47–74 | Yes | Wired |
| `body_tower_misc` | 4 | 16–54×39–61 | Yes | Wired |
| `body_tower_top` | 1/dir × 8d (8) | 101–139×179–200 | Yes | Wired |
| `body_tower_top_destroyed` | 1 | 141×124 | Yes | Wired |
| `body_tower_top_door` | 1/dir × 8d (8) | 4–70×35–69 | Yes | Wired |
| `body_trebuchet_bottom` | 1/dir × 8d (8) | 94–115×92–102 | Yes | Wired |
| `body_trebuchet_destroyed` | 1/dir × 8d (8) | 140–159×88–127 | Yes | Wired |
| `body_trebuchet_loadfire` | 35/dir × 8d (280) | 63–183×81–219 | Yes | Wired |
| `body_trebuchet_loadfire_engineers` | 35/dir × 8d (280) | 35–84×46–77 | Yes | Wired |
| `pitch_tank` | 1 | 126×117 | No | Wired |
| `siege_building` | 2 | 158×139–143 | No | Wired |
| `anim_shields` | 16 | 45×48 | Yes | Unused |
| `anim_tunnels_dig` | 16 | 77×57–70 | Yes | Unused |
| `anim_tunnels_work` | 16 | 77×56–58 | Yes | Unused |
| `archery_target` | 1 | 23×39 | No | Unused |
| `body_tower_top_door_open` | 1/dir × 4d (4) | 76×38–39 | Yes | Unused |
| `burning_stake` | 1 | 94×118 | No | Unused |
| `melee_target` | 1 | 29×31 | No | Unused |
| `wolf_cage` | 22 | 54–94×37–72 | Yes | Unused |

### 3.4 Buildings & Economy

Total: **173 families** (129 wired/partial, 44 unused).

#### Unused Buildings & Economy Families

| Sprite Family | Frames / Dirs | Dimensions (px) | Offsets | Status |
|---|---|---|---|---|
| `anim_brewer_wall` | 16 | 21×18 | Yes | Unused |
| `anim_iron_miner_wait` | 16 | 45–61×48–51 | Yes | Unused |
| `anim_market` | 18 | 22–38×45–47 | Yes | Unused |
| `anim_stables_horse` | 37 | 33–41×23–28 | Yes | Unused |
| `anim_stables_horse_2` | 1 | 24×29 | Yes | Unused |
| `anim_stables_misc` | 4 | 26–51×45–72 | Yes | Unused |
| `anim_tunnelors_guild` | 6 | 49×39 | Yes | Unused |
| `armory_wooden_inside` | 1 | 126×150 | No | Unused |
| `armory_wooden_outside` | 1 | 126×150 | No | Unused |
| `chopping_block` | 1 | 94×75 | No | Unused |
| `dungeon_closed` | 1 | 158×105 | No | Unused |
| `dungeon_open` | 1 | 158×105 | No | Unused |
| `dunking_stool` | 1 | 158×109 | No | Unused |
| `empty_rack` | 1 | 62×60 | No | Unused |
| `empty_stockpile` | 1 | 62×34 | No | Unused |
| `gallows` | 2 | 62×134 | No | Unused |
| `gibbit` | 1 | 62×134 | No | Unused |
| `goods_cart` | 1 | 126×72 | No | Unused |
| `iron_mine_inferior` | 1 | 126×108 | No | Unused |
| `manor` | 3 | 126×238 | No | Unused |
| `market_empty` | 1 | 158×176 | No | Unused |
| `mine` | 1 | 126×64 | No | Unused |
| `mine_anim` | 5 | 42×33 | No | Unused |
| `pitch_animation` | 128 | 30×16 | No | Unused |
| `single_stone_piece_tile` | 1 | 30×20 | No | Unused |
| `small_stone_pieces` | 4 | 30×25–27 | No | Unused |
| `small_town_home` | 1 | 126×238 | No | Unused |
| `stack_of_goods_big` | 1 | 94×61 | No | Unused |
| `stacks_of_goods_small` | 3 | 62×35–44 | No | Unused |
| `stockpile_base` | 1 | 62×34 | No | Unused |
| `stocks` | 1 | 94×54 | No | Unused |
| `tile_buildings_crossroad_sign` | 1 | 62×113 | No | Unused |
| `tile_buildings_misc` | 3 | 30×16–54 | No | Unused |
| `tile_farmland_hops_1_bad` | 1 | 30×72 | No | Unused |
| `tile_farmland_hops_2_bad` | 1 | 30×73 | No | Unused |
| `tile_farmland_orchard` | 1 | 30×59 | No | Unused |
| `tile_farmland_stage_1_bad` | 4 | 30×19–21 | No | Unused |
| `tile_farmland_stage_2_bad` | 4 | 30×20–22 | No | Unused |
| `tile_farmland_stage_3_bad` | 4 | 30×27–31 | No | Unused |
| `town_home` | 5 | 126×238 | No | Unused |
| `weapon_stockpile` | 1 | 62×60 | No | Unused |
| `windmill_base` | 1 | 94×119 | No | Unused |
| `wood_logs` | 3 | 34×26 | No | Unused |
| `wood_planks` | 3 | 31×23 | No | Unused |

<details><summary>Wired / Partial Buildings & Economy Families (129 families)</summary>

| Sprite Family | Frames / Dirs | Dimensions (px) | Status |
|---|---|---|---|
| `anim_baker` | 64 | 18–36×25–37 | Wired |
| `anim_baker_bread` | 4 | 11×6–16 | Wired |
| `anim_brewer` | 48 | 40–42×35–47 | Wired |
| `anim_ducking_stool` | 10 | 116–117×88–97 | Wired |
| `anim_dungeon` | 13 | 78–105×76–93 | Wired |
| `anim_flag_small` | 32 | 15–22×24 | Wired |
| `anim_gallows` | 20 | 38×62–64 | Wired |
| `anim_gibbet` | 17 | 29×60 | Wired |
| `anim_healer` | 42 | 27–76×40–70 | Wired |
| `anim_hunter` | 19 | 58×49 | Wired |
| `anim_hunter_meat` | 6 | 15–27×23–43 | Wired |
| `anim_inn` | 31 | 67–68×76 | Wired |
| `anim_inn_animal` | 24 | 33–36×20–28 | Wired |
| `anim_inn_guy` | 16 | 24×29 | Wired |
| `anim_iron_miner_cast` | 24 | 9–21×13–26 | Wired |
| `anim_iron_miner_hole` | 38 | 16–48×6–47 | Wired |
| `anim_iron_miner_pour` | 20 | 18–28×39–57 | Wired |
| `anim_iron_miner_pull` | 8 | 9–18×22–30 | Wired |
| `anim_iron_miner_rope` | 12 | 27–42×37–45 | Wired |
| `anim_iron_miner_stack` | 8 | 16–42×11–30 | Wired |
| `anim_maypole_empty` | 20 | 31–37×75–80 | Wired |
| `anim_maypole_full` | 32 | 80–100×88–95 | Wired |
| `anim_pitch_dugout` | 48 | 102×68–72 | Wired |
| `anim_poleturner` | 61 | 78×51–52 | Wired |
| `anim_poleturner_2` | 33 | 68×48 | Wired |
| `anim_poleturner_3` | 33 | 75×89 | Wired |
| `anim_quarry_cut` | 131 | 45–63×41–52 | Wired |
| `anim_quarry_hook` | 61 | 20–66×65–104 | Wired |
| `anim_quarry_hook_empty` | 1 | 20×90 | Wired |
| `anim_quarry_lower` | 70 | 12–50×21–52 | Wired |
| `anim_quarry_pull` | 61 | 40–42×41–43 | Wired |
| `anim_rack` | 21 | 86–89×52–54 | Wired |
| `anim_stake` | 20 | 54–58×82 | Wired |
| `anim_stocks` | 7 | 43×21 | Wired |
| `anim_tanner_1` | 25 | 29–31×28–40 | Wired |
| `anim_tanner_2` | 26 | 42–44×29–34 | Wired |
| `anim_tanner_3` | 25 | 23–48×45–70 | Wired |
| `anim_windmill_fan` | 15 | 38–44×148–181 | Wired |
| `anim_windmill_filling` | 30 | 25–27×31–32 | Wired |
| `anim_windmill_inside` | 15 | 57–61×129 | Wired |
| `anim_windmill_outside` | 15 | 57–59×127 | Wired |
| `anim_woodcutter_logs` | 3 | 20–30×15–20 | Wired |
| `anim_woodcutter_planks` | 3 | 27–30×14–21 | Wired |
| `anim_woodcutter_saw` | 19 | 30×37 | Wired |
| `apothecary` | 1 | 190×185 | Wired |
| `apothecary_inside` | 1 | 190×185 | Wired |
| `apple_goods` | 8 | 14–27×15–38 | Wired |
| `armory` | 2 | 126×150 | Wired |
| `armourer_anim` | 16 | 21–27×29–43 | Wired |
| `armourer_workshop` | 18 | 126×116–147 | Wired |
| `bakery_workshop` | 18 | 126×126–148 | Wired |
| `barracks` | 2 | 158×150–159 | Wired |
| `beer_workshop` | 18 | 126×132–165 | Wired |
| `blacksmith_workshop` | 18 | 126×129–147 | Wired |
| `blacksmith_workshop_anim_anvil` | 86 | 32–50×37–52 | Wired |
| `blacksmith_workshop_anim_forge` | 24 | 71×47 | Wired |
| `blacksmith_workshop_anim_mace` | 89 | 34–36×40–44 | Wired |
| `bow_goods` | 16 | 56×58 | Wired |
| `bread_goods` | 32 | 10–27×7–38 | Wired |
| `campfire` | 19 | 52×30–52 | Wired |
| `cheese_goods` | 16 | 12–24×11–44 | Wired |
| `chopping_block_anim` | 21 | 53–66×65–71 | Wired |
| `church_large` | 1 | 414×402 | Wired |
| `church_medium` | 1 | 286×293 | Wired |
| `church_small` | 1 | 190×181 | Wired |
| `crossbow_goods` | 16 | 56×54 | Wired |
| `dairy_farm_anim_babycow` | 24 | 34–41×29 | Wired |
| `dairy_farm_anim_cheese_ferment` | 8 | 14–18×8–15 | Wired |
| `dairy_farm_anim_cowhead` | 16 | 37×29 | Wired |
| `dairy_farm_anim_mil` | 31 | 36–37×35–41 | Wired |
| `farm` | 4 | 94×101–125 | Wired |
| `flag_type_1` | 32 | 10–37×47 | Wired |
| `flag_type_2` | 32 | 17–39×73–75 | Wired |
| `flag_type_3` | 32 | 9–21×53 | Wired |
| `flag_type_4` | 32 | 20×52 | Wired |
| `fletcher_bow` | 36 | 50–61×30–34 | Wired |
| `fletcher_crossbow` | 36 | 45–55×29–36 | Wired |
| `fletcher_workshop` | 18 | 126×112–144 | Wired |
| `flour_stockpile` | 32 | 62×34–47 | Wired |
| `granary` | 2 | 126×142 | Wired |
| `graveyard` | 7 | 62×48–92 | Wired |
| `head_on_stick` | 7 | 8–16×28–43 | Wired |
| `hops_stockpile` | 16 | 62×41–50 | Wired |
| `house_big` | 2 | 126×144–146 | Wired |
| `housing` | 5 | 126×103–121 | Wired |
| `hunter_hut` | 1 | 94×85 | Wired |
| `inn` | 1 | 158×170 | Wired |
| `inn_inside` | 1 | 158×170 | Wired |
| `iron_mine` | 1 | 126×108 | Wired |
| `iron_stockpile` | 48 | 62×37–51 | Wired |
| `kegs_stockpile` | 16 | 62×46–60 | Wired |
| `leather_goods` | 16 | 63×51–52 | Wired |
| `mace_goods` | 16 | 65×67 | Wired |
| `market` | 1 | 158×176 | Wired |
| `meat_goods` | 16 | 19–33×58–62 | Wired |
| `pike_goods` | 16 | 55–58×79 | Wired |
| `pitch` | 1 | 126×75 | Wired |
| `pitch_stockpile` | 16 | 62×42–59 | Wired |
| `poleturner_workshop` | 18 | 126×107–142 | Wired |
| `shield_goods` | 16 | 45×48 | Wired |
| `shrines` | 2 | 62×48–65 | Wired |
| `small_stone_stack` | 2 | 35×24 | Wired |
| `spear_goods` | 16 | 55×72 | Wired |
| `stable` | 1 | 190×155 | Wired |
| `statue_nordic` | 4 | 62×63–86 | Wired |
| `statues` | 3 | 62×76–81 | Wired |
| `stockpile` | 1 | 158×92 | Wired |
| `stone_oax_base` | 9 | 62×59 | Wired |
| `stone_quarry` | 1 | 190×214 | Wired |
| `stone_stockpile` | 48 | 62×41–79 | Wired |
| `stretching_rack` | 1 | 94×71 | Wired |
| `sword_goods` | 16 | 62×66 | Wired |
| `tanner_workshop` | 18 | 126×107–140 | Wired |
| `tile_buildings_gardens` | 12 | 62–126×34–82 | Wired |
| `tile_buildings_ponds` | 4 | 158–190×89–97 | Wired |
| `tile_farmland_fence` | 6 | 30×38–39 | Wired |
| `tile_farmland_hay` | 1 | 30×22 | Wired |
| `tile_farmland_hops_1` | 8 | 30×72 | Wired |
| `tile_farmland_hops_2` | 8 | 30×73 | Wired |
| `tile_farmland_stage_0` | 4 | 30×16 | Wired |
| `tile_farmland_stage_1` | 4 | 30×16–17 | Wired |
| `tile_farmland_stage_2` | 8 | 30×17 | Wired |
| `tile_farmland_stage_3` | 4 | 30×22–26 | Wired |
| `tile_farmland_stage_4` | 4 | 30×31–32 | Wired |
| `well` | 1 | 94×81 | Wired |
| `wheat_stockpile` | 32 | 62×45–67 | Wired |
| `windmill_whole` | 1 | 94×243 | Wired |
| `wood_stockpile` | 48 | 62×34–57 | Wired |
| `woodcutter_hut` | 1 | 94×80 | Wired |

</details>

### 3.5 Environment & Terrain (Terrain, Trees, Rocks, Water, Animals)

| Sub-Group | Families | Quads | Wired/Partial | Unused | Notable Unused Families |
|---|---:|---:|---:|---:|---|
| **Animals & Wildlife** | 116 | 5,344 | 40 | 76 | `baddies`, `body_animal_burning_big`, `body_animal_burning_small`, `body_bear_attack`, `body_bear_die_arrow` (+71) |
| **Ground & Grass Tiles** | 61 | 385 | 60 | 1 | `Cobble_road` |
| **Hills, Mountains & Slopes** | 64 | 1,305 | 50 | 14 | `building_slopes`, `mountain_grass_c_1x1`, `mountain_grass_c_1x1_light_1`, `mountain_grass_c_1x1_light_2`, `mountain_grass_c_1x1_light_3` (+9) |
| **Rocks, Cliffs & Ore** | 7 | 131 | 5 | 2 | `rocks_1tile`, `tile_land3_small_rocks` |
| **Trees & Flora** | 46 | 697 | 40 | 6 | `shrub_1`, `shrub_2`, `tree_apple_bloom`, `tree_apple_no_leaves`, `tree_apple_trunk` (+1) |
| **Water, Lakes & Swamps** | 35 | 500 | 14 | 21 | `sea`, `sea_misc`, `sea_splash`, `sea_wave`, `tile_lake_border` (+16) |

### 3.6 VFX & Projectiles

Total: **82 atlas families** (+ 144 standalone arrow PNGs in `assets/projectiles/arrows/`).

| Sprite Family | Frames / Dirs | Dimensions (px) | Status |
|---|---|---|---|
| `anim_boiled_oil_fire` | 16 | 56×31 | Wired |
| `anim_inn_fire` | 16 | 50×34 | Wired |
| `anim_iron_miner_chimney_glow` | 8 | 23×14 | Wired |
| `anim_iron_miner_glow` | 8 | 34–39×19–39 | Wired |
| `anim_iron_miner_smoke` | 28 | 29–70×26–66 | Wired |
| `body_missile_2_arrow_1` | 9 | 15–28×7–37 | Wired |
| `body_missile_2_arrow_10` | 9 | 19–37×4–34 | Wired |
| `body_missile_2_arrow_11` | 9 | 21–40×5–30 | Wired |
| `body_missile_2_arrow_12` | 9 | 21–37×7–34 | Wired |
| `body_missile_2_arrow_13` | 9 | 16–28×6–37 | Wired |
| `body_missile_2_arrow_14` | 9 | 9–16×6–39 | Wired |
| `body_missile_2_arrow_15` | 9 | 2–5×4–39 | Wired |
| `body_missile_2_arrow_16` | 9 | 10–17×6–39 | Wired |
| `body_missile_2_arrow_2` | 9 | 18–37×6–34 | Wired |
| `body_missile_2_arrow_3` | 9 | 21–40×5–31 | Wired |
| `body_missile_2_arrow_4` | 9 | 21–37×6–33 | Wired |
| `body_missile_2_arrow_5` | 9 | 16–28×8–37 | Wired |
| `body_missile_2_arrow_6` | 9 | 9–16×4–39 | Wired |
| `body_missile_2_arrow_7` | 9 | 2–5×4–39 | Wired |
| `body_missile_2_arrow_8` | 9 | 10–17×4–39 | Wired |
| `body_missile_2_arrow_9` | 9 | 16–29×7–37 | Wired |
| `body_missile_arrow_1` | 9 | 11–19×6–25 | Wired |
| `body_missile_arrow_10` | 9 | 12–24×3–22 | Wired |
| `body_missile_arrow_11` | 9 | 14–26×3–20 | Wired |
| `body_missile_arrow_12` | 9 | 13–24×4–22 | Wired |
| `body_missile_arrow_13` | 9 | 10–19×5–24 | Wired |
| `body_missile_arrow_14` | 9 | 7–10×3–26 | Wired |
| `body_missile_arrow_15` | 9 | 4–5×2–26 | Wired |
| `body_missile_arrow_16` | 9 | 8–12×4–26 | Wired |
| `body_missile_arrow_2` | 9 | 12–25×5–22 | Wired |
| `body_missile_arrow_3` | 9 | 14–26×5–20 | Wired |
| `body_missile_arrow_4` | 9 | 13–24×4–23 | Wired |
| `body_missile_arrow_5` | 9 | 10–19×6–25 | Wired |
| `body_missile_arrow_6` | 9 | 6–11×3–26 | Wired |
| `body_missile_arrow_7` | 9 | 4–5×2–26 | Wired |
| `body_missile_arrow_8` | 9 | 8–12×3–26 | Wired |
| `body_missile_arrow_9` | 9 | 11–20×5–25 | Wired |
| `body_missile_cow_flying` | 12 | 48–86×34–56 | Wired |
| `body_missile_cow_landing` | 5 | 83–90×43–50 | Wired |
| `body_missile_cow_shadow` | 7 | 49–87×24–43 | Wired |
| `body_missile_fire_arrow_1` | 9 | 12–21×8–26 | Wired |
| `body_missile_fire_arrow_10` | 9 | 14–26×6–24 | Wired |
| `body_missile_fire_arrow_11` | 9 | 15–27×6–21 | Wired |
| `body_missile_fire_arrow_12` | 9 | 14–25×6–23 | Wired |
| `body_missile_fire_arrow_13` | 9 | 12–21×7–25 | Wired |
| `body_missile_fire_arrow_14` | 9 | 8–14×7–27 | Wired |
| `body_missile_fire_arrow_15` | 9 | 5×9–27 | Wired |
| `body_missile_fire_arrow_16` | 9 | 9–13×7–27 | Wired |
| `body_missile_fire_arrow_2` | 9 | 14–25×6–24 | Wired |
| `body_missile_fire_arrow_3` | 9 | 16–26×7–21 | Wired |
| `body_missile_fire_arrow_4` | 9 | 15–25×6–24 | Wired |
| `body_missile_fire_arrow_5` | 9 | 13–20×7–25 | Wired |
| `body_missile_fire_arrow_6` | 9 | 9–13×6–26 | Wired |
| `body_missile_fire_arrow_7` | 9 | 5–6×9–26 | Wired |
| `body_missile_fire_arrow_8` | 9 | 9–14×7–26 | Wired |
| `body_missile_fire_arrow_9` | 9 | 12–21×7–25 | Wired |
| `body_missile_stone_big` | 8 | 16–19×17–18 | Wired |
| `body_missile_stone_medium` | 8 | 14–17×15–18 | Wired |
| `body_missile_stone_shadow` | 16 | 1–15×1–15 | Wired |
| `body_missile_stone_small` | 8 | 8×7–9 | Wired |
| `float_circle_green` | 51 | 40×23 | Wired |
| `float_circle_red` | 51 | 40×23 | Wired |
| `float_inaccessible` | 16 | 34×33 | Wired |
| `oil_drop_type_1` | 16 | 10–49×16–71 | Wired |
| `oil_drop_type_2` | 16 | 8–24×14–70 | Wired |
| `rock_chips` | 16 | 1–7×1–8 | Wired |
| `sleep_float` | 8 | 100×100 | Wired |
| `smoke_30_loop` | 16 | 13–25×17–20 | Wired |
| `smoke_30_puff` | 16 | 5–14×5–13 | Wired |
| `wood_chips` | 16 | 3–5×2–5 | Wired |
| `anim_whitecaps` | 32 | 9–13×5–6 | Unused |
| `bloody_battlefield` | 16 | 30×16–21 | Unused |
| `body_splash` | 24 | 2–34×1–16 | Unused |
| `float_pop_circ_green` | 51 | 40×23 | Unused |
| `float_pop_circ_red` | 50 | 40×23 | Unused |
| `mini_cross` | 1 | 13×9 | Unused |
| `mini_dig` | 1 | 11×11 | Unused |
| `mini_green` | 1 | 14×7 | Unused |
| `mini_red` | 1 | 14×7 | Unused |
| `tile_lake_unused_splash` | 36 | 30×16–37 | Unused |
| `tile_lake_waterfall_anim` | 16 | 30×21–24 | Unused |
| `tile_lake_wave_clash` | 8 | 30×16–19 | Unused |

### 3.7 Misc / Uncategorized

Total: **20 families** (1 wired/partial, 19 unused).

| Sprite Family | Frames / Dirs | Dimensions (px) | Status |
|---|---|---|---|
| `Image1` | 1 | 27×47 | Unused |
| `Image10` | 1 | 22×40 | Unused |
| `Image11` | 1 | 25×41 | Unused |
| `Image12` | 1 | 19×25 | Unused |
| `Image13` | 1 | 21×27 | Unused |
| `Image14` | 1 | 11×24 | Unused |
| `Image15` | 1 | 18×22 | Unused |
| `Image16` | 1 | 14×14 | Unused |
| `Image2` | 1 | 19×40 | Unused |
| `Image3` | 1 | 17×40 | Unused |
| `Image4` | 1 | 25×30 | Unused |
| `Image5` | 1 | 15×20 | Unused |
| `Image6` | 1 | 17×22 | Unused |
| `Image7` | 1 | 18×24 | Unused |
| `Image8` | 1 | 15×17 | Unused |
| `Image9` | 1 | 21×41 | Unused |
| `empty` | 1 | 0×0 | Wired |
| `tileset` | 1 | 990×496 | Unused |
| `weight_thingy` | 1 | 30×31 | Unused |
| `weird_pole_things` | 8 | 30×61–103 | Unused |

## 4. Standalone Images, UI & Fonts (`assets/**`)

| Directory (`assets/...`) | Files | Wired | Unused | Notable Unused Files |
|---|---:|---:|---:|---|
| `.` | 2 | 2 | 0 | — |
| `colortables/Archer` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Armourer` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Baker` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/BatteringRam` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/BirchTree` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Blacksmith` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Boy` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Brewer` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Catapult` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/ChestnutTree` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Chicken` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Crossbowman` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Engineer` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Farmer` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Fletcher` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Girl` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Healer` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Hunter` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Innkeeper` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Ladderman` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Lady` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Lord` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Maceman` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Mangonel` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Miller` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Miner` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Monk` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Mother` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/OakTree` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/OrchardTree` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Peasant` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Pikeman` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/PineTree` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Pitcher` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Poleturner` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Priest` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Rabbit` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Shield` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Shrub` | 20 | 0 | 20 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable11.png`, `ColorTable12.png` (+16) |
| `colortables/SiegeTower` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Spearman` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Stonemason` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Swordsman` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Tanner` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Tent` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Trader` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Trebuchet` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Tunnelor` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `colortables/Woodcutter` | 10 | 0 | 10 | `ColorTable1.png`, `ColorTable10.png`, `ColorTable2.png`, `ColorTable3.png` (+6) |
| `fonts` | 33 | 13 | 20 | `Geologica-Black.ttf`, `Geologica-ExtraBold.ttf`, `Geologica-ExtraLight.ttf`, `Geologica-Light.ttf` (+16) |
| `other` | 9 | 4 | 5 | `generated_missing_sprites_sheet.png`, `icon.png`, `screenshot_1.jpg`, `screenshot_2.png` (+1) |
| `projectiles/arrows` | 144 | 144 | 0 | — |
| `saves/.` | 2 | 0 | 2 | `fernhaven_preview.png`, `grasslands_preview.png` |
| `tiles` | 18 | 12 | 6 | `LICENSE`, `image_strip.png`, `sdf_atlas_manifest.lua`, `sdf_atlas_rg16.bin` (+2) |
| `tiles/generated` | 5 | 5 | 0 | — |
| `tiles/terrain_array` | 8 | 8 | 0 | — |
| `tiles/terrain_v2_sources` | 7 | 0 | 7 | `basin_ice_floor.jpg`, `ore_iron_cluster.png`, `slate_cliff_rock.jpg`, `snow_wind_ripples.jpg` (+3) |
| `ui` | 143 | 135 | 8 | `action_bar_background.png`, `action_bar_house.pdn`, `action_topbar_end.png`, `armoury_ab.png` (+4) |
| `ui/armoury` | 16 | 16 | 0 | — |
| `ui/banners` | 2 | 2 | 0 | — |
| `ui/barracks` | 34 | 34 | 0 | — |
| `ui/decor` | 15 | 15 | 0 | — |
| `ui/defenses` | 6 | 6 | 0 | — |
| `ui/economic_missions` | 1 | 1 | 0 | — |
| `ui/fletcher` | 4 | 4 | 0 | — |
| `ui/fortifications/stone` | 11 | 11 | 0 | — |
| `ui/fortifications/wooden` | 10 | 10 | 0 | — |
| `ui/freebuild` | 4 | 3 | 1 | `paginator.png` |
| `ui/goods` | 79 | 72 | 7 | `auto_button_clicked.png`, `auto_button_normal.png`, `autotrade_off.png`, `autotrade_on.png` (+3) |
| `ui/guilds` | 11 | 11 | 0 | — |
| `ui/healthbars/regular` | 11 | 11 | 0 | — |
| `ui/house` | 7 | 7 | 0 | — |
| `ui/keep` | 12 | 11 | 1 | `keep.png` |
| `ui/lords` | 4 | 4 | 0 | — |
| `ui/scribe` | 12 | 12 | 0 | — |
| `ui/siege` | 7 | 7 | 0 | — |
| `ui/unit_control` | 1 | 1 | 0 | — |
| `ui/unit_ui` | 76 | 76 | 0 | — |
| `ui/workshops` | 16 | 14 | 2 | `emptyButton.png`, `emptyButtonPressed.png` |

## 5. Audio Inventory (`sounds/**`)

| Audio Category | Registered Keys / Tracks | Wired in Gameplay | Registered but Unused |
|---|---:|---:|---:|

- **Unregistered files on disk**: `701` in `sounds/fx/`, `137` unique speech clips in `sounds/speech/<lang>/`, `35` in `sounds/music/`.

## 6. High-Value Unused Assets ("Free Wins" — Ready to Wire)

These assets **already exist in the atlas or on disk** (often with full 8-direction animations and `quad_offset.lua` entries) and require **zero new art** to wire into gameplay:

1. **Knights & Stables (`body_knight_*`, `body_horse`, `anim_stables_*`)**: 0 unused families, 0 quads + `body_horse` + `anim_stables_horse` (37 frames). `Stable` and `Knight` are currently gated as "Coming soon" only because Lua unit/animation files aren't written yet—the sprites and UI buttons (`stable_ab.png`, `barracks/knight_*.png`) are already present.
2. **Gate Portcullis & Wooden Doors (`body_gate`, `wood_door`, `doors_bits`, `*_gate_fancy`)**: `body_gate` (6 frames × 2 dirs, 23×71 px, offsets pre-defined in `quad_offset.lua`) and `wood_door` (`east`/`south`) are unused while `StoneGate.lua`, `StoneGateBig.lua`, `WoodenGate.lua`, and `WoodenGateBig.lua` rely on `CLOSED_SHADOW = 0.65` darkening.
3. **Full Siege Arsenal (`body_catapult_*`, `body_trebuchet_*`, `body_ballista_*`, `body_mangonel_*`, `body_ram_*`, `body_tower_*`, `body_shield_*`, `body_brazier`, `body_tent`)**: Catapult (0 unused families, 0 quads), Trebuchet (0 unused families, 0 quads), Ballista (0 unused families, 0 quads), Mangonel (0 unused families, 0 quads), Battering Ram (0 unused families, 0 quads), Siege Tower (1 unused families, 4 quads), Portable Shield (0 unused families, 0 quads), plus `body_missile_*` (0 unused families, 0 quads).
4. **Castle Traps, Boiling Oil & Drawbridges**: `anim_boiled_oil_*` (0 unused families, 0 quads), `oil_drop_type_1/2` (32 quads), `anim_killing_pits` (32 frames), `drawbridge` (32 frames) + `drawbridge_chain` + `drawbridge_moats`, `wolf_cage` (22 frames).
5. **Destruction, Rubble & Smoke VFX**: `smoke_30_loop` (16), `smoke_30_puff` (16), `rock_chips` (16), `wood_chips` (16), `stone_rubble_*` (41 quads), `ruins_1x1/2x2/3x3` (37 quads), `tile_destroyed_stone` (32), `tile_land3_destroyed_wall` (9), `diagonal_walls_damaged` (28), and 5 destroyed tower sprites (`large_wooden_tower_destroyed`, `medium_wooden_tower_destroyed`, `stone_lookout_tower_destroyed`, `wood_tower_destroyed`, `wood_and_stone_lookout_destroyed`).
6. **Fear Factor & Good/Bad Buildings**: `anim_dungeon`, `anim_rack`, `anim_stake`, `anim_stocks`, `anim_ducking_stool`, `chopping_block_anim`, `dungeon_closed`/`dungeon_open`, `graveyard`, `head_on_stick`, `stretching_rack`, `statue_nordic`, `statues`, `shrines`, `well`.
7. **Tanner Production Chain**: `body_tanner_*` (5 unused families, 264 quads), `tanner_workshop` (18), `anim_tanner_1/2/3` (76 frames)—ready for leather armor production.
8. **Wildlife & Ambient Civilians**: `body_wolf_*` (7 unused families, 800 quads), `body_dog_*` (4 unused families, 408 quads), `body_seagull_*` (32 unused families, 144 quads), `crow_fly_*` (16 unused families, 192 quads), plus ambient townsfolk (`body_boy`, `body_girl`, `body_lady`, `body_man`, `body_mother`, `body_trader`).
9. **Massive Unused Audio Library**: 0 registered SFX keys (out of 0) and 0 registered scribe/advisor speech clips (out of 0, localized in all 7 languages) are ready to trigger with zero new recording.

## 7. Broken References & Placeholder Workarounds Detected

- **Animation tables with missing atlas quads**: `0` of `20` tables (`objects/Animations/*.lua`):
- **Placeholder / Fallback Workarounds (0)**:
- **Broken Audio References (510)**:
  - `objects/buildings.lua`: `adjacent_stockpile` (speech)
  - `objects/buildings.lua`: `adjacent_granary` (speech)
  - `objects/buildings.lua`: `iron_mine_needs_iron_ore` (speech)
  - `objects/buildings.lua`: `adjacent_armory` (speech)
  - `objects/Controllers/ArrowController.lua`: `cowhitsdust` (fx)
  - `objects/Controllers/ArrowController.lua`: `cowhitsdust` (fx)
  - `objects/Controllers/ArrowController.lua`: `cowsplat_01` (fx)
  - `objects/Controllers/ArrowController.lua`: `cowsplat_01` (fx)
  - `objects/Controllers/ArrowController.lua`: `bowtwang 22k` (fx)
  - `objects/Controllers/ArrowController.lua`: `arrowswish1 22k` (fx)
  - `objects/Controllers/ArrowController.lua`: `arrowswish2 22k` (fx)
  - `objects/Controllers/ArrowController.lua`: `flamearrow_01` (fx)
  - `objects/Controllers/ArrowController.lua`: `flamearrow_02` (fx)
  - `objects/Controllers/ArrowController.lua`: `flamearrow_03` (fx)
  - `objects/Controllers/ArrowController.lua`: `flamearrow_04` (fx)
  - `objects/Controllers/ArrowController.lua`: `tr_fire1` (fx)
  - `objects/Controllers/ArrowController.lua`: `tr_fire2` (fx)
  - `objects/Controllers/ArrowController.lua`: `tr_fire3` (fx)
  - `objects/Controllers/ArrowController.lua`: `ca_fire1` (fx)
  - `objects/Controllers/ArrowController.lua`: `ca_fire2` (fx)
  - `objects/Controllers/ArrowController.lua`: `ca_fire3` (fx)
  - `objects/Controllers/ArrowController.lua`: `ma_fire1` (fx)
  - `objects/Controllers/ArrowController.lua`: `ma_fire2` (fx)
  - `objects/Controllers/ArrowController.lua`: `ma_fire3` (fx)
  - `objects/Controllers/ArrowController.lua`: `cbow_04` (fx)
  - `objects/Controllers/ArrowController.lua`: `cbow_05` (fx)
  - `objects/Controllers/BuildController.lua`: `building_place` (fx)
  - `objects/Controllers/BuildController.lua`: `building_place_v2` (fx)
  - `objects/Controllers/BuildController.lua`: `cannot_place_1` (speech)
  - `objects/Controllers/BuildController.lua`: `cannot_place_2` (speech)
  - `objects/Controllers/BuildController.lua`: `place_granary` (speech)
  - `objects/Controllers/DestructionController.lua`: `towersmash_01` (fx)
  - `objects/Controllers/DestructionController.lua`: `towersmash_02` (fx)
  - `objects/Controllers/DestructionController.lua`: `towersmash_03` (fx)
  - `objects/Controllers/DestructionController.lua`: `walldrop_01` (fx)
  - `objects/Controllers/DestructionController.lua`: `walldrop_02` (fx)
  - `objects/Controllers/DestructionController.lua`: `walldrop_03` (fx)
  - `objects/Controllers/DestructionController.lua`: `walldrop_04` (fx)
  - `objects/Controllers/DestructionController.lua`: `buildingwreck_01` (fx)
  - `objects/Controllers/DestructionController.lua`: `buildingwreck_01` (fx)
  - `objects/Controllers/StockpileController.lua`: `plank1` (fx)
  - `objects/Controllers/StockpileController.lua`: `plank2` (fx)
  - `objects/Controllers/StockpileController.lua`: `plank3` (fx)
  - `objects/Controllers/StockpileController.lua`: `stckhops1` (fx)
  - `objects/Controllers/StockpileController.lua`: `stckstone1` (fx)
  - `objects/Controllers/StockpileController.lua`: `stckiron2` (fx)
  - `objects/Controllers/StockpileController.lua`: `stckpitch2` (fx)
  - `objects/Controllers/StockpileController.lua`: `stckfood1` (fx)
  - `objects/Controllers/StockpileController.lua`: `stckale1` (fx)
  - `objects/Controllers/StockpileController.lua`: `stckwheat1` (fx)
  - `objects/Controllers/WaveController.lua`: `battlehorn` (fx)
  - `objects/Controllers/WaveController.lua`: `battlehorn` (fx)
  - `objects/Environment/Tree.lua`: `liltreefall` (fx)
  - `objects/Environment/Tree.lua`: `bigtreefall1` (fx)
  - `objects/Environment/Tree.lua`: `bigtreefall2` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `harvest_01` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `harvest_02` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `harvest_03` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `harvest_04` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `harvest_05` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `harvest_06` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `hoe_01` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `hoe_02` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `hoe_03` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `hoe_04` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `hoe_05` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `hoe_06` (fx)
  - `objects/Mixins/CropFarmerMixin.lua`: `hoe_07` (fx)
  - `objects/Structures/Armorer.lua`: `armourhit_01` (fx)
  - `objects/Structures/Armorer.lua`: `armourhit_02` (fx)
  - `objects/Structures/Armorer.lua`: `armourhit_03` (fx)
  - `objects/Structures/Armorer.lua`: `armourhit_04` (fx)
  - `objects/Structures/Armorer.lua`: `armourhit_05` (fx)
  - `objects/Structures/Armoury.lua`: `stckweap2` (fx)
  - `objects/Structures/Bakery.lua`: `bakebig1` (fx)
  - `objects/Structures/Bakery.lua`: `bakebig4` (fx)
  - `objects/Structures/Bakery.lua`: `bakebig5` (fx)
  - `objects/Structures/Bakery.lua`: `bakesmall2` (fx)
  - `objects/Structures/Bakery.lua`: `bakesmall3` (fx)
  - `objects/Structures/Bakery.lua`: `bakesmall4` (fx)
  - `objects/Structures/Bakery.lua`: `bakesmall5` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_anvil1` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_anvil2` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_anvil3` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_anvil4` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_anvil5` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_cooling2` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_cooling3` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_file9` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_file10` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_file12` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_file13` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_open4` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_pour3` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_bellow1` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_bellow3` (fx)
  - `objects/Structures/Blacksmith.lua`: `bs_bellow4` (fx)
  - `objects/Structures/BoilingOilPot.lua`: `ignite_oil` (fx)
  - `objects/Structures/BoilingOilPot.lua`: `ignite_oil` (fx)
  - `objects/Structures/Brewery.lua`: `stir1` (fx)
  - `objects/Structures/Brewery.lua`: `stir2` (fx)
  - `objects/Structures/Brewery.lua`: `stir3` (fx)
  - `objects/Structures/Brewery.lua`: `stir4` (fx)
  - `objects/Structures/Brewery.lua`: `stir5` (fx)
  - `objects/Structures/Brewery.lua`: `stir6` (fx)
  - `objects/Structures/Campfire.lua`: `fireloop1` (fx)
  - `objects/Structures/Campfire.lua`: `fireloop2` (fx)
  - `objects/Structures/Cathedral.lua`: `cathedral_01` (fx)
  - `objects/Structures/Chapel.lua`: `chapel` (fx)
  - `objects/Structures/Church.lua`: `church_01` (fx)
  - `objects/Structures/Drawbridge.lua`: `drawbridge_lowered` (fx)
  - `objects/Structures/Drawbridge.lua`: `drawbridge_raised` (fx)
  - `objects/Structures/Fletcher.lua`: `fletch23` (fx)
  - `objects/Structures/Fletcher.lua`: `fletch24` (fx)
  - `objects/Structures/Fletcher.lua`: `fletch25` (fx)
  - `objects/Structures/Granary.lua`: `stckfood1` (fx)
  - `objects/Structures/HunterHut.lua`: `huntercut_01` (fx)
  - `objects/Structures/HunterHut.lua`: `huntercut_02` (fx)
  - `objects/Structures/HunterHut.lua`: `huntercut_03` (fx)
  - `objects/Structures/Inn.lua`: `inn_01` (fx)
  - `objects/Structures/Inn.lua`: `inn_02` (fx)
  - `objects/Structures/KillingPits.lua`: `pit_scoop1` (fx)
  - `objects/Structures/KillingPits.lua`: `pit_scoop1` (fx)
  - `objects/Structures/Mine.lua`: `iron_pull5` (fx)
  - `objects/Structures/Mine.lua`: `iron_pull6` (fx)
  - `objects/Structures/Mine.lua`: `iron_pull7` (fx)
  - `objects/Structures/Mine.lua`: `iron_straining1` (fx)
  - `objects/Structures/Mine.lua`: `iron_straining2` (fx)
  - `objects/Structures/Mine.lua`: `iron_straining3` (fx)
  - `objects/Structures/Mine.lua`: `iron_dump1` (fx)
  - `objects/Structures/Mine.lua`: `iron_dump2` (fx)
  - `objects/Structures/Mine.lua`: `iron_boil1` (fx)
  - `objects/Structures/Mine.lua`: `iron_pour1` (fx)
  - `objects/Structures/Mine.lua`: `iron_pour2` (fx)
  - `objects/Structures/Moat.lua`: `moatdig2` (fx)
  - `objects/Structures/Moat.lua`: `moatdig2` (fx)
  - `objects/Structures/PitchDitch.lua`: `ignite_pitch` (fx)
  - `objects/Structures/PitchDitch.lua`: `ignite_pitch` (fx)
  - `objects/Structures/PitchDitch.lua`: `fireout1` (fx)
  - `objects/Structures/PitchDitch.lua`: `fireout1` (fx)
  - `objects/Structures/Poleturner.lua`: `pole_turn1` (fx)
  - `objects/Structures/Poleturner.lua`: `pole_turn2` (fx)
  - `objects/Structures/Poleturner.lua`: `pole_turn3` (fx)
  - `objects/Structures/Poleturner.lua`: `pole_grind2` (fx)
  - `objects/Structures/Poleturner.lua`: `pole_grind3` (fx)
  - `objects/Structures/Poleturner.lua`: `pole_grind6` (fx)
  - `objects/Structures/Quarry.lua`: `pryer_lever1` (fx)
  - `objects/Structures/Quarry.lua`: `pryer_lever2` (fx)
  - `objects/Structures/Quarry.lua`: `pryer_lever3` (fx)
  - `objects/Structures/Quarry.lua`: `puller_strain` (fx)
  - `objects/Structures/Quarry.lua`: `puller_return` (fx)
  - `objects/Structures/Quarry.lua`: `puller_impact` (fx)
  - `objects/Structures/Quarry.lua`: `mason_chip1` (fx)
  - `objects/Structures/Quarry.lua`: `mason_chip2` (fx)
  - `objects/Structures/Quarry.lua`: `mason_chip3` (fx)
  - `objects/Structures/Quarry.lua`: `mason_crumble1` (fx)
  - `objects/Structures/Quarry.lua`: `mason_crumble2` (fx)
  - `objects/Structures/StoneGate.lua`: `portlift1` (fx)
  - `objects/Structures/StoneGate.lua`: `portdrop1` (fx)
  - `objects/Structures/StoneGateBig.lua`: `portlift1` (fx)
  - `objects/Structures/StoneGateBig.lua`: `portdrop1` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_cut4` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_cut5` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_cut6` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_lilcut7` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_lilcut8` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_lilcut9` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_dnbrush1` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_dnbrush2` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_dnbrush3` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_upbrush1` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_upbrush2` (fx)
  - `objects/Structures/TannerWorkshop.lua`: `tan_upbrush3` (fx)
  - `objects/Structures/Windmill.lua`: `windmill-interior-old-mill-big-1` (fx)
  - `objects/Structures/Windmill.lua`: `windmill-interior-old-mill-big-2` (fx)
  - `objects/Structures/Windmill.lua`: `windmill-interior-old-mill-big-3` (fx)
  - `objects/Structures/Windmill.lua`: `windmill-interior-old-mill-big-4` (fx)
  - `objects/Structures/Windmill.lua`: `windmill-interior-old-mill-big-5` (fx)
  - `objects/Structures/Windmill.lua`: `windmill-interior-old-mill-big-6` (fx)
  - `objects/Structures/Windmill.lua`: `windmill-interior-old-mill-big-7` (fx)
  - `objects/Structures/Windmill.lua`: `windmill-interior-old-mill-big-8` (fx)
  - `objects/Structures/WoodcutterHut.lua`: `sawpull1 22k` (fx)
  - `objects/Structures/WoodcutterHut.lua`: `sawpull2 22k` (fx)
  - `objects/Structures/WoodcutterHut.lua`: `sawpull3 22k` (fx)
  - `objects/Structures/WoodcutterHut.lua`: `sawpush1 22k` (fx)
  - `objects/Structures/WoodcutterHut.lua`: `sawpush2 22k` (fx)
  - `objects/Structures/WoodcutterHut.lua`: `sawpush3 22k` (fx)
  - `objects/Structures/WoodcutterHut.lua`: `droplog` (fx)
  - `objects/Structures/WoodenGate.lua`: `portlift1` (fx)
  - `objects/Structures/WoodenGate.lua`: `portdrop1` (fx)
  - `objects/Structures/WoodenGateBig.lua`: `portlift1` (fx)
  - `objects/Structures/WoodenGateBig.lua`: `portdrop1` (fx)
  - `objects/Units/Archer.lua`: `Archer_Selected_1` (fx)
  - `objects/Units/Archer.lua`: `Archer_Selected_2` (fx)
  - `objects/Units/Archer.lua`: `Archer_Selected_3` (fx)
  - `objects/Units/Archer.lua`: `Archer_Selected_4` (fx)
  - `objects/Units/Archer.lua`: `Archer_Selected_5` (fx)
  - `objects/Units/Archer.lua`: `Archer_Selected_6` (fx)
  - `objects/Units/Archer.lua`: `Archer_Move_1` (fx)
  - `objects/Units/Archer.lua`: `Archer_Move_2` (fx)
  - `objects/Units/Archer.lua`: `Archer_Move_3` (fx)
  - `objects/Units/Archer.lua`: `Archer_Move_Inaccessible` (fx)
  - `objects/Units/Archer.lua`: `arrowshoot1 22k` (fx)
  - `objects/Units/Archer.lua`: `arrowbasic_01` (fx)
  - `objects/Units/Archer.lua`: `arrowbasic_02` (fx)
  - `objects/Units/Archer.lua`: `arrwdth_01` (fx)
  - `objects/Units/Archer.lua`: `arrwdth_02` (fx)
  - `objects/Units/Archer.lua`: `arrwdth_03` (fx)
  - `objects/Units/Archer.lua`: `arrwdth_04` (fx)
  - `objects/Units/Ballista.lua`: `ballistalaunch_01` (fx)
  - `objects/Units/Ballista.lua`: `ballistalaunch_02` (fx)
  - `objects/Units/Ballista.lua`: `ballistalaunch_03` (fx)
  - `objects/Units/Ballista.lua`: `baliscrank_01` (fx)
  - `objects/Units/Ballista.lua`: `baliscrank_02` (fx)
  - `objects/Units/Ballista.lua`: `baliscrank_03` (fx)
  - `objects/Units/BatteringRam.lua`: `ramhit_01` (fx)
  - `objects/Units/BatteringRam.lua`: `ramhit_02` (fx)
  - `objects/Units/BatteringRam.lua`: `ramhit_03` (fx)
  - `objects/Units/Catapult.lua`: `ca_fire1` (fx)
  - `objects/Units/Catapult.lua`: `ca_fire2` (fx)
  - `objects/Units/Catapult.lua`: `ca_fire3` (fx)
  - `objects/Units/Catapult.lua`: `ca_load1` (fx)
  - `objects/Units/Catapult.lua`: `ca_load2` (fx)
  - `objects/Units/Catapult.lua`: `ca_load3` (fx)
  - `objects/Units/Chicken.lua`: `chicflap_01` (fx)
  - `objects/Units/Chicken.lua`: `chicflap_02` (fx)
  - `objects/Units/Chicken.lua`: `chicflap_03` (fx)
  - `objects/Units/Chicken.lua`: `chicflap_04` (fx)
  - `objects/Units/Cow.lua`: `cow_slaughter` (fx)
  - `objects/Units/Cow.lua`: `cow_slaughter` (fx)
  - `objects/Units/Crossbowman.lua`: `Crossbowman_Selected_1` (fx)
  - `objects/Units/Crossbowman.lua`: `Crossbowman_Selected_2` (fx)
  - `objects/Units/Crossbowman.lua`: `Crossbowman_Selected_3` (fx)
  - `objects/Units/Crossbowman.lua`: `Crossbowman_Selected_4` (fx)
  - `objects/Units/Crossbowman.lua`: `Crossbowman_Selected_5` (fx)
  - `objects/Units/Crossbowman.lua`: `Crossbowman_Selected_6` (fx)
  - `objects/Units/Crossbowman.lua`: `Crossbowman_Move_1` (fx)
  - `objects/Units/Crossbowman.lua`: `Crossbowman_Move_2` (fx)
  - `objects/Units/Crossbowman.lua`: `Crossbowman_Move_3` (fx)
  - `objects/Units/Crossbowman.lua`: `Crossbowman_Move_Inaccessible` (fx)
  - `objects/Units/Crossbowman.lua`: `cbow_01` (fx)
  - `objects/Units/Crossbowman.lua`: `cbow_02` (fx)
  - `objects/Units/Crossbowman.lua`: `cbow_03` (fx)
  - `objects/Units/Crossbowman.lua`: `arrowhit4 22k` (fx)
  - `objects/Units/Crossbowman.lua`: `arrowstab_01` (fx)
  - `objects/Units/Crossbowman.lua`: `arrwdth_01` (fx)
  - `objects/Units/Crossbowman.lua`: `arrwdth_02` (fx)
  - `objects/Units/Crossbowman.lua`: `arrwdth_03` (fx)
  - `objects/Units/Crossbowman.lua`: `arrwdth_04` (fx)
  - `objects/Units/Deer.lua`: `arrowbasic_01` (fx)
  - `objects/Units/Deer.lua`: `arrowbasic_02` (fx)
  - `objects/Units/Deer.lua`: `deerfall_1` (fx)
  - `objects/Units/Digger.lua`: `Maceman_Selected_1` (fx)
  - `objects/Units/Digger.lua`: `Maceman_Selected_2` (fx)
  - `objects/Units/Digger.lua`: `Maceman_Selected_3` (fx)
  - `objects/Units/Digger.lua`: `Maceman_Move_1` (fx)
  - `objects/Units/Digger.lua`: `Maceman_Move_2` (fx)
  - `objects/Units/Digger.lua`: `Maceman_Move_3` (fx)
  - `objects/Units/Digger.lua`: `Maceman_Move_Inaccessible` (fx)
  - `objects/Units/Digger.lua`: `tunnel1` (fx)
  - `objects/Units/Digger.lua`: `tunnel2` (fx)
  - `objects/Units/Digger.lua`: `tunnel3` (fx)
  - `objects/Units/Digger.lua`: `tunnel4` (fx)
  - `objects/Units/Digger.lua`: `hit_01` (fx)
  - `objects/Units/Digger.lua`: `swdth_08` (fx)
  - `objects/Units/Digger.lua`: `swdth_09` (fx)
  - `objects/Units/Engineer.lua`: `Crossbowman_Selected_1` (fx)
  - `objects/Units/Engineer.lua`: `Crossbowman_Selected_2` (fx)
  - `objects/Units/Engineer.lua`: `Archer_Selected_1` (fx)
  - `objects/Units/Engineer.lua`: `Crossbowman_Move_1` (fx)
  - `objects/Units/Engineer.lua`: `Crossbowman_Move_2` (fx)
  - `objects/Units/Engineer.lua`: `Crossbowman_Move_3` (fx)
  - `objects/Units/Engineer.lua`: `Crossbowman_Move_Inaccessible` (fx)
  - `objects/Units/Engineer.lua`: `hit_01` (fx)
  - `objects/Units/Engineer.lua`: `swdth_04` (fx)
  - `objects/Units/Engineer.lua`: `swdth_05` (fx)
  - `objects/Units/Hunter.lua`: `arrowshoot1 22k` (fx)
  - `objects/Units/Hunter.lua`: `arrowbasic_01` (fx)
  - `objects/Units/Hunter.lua`: `arrowbasic_02` (fx)
  - `objects/Units/Knight.lua`: `Swordsman_Selected_1` (fx)
  - `objects/Units/Knight.lua`: `Swordsman_Selected_2` (fx)
  - `objects/Units/Knight.lua`: `Swordsman_Selected_3` (fx)
  - `objects/Units/Knight.lua`: `Swordsman_Selected_4` (fx)
  - `objects/Units/Knight.lua`: `Swordsman_Selected_5` (fx)
  - `objects/Units/Knight.lua`: `Swordsman_Selected_6` (fx)
  - `objects/Units/Knight.lua`: `Swordsman_Move_1` (fx)
  - `objects/Units/Knight.lua`: `Swordsman_Move_2` (fx)
  - `objects/Units/Knight.lua`: `Swordsman_Move_3` (fx)
  - `objects/Units/Knight.lua`: `Swordsman_Move_Inaccessible` (fx)
  - `objects/Units/Knight.lua`: `swordbasic_01` (fx)
  - `objects/Units/Knight.lua`: `swordbasic_02` (fx)
  - `objects/Units/Knight.lua`: `swclang1` (fx)
  - `objects/Units/Knight.lua`: `swclang2` (fx)
  - `objects/Units/Knight.lua`: `swclang3` (fx)
  - `objects/Units/Knight.lua`: `swhit1` (fx)
  - `objects/Units/Knight.lua`: `swhit3` (fx)
  - `objects/Units/Knight.lua`: `armycharge1` (fx)
  - `objects/Units/Knight.lua`: `armycharge2` (fx)
  - `objects/Units/Knight.lua`: `whinny_m_01` (fx)
  - `objects/Units/Knight.lua`: `whinny_s_02` (fx)
  - `objects/Units/Knight.lua`: `trot_mult_01` (fx)
  - `objects/Units/Knight.lua`: `trot_mult_02` (fx)
  - `objects/Units/Knight.lua`: `trot_sing_01` (fx)
  - `objects/Units/Knight.lua`: `horsedie_01` (fx)
  - `objects/Units/Knight.lua`: `horsedie_02` (fx)
  - `objects/Units/Knight.lua`: `horsedie_03` (fx)
  - `objects/Units/Knight.lua`: `swdth_01` (fx)
  - `objects/Units/Knight.lua`: `swdth_02` (fx)
  - `objects/Units/Knight.lua`: `swdth_03` (fx)
  - `objects/Units/Ladderman.lua`: `Spearman_Selected_1` (fx)
  - `objects/Units/Ladderman.lua`: `Spearman_Selected_2` (fx)
  - `objects/Units/Ladderman.lua`: `Spearman_Selected_3` (fx)
  - `objects/Units/Ladderman.lua`: `Spearman_Move_1` (fx)
  - `objects/Units/Ladderman.lua`: `Spearman_Move_2` (fx)
  - `objects/Units/Ladderman.lua`: `Spearman_Move_3` (fx)
  - `objects/Units/Ladderman.lua`: `Spearman_Move_Inaccessible` (fx)
  - `objects/Units/Ladderman.lua`: `ladder_01` (fx)
  - `objects/Units/Ladderman.lua`: `ladder_02` (fx)
  - `objects/Units/Ladderman.lua`: `ladder_03` (fx)
  - `objects/Units/Ladderman.lua`: `hit_01` (fx)
  - `objects/Units/Ladderman.lua`: `swdth_06` (fx)
  - `objects/Units/Ladderman.lua`: `swdth_07` (fx)
  - `objects/Units/Ladderman.lua`: `ladderbreak_01` (fx)
  - `objects/Units/Ladderman.lua`: `ladderbreak_02` (fx)
  - `objects/Units/Lord.lua`: `Swordsman_Selected_1` (fx)
  - `objects/Units/Lord.lua`: `Swordsman_Selected_2` (fx)
  - `objects/Units/Lord.lua`: `Swordsman_Selected_3` (fx)
  - `objects/Units/Lord.lua`: `Swordsman_Move_1` (fx)
  - `objects/Units/Lord.lua`: `Swordsman_Move_2` (fx)
  - `objects/Units/Lord.lua`: `Swordsman_Move_3` (fx)
  - `objects/Units/Lord.lua`: `Swordsman_Move_Inaccessible` (fx)
  - `objects/Units/Lord.lua`: `swclang4` (fx)
  - `objects/Units/Lord.lua`: `swclang5` (fx)
  - `objects/Units/Lord.lua`: `swhit8` (fx)
  - `objects/Units/Lord.lua`: `swhit9` (fx)
  - `objects/Units/Lord.lua`: `swhit11` (fx)
  - `objects/Units/Lord.lua`: `swhit15` (fx)
  - `objects/Units/Lord.lua`: `lorddie_01` (fx)
  - `objects/Units/Lord.lua`: `lorddie_01` (fx)
  - `objects/Units/Lord.lua`: `lorddie_01` (fx)
  - `objects/Units/Maceman.lua`: `Maceman_Selected_1` (fx)
  - `objects/Units/Maceman.lua`: `Maceman_Selected_2` (fx)
  - `objects/Units/Maceman.lua`: `Maceman_Selected_3` (fx)
  - `objects/Units/Maceman.lua`: `Maceman_Selected_4` (fx)
  - `objects/Units/Maceman.lua`: `Maceman_Selected_5` (fx)
  - `objects/Units/Maceman.lua`: `Maceman_Selected_6` (fx)
  - `objects/Units/Maceman.lua`: `Maceman_Move_1` (fx)
  - `objects/Units/Maceman.lua`: `Maceman_Move_2` (fx)
  - `objects/Units/Maceman.lua`: `Maceman_Move_3` (fx)
  - `objects/Units/Maceman.lua`: `Maceman_Move_Inaccessible` (fx)
  - `objects/Units/Maceman.lua`: `macebasic_01` (fx)
  - `objects/Units/Maceman.lua`: `macebasic_02` (fx)
  - `objects/Units/Maceman.lua`: `macebasic_03` (fx)
  - `objects/Units/Maceman.lua`: `clubdth_01` (fx)
  - `objects/Units/Maceman.lua`: `clubdth_02` (fx)
  - `objects/Units/Maceman.lua`: `clubdth_03` (fx)
  - `objects/Units/Mangonel.lua`: `ma_fire1` (fx)
  - `objects/Units/Mangonel.lua`: `ma_fire2` (fx)
  - `objects/Units/Mangonel.lua`: `ma_fire3` (fx)
  - `objects/Units/Mangonel.lua`: `ma_load1` (fx)
  - `objects/Units/Mangonel.lua`: `ma_load2` (fx)
  - `objects/Units/Mangonel.lua`: `ma_load3` (fx)
  - `objects/Units/Monk.lua`: `Pikeman_Selected_1` (fx)
  - `objects/Units/Monk.lua`: `Pikeman_Selected_2` (fx)
  - `objects/Units/Monk.lua`: `Pikeman_Selected_3` (fx)
  - `objects/Units/Monk.lua`: `Pikeman_Move_1` (fx)
  - `objects/Units/Monk.lua`: `Pikeman_Move_2` (fx)
  - `objects/Units/Monk.lua`: `Pikeman_Move_3` (fx)
  - `objects/Units/Monk.lua`: `Pikeman_Move_Inaccessible` (fx)
  - `objects/Units/Monk.lua`: `hit_01` (fx)
  - `objects/Units/Monk.lua`: `hit_02` (fx)
  - `objects/Units/Monk.lua`: `clubdth_04` (fx)
  - `objects/Units/Monk.lua`: `clubdth_05` (fx)
  - `objects/Units/Pikeman.lua`: `Pikeman_Selected_1` (fx)
  - `objects/Units/Pikeman.lua`: `Pikeman_Selected_2` (fx)
  - `objects/Units/Pikeman.lua`: `Pikeman_Selected_3` (fx)
  - `objects/Units/Pikeman.lua`: `Pikeman_Selected_4` (fx)
  - `objects/Units/Pikeman.lua`: `Pikeman_Selected_5` (fx)
  - `objects/Units/Pikeman.lua`: `Pikeman_Selected_6` (fx)
  - `objects/Units/Pikeman.lua`: `Pikeman_Move_1` (fx)
  - `objects/Units/Pikeman.lua`: `Pikeman_Move_2` (fx)
  - `objects/Units/Pikeman.lua`: `Pikeman_Move_3` (fx)
  - `objects/Units/Pikeman.lua`: `Pikeman_Move_Inaccessible` (fx)
  - `objects/Units/Pikeman.lua`: `pikebasic_01` (fx)
  - `objects/Units/Pikeman.lua`: `pikebasic_02` (fx)
  - `objects/Units/Pikeman.lua`: `speardth_04` (fx)
  - `objects/Units/Pikeman.lua`: `speardth_05` (fx)
  - `objects/Units/Pikeman.lua`: `speardth_06` (fx)
  - `objects/Units/SiegeEngine.lua`: `siegeroll1` (fx)
  - `objects/Units/SiegeEngine.lua`: `siegeroll2` (fx)
  - `objects/Units/SiegeEngine.lua`: `siegeroll3` (fx)
  - `objects/Units/SiegeEngine.lua`: `siegeroll4` (fx)
  - `objects/Units/SiegeEngine.lua`: `siegedie_1` (fx)
  - `objects/Units/SiegeEngine.lua`: `siegedie_2` (fx)
  - `objects/Units/SiegeEngine.lua`: `siegedie_3` (fx)
  - `objects/Units/SiegeTower.lua`: `woodhit_01` (fx)
  - `objects/Units/SiegeTower.lua`: `ramhit_01` (fx)
  - `objects/Units/SiegeTower.lua`: `ladder_04` (fx)
  - `objects/Units/SiegeTower.lua`: `ladder_04` (fx)
  - `objects/Units/Spearman.lua`: `Spearman_Selected_1` (fx)
  - `objects/Units/Spearman.lua`: `Spearman_Selected_2` (fx)
  - `objects/Units/Spearman.lua`: `Spearman_Selected_3` (fx)
  - `objects/Units/Spearman.lua`: `Spearman_Selected_4` (fx)
  - `objects/Units/Spearman.lua`: `Spearman_Selected_5` (fx)
  - `objects/Units/Spearman.lua`: `Spearman_Selected_6` (fx)
  - `objects/Units/Spearman.lua`: `Spearman_Move_1` (fx)
  - `objects/Units/Spearman.lua`: `Spearman_Move_2` (fx)
  - `objects/Units/Spearman.lua`: `Spearman_Move_3` (fx)
  - `objects/Units/Spearman.lua`: `Spearman_Move_Inaccessible` (fx)
  - `objects/Units/Spearman.lua`: `spearbasic_01` (fx)
  - `objects/Units/Spearman.lua`: `spearbasic_02` (fx)
  - `objects/Units/Spearman.lua`: `speardth_01` (fx)
  - `objects/Units/Spearman.lua`: `speardth_02` (fx)
  - `objects/Units/Spearman.lua`: `speardth_03` (fx)
  - `objects/Units/Swordsman.lua`: `Swordsman_Selected_1` (fx)
  - `objects/Units/Swordsman.lua`: `Swordsman_Selected_2` (fx)
  - `objects/Units/Swordsman.lua`: `Swordsman_Selected_3` (fx)
  - `objects/Units/Swordsman.lua`: `Swordsman_Selected_4` (fx)
  - `objects/Units/Swordsman.lua`: `Swordsman_Selected_5` (fx)
  - `objects/Units/Swordsman.lua`: `Swordsman_Selected_6` (fx)
  - `objects/Units/Swordsman.lua`: `Swordsman_Move_1` (fx)
  - `objects/Units/Swordsman.lua`: `Swordsman_Move_2` (fx)
  - `objects/Units/Swordsman.lua`: `Swordsman_Move_3` (fx)
  - `objects/Units/Swordsman.lua`: `Swordsman_Move_Inaccessible` (fx)
  - `objects/Units/Swordsman.lua`: `swordbasic_01` (fx)
  - `objects/Units/Swordsman.lua`: `swordbasic_02` (fx)
  - `objects/Units/Swordsman.lua`: `swdth_01` (fx)
  - `objects/Units/Swordsman.lua`: `swdth_02` (fx)
  - `objects/Units/Swordsman.lua`: `swdth_03` (fx)
  - `objects/Units/Trebuchet.lua`: `tr_fire1` (fx)
  - `objects/Units/Trebuchet.lua`: `tr_fire2` (fx)
  - `objects/Units/Trebuchet.lua`: `tr_fire3` (fx)
  - `objects/Units/Trebuchet.lua`: `tr_load1` (fx)
  - `objects/Units/Trebuchet.lua`: `tr_load2` (fx)
  - `objects/Units/Unit.lua`: `footstep_grass_1` (fx)
  - `objects/Units/Unit.lua`: `footstep_grass_2` (fx)
  - `objects/Units/Unit.lua`: `footstep_grass_3` (fx)
  - `objects/Units/Unit.lua`: `footstep_grass_4` (fx)
  - `objects/Units/Unit.lua`: `footstep_grass_5` (fx)
  - `objects/Units/Woodcutter.lua`: `chop1 22k` (fx)
  - `objects/Units/Woodcutter.lua`: `chop2 22k` (fx)
  - `objects/Units/Woodcutter.lua`: `chop3 22k` (fx)
  - `objects/Units/Woodcutter.lua`: `chop4 22k` (fx)
  - `objects/Units/Woodcutter.lua`: `wood_chop_1` (fx)
  - `objects/Units/Woodcutter.lua`: `wood_chop_2` (fx)
  - `objects/Units/Woodcutter.lua`: `wood_chop_3` (fx)
  - `states/game.lua`: `place_a_keep` (speech)
  - `states/start_menu.lua`: `General_Startgame` (speech)
  - `states/ui/ActionBar.lua`: `woodpush2` (fx)
  - `states/ui/ActionBar.lua`: `action_bar_rotate` (fx)
  - `states/ui/ActionBarButton.lua`: `woodrollover2` (fx)
  - `states/ui/ActionBarButton.lua`: `woodrollover3` (fx)
  - `states/ui/ActionBarButton.lua`: `woodrollover7` (fx)
  - `states/ui/ActionBarButton.lua`: `woodrollover8` (fx)
  - `states/ui/ActionBarButton.lua`: `metrollover3a` (fx)
  - `states/ui/ActionBarButton.lua`: `metrollover13` (fx)
  - `states/ui/ActionBarButton.lua`: `metrollover2` (fx)
  - `states/ui/ActionBarButton.lua`: `metrollover15` (fx)
  - `states/ui/ActionBarButton.lua`: `metrollover12` (fx)
  - `states/ui/ActionBarButton.lua`: `metrollover4` (fx)
  - `states/ui/ActionBarButton.lua`: `menusl_1` (fx)
  - `states/ui/ActionBarButton.lua`: `menusl_2` (fx)
  - `states/ui/ActionBarButton.lua`: `menusl_3` (fx)
  - `states/ui/ActionBarButton.lua`: `clickglove` (fx)
  - `states/ui/ActionBarButton.lua`: `shieldclick` (fx)
  - `states/ui/ActionBarButton.lua`: `button4 22k` (fx)
  - `states/ui/LoadListItem.lua`: `General_Loading` (speech)
  - `states/ui/barracks/units_recruitment.lua`: `weapons_needed` (speech)
  - `states/ui/barracks/units_recruitment.lua`: `recruits_needed` (speech)
  - `states/ui/barracks/units_recruitment.lua`: `weapons_needed` (speech)
  - `states/ui/construction/level_2_castle.lua`: `metpush7` (fx)
  - `states/ui/construction/level_2_farms.lua`: `metpush15` (fx)
  - `states/ui/construction/level_2_house.lua`: `metpush13` (fx)
  - `states/ui/construction/level_2_resource.lua`: `metpush12` (fx)
  - `states/ui/construction/level_2_shield.lua`: `metpush1` (fx)
  - `states/ui/construction/level_2_sickle.lua`: `metpush5` (fx)
  - `states/ui/construction/level_3_castleStone.lua`: `metpush15` (fx)
  - `states/ui/construction/level_3_castleStone.lua`: `metpush15` (fx)
  - `states/ui/construction/level_3_castleStone.lua`: `metpush15` (fx)
  - `states/ui/construction/level_3_castleWood.lua`: `metpush15` (fx)
  - `states/ui/construction/level_3_defenses.lua`: `metpush15` (fx)
  - `states/ui/construction/level_3_defenses.lua`: `metpush15` (fx)
  - `states/ui/construction/level_3_fear_buildings.lua`: `metpush13` (fx)
  - `states/ui/construction/level_3_fear_buildings.lua`: `metpush13` (fx)
  - `states/ui/construction/level_3_good_buildings.lua`: `metpush13` (fx)
  - `states/ui/construction/level_3_good_buildings.lua`: `metpush13` (fx)
  - `states/ui/construction/level_3_house.lua`: `metpush15` (fx)
  - `states/ui/economic/window.lua`: `General_Loading` (speech)
  - `states/ui/freebuild/window.lua`: `General_Loading` (speech)
  - `states/ui/guilds/guild_ui.lua`: `shieldrollover` (fx)
  - `states/ui/guilds/guild_ui.lua`: `shieldrollover` (fx)
  - `states/ui/guilds/guild_ui.lua`: `clickglove` (fx)
  - `states/ui/guilds/guild_ui.lua`: `clickglove` (fx)
  - `states/ui/market/market_trade.lua`: `shieldrollover` (fx)
  - `states/ui/market/market_trade.lua`: `shieldrollover` (fx)
  - `states/ui/market/market_trade.lua`: `menusl_1` (fx)
  - `states/ui/market/market_trade.lua`: `menusl_1` (fx)
  - `states/ui/market/market_trade.lua`: `shieldrollover` (fx)
  - `states/ui/market/market_trade.lua`: `shieldrollover` (fx)
  - `states/ui/market/market_trade.lua`: `menusl_2` (fx)
  - `states/ui/market/market_trade.lua`: `menusl_2` (fx)
  - `states/ui/market/market_trade.lua`: `menusl_3` (fx)
  - `states/ui/market/market_trade.lua`: `menusl_3` (fx)
  - `states/ui/market/market_trade.lua`: `drawbridge_control` (fx)
  - `states/ui/market/market_trade.lua`: `menusl_3` (fx)
  - `states/ui/market/market_trade.lua`: `menusl_3` (fx)
  - `states/ui/market/market_trade.lua`: `drawbridge_control` (fx)
  - `states/ui/market/market_trade.lua`: `not_enough_goods` (speech)
  - `states/ui/market/market_trade.lua`: `not_enough_goods` (speech)
  - `states/ui/pause/menu.lua`: `General_Saving` (speech)

## 8. Art & Audio Gap Audit ("What We Lack" vs. Complete Stronghold 1)

### P0 — Current Gameplay Gaps (Immediate Visual & UX Polish)

- [ ] **Fix broken unit animation quad mappings**: 11 of 12 `objects/Animations/*.lua` tables reference non-existent atlas quad names or out-of-range frame indices (e.g., `Pikeman.lua` references `pikemen_attack_1`/`pikemen_die` while the atlas has `pikemen_attack_high/medium/low` and `pikemen_die_arrow/spear/sword`; `Spearman.lua` has the same mismatch; `Engineer.lua` references `body_archer_walk_pitch` and frame 16 of 8-frame `body_siege_engineer_idle_1`; `Peasant.lua` references frames 6–14 of 5-frame `body_peasant_idle_3_*`).
- [x] **Dedicated UI Action Bar Icons for Placeholder/Fallback Buttons**: `wooden_stairs_ab.png`, `gallows_ab.png`, and `gibbet_ab.png` are generated and wired.
- [ ] **Closed-Gate Visual States**: Wire existing `body_gate_west`/`body_gate_north` (stone portcullis) and `wood_door_east`/`wood_door_south` (wooden gate doors) to replace `CLOSED_SHADOW = 0.65` tinting; **big gatehouses** (`large_stone_gate`, `large_wooden_gate`) may need custom wide portcullis/door overlays if single-door quads don't span the wider archway.
- [ ] **Building Damage, Burning & Rubble States**: Wire existing `stone_rubble_*`, `ruins_*`, `smoke_30_*`, and `*_destroyed` tower sprites; **missing art**: general multi-tile building fire/flame loops (only `anim_inn_fire` and `anim_boiled_oil_fire` exist) and damaged economic building overlays.
- [ ] **Knights & Stables Wiring**: Atlas sprites (`body_knight_*`, `body_horse`, `anim_stables_horse`) and UI assets (`stable_ab.png`, `barracks/knight_*.png`) already exist—only `objects/Animations/Knight.lua`, `objects/Units/Knight.lua`, and Knight voice lines are missing.
- [ ] **Fix broken audio & environment quad references**: `Blacksmith.lua` calls missing `_G.fx["bs_pour4"]` (only `bs_pour3` exists); `BirchTree.lua`, `DairyFarmer.lua`, and `Pitcher.lua` reference out-of-range/missing quad indices.

### P1 — Next Milestone (Siege, AI Lords & Deeper Military)

- [ ] **Siege Equipment Wiring & Missing UI Icons**: Atlas sprites exist for Catapult, Trebuchet, Ballista, Mangonel, Battering Ram, Siege Tower, Portable Shield, and Brazier, **but dedicated siege-construction action-bar icons** (`assets/ui/` has no siege camp / catapult / trebuchet / ram / siege tower buttons) are missing.
- [ ] **Boiling Oil, Moat & Pitch Ditch**: `anim_boiled_oil_*`, `oil_drop_type_*`, `pitch_tank`, and `drawbridge*` exist in the atlas, **but missing art**: dug moat water-trench tiles, ignitable pitch-ditch ground strips, and burning pitch flame loops.
- [ ] **AI Lord Portraits, Banners & Diplomacy UI**: Zero AI Lord portraits (Rat, Snake, Pig, Wolf equivalents), taunt/diplomacy message frames, or faction coat-of-arms crests exist in `assets/ui/`.
- [ ] **Enemy Faction Color Palettes / Team-Color Shaders**: Military sprites share a single packed atlas color; `colortables/` exists at repo root, but full team-color palette remapping for enemy units, banners (`flag_type_1..4`), and keeps needs art-pipeline/shader integration.
- [ ] **Non-Arrow Projectiles**: `assets/projectiles/arrows/` covers 144 arrow frames and `body_missile_*` has 55 unused atlas families—audit and wire crossbow bolts, flaming arrows, catapult boulders, diseased cows, and ballista bolts into `ArrowController`.

### P2 — Polish & Immersion

- [ ] **Missing Unit Voice Sets**: `sounds/fx.lua` registers Move/Selected/Inaccessible voice lines for 6 units (`Archer`, `Crossbowman`, `Maceman`, `Pikeman`, `Spearman`, `Swordsman`), but **no voice sets exist** for `Knight`, `Engineer`, `Ladderman`, `Digger`/Tunneler, `Monk`, or `Lord`.
- [ ] **Victory / Defeat & Campaign Screens**: No dedicated victory/defeat banners, heraldic summary screens, or campaign map artwork exist in `assets/ui/` or `assets/other/`.
- [ ] **Weather & Biome Ambience**: No rain/snow particle overlays or day/night lighting LUTs; wire the unused ambient SFX loops already in `sounds/fx/`.
- [ ] **Extra Decorations & Fear/Good UI Icons**: Atlas includes `anim_dungeon`, `anim_rack`, `anim_stake`, `anim_stocks`, `anim_ducking_stool`, `chopping_block_anim`, `graveyard`, `statues`, `shrines`, and `well`, all of which need dedicated `assets/ui/*_ab.png` construction icons.
