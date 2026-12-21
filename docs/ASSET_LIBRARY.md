# Stone Kingdoms — Asset Library & Art Gap Audit

> Generated deterministically by `python3 scripts/audit_assets.py`. Exhaustive machine-readable inventory with per-file `used_in` references lives in `docs/asset_manifest.json`.

## 1. Executive Summary

| Asset Domain | Total | Wired / Active | Partial | Unused / Unwired | Notes |
|---|---:|---:|---:|---:|---|
| **Atlas Quads (Unique)** | 38,181 | 19,974 | — | 18,207 | 38,466 assignments in `objects/object_quads.lua` (285 duplicate keys); 52.3% wired |
| **Sprite Families (Grouped)** | 1,036 | 468 | 5 | 563 | 45.7% wired/partial, 54.3% unused |
| **Unit Animation Tables** | 12 | 1 valid | 11 w/ broken refs | 0 | `objects/Animations/*.lua` |
| **UI Images (`assets/ui/`)** | 449 | 426 | — | 23 | 94.9% wired |
| **All Standalone Images** | 620 | 586 | — | 34 | UI (449) + arrows (144) + tiles (3) + other (8) + bitmap fonts (8) |
| **Fonts (`assets/fonts/*.ttf`)** | 25 | 5 | — | 20 | TrueType fonts |
| **SFX (`sounds/fx.lua`)** | 761 keys (701 disk) | 263 | — | 498 reg + 0 disk | 34.6% wired in gameplay (`fx_volume.lua` excluded); includes 60 unit voice keys |
| **Speech (`sounds/speech.lua`)** | 83 keys (137 clips × 7 langs) | 33 | — | 50 reg + 0 disk | 959 total `.ogg` files across `deu, eng, fra, ita, pol, por, rus` |
| **Music (`sounds/music.lua`)** | 31 tracks (35 disk) | 31 | — | 5 disk | Played via `sounds/music_playlist.lua` |

### Atlas Sprite Families by Category

| Category | Families | Total Quads | Wired | Partial | Unused |
|---|---:|---:|---:|---:|---:|
| **Units & Characters** | 284 | 22,507 | 121 | 5 | 158 |
| **Buildings & Economy** | 173 | 2,772 | 107 | 0 | 66 |
| **Fortifications** | 98 | 682 | 24 | 0 | 74 |
| **Siege & Military Props** | 50 | 2,800 | 4 | 0 | 46 |
| **Environment & Terrain** | 329 | 8,362 | 202 | 0 | 127 |
| **VFX & Projectiles** | 82 | 1,031 | 9 | 0 | 73 |
| **Misc / Uncategorized** | 20 | 27 | 1 | 0 | 19 |

## 2. Unit Animation Definitions (`objects/Animations/*.lua`)

| Unit Table | States | 8-Dir Coverage | Atlas Validation | Notes / Broken Quad Refs |
|---|---:|---|---|---|
| `Archer` | 7 | 2/6 dir states complete | Broken (5 states) | Missing quads in: `body_archer_attack_1`, `body_archer_attack_2`, `body_archer_idle`, `body_archer_walk_sword` (+1 more) |
| `Crossbowman` | 7 | 2/6 dir states complete | Broken (5 states) | Missing quads in: `body_crossbowman_attack_1`, `body_crossbowman_attack_2`, `body_crossbowman_idle`, `body_crossbowman_walk_sword` (+1 more) |
| `Digger` | 8 | 5/7 dir states complete | Broken (3 states) | Missing quads in: `body_tunnelor_idle_1`, `body_tunnelor_idle_2`, `body_tunnelor_die` |
| `Engineer` | 10 | 4/9 dir states complete | Broken (6 states) | Missing quads in: `body_siege_engineer_carry_pitch`, `body_siege_engineer_idle_1`, `body_siege_engineer_idle_2`, `body_siege_engineer_idle_stand` (+2 more) |
| `Ladderman` | 6 | 3/5 dir states complete | Broken (2 states) | Missing quads in: `body_ladder_bearer_idle_1`, `body_ladder_bearer_idle_2` |
| `Lord` | 7 | 6/6 dir states complete | Valid | All referenced quads exist in `object_quads.lua` |
| `Maceman` | 12 | 8/11 dir states complete | Broken (4 states) | Missing quads in: `body_maceman_idle_1`, `body_maceman_idle_2`, `body_maceman_misc`, `body_maceman_die` |
| `Monk` | 7 | 4/6 dir states complete | Broken (3 states) | Missing quads in: `body_fighting_monk_idle_1`, `body_fighting_monk_idle_2`, `body_fighting_monk_die` |
| `Peasant` | 6 | 0/6 dir states complete | Broken (1 states) | Missing quads in: `body_peasant_idle_3` |
| `Pikeman` | 7 | 2/6 dir states complete | Broken (5 states) | Missing quads in: `pikemen_attack_1`, `pikemen_attack_2`, `pikemen_idle`, `pikemen_walk_sword` (+1 more) |
| `Spearman` | 7 | 2/6 dir states complete | Broken (5 states) | Missing quads in: `spearman_attack_1`, `spearman_attack_2`, `spearman_idle`, `spearman_walk_sword` (+1 more) |
| `Swordsman` | 7 | 2/6 dir states complete | Broken (5 states) | Missing quads in: `body_swordsman_attack_1`, `body_swordsman_attack_2`, `body_swordsman_idle`, `body_swordsman_walk_sword` (+1 more) |

## 3. Atlas Sprite Inventory by Category

### 3.1 Units & Characters

| Unit / Character Group | Families | Quads | Status | Wired Families | Sample Unused Families |
|---|---:|---:|---|---|---|
| `body_archer` | 15 | 1,176 | Partial | 1/15 | `body_archer_climb`, `body_archer_die_arrow`, `body_archer_die_spear` (+11) |
| `body_armourer` | 6 | 448 | Partial | 4/6 | `body_armourer_die_arrow`, `body_armourer_die_sword` |
| `body_baker` | 6 | 453 | Partial | 4/6 | `body_baker_die_arrow`, `body_baker_die_sword` |
| `body_blacksmith` | 10 | 712 | Partial | 5/10 | `body_blacksmith_attack`, `body_blacksmith_die_arrow`, `body_blacksmith_die_spear` (+2) |
| `body_boy` | 4 | 656 | Unused | 0/4 | `body_boy_idle`, `body_boy_run`, `body_boy_throw_rocks` (+1) |
| `body_brewer` | 6 | 448 | Partial | 4/6 | `body_brewer_die_arrow`, `body_brewer_die_sword` |
| `body_crossbowman` | 10 | 680 | Partial | 2/10 | `body_crossbowman_die_arrow`, `body_crossbowman_die_spear`, `body_crossbowman_die_sword` (+5) |
| `body_drunkard` | 3 | 272 | Wired | 3/3 | — |
| `body_farmer` | 15 | 1,440 | Partial | 12/15 | `body_farmer_die_arrow`, `body_farmer_die_sword`, `body_farmer_pick_apple` |
| `body_fighting_monk` | 8 | 488 | Partial | 5/8 | `body_fighting_monk_die_arrow`, `body_fighting_monk_die_spear`, `body_fighting_monk_die_sword` |
| `body_fletcher` | 7 | 576 | Partial | 5/7 | `body_fletcher_die_arrow`, `body_fletcher_die_sword` |
| `body_girl` | 4 | 656 | Unused | 0/4 | `body_girl_idle`, `body_girl_run`, `body_girl_throw_rocks` (+1) |
| `body_healer` | 4 | 304 | Partial | 2/4 | `body_healer_die_arrow`, `body_healer_die_sword` |
| `body_hunter` | 12 | 1,144 | Partial | 7/12 | `body_hunter_die_arrow`, `body_hunter_die_spear`, `body_hunter_die_sword` (+2) |
| `body_innkeeper` | 7 | 376 | Partial | 4/7 | `body_innkeeper_die_arrow`, `body_innkeeper_die_spear`, `body_innkeeper_die_sword` |
| `body_iron_miner` | 4 | 304 | Partial | 2/4 | `body_iron_miner_die_arrow`, `body_iron_miner_die_spear` |
| `body_knight` | 13 | 1,072 | Unused | 0/13 | `body_knight_die`, `body_knight_die_2`, `body_knight_idle` (+10) |
| `body_ladder_bearer` | 8 | 320 | Partial | 5/8 | `body_ladder_bearer_die_arrow`, `body_ladder_bearer_die_spear`, `body_ladder_bearer_die_sword` |
| `body_lady` | 4 | 472 | Unused | 0/4 | `body_lady_die`, `body_lady_idle`, `body_lady_run` (+1) |
| `body_lord` | 6 | 764 | Wired | 6/6 | — |
| `body_maceman` | 13 | 952 | Partial | 10/13 | `body_maceman_die_arrow`, `body_maceman_die_arrow_spear`, `body_maceman_die_sword` |
| `body_man` | 2 | 312 | Unused | 0/2 | `body_man_burning_dying`, `body_man_burning_run` |
| `body_miller` | 6 | 444 | Partial | 3/6 | `body_miller_die_arrow`, `body_miller_idle`, `body_miller_sword` |
| `body_mother` | 4 | 288 | Unused | 0/4 | `body_mother_idle_1`, `body_mother_idle_2`, `body_mother_run` (+1) |
| `body_peasant` | 8 | 464 | Partial | 5/8 | `body_peasant_die_arrow`, `body_peasant_die_spear`, `body_peasant_die_sword` |
| `body_pitch_worker` | 5 | 296 | Partial | 3/5 | `body_pitch_worker_die_arrow`, `body_pitch_worker_die_sword` |
| `body_poleturner` | 9 | 728 | Partial | 5/9 | `body_poleturner_die_arrow`, `body_poleturner_die_spear`, `body_poleturner_die_sword` (+1) |
| `body_priest` | 5 | 320 | Partial | 3/5 | `body_priest_die_spear`, `body_priest_die_sword` |
| `body_siege_engineer` | 10 | 700 | Partial | 6/10 | `body_siege_engineer_die_arrow`, `body_siege_engineer_die_spear`, `body_siege_engineer_die_sword` (+1) |
| `body_spearman` | 1 | 64 | Unused | 0/1 | `body_spearman_attack_ladder` |
| `body_stonemason` | 5 | 440 | Partial | 2/5 | `body_stonemason_attack`, `body_stonemason_die_arrow`, `body_stonemason_die_sword` |
| `body_swordsman` | 9 | 680 | Partial | 4/9 | `body_swordsman_die_arrow`, `body_swordsman_die_spear`, `body_swordsman_die_sword` (+2) |
| `body_tanner` | 8 | 536 | Unused | 0/8 | `body_tanner_attack`, `body_tanner_die_arrow`, `body_tanner_die_spear` (+5) |
| `body_trader` | 2 | 256 | Unused | 0/2 | `body_trader_run`, `body_trader_walk` |
| `body_tunnelor` | 9 | 584 | Partial | 6/9 | `body_tunnelor_die_arrow`, `body_tunnelor_die_spear`, `body_tunnelor_die_sword` |
| `body_woodcutter` | 11 | 1,032 | Partial | 5/11 | `body_woodcutter_chop`, `body_woodcutter_die_arrow`, `body_woodcutter_die_sword` (+3) |
| `pikemen` | 10 | 602 | Partial | 2/10 | `pikemen_attack_high`, `pikemen_attack_low`, `pikemen_attack_medium` (+5) |
| `spearman` | 15 | 1,048 | Partial | 1/15 | `spearman_attack_6framer`, `spearman_attack_high`, `spearman_attack_low` (+11) |

### 3.2 Fortifications (Walls, Gates, Towers, Stairs, Battlements, Castles)

| Sprite Family | Frames / Dirs | Dimensions (px) | Offsets | Status |
|---|---|---|---|---|
| `doors_bits` | 16 | 30×66–110 | No | Wired |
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
| `small_stone_castle` | 2 | 222×137–234 | No | Wired |
| `small_stone_gate` | 2 | 158×234 | No | Wired |
| `small_tower` | 2 | 126×216–238 | No | Wired |
| `small_wooden_castle` | 4 | 222×127–205 | No | Wired |
| `tile_buildings_stone_wall_crenelated_empty` | 4 | 30×117 | No | Wired |
| `tile_buildings_stone_wall_full` | 3 | 30×97 | No | Wired |
| `tile_buildings_wood_wall` | 4 | 30×112–128 | No | Wired |
| `tile_destroyed_stone` | 32 | 30×25–38 | No | Wired |
| `tile_land3_stair_stone` | 5 | 30×19–28 | No | Wired |
| `tile_land3_wood_stairs` | 5 | 30×21–32 | No | Wired |
| `wood_tower` | 1 | 62×99 | No | Wired |
| `wood_wall_walkable` | 1 | 30×84 | No | Wired |
| `wooden_gate` | 2 | 94×140–147 | No | Wired |
| `Halftower1-1` | 1 | 158×257 | No | Unused |
| `Halftower1-2` | 1 | 135×256 | No | Unused |
| `Halftower1-3` | 1 | 158×258 | No | Unused |
| `Halftower1-4` | 1 | 156×258 | No | Unused |
| `arc` | 1/dir × 2d (2) | 126×131–138 | No | Unused |
| `big_arc` | 1/dir × 2d (2) | 125–126×193–197 | No | Unused |
| `body_gate` | 6/dir × 2d (12) | 23×23–71 | Yes | Unused |
| `castle_anim_bits` | 17 | 15–58×10–60 | No | Unused |
| `castle_crowns` | 4 | 190–332×85–128 | No | Unused |
| `castle_flatties` | 6 | 30×16 | No | Unused |
| `crenulated_wall_pieces` | 27 | 30×19–46 | No | Unused |
| `diagonal_crenulated_wall_pieces` | 12 | 30×34–52 | No | Unused |
| `diagonal_walls` | 28 | 32×99–130 | No | Unused |
| `diagonal_walls_damaged` | 28 | 32×50–130 | No | Unused |
| `drawbridge` | 4–8/dir × 4d (32) | 26–158×70–173 | Yes | Unused |
| `drawbridge_chain` | 4 | 75–76×54–125 | No | Unused |
| `drawbridge_moats` | 4 | 158×88–89 | No | Unused |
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
| `ruins_1x1` | 28 | 30×16–47 | No | Unused |
| `ruins_2x2` | 6 | 62×40–66 | No | Unused |
| `ruins_3x3` | 3 | 126×100–109 | No | Unused |
| `small_gate` | 2 | 78×99 | No | Unused |
| `small_stone_gate_fancy` | 2 | 158×234 | No | Unused |
| `small_tower_flattie` | 1 | 126×89 | No | Unused |
| `stone_east_gate_1` | 2 | 16×108–109 | No | Unused |
| `stone_east_gate_2` | 2 | 16×98 | No | Unused |
| `stone_flatties_tile_land` | 16 | 30×17 | No | Unused |
| `stone_lookout_tower` | 1 | 94×359 | No | Unused |
| `stone_lookout_tower_destroyed` | 1 | 94×199 | No | Unused |
| `stone_rubble_` | 9 | 30×28–38 | No | Unused |
| `stone_rubble_1` | 16 | 30×25–38 | No | Unused |
| `stone_rubble_3` | 16 | 30×25–38 | No | Unused |
| `stone_small_gate` | 2/dir × 2d (4) | 16×78–79 | No | Unused |
| `stone_south_gate_1` | 2 | 16×108–109 | No | Unused |
| `stone_south_gate_2` | 2 | 16×99 | No | Unused |
| `tile_buildings_stone_wall_crenelated_red` | 1 | 30×117 | No | Unused |
| `tile_buildings_stone_wall_empty` | 9 | 30×35–97 | No | Unused |
| `tile_buildings_stone_wall_red` | 1 | 30×97 | No | Unused |
| `tile_land3_crenelation_2` | 13 | 30×34–52 | No | Unused |
| `tile_land3_destroyed_wall` | 9 | 30×28–38 | No | Unused |
| `tile_land3_wood_wall_tips` | 8 | 30×33–48 | No | Unused |
| `tile_walls_stone` | 63 | 30×179 | No | Unused |
| `tile_walls_stone_iso` | 63 | 30×194 | No | Unused |
| `tile_walls_wood` | 9 | 30×68–80 | No | Unused |
| `tile_walls_wood_iso` | 8 | 30×95 | No | Unused |
| `tower_crowns` | 4 | 91–166×50–76 | No | Unused |
| `wall_crenelations_tile_land3` | 21 | 30×26–46 | No | Unused |
| `wood_and_stone_lookout` | 1 | 94×359 | No | Unused |
| `wood_and_stone_lookout_destroyed` | 1 | 94×104 | No | Unused |
| `wood_door` | 1/dir × 2d (2) | 30–33×59–61 | No | Unused |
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
| `barracks_pole_actual` | 1 | 30×109 | No | Wired |
| `barracks_target_actual` | 1 | 30×61 | No | Wired |
| `barracks_trainer_actual` | 1 | 30×43 | No | Wired |
| `siege_building` | 2 | 158×139–143 | No | Wired |
| `anim_boiled_oil_fill` | 32 | 49×66 | Yes | Unused |
| `anim_boiled_oil_ladder` | 29 | 21–29×70–76 | Yes | Unused |
| `anim_boiled_oil_pot` | 61 | 53–87×48–59 | Yes | Unused |
| `anim_killing_pits` | 32 | 18–39×16–34 | Yes | Unused |
| `anim_shields` | 16 | 45×48 | Yes | Unused |
| `anim_tunnels_dig` | 16 | 77×57–70 | Yes | Unused |
| `anim_tunnels_work` | 16 | 77×56–58 | Yes | Unused |
| `archery_target` | 1 | 23×39 | No | Unused |
| `body_ballista_destroyed` | 1/dir × 8d (8) | 83–91×43–59 | Yes | Unused |
| `body_ballista_engineers` | 21/dir × 8d (168) | 22–65×42–65 | Yes | Unused |
| `body_ballista_fire` | 8/dir × 8d (64) | 73–83×62–90 | Yes | Unused |
| `body_ballista_load` | 8/dir × 8d (64) | 73–89×62–90 | Yes | Unused |
| `body_ballista_rotate` | 5/dir × 8d (40) | 75–106×62–97 | Yes | Unused |
| `body_brazier` | 8 | 22×35–37 | Yes | Unused |
| `body_catapult_destroyed` | 1/dir × 8d (8) | 80–115×46–66 | Yes | Unused |
| `body_catapult_fire` | 28/dir × 8d (224) | 58–119×54–102 | Yes | Unused |
| `body_catapult_fire_engineers` | 28/dir × 8d (224) | 27–95×41–88 | Yes | Unused |
| `body_catapult_move` | 16/dir × 8d (128) | 59–108×86–103 | Yes | Unused |
| `body_catapult_move_engineers` | 16/dir × 8d (128) | 26–86×34–66 | Yes | Unused |
| `body_mangonel_destroyed` | 1/dir × 8d (8) | 76–107×41–63 | Yes | Unused |
| `body_mangonel_fire` | 10/dir × 8d (80) | 49–106×63–129 | Yes | Unused |
| `body_mangonel_load` | 20/dir × 8d (160) | 49–92×50–82 | Yes | Unused |
| `body_mangonel_loadfire_engineers` | 30/dir × 8d (240) | 27–95×41–88 | Yes | Unused |
| `body_ram_anim` | 16/dir × 8d (128) | 36–119×45–74 | Yes | Unused |
| `body_ram_body` | 1/dir × 8d (8) | 64–107×75–102 | Yes | Unused |
| `body_ram_destroyed` | 2 | 117×69 | Yes | Unused |
| `body_ram_move` | 8/dir × 8d (64) | 60–118×52–66 | Yes | Unused |
| `body_ram_wheels` | 1/dir × 8d (8) | 61–111×43–58 | Yes | Unused |
| `body_shield_destroyed` | 1 | 92×46 | Yes | Unused |
| `body_shield_unmanned` | 1/dir × 8d (8) | 33–64×71–84 | Yes | Unused |
| `body_shield_walk` | 16/dir × 8d (128) | 30–66×74–89 | Yes | Unused |
| `body_tent` | 3 | 79×91–108 | Yes | Unused |
| `body_tower_bottom_move` | 8/dir × 8d (64) | 98–142×47–74 | Yes | Unused |
| `body_tower_misc` | 4 | 16–54×39–61 | Yes | Unused |
| `body_tower_top` | 1/dir × 8d (8) | 101–139×179–200 | Yes | Unused |
| `body_tower_top_destroyed` | 1 | 141×124 | Yes | Unused |
| `body_tower_top_door` | 1/dir × 8d (8) | 4–70×35–69 | Yes | Unused |
| `body_tower_top_door_open` | 1/dir × 4d (4) | 76×38–39 | Yes | Unused |
| `body_trebuchet_bottom` | 1/dir × 8d (8) | 94–115×92–102 | Yes | Unused |
| `body_trebuchet_destroyed` | 1/dir × 8d (8) | 140–159×88–127 | Yes | Unused |
| `body_trebuchet_loadfire` | 35/dir × 8d (280) | 63–183×81–219 | Yes | Unused |
| `body_trebuchet_loadfire_engineers` | 35/dir × 8d (280) | 35–84×46–77 | Yes | Unused |
| `burning_stake` | 1 | 94×118 | No | Unused |
| `melee_target` | 1 | 29×31 | No | Unused |
| `pitch_tank` | 1 | 126×117 | No | Unused |
| `wolf_cage` | 22 | 54–94×37–72 | Yes | Unused |

### 3.4 Buildings & Economy

Total: **173 families** (107 wired/partial, 66 unused).

#### Unused Buildings & Economy Families

| Sprite Family | Frames / Dirs | Dimensions (px) | Offsets | Status |
|---|---|---|---|---|
| `anim_brewer_wall` | 16 | 21×18 | Yes | Unused |
| `anim_ducking_stool` | 10 | 116–117×88–97 | Yes | Unused |
| `anim_dungeon` | 13 | 78–105×76–93 | Yes | Unused |
| `anim_flag_small` | 32 | 15–22×24 | Yes | Unused |
| `anim_iron_miner_wait` | 16 | 45–61×48–51 | Yes | Unused |
| `anim_market` | 18 | 22–38×45–47 | Yes | Unused |
| `anim_rack` | 21 | 86–89×52–54 | Yes | Unused |
| `anim_stables_horse` | 37 | 33–41×23–28 | Yes | Unused |
| `anim_stables_horse_2` | 1 | 24×29 | Yes | Unused |
| `anim_stables_misc` | 4 | 26–51×45–72 | Yes | Unused |
| `anim_stake` | 20 | 54–58×82 | Yes | Unused |
| `anim_stocks` | 7 | 43×21 | Yes | Unused |
| `anim_tanner_1` | 25 | 29–31×28–40 | Yes | Unused |
| `anim_tanner_2` | 26 | 42–44×29–34 | Yes | Unused |
| `anim_tanner_3` | 25 | 23–48×45–70 | Yes | Unused |
| `anim_tunnelors_guild` | 6 | 49×39 | Yes | Unused |
| `armory_wooden_inside` | 1 | 126×150 | No | Unused |
| `armory_wooden_outside` | 1 | 126×150 | No | Unused |
| `chopping_block` | 1 | 94×75 | No | Unused |
| `chopping_block_anim` | 21 | 53–66×65–71 | Yes | Unused |
| `dungeon_closed` | 1 | 158×105 | No | Unused |
| `dungeon_open` | 1 | 158×105 | No | Unused |
| `dunking_stool` | 1 | 158×109 | No | Unused |
| `empty_rack` | 1 | 62×60 | No | Unused |
| `empty_stockpile` | 1 | 62×34 | No | Unused |
| `flag_type_1` | 32 | 10–37×47 | Yes | Unused |
| `flag_type_2` | 32 | 17–39×73–75 | Yes | Unused |
| `flag_type_3` | 32 | 9–21×53 | Yes | Unused |
| `flag_type_4` | 32 | 20×52 | Yes | Unused |
| `gallows` | 2 | 62×134 | No | Unused |
| `gibbit` | 1 | 62×134 | No | Unused |
| `goods_cart` | 1 | 126×72 | No | Unused |
| `graveyard` | 7 | 62×48–92 | No | Unused |
| `head_on_stick` | 7 | 8–16×28–43 | No | Unused |
| `iron_mine_inferior` | 1 | 126×108 | No | Unused |
| `manor` | 3 | 126×238 | No | Unused |
| `market_empty` | 1 | 158×176 | No | Unused |
| `mine` | 1 | 126×64 | No | Unused |
| `mine_anim` | 5 | 42×33 | No | Unused |
| `pitch_animation` | 128 | 30×16 | No | Unused |
| `shrines` | 2 | 62×48–65 | No | Unused |
| `single_stone_piece_tile` | 1 | 30×20 | No | Unused |
| `small_stone_pieces` | 4 | 30×25–27 | No | Unused |
| `small_town_home` | 1 | 126×238 | No | Unused |
| `stack_of_goods_big` | 1 | 94×61 | No | Unused |
| `stacks_of_goods_small` | 3 | 62×35–44 | No | Unused |
| `statue_nordic` | 4 | 62×63–86 | No | Unused |
| `statues` | 3 | 62×76–81 | No | Unused |
| `stockpile_base` | 1 | 62×34 | No | Unused |
| `stocks` | 1 | 94×54 | No | Unused |
| `stretching_rack` | 1 | 94×71 | No | Unused |
| `tanner_workshop` | 18 | 126×107–140 | No | Unused |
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
| `well` | 1 | 94×81 | No | Unused |
| `windmill_base` | 1 | 94×119 | No | Unused |
| `wood_logs` | 3 | 34×26 | No | Unused |
| `wood_planks` | 3 | 31×23 | No | Unused |

<details><summary>Wired / Partial Buildings & Economy Families (107 families)</summary>

| Sprite Family | Frames / Dirs | Dimensions (px) | Status |
|---|---|---|---|
| `anim_baker` | 64 | 18–36×25–37 | Wired |
| `anim_baker_bread` | 4 | 11×6–16 | Wired |
| `anim_brewer` | 48 | 40–42×35–47 | Wired |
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
| `church_large` | 1 | 414×402 | Wired |
| `church_medium` | 1 | 286×293 | Wired |
| `church_small` | 1 | 190×181 | Wired |
| `crossbow_goods` | 16 | 56×54 | Wired |
| `dairy_farm_anim_babycow` | 24 | 34–41×29 | Wired |
| `dairy_farm_anim_cheese_ferment` | 8 | 14–18×8–15 | Wired |
| `dairy_farm_anim_cowhead` | 16 | 37×29 | Wired |
| `dairy_farm_anim_mil` | 31 | 36–37×35–41 | Wired |
| `farm` | 4 | 94×101–125 | Wired |
| `fletcher_bow` | 36 | 50–61×30–34 | Wired |
| `fletcher_crossbow` | 36 | 45–55×29–36 | Wired |
| `fletcher_workshop` | 18 | 126×112–144 | Wired |
| `flour_stockpile` | 32 | 62×34–47 | Wired |
| `granary` | 2 | 126×142 | Wired |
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
| `small_stone_stack` | 2 | 35×24 | Wired |
| `spear_goods` | 16 | 55×72 | Wired |
| `stable` | 1 | 190×155 | Wired |
| `stockpile` | 1 | 158×92 | Wired |
| `stone_oax_base` | 9 | 62×59 | Wired |
| `stone_quarry` | 1 | 190×214 | Wired |
| `stone_stockpile` | 48 | 62×41–79 | Wired |
| `sword_goods` | 16 | 62×66 | Wired |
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
| `wheat_stockpile` | 32 | 62×45–67 | Wired |
| `windmill_whole` | 1 | 94×243 | Wired |
| `wood_stockpile` | 48 | 62×34–57 | Wired |
| `woodcutter_hut` | 1 | 94×80 | Wired |

</details>

### 3.5 Environment & Terrain (Terrain, Trees, Rocks, Water, Animals)

| Sub-Group | Families | Quads | Wired/Partial | Unused | Notable Unused Families |
|---|---:|---:|---:|---:|---|
| **Animals & Wildlife** | 116 | 5,344 | 33 | 83 | `baddies`, `body_animal_burning_big`, `body_animal_burning_small`, `body_bear_attack`, `body_bear_die_arrow` (+78) |
| **Ground & Grass Tiles** | 61 | 385 | 60 | 1 | `Cobble_road` |
| **Hills, Mountains & Slopes** | 64 | 1,305 | 50 | 14 | `building_slopes`, `mountain_grass_c_1x1`, `mountain_grass_c_1x1_light_1`, `mountain_grass_c_1x1_light_2`, `mountain_grass_c_1x1_light_3` (+9) |
| **Rocks, Cliffs & Ore** | 7 | 131 | 5 | 2 | `rocks_1tile`, `tile_land3_small_rocks` |
| **Trees & Flora** | 46 | 697 | 40 | 6 | `shrub_1`, `shrub_2`, `tree_apple_bloom`, `tree_apple_no_leaves`, `tree_apple_trunk` (+1) |
| **Water, Lakes & Swamps** | 35 | 500 | 14 | 21 | `sea`, `sea_misc`, `sea_splash`, `sea_wave`, `tile_lake_border` (+16) |

### 3.6 VFX & Projectiles

Total: **82 atlas families** (+ 144 standalone arrow PNGs in `assets/projectiles/arrows/`).

| Sprite Family | Frames / Dirs | Dimensions (px) | Status |
|---|---|---|---|
| `anim_inn_fire` | 16 | 50×34 | Wired |
| `anim_iron_miner_chimney_glow` | 8 | 23×14 | Wired |
| `anim_iron_miner_glow` | 8 | 34–39×19–39 | Wired |
| `anim_iron_miner_smoke` | 28 | 29–70×26–66 | Wired |
| `float_circle_green` | 51 | 40×23 | Wired |
| `float_circle_red` | 51 | 40×23 | Wired |
| `float_inaccessible` | 16 | 34×33 | Wired |
| `sleep_float` | 8 | 100×100 | Wired |
| `smoke_30_loop` | 16 | 13–25×17–20 | Wired |
| `anim_boiled_oil_fire` | 16 | 56×31 | Unused |
| `anim_whitecaps` | 32 | 9–13×5–6 | Unused |
| `bloody_battlefield` | 16 | 30×16–21 | Unused |
| `body_missile_2_arrow_1` | 9 | 15–28×7–37 | Unused |
| `body_missile_2_arrow_10` | 9 | 19–37×4–34 | Unused |
| `body_missile_2_arrow_11` | 9 | 21–40×5–30 | Unused |
| `body_missile_2_arrow_12` | 9 | 21–37×7–34 | Unused |
| `body_missile_2_arrow_13` | 9 | 16–28×6–37 | Unused |
| `body_missile_2_arrow_14` | 9 | 9–16×6–39 | Unused |
| `body_missile_2_arrow_15` | 9 | 2–5×4–39 | Unused |
| `body_missile_2_arrow_16` | 9 | 10–17×6–39 | Unused |
| `body_missile_2_arrow_2` | 9 | 18–37×6–34 | Unused |
| `body_missile_2_arrow_3` | 9 | 21–40×5–31 | Unused |
| `body_missile_2_arrow_4` | 9 | 21–37×6–33 | Unused |
| `body_missile_2_arrow_5` | 9 | 16–28×8–37 | Unused |
| `body_missile_2_arrow_6` | 9 | 9–16×4–39 | Unused |
| `body_missile_2_arrow_7` | 9 | 2–5×4–39 | Unused |
| `body_missile_2_arrow_8` | 9 | 10–17×4–39 | Unused |
| `body_missile_2_arrow_9` | 9 | 16–29×7–37 | Unused |
| `body_missile_arrow_1` | 9 | 11–19×6–25 | Unused |
| `body_missile_arrow_10` | 9 | 12–24×3–22 | Unused |
| `body_missile_arrow_11` | 9 | 14–26×3–20 | Unused |
| `body_missile_arrow_12` | 9 | 13–24×4–22 | Unused |
| `body_missile_arrow_13` | 9 | 10–19×5–24 | Unused |
| `body_missile_arrow_14` | 9 | 7–10×3–26 | Unused |
| `body_missile_arrow_15` | 9 | 4–5×2–26 | Unused |
| `body_missile_arrow_16` | 9 | 8–12×4–26 | Unused |
| `body_missile_arrow_2` | 9 | 12–25×5–22 | Unused |
| `body_missile_arrow_3` | 9 | 14–26×5–20 | Unused |
| `body_missile_arrow_4` | 9 | 13–24×4–23 | Unused |
| `body_missile_arrow_5` | 9 | 10–19×6–25 | Unused |
| `body_missile_arrow_6` | 9 | 6–11×3–26 | Unused |
| `body_missile_arrow_7` | 9 | 4–5×2–26 | Unused |
| `body_missile_arrow_8` | 9 | 8–12×3–26 | Unused |
| `body_missile_arrow_9` | 9 | 11–20×5–25 | Unused |
| `body_missile_cow_flying` | 12 | 48–86×34–56 | Unused |
| `body_missile_cow_landing` | 5 | 83–90×43–50 | Unused |
| `body_missile_cow_shadow` | 7 | 49–87×24–43 | Unused |
| `body_missile_fire_arrow_1` | 9 | 12–21×8–26 | Unused |
| `body_missile_fire_arrow_10` | 9 | 14–26×6–24 | Unused |
| `body_missile_fire_arrow_11` | 9 | 15–27×6–21 | Unused |
| `body_missile_fire_arrow_12` | 9 | 14–25×6–23 | Unused |
| `body_missile_fire_arrow_13` | 9 | 12–21×7–25 | Unused |
| `body_missile_fire_arrow_14` | 9 | 8–14×7–27 | Unused |
| `body_missile_fire_arrow_15` | 9 | 5×9–27 | Unused |
| `body_missile_fire_arrow_16` | 9 | 9–13×7–27 | Unused |
| `body_missile_fire_arrow_2` | 9 | 14–25×6–24 | Unused |
| `body_missile_fire_arrow_3` | 9 | 16–26×7–21 | Unused |
| `body_missile_fire_arrow_4` | 9 | 15–25×6–24 | Unused |
| `body_missile_fire_arrow_5` | 9 | 13–20×7–25 | Unused |
| `body_missile_fire_arrow_6` | 9 | 9–13×6–26 | Unused |
| `body_missile_fire_arrow_7` | 9 | 5–6×9–26 | Unused |
| `body_missile_fire_arrow_8` | 9 | 9–14×7–26 | Unused |
| `body_missile_fire_arrow_9` | 9 | 12–21×7–25 | Unused |
| `body_missile_stone_big` | 8 | 16–19×17–18 | Unused |
| `body_missile_stone_medium` | 8 | 14–17×15–18 | Unused |
| `body_missile_stone_shadow` | 16 | 1–15×1–15 | Unused |
| `body_missile_stone_small` | 8 | 8×7–9 | Unused |
| `body_splash` | 24 | 2–34×1–16 | Unused |
| `float_pop_circ_green` | 51 | 40×23 | Unused |
| `float_pop_circ_red` | 50 | 40×23 | Unused |
| `mini_cross` | 1 | 13×9 | Unused |
| `mini_dig` | 1 | 11×11 | Unused |
| `mini_green` | 1 | 14×7 | Unused |
| `mini_red` | 1 | 14×7 | Unused |
| `oil_drop_type_1` | 16 | 10–49×16–71 | Unused |
| `oil_drop_type_2` | 16 | 8–24×14–70 | Unused |
| `rock_chips` | 16 | 1–7×1–8 | Unused |
| `smoke_30_puff` | 16 | 5–14×5–13 | Unused |
| `tile_lake_unused_splash` | 36 | 30×16–37 | Unused |
| `tile_lake_waterfall_anim` | 16 | 30×21–24 | Unused |
| `tile_lake_wave_clash` | 8 | 30×16–19 | Unused |
| `wood_chips` | 16 | 3–5×2–5 | Unused |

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
| `fonts` | 33 | 13 | 20 | `Geologica-Black.ttf`, `Geologica-ExtraBold.ttf`, `Geologica-ExtraLight.ttf`, `Geologica-Light.ttf` (+16) |
| `other` | 9 | 4 | 5 | `generated_missing_sprites_sheet.png`, `icon.png`, `screenshot_1.jpg`, `screenshot_2.png` (+1) |
| `projectiles/arrows` | 144 | 144 | 0 | — |
| `tiles` | 4 | 2 | 2 | `LICENSE`, `image_strip.png` |
| `tiles/generated` | 5 | 0 | 5 | `building_fire_loop_1.png`, `building_fire_loop_2.png`, `large_portcullis_closed.png`, `moat_trench_tile.png` (+1) |
| `ui` | 141 | 132 | 9 | `action_bar_background.png`, `action_bar_house.pdn`, `action_bar_stockpile.png`, `action_topbar_end.png` (+5) |
| `ui/armoury` | 16 | 16 | 0 | — |
| `ui/barracks` | 34 | 34 | 0 | — |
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
| `ui/scribe` | 12 | 12 | 0 | — |
| `ui/siege` | 4 | 0 | 4 | `siege_catapult_ab.png`, `siege_ram_ab.png`, `siege_tower_ab.png`, `siege_trebuchet_ab.png` |
| `ui/unit_control` | 1 | 1 | 0 | — |
| `ui/unit_ui` | 76 | 76 | 0 | — |
| `ui/workshops` | 16 | 14 | 2 | `emptyButton.png`, `emptyButtonPressed.png` |

## 5. Audio Inventory (`sounds/**`)

| Audio Category | Registered Keys / Tracks | Wired in Gameplay | Registered but Unused |
|---|---:|---:|---:|
| **Ambience & Environment** | 62 | 13 | 49 |
| **Combat** | 238 | 43 | 195 |
| **Construction & Destruction** | 34 | 24 | 10 |
| **Gates & Fortifications** | 16 | 1 | 15 |
| **Music** | 31 | 31 | 0 |
| **Other / Economy** | 334 | 112 | 222 |
| **Scribe & Advisor Speech** | 83 | 33 | 50 |
| **UI** | 17 | 10 | 7 |
| **Unit Voice Lines** | 60 | 60 | 0 |

- **Unregistered files on disk**: `0` in `sounds/fx/`, `0` unique speech clips in `sounds/speech/<lang>/`, `5` in `sounds/music/`.

## 6. High-Value Unused Assets ("Free Wins" — Ready to Wire)

These assets **already exist in the atlas or on disk** (often with full 8-direction animations and `quad_offset.lua` entries) and require **zero new art** to wire into gameplay:

1. **Knights & Stables (`body_knight_*`, `body_horse`, `anim_stables_*`)**: 13 unused families, 1,072 quads + `body_horse` + `anim_stables_horse` (37 frames). `Stable` and `Knight` are currently gated as "Coming soon" only because Lua unit/animation files aren't written yet—the sprites and UI buttons (`stable_ab.png`, `barracks/knight_*.png`) are already present.
2. **Gate Portcullis & Wooden Doors (`body_gate`, `wood_door`, `doors_bits`, `*_gate_fancy`)**: `body_gate` (6 frames × 2 dirs, 23×71 px, offsets pre-defined in `quad_offset.lua`) and `wood_door` (`east`/`south`) are unused while `StoneGate.lua`, `StoneGateBig.lua`, `WoodenGate.lua`, and `WoodenGateBig.lua` rely on `CLOSED_SHADOW = 0.65` darkening.
3. **Full Siege Arsenal (`body_catapult_*`, `body_trebuchet_*`, `body_ballista_*`, `body_mangonel_*`, `body_ram_*`, `body_tower_*`, `body_shield_*`, `body_brazier`, `body_tent`)**: Catapult (5 unused families, 712 quads), Trebuchet (4 unused families, 576 quads), Ballista (5 unused families, 344 quads), Mangonel (4 unused families, 488 quads), Battering Ram (5 unused families, 210 quads), Siege Tower (6 unused families, 89 quads), Portable Shield (3 unused families, 137 quads), plus `body_missile_*` (55 unused families, 496 quads).
4. **Castle Traps, Boiling Oil & Drawbridges**: `anim_boiled_oil_*` (4 unused families, 138 quads), `oil_drop_type_1/2` (32 quads), `anim_killing_pits` (32 frames), `drawbridge` (32 frames) + `drawbridge_chain` + `drawbridge_moats`, `wolf_cage` (22 frames).
5. **Destruction, Rubble & Smoke VFX**: `smoke_30_loop` (16), `smoke_30_puff` (16), `rock_chips` (16), `wood_chips` (16), `stone_rubble_*` (41 quads), `ruins_1x1/2x2/3x3` (37 quads), `tile_destroyed_stone` (32), `tile_land3_destroyed_wall` (9), `diagonal_walls_damaged` (28), and 5 destroyed tower sprites (`large_wooden_tower_destroyed`, `medium_wooden_tower_destroyed`, `stone_lookout_tower_destroyed`, `wood_tower_destroyed`, `wood_and_stone_lookout_destroyed`).
6. **Fear Factor & Good/Bad Buildings**: `anim_dungeon`, `anim_rack`, `anim_stake`, `anim_stocks`, `anim_ducking_stool`, `chopping_block_anim`, `dungeon_closed`/`dungeon_open`, `graveyard`, `head_on_stick`, `stretching_rack`, `statue_nordic`, `statues`, `shrines`, `well`.
7. **Tanner Production Chain**: `body_tanner_*` (8 unused families, 536 quads), `tanner_workshop` (18), `anim_tanner_1/2/3` (76 frames)—ready for leather armor production.
8. **Wildlife & Ambient Civilians**: `body_wolf_*` (9 unused families, 832 quads), `body_dog_*` (8 unused families, 481 quads), `body_seagull_*` (32 unused families, 144 quads), `crow_fly_*` (17 unused families, 208 quads), plus ambient townsfolk (`body_boy`, `body_girl`, `body_lady`, `body_man`, `body_mother`, `body_trader`).
9. **Massive Unused Audio Library**: 498 registered SFX keys (out of 761) and 50 registered scribe/advisor speech clips (out of 83, localized in all 7 languages) are ready to trigger with zero new recording.

## 7. Broken References & Placeholder Workarounds Detected

- **Animation tables with missing atlas quads**: `11` of `12` tables (`objects/Animations/*.lua`):
  - **`Archer`** (`objects/Animations/Archer.lua`): `body_archer_attack_1` → `body_archer_attack_1` (128 missing); `body_archer_attack_2` → `body_archer_attack_2` (160 missing); `body_archer_idle` → `body_archer_idle` (192 missing); `body_archer_walk_sword` → `body_archer_walk_sword` (128 missing); `body_archer_die` → `body_archer_die` (28 missing)
  - **`Crossbowman`** (`objects/Animations/Crossbowman.lua`): `body_crossbowman_attack_1` → `body_crossbowman_attack_1` (128 missing); `body_crossbowman_attack_2` → `body_crossbowman_attack_2` (160 missing); `body_crossbowman_idle` → `body_crossbowman_idle` (192 missing); `body_crossbowman_walk_sword` → `body_crossbowman_walk_sword` (128 missing); `body_crossbowman_die` → `body_crossbowman_die` (28 missing)
  - **`Digger`** (`objects/Animations/Digger.lua`): `body_tunnelor_idle_1` → `body_tunnelor_idle_1` (128 missing); `body_tunnelor_idle_2` → `body_tunnelor_idle_2` (128 missing); `body_tunnelor_die` → `body_tunnelor_die` (24 missing)
  - **`Engineer`** (`objects/Animations/Engineer.lua`): `body_siege_engineer_carry_pitch` → `body_siege_engineer_carry_pitch` (128 missing); `body_siege_engineer_idle_1` → `body_siege_engineer_idle_1` (64 missing); `body_siege_engineer_idle_2` → `body_siege_engineer_idle_2` (288 missing); `body_siege_engineer_idle_stand` → `body_siege_engineer_idle_1` (8 missing); `body_archer_walk_pitch` → `body_archer_walk_pitch` (128 missing); `body_siege_engineer_die` → `body_siege_engineer_die` (24 missing)
  - **`Ladderman`** (`objects/Animations/Ladderman.lua`): `body_ladder_bearer_idle_1` → `body_ladder_bearer_idle_1` (128 missing); `body_ladder_bearer_idle_2` → `body_ladder_bearer_idle_2` (128 missing)
  - **`Maceman`** (`objects/Animations/Maceman.lua`): `body_maceman_idle_1` → `body_maceman_idle_1` (128 missing); `body_maceman_idle_2` → `body_maceman_idle_2` (128 missing); `body_maceman_misc` → `body_maceman_misc` (32 missing); `body_maceman_die` → `body_maceman_die` (28 missing)
  - **`Monk`** (`objects/Animations/Monk.lua`): `body_fighting_monk_idle_1` → `body_fighting_monk_idle_1` (128 missing); `body_fighting_monk_idle_2` → `body_fighting_monk_idle_2` (128 missing); `body_fighting_monk_die` → `body_fighting_monk_die` (24 missing)
  - **`Peasant`** (`objects/Animations/Peasant.lua`): `body_peasant_idle_3` → `body_peasant_idle_3` (72 missing)
  - **`Pikeman`** (`objects/Animations/Pikeman.lua`): `pikemen_attack_1` → `pikemen_attack_1` (128 missing); `pikemen_attack_2` → `pikemen_attack_2` (160 missing); `pikemen_idle` → `pikemen_idle` (192 missing); `pikemen_walk_sword` → `pikemen_walk_sword` (128 missing); `pikemen_die` → `pikemen_die` (28 missing)
  - **`Spearman`** (`objects/Animations/Spearman.lua`): `spearman_attack_1` → `spearman_attack_1` (128 missing); `spearman_attack_2` → `spearman_attack_2` (160 missing); `spearman_idle` → `spearman_idle` (192 missing); `spearman_walk_sword` → `spearman_walk_sword` (128 missing); `spearman_die` → `spearman_die` (28 missing)
  - **`Swordsman`** (`objects/Animations/Swordsman.lua`): `body_swordsman_attack_1` → `body_swordsman_attack_1` (32 missing); `body_swordsman_attack_2` → `body_swordsman_attack_2` (64 missing); `body_swordsman_idle` → `body_swordsman_idle` (160 missing); `body_swordsman_walk_sword` → `body_swordsman_walk_sword` (128 missing); `body_swordsman_die` → `body_swordsman_die` (28 missing)
- **Placeholder / Fallback Workarounds (4)**:
  - `objects/Structures/StoneGate.lua` (`closed_gate_shadow_tint`): Uses shadowValue darkening (CLOSED_SHADOW) instead of portcullis/wooden door overlay sprites.
  - `objects/Structures/StoneGateBig.lua` (`closed_gate_shadow_tint`): Uses shadowValue darkening (CLOSED_SHADOW) instead of portcullis/wooden door overlay sprites.
  - `objects/Structures/WoodenGate.lua` (`closed_gate_shadow_tint`): Uses shadowValue darkening (CLOSED_SHADOW) instead of portcullis/wooden door overlay sprites.
  - `objects/Structures/WoodenGateBig.lua` (`closed_gate_shadow_tint`): Uses shadowValue darkening (CLOSED_SHADOW) instead of portcullis/wooden door overlay sprites.
- **Other Broken Quad References (8)**:
  - `objects/Environment/BirchTree.lua`: `tree_birch_medium (1..25)` (indexQuads)
  - `objects/Environment/BirchTree.lua`: `tree_birch_medium_falling (1..8)` (indexQuads)
  - `objects/Environment/BirchTree.lua`: `tree_birch_medium_falling (8..12)` (indexQuads)
  - `objects/Environment/BirchTree.lua`: `tree_birch_very_small (1..25)` (indexQuads)
  - `objects/Environment/BirchTree.lua`: `tree_birch_very_small_falling (1..5)` (indexQuads)
  - `objects/Environment/BirchTree.lua`: `tree_birch_very_small_falling (6..7)` (indexQuads)
  - `objects/Units/DairyFarmer.lua`: `body_farmer_actual_cheese_e (1..10)` (indexQuads)
  - `objects/Units/Pitcher.lua`: `body_pitch_worker_idle (1..21)` (indexQuads)
- **Broken Audio References (1)**:
  - `objects/Structures/Blacksmith.lua`: `bs_pour4` (fx)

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
