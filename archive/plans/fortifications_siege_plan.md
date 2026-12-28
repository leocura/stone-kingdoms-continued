# Stone Kingdoms — Castle-Siege Fortifications, Elevation Combat & Wall-Scaling Siege Plan

## Overview & Locked Architecture Decisions

Evolve Stone Kingdoms' fortifications from single-layer elevated geometry and placeholder siege/combat stubs into full Stronghold-style castle-siege warfare — **replacing broken legacy hacks cleanly rather than piling workarounds on top of bad code**.

### Audited Baseline & Legacy Bugs We Are Eliminating ("Bomb Bad Code" Mandate)

- **Solid Foundations Kept:** `Map.walkingHeightmap` (`unsigned short[W][H]`, dual-thread channel sync, sparse serialization), `Grid.canStep` (`MAX_STEP_HEIGHT = 28`), walkable `StoneWall` (`48`) / `WalkableWoodenWall` (`36`) / `StoneStairs` (`24`) / `WoodenStairs` (`18`) / 7 Tower classes / 4 Gatehouse classes, `ArrowController` ballistic projectile engine, `BoilingOilPot` pouring/VFX/crew core, `Digger:digMoat`/`fillMoat`, and existing unused atlas animations (`body_ladder_bearer_break`, `anim_boiled_oil_ladder`, `body_tunnelor_dig`, `body_tower_top_door_open_*`).
- **Broken / Sus Legacy Code Explicitly Replaced by This Plan:**
  1. **Unit Tile-Coordinate Off-By-One Bug (`+0.5` center rounding):** Newly spawned units have integer `gx = 35`, while moved units stop at `fx = 35500` → `gx = 35.5`. Legacy code using `math.round(self.gx)` (`Unit:animate`) or `math.floor(unit.gx + 0.5)` (`Soldier:performRangedAttack`, `BoilingOilPot`, `PitchDitch`, `KillingPits`, `Commander:drawHealthbar`) samples tile **`36` instead of `35`** in real gameplay — breaking wall crenellation cover, trap height checks, and elevated rendering for any unit that has moved! We standardize on `Unit:getTileCoords()` (`math.floor(self.gx), math.floor(self.gy)`), which resolves both `35` and `35.5` to `35`.
  2. **Exterior Ground Stair Leaks on Towers & Wrong-Side Gatehouse Stairs:** All 7 Tower classes currently stamp a built-in `ENTRY_HEIGHT` ground ramp on their south border (`gy + LENGTH - 1`), and all 4 Gatehouse classes hardcode `ENTRY_HEIGHT` on `x == 0` / `y == 0` (which often faces *outside* the castle while leaving the courtyard side a sheer `48`-px cliff!). And `buildings.lua` has a copy-paste `0..2` (3x3) obstacle-cleanup loop on 5x5 and 7x7 Gatehouses. We bomb all of these cleanly.
  3. **Input Dispatch Collisions (`states/game.lua`, `objects/objects.lua`, `Commander.lua`):** `objects.mousepressed` intercepts left-clicks on structures with `onClick` even when `BuildController.active` or `Commander.commandMode` is active (blocking placement on Gatehouses), fires a duplicate `_G.selectedUnit:gotoUserWaypoint` on right-click, and `Commander:mousereleased` unconditionally box-selects on left-release (deselecting units after any drag command). We establish a clean, deterministic input priority chain.
  4. **Stacked-Structure Tile Lookup Collisions (`BoilingOilPot` & `Drawbridge`):** `_G.objectFromSubclassAtGlobal(gx, gy, Structure)` returns the *first* `Structure` on a tile, so demolishing a wall-mounted `BoilingOilPot` would demolish the entire Tower/Gate underneath, while `buildings.lua` destroys `Moat` tiles before `Drawbridge:new()` runs and `DestructionController:revertWalkability` overwrites restored moats. We introduce explicit `IS_WALL_ATTACHMENT` priority handling and post-revert `onDestroyedInWorld()` hooks.
  5. **Placeholder Siege & Combat Stubs:** `SiegeTower` currently acts as a `40`-damage melee battering ram (`100` wall damage per hit in `spec/siege_spec.lua`), `Ladderman` is a `2`-damage melee unit, `BoilingOilPot` ignores climbers (`walkingHeight <= 0`), and `Soldier:findAdjacentWalkableTile` ignores target elevation (causing ground melee troops to stand paralyzed at the foot of a wall even when a ladder/stair is right next to them). We replace all of these cleanly and update obsolete spec assertions to match true siege mechanics.

### Locked Product & Architecture Decisions

1. **Pure Physical Rampart Geometry (Zero Magic Stair Forcefields):**
   - **Remove built-in `ENTRY_HEIGHT` exterior ground ramps from all 7 Tower classes:** Tower decks are uniform `WALKABLE_HEIGHT` (`48` stone / `36` wood) across their `WIDTH x LENGTH` footprint with sheer outer walls on all 4 sides. Units access towers physically via connected walkable walls/gatehouses, adjacent placed `StoneStairs`/`WoodenStairs`, `SiegeLadder`s, or docked `SiegeTower`s.
   - **Courtyard-Oriented Inner Gatehouse Stairs:** Gatehouses resolve their `innerSide` (`"min"` vs. `"max"` along the passage axis, facing the player's Keep `(keepX, keepY)` when placed, persisted on save) and stamp `ENTRY_HEIGHT` (`24` stone / `18` wood) **only on the courtyard-facing flank ends**, keeping the outer enemy-facing face a sheer `48`/`36` wall. Open stairs have **zero faction pathing locks**: if enemies breach or scale a wall, they can physically walk across towers/gatehouses and descend inner stairs into the courtyard.
   - **Climbing Eligibility (`canClimb`):** Base `Unit` defaults to `canClimb = false` (civilians, workers, animals, `Knight` cavalry, and all `SiegeEngine`s stay on flat ground `h == 0` and never climb battlements). Only unmounted military infantry (`Soldier` / `Lord` excluding `Knight` and `SiegeEngine`) have `canClimb = true`.
2. **Two-Layer Gatehouse Overpass (`layer = 0` Ground Passage + `layer = 1` Arch Bridge):**
   - Stamp `Map.overpassHeightmap` (`48` stone / `36` wood) **only on interior arch passage tiles** (`x = 1..W-2` or `y = 1..L-2`, e.g., `(1,1)` on 3x3 `WoodenGate`, `1..3` on 5x5 gates, `1..5` on 7x7 `StoneGateBig`), never protruding over the outer entrance or inner exit roadway.
   - Make `Unit:requestPath`, `Commander:floodfill`, `pathfinding_thread.lua`, `Pathfinder`, `jps.lua` goal checks, and `Path:fill()` fully layer-aware so closing a gate (`walkable = 1` on `layer = 0`) **never** blocks, invalidates, or teleports defenders on `layer = 1` above it.
3. **Smart Stronghold Gatehouses, Linked Drawbridges & Roof Capture:**
   - Modes on all 4 Gatehouse classes and `Drawbridge`: `"auto"` (default), `"locked_open"`, `"locked_closed"`.
   - **Smart `"auto"` Mode:**
     - While hostiles are `> 3.5` tiles away: gate remains open (`isOpen = true`, `walkable = 0` on `layer = 0`) with `ACCESS_AUTO_GATE_PLAYER` so friendly villagers and retreating troops pass freely, enemy pathfinding treats the passage as closed, **and `WaveController` recognizes uncaptured `"auto"` gates as valid blocking breach targets from across the map**!
     - When any hostile enters `<= 3.5` tiles: portcullis slams shut (`isOpen = false`, `walkable = 1` on `layer = 0`) and **nudges any unit currently inside a passage tile** cleanly out to the nearest open entrance/exit tile (never trapping units inside). Re-opens after hostiles clear `> 4.5` tiles for `2.0s`.
   - **Roof Capture:** Enemy infantry holding a gatehouse roof (`h >= 24`) uncontested for `4.0s` capture it (`capturedByFaction = Factions.ENEMY`), forcing the portcullis open (`ACCESS_ALL`) and lowering any linked `Drawbridge` until player infantry clear and reclaim the roof.
   - **Moat-Restoring Drawbridges:** `Drawbridge` records underlying `Moat` coordinates on placement (before clearing moat objects) and restores `Moat` tiles via `onDestroyedInWorld()` *after* `DestructionController:revertWalkability` when destroyed in combat or demolished.
4. **True Wall-Scaling Siege (`SiegeLadder` + Non-Bashing `SiegeTower` Boarding):**
   - `Ladderman` places a `SiegeLadder` on a cardinal ground tile adjacent to `StoneWall`/`WalkableWoodenWall`, creating an infantry-only `24`/`18` height step that wall defenders can push off (`1.5s`, dealing knock-down damage) or boil with oil.
   - `SiegeTower` (`meleeDamage = 0` — no longer a battering ram!) docks flush against `StoneWall`/`WalkableWoodenWall` and deploys a durable boarding ramp (`400 HP`, `12` armor, immune to defender push-off) while `SiegeEngine:getWalkingHeight()` returns `0` so the tower's wheels stay grounded visually instead of levitating 24px into the air.
5. **Stronghold-Style `Digger` Moat UI & Wall/Small-Tower Undermining:**
   - Wire `digIconButton` in `units_control.lua` and click/drag line orders in `Commander.lua` for Dig Moat, Fill Moat, and Undermine.
   - `Digger`s can undermine **Walls and small/perimeter Towers only** (`StoneWall`, `WalkableWoodenWall`, `WoodenWall`, `StoneStairs`, `WoodenStairs`, `WoodenTower`, `WoodenPerimeterTower`, `PerimeterTower`) — **not** heavy towers (`DefenseTower`, `WoodenDefenseTower`, `SquareTower`, `RoundTower`) or Gatehouses — and **unfilled Moats block sapping** until filled.
6. **Full Elevated Combat Suite & Prioritized `BoilingOilPot` Attachments:**
   - Ranged units gain elevation range bonus (`+floor(deltaH / 12)` tiles, clamped `[-2, +6]`), layer-aware `ArrowController` target elevation aiming, and directional cover (`0.55x` crenellated `StoneWall`, `0.60x` Stone Towers/Gates, `0.75x` Wood Towers/Walkable Walls/Gates, `0.80x` uncrenellated `StoneWall`) bypassed when `attackerHeight + 12 >= targetHeight`.
   - Ground ↔ wall unit melee requires `|hA - hB| <= 28`; `Soldier:findAdjacentWalkableTile` filters candidate tiles by elevation reachability so attackers climb ladders/stairs to engage wall defenders, and drop/cooldown unreachable elevated targets on `"No path"` instead of freezing at the base of the wall.
   - `BoilingOilPot` (`IS_WALL_ATTACHMENT = true`) mounts on any elevated fortification/alias (`>= 36`), demolishes cleanly before the underlying structure, cascade-destroys with fall damage when the wall collapses, pours onto **both ground attackers (`h = 0`) and ladder/ramp climbers (`h < potElevation - 8`)**, and supports Engineer crew orders via `oilIconButton` & right-click.

---

## Cross-Phase Invariants & Technical Guardrails

1. **Canonical FFI `struct node` & Thread Sync:**
   - Extract `struct node` `ffi.cdef` into `libraries/jumper/core/node_ffi.lua` required by both `libraries/pathfinding_thread.lua` and pathfinding specs so LuaJIT FFI never hits a conflicting `struct node` redefinition.
   - Every mutation to `Map.overpassHeightmap` or `Map.tileAccessMap` must push to **both** `_G.channel.mapUpdate` and `_G.channel2.mapUpdate` and call `_G.finder:invalidateCache()`.
   - Serialize `overpassHeightmap` and `tileAccessMap` as plain Lua sparse `{ { x, y, val }, ... }` arrays in `Map:serialize()` so `State:load()`'s `isSafeMapGridCtype` validator remains untouched.
2. **Canonical Unit Tile Sampling (`Unit:getTileCoords()`):**
   - Always sample tile grids (`walkingHeightmap`, `overpassHeightmap`, `tileAccessMap`, structure cover, traps, oil) at `math.floor(unit.gx), math.floor(unit.gy)` via `unit:getTileCoords()` — **never** `math.round(unit.gx)` or `math.floor(unit.gx + 0.5)`.
3. **Zero Ghost Ramps or Stuck Elevation Layers:**
   - Temporary climb bridges (`SiegeLadder`, docked `SiegeTower`) must restore `(gx, gy)` via `DefenseController:restoreGroundBridgeTile(gx, gy)` on push-off, undock, movement, death, and wall collapse (`DestructionController:destroyAtLocation`).
   - `Unit:updatePosition()` and `DestructionController:destroyAtLocation()` must clamp `unit.elevationLayer = 0` whenever `map:getOverpassHeight(tx, ty) == 0`.
4. **Deterministic Input Priority (`states/game.lua`, `objects/objects.lua`, `Commander.lua`):**
   - Active modal tools (`BuildController.active`, `DestructionController.active`, `BrushController.active`, `Commander.commandMode`) always take precedence over `structure:onClick()` and `Commander:selectUnitsInArea(...)`.
5. **ActionBar, LoveFrames & YAML Localization Rules:**
   - Register `STATE_GATEHOUSE = 24` across `states/ui/states.lua`, `states/ui/ActionBar.lua`, `states/ui/init.lua`, and `Escape` handling in `states/game.lua`.
   - Use custom `.Draw` hooks with `loveframes.basicfontsmall` (avoiding LoveFrames skin button-font overrides), `disablehover = true` on passive labels, and `SetSize(w, h)` after `SetImage()`.
   - Keep `locale/source/strings.yaml` and `locale/por.yaml` entries single-line double-quoted without inner `\"` escapes or blank lines in `|` blocks.
6. **End-of-Phase Verification Gates:**
   - Headless Busted: `HOME=/tmp/love_data XDG_DATA_HOME=/tmp/love_data XDG_RUNTIME_DIR=/tmp/love_rt love . --test` → `0 failures, 0 errors`.
   - CI `luacheck`: `luacheck . --exclude-files 'busted/*' 'libraries/*' --only 11 12 13 14 41 42 43` → `0 warnings, 0 errors`.
   - Strict `luacheck` on all newly created `.lua` files → `0 warnings, 0 errors`.

---

## Implementation Phases

### Phase 1: Pure Fortification Geometry, Two-Layer Gatehouse Overpass & Layer-Aware Pathfinding

**Goal:** Eliminate unit tile-rounding & gatehouse footprint bugs, switch Towers and Gatehouses to pure Stronghold physical geometry (no exterior tower ground ramps, courtyard-oriented gate stairs, interior-arch-only `layer = 1` overpasses), enforce `canClimb` so only unmounted military infantry climb battlements, and make dual-thread JPS, `PathController`, `Unit`, and `Commander:floodfill` completely layer- and profile-aware.

**Files in Scope:**
- `libraries/jumper/core/node_ffi.lua` (new)
- `libraries/jumper/grid.lua`
- `libraries/jumper/search/jps.lua`
- `libraries/jumper/core/path.lua`
- `libraries/jumper/pathfinder.lua`
- `libraries/pathfinding_thread.lua`
- `objects/Map.lua`
- `objects/Controllers/PathController.lua`
- `objects/Units/Unit.lua`
- `objects/Units/Soldier.lua`
- `objects/Units/Lord.lua`
- `objects/Units/Knight.lua`
- `objects/Units/SiegeEngine.lua`
- `objects/Controllers/Commander.lua`
- `objects/Controllers/DestructionController.lua`
- `objects/buildings.lua`
- `objects/Structures/StoneGate.lua`
- `objects/Structures/StoneGateBig.lua`
- `objects/Structures/WoodenGate.lua`
- `objects/Structures/WoodenGateBig.lua`
- `objects/Structures/SquareTower.lua`
- `objects/Structures/RoundTower.lua`
- `objects/Structures/PerimeterTower.lua`
- `objects/Structures/DefenseTower.lua`
- `objects/Structures/WoodenTower.lua`
- `objects/Structures/WoodenPerimeterTower.lua`
- `objects/Structures/WoodenDefenseTower.lua`
- `objects/Structures/PitchDitch.lua`
- `objects/Structures/KillingPits.lua`
- `spec/fortifications_spec.lua`
- `spec/fortifications_phase1_pathing_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** Ranged elevation bonus/cover, melee isolation, fall damage & `BoilingOilPot` attachment workflow (Phase 2), Gatehouse Auto/Lock modes, roof capture & UI panel (Phase 3), `Ladderman`/`SiegeTower` boarding (Phase 4), `Digger` UI/sapping (Phase 5), `WaveController` siege AI (Phase 6).

**Technical Specifications:**
1. **Bomb the `+0.5` Unit Tile-Coordinate Rounding Bug & Gatehouse `buildings.lua` Copy-Paste Bug:**
   - Add `Unit:getTileCoords()` returning `math.floor(self.gx), math.floor(self.gy)`.
   - Replace `math.round(self.gx)` in `Unit:animate()` and `math.floor(unit.gx + 0.5)` in `PitchDitch.lua`, `KillingPits.lua`, and `Commander:drawHealthbar()` with `math.floor` / `getTileCoords()`.
   - In `objects/buildings.lua`, fix `WoodenGateEastBig`, `WoodenGateSouthBig`, `StoneGateEast`, `StoneGateSouth`, `StoneGateEastBig`, and `StoneGateSouthBig` `build` callbacks to clear `0 .. self.w - 1` by `0 .. self.h - 1` instead of hardcoded `0 .. 2`.
2. **Canonical FFI Node, Sparse Overpass & Tile-Access Maps (`node_ffi.lua`, `Map.lua`, `DestructionController.lua`):**
   - `libraries/jumper/core/node_ffi.lua` defines canonical `struct node` (adding `unsigned char accessFlags; unsigned char layer;`) and exports minimal access bitmasks:
     - `ACCESS_ALL = 0`
     - `ACCESS_AUTO_GATE_PLAYER = 1` (used in Phase 3 `"auto"` gate passages: blocks `Factions.ENEMY` on `layer = 0` while allowing `Factions.PLAYER` and `Factions.NEUTRAL` civilians)
     - `ACCESS_CLIMB_BRIDGE = 2` (marker for temporary ladder/siege-tower ground bridges in Phase 4)
   - `Map` adds sparse `self.overpassHeightmap` and `self.tileAccessMap` with:
     - `setOverpassHeight(gx, gy, h)`, `getOverpassHeight(gx, gy)`, `setTileAccess(gx, gy, flags)`, `getTileAccess(gx, gy)`
     - `isLayerWalkable(gx, gy, layer)` (`layer == 1` → `getOverpassHeight(gx, gy) > 0`; `layer == 0` → `getWalkable(gx, gy) == 0`)
     - `getEffectiveWalkingHeight(gx, gy, layer)` (`layer == 1` → `getOverpassHeight(gx, gy)`; `layer == 0` → `getWalkingHeight(gx, gy)`)
     - Dual-channel updates (`{ "overpass", gx, gy, h }`, `{ "access", gx, gy, flags }`), cache invalidation, sparse serialization/deserialization, `Map:resize()` preservation, and full `WIDTH x LENGTH` zeroing in `DestructionController:destroyAtLocation`.
3. **Pure Physical Tower & Gatehouse Geometry:**
   - **All 7 Towers:** Remove `ENTRY_HEIGHT` stamping from `applyWalkableDeck()`; stamp the entire `WIDTH x LENGTH` deck at `WALKABLE_HEIGHT` (`48` stone / `36` wood) and `walkable = 0`. Update `spec/fortifications_spec.lua` to assert sheer exterior tower faces and rampart access via adjacent `StoneStairs`/`WoodenStairs` or walls.
   - **All 4 Gatehouses (`StoneGate` 5x5, `StoneGateBig` 7x7, `WoodenGate` 3x3, `WoodenGateBig` 5x5):**
     - Resolve `self.innerSide` (`"min"` for `x == 0` / `y == 0` vs. `"max"` for `x == W-1` / `y == L-1`) on creation toward `(_G.state.keepX, _G.state.keepY)` when `keepX ~= 0 or keepY ~= 0` (defaulting to `"min"` when no Keep is placed, preserving deterministic unit-test coordinates; allow explicit `options.innerSide` override and persist `innerSide` in `serialize()`/`load()`).
     - Stamp `ENTRY_HEIGHT` (`24` stone / `18` wood) **only** on the `innerSide` flank tiles (`y = 1, 3` on 5x5; `y = 1, 5` on 7x7; `y = 0, 2` on 3x3 for `"east"`, mirrored for `"south"`). Outer flank tiles stay at full `WALKABLE_HEIGHT` (`48` / `36`).
     - Add `gate:getArchOverpassTiles()` returning **only interior arch passage tiles** (`1 .. W-2` along the passage axis: `(1,1)` on 3x3; `1..3` on 5x5; `1..5` on 7x7) and stamp `overpassHeight = WALKABLE_HEIGHT` there while keeping `layer = 0` passage at `walkingHeight = 0`.
4. **Two-Layer Overpass & `canClimb` Pathfinding (`grid.lua`, `jps.lua`, `path.lua`, `pathfinder.lua`, `pathfinding_thread.lua`):**
   - `applyMapUpdate` maintains sparse `grid._overpassNodes[x][y]` (`_x = x, _y = y, layer = 1, walkable = 0, walkingHeight = h, accessFlags = 0`) whenever `overpassHeight > 0`.
   - `Grid.canStepNode(grid, fromNode, toNode, profile)` (with backward-compatible `Grid.canStep(nodes, fromX, fromY, toX, toY, profile)` defaulting `profile` to `{ faction = Factions.PLAYER, canClimb = true }`):
     - Rejects out-of-bounds, `toNode.walkable ~= 0`, or `abs(hFrom - hTo) > Grid.MAX_STEP_HEIGHT` (`28`), plus diagonal flanking-corner clearance across compatible layers/heights.
     - If `profile.canClimb == false`: rejects `toNode.layer == 1` or `(toNode.walkingHeight or 0) > 0`.
     - If `toNode.layer == 0` and `bit.band(toNode.accessFlags, ACCESS_AUTO_GATE_PLAYER) ~= 0` and `profile.faction == Factions.ENEMY`: rejects step.
   - `Grid:getNeighbours(node, ..., profile)` considers both `layer = 0` and any `layer = 1` overpass node at adjacent `(nx, ny)` passing `canStepNode`.
   - `jps.lua`:
     - Goal checks in both `jump()` and the open-list loop require `(node.layer or 0) == (endNode.layer or 0)` as well as matching `(_x, _y)`.
     - `jump()` stops (returning `node` as a jump point) whenever `node` or `parent` has `layer == 1`, an overpass node exists at `(x, y)`, `walkingHeight` changes, or `accessFlags` changes; `findNeighbours()` falls back to full `getNeighbours` expansion at any such transition.
   - `Path:fill()` preserves `layer = 1` when interpolating between overpass nodes; `pathfinding_thread.lua` checks start/end walkability on the requested `startLayer` / `endLayer` (never rejecting a `layer = 1` request when `layer = 0` gate below is closed!) and serializes `{ node._x, node._y, 1 }` for `layer == 1` waypoints (`{ node._x, node._y }` for `layer == 0`).
5. **Profile-Partitioned `PathController`, Unit `elevationLayer`, & Rampart `Commander:floodfill`:**
   - `Unit:canClimb()` returns `false` on base `Unit`, `true` on `Soldier` and `Lord`, and `false` on `Knight` and `SiegeEngine`.
   - `Unit:getPathProfile(endLayer)` returns `{ faction = self.faction or Factions.NEUTRAL, canClimb = self:canClimb(), startLayer = self.elevationLayer or 0, endLayer = endLayer or 0 }`.
   - Refactor `PathController` cache storage & FIFO eviction to key cleanly by `(sx, sy, ex, ey, profileKey)` while keeping 4-arg `requestPath(sx, sy, ex, ey)` / `getPath(sx, sy, ex, ey)` backward-compatible; also forward `profile` in `requestPathToMultipleGoals`.
   - `Unit` tracks & serializes `self.elevationLayer = 0`, updates `self.elevationLayer = wp[3] or 0` as waypoints advance (clamping to `0` if `overpassHeight == 0`), adds `Unit:getWalkingHeight()` (`0` when `not self:canClimb()`, else `map:getEffectiveWalkingHeight(tx, ty, self.elevationLayer)`), and makes `Unit:requestPath(xx, yy, cb, targetLayer)` check `map:isLayerWalkable(...)` on `self.elevationLayer` and resolved `endLayer` (never teleporting roof units when a gate below closes!).
   - Update `Commander:resolveClickTargetLayer(gx, gy)` and `Commander:floodfill(x, y, unitCount, targetLayer)` so clicking a rampart or closed/open gatehouse arch with climbing infantry keeps units distributed across connected elevated/overpass tiles (`|deltaH| <= 28`) instead of spilling onto ground.

**Phase 1 Tasks:**
- [x] Fix `Unit:getTileCoords()` (`math.floor`) rounding sites in `Unit.lua`, `PitchDitch.lua`, `KillingPits.lua`, and `Commander.lua`, and fix the `0..2` Gatehouse obstacle-clear bug in `objects/buildings.lua`.
- [x] Create `libraries/jumper/core/node_ffi.lua` and add sparse `overpassHeightmap`, `tileAccessMap`, `isLayerWalkable`, `getEffectiveWalkingHeight`, dual-channel sync, serialization, and `DestructionController` cleanup to `objects/Map.lua`.
- [x] Switch all 7 Tower classes to pure sheer-walled decks (removing exterior `ENTRY_HEIGHT` leaks) and all 4 Gatehouse classes to courtyard-oriented `innerSide` stairs + interior-arch-only `overpassHeight`.
- [x] Implement layer-aware start/end checks, `layer = 1` overpass nodes, and `canClimb` / `ACCESS_AUTO_GATE_PLAYER` filtering across `grid.lua`, `jps.lua`, `path.lua`, `pathfinder.lua`, and `pathfinding_thread.lua`.
- [x] Partition `PathController.lua` by profile + layer, wire `Unit.elevationLayer` / `Unit:canClimb()` (`false` on civilians, animals, `Knight`, `SiegeEngine`), and make `Commander:floodfill()` layer- & elevation-aware.
- [x] Update `spec/fortifications_spec.lua` for pure tower geometry and create `spec/fortifications_phase1_pathing_spec.lua` (registered in `spec/objects_spec.lua`) verifying wall-over-closed-gate crossing, simultaneous ground passage underneath, civilian/cavalry/siege climb rejection, courtyard-oriented gate stairs, rampart floodfill, and save/load round-trip.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 2: Elevated Combat, Directional Cover, Smart Melee Reach, Collapse Damage & Wall-Mounted Boiling Oil

**Goal:** Make ramparts tactically decisive and bug-free in live combat: elevation range bonus, `elevationLayer`-aware projectile aiming, fixed tile-accurate directional cover, height-aware melee pathing without ground-unit paralysis, lethal wall-collapse fall damage, deterministic mouse input priority, and prioritized `IS_WALL_ATTACHMENT` `BoilingOilPot` placement + Engineer crew workflow.

**Files in Scope:**
- `states/game.lua`
- `objects/objects.lua`
- `objects/Controllers/Commander.lua`
- `objects/Units/Soldier.lua`
- `objects/Units/Engineer.lua`
- `objects/Controllers/ArrowController.lua`
- `objects/Controllers/DestructionController.lua`
- `objects/Controllers/BuildController.lua`
- `objects/Structures/BoilingOilPot.lua`
- `objects/Structure.lua`
- `objects/Object.lua`
- `objects/buildings.lua`
- `states/ui/units/units_control.lua`
- `spec/defenses_spec.lua`
- `spec/fortifications_phase2_combat_oil_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** Gatehouse Auto/Lock modes, roof capture & Gatehouse UI (Phase 3), `Ladderman`/`SiegeTower` (Phase 4), `Digger` UI/sapping (Phase 5), `WaveController` siege AI (Phase 6).

**Technical Specifications:**
1. **Clean Deterministic Mouse Dispatch (`objects/objects.lua`, `Commander.lua`, `states/game.lua`):**
   - In `objects/objects.lua`:
     - Do **not** trigger `structure:onClick()` or civilian `unit_details` when `_G.BuildController.active`, `_G.DestructionController.active`, `_G.BrushController.active`, or `(_G.Commander and _G.Commander.commandMode ~= nil)` is active — forward build clicks cleanly to `_G.BuildController:mousepressed(mx, my)` so players can build `BoilingOilPot`s atop Gatehouses!
     - Prioritize clickable `Structure`s (`structure.onClick`) over ambient/worker civilians passing through a Gatehouse tile, and guard legacy right-click `_G.selectedUnit:gotoUserWaypoint` so it never fires when `#_G.Commander.selectedUnits > 0`.
   - In `Commander.lua`: ensure left-click release after consuming any `self.commandMode` action never falls through into `selectUnitsInArea(...)` (preserving unit selection).
2. **Elevation Range Bonus & Layer-Aware Ballistics (`Soldier.lua`, `ArrowController.lua`):**
   - Fix `Soldier:performRangedAttack` unit tile sampling to `tx, ty = target:getTileCoords()` (`math.floor`, fixing the live-combat `+0.5` cover miss!).
   - Add `Soldier:getElevationRangeBonus(target)` for ranged units (`self.isRanged == true`):
     - With `target`: `deltaH = self:getWalkingHeight() - (target.getWalkingHeight and target:getWalkingHeight() or 0)`; bonus = `math.max(-2, math.min(6, math.floor(deltaH / 12)))` (`+4` from stone wall `48` → ground `0`; `+3` from wood wall `36` → `0`; `0` wall-vs-wall).
     - Scan radius without target: `math.min(6, math.floor(self:getWalkingHeight() / 12))`.
   - Wire `getEffectiveAttackRange(target)` and `getEffectiveAggroRange()` into `getScanRadius()`, `findNearestHostile()`, `setStance()`, `takeDamage()`, and `updateAttacking()`.
   - Update `ArrowController:shootProjectile` / `shootArrow` to accept `options.originHeight` (`originUnit:getWalkingHeight()`) and `options.targetHeight` (`target:getWalkingHeight()`) + `options.targetLayer` (`target.elevationLayer`) so arrows fired from or **at** a `layer = 1` Gatehouse arch overpass aim and impact at `h = 48`/`36` instead of `h = 0` under the arch, while ground-to-ground arrows still fly cleanly *through* open gate passages!
3. **Directional Crenellation, Tower & Gatehouse Cover (`ArrowController.lua`, `Soldier.lua`):**
   - Upgrade `ArrowController:getRangedDamageMultiplier(gx, gy, attackerHeight, targetHeight)` (and `modifyDamageForTile`):
     - Legacy 2-arg call (`attackerHeight == nil`) keeps `0.6` on crenellated `StoneWall`.
     - When elevation heights are passed: if `(attackerHeight or 0) + 12 >= (targetHeight or 0)` return `1.0` (equal/higher elevation bypasses parapet cover).
     - Otherwise inspect base fortification at `(gx, gy)` (resolving `alias.parent` and ignoring `IS_WALL_ATTACHMENT`):
       - Crenellated `StoneWall`: `0.55`
       - Stone Towers (`SquareTower`, `RoundTower`, `DefenseTower`, `PerimeterTower`) & Stone Gates (`StoneGate`, `StoneGateBig`): `0.60`
       - Wood Towers (`WoodenTower`, `WoodenPerimeterTower`, `WoodenDefenseTower`), `WalkableWoodenWall`, & Wood Gates (`WoodenGate`, `WoodenGateBig`): `0.75`
       - Uncrenellated `StoneWall`: `0.80`
4. **Height-Aware Melee Isolation Without Ground Paralysis (`Soldier.lua`):**
   - `Soldier:canMeleeReach(target)`: `true` for `Structure` targets; for unit targets, `math.abs(self:getWalkingHeight() - target:getWalkingHeight()) <= 28`.
   - **Fix `Soldier:findAdjacentWalkableTile(target)`:** For unit targets, compute `targetH = target:getWalkingHeight()` and only consider adjacent `(nx, ny, layer)` tiles where `isLayerWalkable` is true, `(candH == 0 or self:canClimb())`, and `math.abs(candH - targetH) <= 28` — returning `bestX, bestY, bestLayer`! Thus, when a ladder or stair exists, melee attackers automatically path **onto the rampart** next to the wall archer instead of walking to the ground tile below the wall!
   - **Prevent Unreachable-Target Paralysis:**
     - Add transient `self.unreachableTargets` (`[target] = expireGameTime`, `3.0s` TTL) skipped in `findNearestHostile()`.
     - In `takeDamage`: non-ranged units do not aggro onto an elevated attacker if `not self:canClimb()` or `self.stance == "stand_ground"`.
     - In `updateAttacking`: enforce `canMeleeReach(self.target)` before melee strikes (including ranged units' `dist <= 1.5` melee fallback, falling back to ranged fire when vertically separated!); if `not self.isRanged` and `not canMeleeReach(self.target)` and (`findAdjacentWalkableTile` returns `nil` or `self.pathState == "No path"`), record `self.unreachableTargets[self.target] = now + 3.0` and call `self:resumeAfterCombat()` so ground troops immediately switch to reachable targets or structures!
5. **Wall/Tower Collapse Fall Damage & Prioritized `BoilingOilPot` Attachments:**
   - Mark `BoilingOilPot.static.IS_WALL_ATTACHMENT = true`:
     - Expand `buildings.lua` `BoilingOilPot.allowedObstacleClasses` to all walkable wall, tower, gate, and `*Alias` classes, and require `max(map:getWalkingHeight(gx, gy), map:getOverpassHeight(gx, gy)) >= 36` with no existing `BoilingOilPot` at `(gx, gy)` (allow direct `BoilingOilPot:new(gx, gy)` in unit tests on flat tiles while computing `pot:getMountedElevation()` dynamically from `max(walkingHeight, overpassHeight)`).
     - Offset `BoilingOilPot` static `render()`, `Structure:animate()`, and `BuildController:draw()` preview ghost by `max(walkingHeight, overpassHeight)` without mutating the underlying wall's `walkable` or `walkingHeight`.
     - In `DestructionController:destroyAtLocation`: if an `IS_WALL_ATTACHMENT` exists at `(gx, gy)` and we are demolishing `(gx, gy)` directly, destroy **only** the attachment (preserving the underlying wall/tower/gate!). When destroying a base fortification (`WALKABLE_HEIGHT >= 24`), first drop every elevated unit on its `WIDTH x LENGTH` footprint (`unit.elevationLayer = 0`, clear path, apply lethal/heavy collapse damage `max(25, floor(maxHealth * 0.45) + 15)` bypassing armor via `takeDamage(dmg + (unit.armor or 0), nil)`) and cascade-destroy all mounted `BoilingOilPot`s on that footprint.
     - Update `BoilingOilPot:findNearestHostileInRange()` and `pour()` to hit any hostile with `unit:getWalkingHeight() <= math.max(0, self:getMountedElevation() - 12)` — **hitting both ground attackers (`h = 0`) AND climbers on `SiegeLadder`s / `SiegeTower` ramps (`h = 18` or `24`)**, while sparing rampart defenders (`h >= 36`)!
   - Wire `oilIconButton.OnClick` in `units_control.lua` to `Commander:beginAssignOilPotMode()` + direct right-click on a friendly `BoilingOilPot` with `Engineer`s selected → `Engineer:orderCrewOilPot(pot)` (paths onto rampart/overpass to `(pot.gx, pot.gy)`, calls `pot:assignEngineer(self)`, enters `"Operating oil"`, and persists across save/load).

**Phase 2 Tasks:**
- [x] Clean up mouse input priority in `objects/objects.lua`, `Commander.lua`, and `states/game.lua` so active build/command tools never collide with `structure:onClick()` or box-deselection.
- [x] Implement ranged elevation range bonuses, tile-accurate target cover lookup, directional wall/tower/gate cover, and `elevationLayer`-aware `ArrowController` ballistics.
- [x] Implement `Soldier:canMeleeReach(target)`, elevation-filtered `Soldier:findAdjacentWalkableTile(target)`, and `3.0s` unreachable-target drop/cooldown so ground troops climb available ramps or switch targets instead of stalling under walls.
- [x] Implement fortification collapse fall damage and `IS_WALL_ATTACHMENT` priority demolition + cascade cleanup in `DestructionController.lua`.
- [x] Upgrade `BoilingOilPot` placement across all wall/tower/gate aliases, elevated rendering/preview, climber-hitting height check, and `Engineer:orderCrewOilPot` UI/right-click workflow (`units_control.lua`, `Commander.lua`, `Engineer.lua`).
- [x] Create `spec/fortifications_phase2_combat_oil_spec.lua` (registered in `spec/objects_spec.lua`) covering live-unit crenellation/tower cover, overpass arrow aiming, melee isolation + ramp climbing + no-path target drop, wall-collapse fall damage, attachment-first demolition vs. cascade destruction, oil hitting `h = 24` climbers, and Engineer oil-pot assignment.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 3: Smart Stronghold Gatehouses, Moat-Restoring Drawbridges, Roof Capture & Gatehouse ActionBar Panel

**Goal:** Turn Gatehouses and Drawbridges into authentic tactical choke points: Smart `"auto"` mode (friendly retreat until `<= 3.5` tiles, safe passage nudging on close, enemy path block while remaining a valid AI breach target), `"locked_open"` / `"locked_closed"` modes, uncontested roof capture & reclaim, post-revert `Moat` restoration on destroyed `Drawbridge`s, and a diegetic Gatehouse/Drawbridge ActionBar panel (`STATE_GATEHOUSE = 24`).

**Files in Scope:**
- `objects/Combat/GatehouseBehavior.lua` (new)
- `objects/Structures/StoneGate.lua`
- `objects/Structures/StoneGateBig.lua`
- `objects/Structures/WoodenGate.lua`
- `objects/Structures/WoodenGateBig.lua`
- `objects/Structures/Drawbridge.lua`
- `objects/Structures/DrawbridgeEast.lua`
- `objects/Structures/DrawbridgeSouth.lua`
- `objects/buildings.lua`
- `objects/Controllers/DefenseController.lua`
- `objects/Controllers/DestructionController.lua`
- `objects/Controllers/WaveController.lua`
- `objects/Enums/Events.lua`
- `states/ui/states.lua`
- `states/ui/ActionBar.lua`
- `states/ui/init.lua`
- `states/game.lua`
- `states/ui/fortifications/gatehouse_ui.lua` (new)
- `spec/fortifications_phase3_gatehouse_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** `Ladderman`/`SiegeLadder`/`SiegeTower` (Phase 4), `Digger` UI/sapping (Phase 5), combined-arms `WaveController` wall-scaling/sapping AI & localization strings (Phase 6).

**Technical Specifications:**
1. **Smart Stronghold Gatehouse State Machine (`objects/Combat/GatehouseBehavior.lua`):**
   - Modes: `"auto"` (default), `"locked_open"`, `"locked_closed"`.
   - Constants: `AUTO_SLAM_RADIUS = 3.5`, `AUTO_CLEAR_RADIUS = 4.5`, `AUTO_OPEN_DELAY = 2.0`, `CAPTURE_DURATION = 4.0`.
   - Fields on all 4 Gate classes: `gateMode = "auto"`, `autoCloseTimer = 0`, `capturedByFaction = nil`, `captureProgress = 0`, `contested = false`.
   - **Ground Passage (`layer = 0`) Matrix (while `layer = 1` interior arch overpass stays permanently open to `canClimb` infantry!):**
     - `capturedByFaction == Factions.ENEMY` or `gateMode == "locked_open"`: `isOpen = true`, passage `walkable = 0`, `tileAccess = ACCESS_ALL`.
     - `gateMode == "locked_closed"`: `isOpen = false`, passage `walkable = 1`, `tileAccess = ACCESS_ALL`.
     - `gateMode == "auto"`:
       - Hostile within `AUTO_SLAM_RADIUS` (`3.5` tiles of passage) or `autoCloseTimer > 0`: `isOpen = false`, passage `walkable = 1`, `tileAccess = ACCESS_AUTO_GATE_PLAYER`.
       - Clear of close hostiles: `isOpen = true`, passage `walkable = 0`, `tileAccess = ACCESS_AUTO_GATE_PLAYER` (friendlies/civilians retreat & haul goods freely right up until enemies reach the gate; enemies cannot path through `layer = 0`).
   - **Safe Passage Nudging on Slam (`nudgeUnitsFromPassage(gate)`):**
     - Whenever a gate transitions from `isOpen == true` to `isOpen == false` (or a `Drawbridge` raises), any ground unit (`elevationLayer == 0`) currently standing on a closing passage tile is smoothly nudged to the nearest open entrance or exit tile just outside the passage (`updatePosition()` + re-request path if moving) so nobody is ever entombed inside `walkable = 1` tiles!
   - **AI Breach Recognition Fix (`WaveController.lua`):**
     - Update `WaveController:isPathBlockedTo(raider, target)` to pass `raider:getPathProfile()` into `_G.finder:getPath(...)` (instead of 4-arg player default!).
     - Add `gate:blocksEnemyGroundTraffic()` (`true` whenever `capturedByFaction ~= Factions.ENEMY` and `gateMode ~= "locked_open"`) and update `WaveController:findBlockingStructure` / `findNearestBreachTarget` to check `blocksEnemyGroundTraffic()` instead of `struct.isOpen ~= true` — so Raiders and Battering Rams **always** recognize `"auto"` gates as valid breach targets from 50+ tiles away even while the gate is visually open for player peasants!
   - **Roof Capture & Reclaim (`DefenseController:update(dt)`):**
     - Sample living `canClimb` infantry standing on the gatehouse footprint at elevated height (`unit:getWalkingHeight() >= 24`).
     - Enemy > 0 & Player == 0: `contested = true`, advance `captureProgress` to `1.0` over `4.0s` → set `capturedByFaction = Factions.ENEMY`, force gate open (`ACCESS_ALL`), force any linked `Drawbridge` lowered, emit `Events.OnGateCaptured`.
     - Player > 0 & Enemy == 0: decay `captureProgress` to `0`; if previously captured, clear `capturedByFaction = nil`, restore `gateMode`, emit `Events.OnGateReclaimed`.
     - Both > 0: `contested = true`, freeze `captureProgress` while roof melee resolves.
   - Preserve programmatic `gate:toggleGate()` (`isOpen` flip between `"locked_closed"` and `"auto"`/`"locked_open"`).
2. **Linked Drawbridges & Race-Free Moat Restoration (`Drawbridge.lua`, `buildings.lua`, `DestructionController.lua`):**
   - In `buildings.lua` (`DrawbridgeEast` / `DrawbridgeSouth`), record `underlyingMoatCoords` **before** destroying existing `Moat` tiles, and pass `underlyingMoatCoords` into `DrawbridgeEast:new(gx, gy, underlyingMoatCoords)` / `DrawbridgeSouth:new(...)`.
   - `Drawbridge` gains `bridgeMode` (`"auto"`, `"locked_open"`, `"locked_closed"`), auto-links to any adjacent Gatehouse within 2 tiles when in `"auto"` mode (applying `ACCESS_AUTO_GATE_PLAYER` while lowered in `"auto"`, raising at `<= 3.5` tiles, and forcing lowered if the linked gatehouse is enemy-captured).
   - Add `Drawbridge:onDestroyedInWorld()` invoked by `DestructionController:destroyAtLocation` **after** `revertWalkability` completes (never inside `Drawbridge:destroy()`!), respawning `Moat:new(tx, ty)` on every saved `underlyingMoatCoords` tile so `walkable = 1` stays intact and `State:destroy()` / save-load teardown never spawns phantom moats.
3. **Diegetic Gatehouse & Drawbridge ActionBar Panel (`states/ui/fortifications/gatehouse_ui.lua`, `STATE_GATEHOUSE = 24`):**
   - Register `STATE_GATEHOUSE = 24` in `states/ui/states.lua`, `ActionBar.lua`, `states/ui/init.lua`, and `states/game.lua` (`Escape` close).
   - `Gate:onClick()` and `Drawbridge:onClick()` open `gatehouse_ui` (`ActionBar:switchMode("gatehouse")`) showing structure name, HP, live badge (`Open (Auto)`, `Closed (Auto)`, `Locked Open`, `Locked Closed`, `Contested!`, `Captured!`), linked drawbridge status, and 3 tactile mode buttons (`Auto`, `Lock Open`, `Lock Closed`) + slot-12 `backButton`, with headless `setStructure`, `selectMode`, and `buildViewModel` helpers.
   - Full save/load persistence for `gateMode`, `capturedByFaction`, `captureProgress`, `autoCloseTimer`, `bridgeMode`, and `underlyingMoatCoords`.

**Phase 3 Tasks:**
- [x] Add `Events.OnGateCaptured` and `Events.OnGateReclaimed` to `objects/Enums/Events.lua`.
- [x] Implement `objects/Combat/GatehouseBehavior.lua` (Smart `"auto"` 3.5-tile slam + friendly retreat, passage unit nudging, `"locked_open"`/`"locked_closed"`, roof capture/reclaim) across all 4 Gatehouse classes and register in `DefenseController.lua`.
- [x] Update `WaveController.lua` (`isPathBlockedTo` profile forwarding + `blocksEnemyGroundTraffic()`) so distant raiders/rams always target `"auto"` gates as blocking fortifications.
- [x] Upgrade `Drawbridge.lua` (`DrawbridgeEast`/`DrawbridgeSouth` + `buildings.lua` + `DestructionController.lua`) with gatehouse auto-linking, `bridgeMode`, and post-revert `onDestroyedInWorld()` `Moat` restoration.
- [x] Register `STATE_GATEHOUSE = 24` and build `states/ui/fortifications/gatehouse_ui.lua` wired into `ActionBar.lua`, `states/ui/init.lua`, and `states/game.lua`.
- [x] Create `spec/fortifications_phase3_gatehouse_spec.lua` (registered in `spec/objects_spec.lua`) verifying friendly retreat vs. enemy block in `"auto"`, 3.5-tile slam & passage unit nudging, distant AI breach recognition, roof capture & reclaim, linked drawbridge + moat restoration on combat destruction, UI mode switching, and save/load round-trip.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 4: True Wall-Scaling Siege (`SiegeLadder`, `Ladderman`, & Non-Bashing `SiegeTower` Boarding)

**Goal:** Replace placeholder `Ladderman` and `SiegeTower` melee stubs with authentic wall-scaling mechanics: destructible/pushable `SiegeLadder`s, grounded non-bashing `SiegeTower` boarding ramps (`400 HP`, immune to push-off, zero sprite levitation), boiling-oil vulnerability on ladders, and leak-free ramp cleanup.

**Files in Scope:**
- `objects/Structures/SiegeLadder.lua` (new)
- `objects/Units/Ladderman.lua`
- `objects/Units/SiegeTower.lua`
- `objects/Combat/UnitStats.lua`
- `objects/Controllers/DefenseController.lua`
- `objects/Controllers/DestructionController.lua`
- `objects/Controllers/Commander.lua`
- `spec/siege_spec.lua`
- `spec/fortifications_phase4_wall_scaling_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** `Digger` UI & wall/small-tower undermining (Phase 5), `WaveController` siege AI & localization (Phase 6).

**Technical Specifications:**
1. **`SiegeLadder` Attachment & Defender Push-Off (`objects/Structures/SiegeLadder.lua`, `DefenseController.lua`):**
   - Lightweight destructible ramp entity (`IS_WALL_ATTACHMENT = true`, `health = 80`) placed on a cardinal ground tile `(gx, gy)` adjacent to a living `StoneWall` (`bridgeHeight = 24`) or `WalkableWoodenWall` (`bridgeHeight = 18`) — rejected if `(gx, gy)` contains a `Moat`, water, blocking building, or existing bridge.
   - Stamps `(gx, gy)` with `walkable = 0`, `walkingHeight = bridgeHeight`, and `tileAccess = ACCESS_CLIMB_BRIDGE` (since base `Unit`, `Knight`, and `SiegeEngine` have `canClimb = false` from Phase 1, **only infantry `Soldier`s climb or elevate visually on `(gx, gy)`, while any non-climbing unit stays grounded at `h = 0`**!).
   - Renders leaning ladder quad (`anim_boiled_oil_ladder (1)`) oriented toward `(wallGX, wallGY)` and plays `ladder_01..03`.
   - **Defender Push-Off Counterplay:** When any living infantry hostile to `ladder.faction` stands on `(wallGX, wallGY)` (or adjacent elevated rampart tile `<= 1.5` tiles away at `h >= 36`), advances `pushOffProgress` (`1.5s` base, faster with multiple defenders). At `1.0`: plays `ladderbreak_01..02`, deals `20` knock-down fall damage to any climbers currently on `(gx, gy)` (`elevationLayer = 0`), and destroys the ladder.
   - **Shared Bridge Teardown (`DefenseController:restoreGroundBridgeTile(gx, gy)`):** Zeroes `walkingHeight` and clears `ACCESS_CLIMB_BRIDGE` on `(gx, gy)` only when no active `SiegeLadder`, docked `SiegeTower`, or permanent `Stairs` remains on `(gx, gy)`. Triggered on ladder push-off, ladder HP death (e.g. fire/boiling oil/melee), and supporting-wall collapse in `DestructionController`.
2. **`Ladderman` Placement Loop (`objects/Units/Ladderman.lua`, `Commander.lua`):**
   - Fields: `self.hasLadder = true`, `self.ladderTargetWall = nil`, `self.ladderPlaceTile = nil`, `self.placeTimer = 0`.
   - `Ladderman:orderPlaceLadder(wall)` (also invoked when `attackTarget(wall)` or right-clicking a climbable `StoneWall`/`WalkableWoodenWall` while `hasLadder == true`):
     - Finds nearest valid cardinal ground tile `(gx, gy)` adjacent to `wall`, paths there in `state = "Placing ladder"`, plays `body_ladder_bearer_break` (`0.5s`), spawns `SiegeLadder:new(gx, gy, wall, self.faction)`, sets `self.hasLadder = false`, and returns to `"Idle"`.
   - Persist `hasLadder` and queued `ladderTargetWall` coords across `serialize()`/`load()`.
3. **Non-Bashing `SiegeTower` Docking & Grounded Boarding Ramp (`SiegeTower.lua`, `UnitStats.lua`, `spec/siege_spec.lua`):**
   - **Bomb Legacy Melee Bashing:** Set `UnitStats.SiegeTower.meleeDamage = 0` (`structureDamageMultiplier = 0`) and update `spec/siege_spec.lua` so `SiegeTower` is tested as a wall-docking boarding engine rather than a 100-damage battering ram!
   - **Zero Hull Levitation:** Because `SiegeEngine:canClimb()` is `false` and `Unit:getWalkingHeight()` returns `0` when `not self:canClimb()`, the docked `SiegeTower` sprite at `(dockGX, dockGY)` renders firmly at ground height `0` even while stamping `walkingHeight = 24`/`18` for climbing infantry!
   - `SiegeTower:orderDockWall(wall)` (also triggered by `attackTarget(wall)` or player right-click on `StoneWall`/`WalkableWoodenWall` when crewed):
     - Paths to nearest valid cardinal ground tile `(dockGX, dockGY)` adjacent to `wall` (blocked by `Moat`/water) in `state = "Docking"`.
     - On arrival: calls `dockToWall(wall)` → faces wall, calls `deployBridge()`, sets `self.docked = true`, `self.state = "Docked"`, registers in `DefenseController:registerDockedSiegeTower(self)`, and stamps `(dockGX, dockGY)` with `walkingHeight = 24`/`18` + `ACCESS_CLIMB_BRIDGE`.
     - Immune to defender push-off (must be destroyed via its `400 HP` / `12` armor hull!).
     - Calls `undock()` (`retractBridge()` + `restoreGroundBridgeTile`) automatically on movement order (`gotoUserWaypoint`, `attackMove`), `die()`/`finishDeath()`, or `dockedWall` destruction in `DestructionController`.
   - Persist `docked`, `dockGX`, `dockGY`, and `dockedWallCoords` across `serialize()`/`load()`.

**Phase 4 Tasks:**
- [x] Implement `objects/Structures/SiegeLadder.lua` (climbable infantry bridge, defender push-off & knock-down damage, serialization) and bridge registries + `restoreGroundBridgeTile` in `DefenseController.lua` & `DestructionController.lua`.
- [x] Upgrade `objects/Units/Ladderman.lua` with `hasLadder`, `orderPlaceLadder(wall)`, placement animation/SFX, right-click targeting in `Commander.lua`, and serialization.
- [x] Remove legacy wall-bashing damage from `SiegeTower` (`UnitStats.lua`, `SiegeTower.lua`, updating `spec/siege_spec.lua`) and implement `orderDockWall`, `dockToWall`, `undock`, grounded hull rendering, and serialization.
- [x] Create `spec/fortifications_phase4_wall_scaling_spec.lua` (registered in `spec/objects_spec.lua`) verifying ladder placement & infantry climb-to-melee on wall archers, boiling oil hitting ladder climbers, defender push-off, SiegeTower docking without hull levitation, push-off immunity, clean undock/wall-collapse teardown, and save/load persistence.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 5: Stronghold-Style Digger (Tunneler) UI, Line-Drag Moat Workflow & Wall/Small-Tower Undermining

**Goal:** Give `Digger`s a responsive player command workflow (`digIconButton` click-or-drag Bresenham line for Dig/Fill Moat + context right-click) and animated Stronghold-style undermining against **Walls and small/perimeter Towers only**, countered by unfilled Moats.

**Files in Scope:**
- `objects/Units/Digger.lua`
- `objects/Controllers/Commander.lua`
- `states/ui/units/units_control.lua`
- `spec/fortifications_phase5_digger_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** `WaveController` siege AI, AI Lord wave compositions, localization & end-to-end castle siege verification (Phase 6).

**Technical Specifications:**
1. **Animated `Digger` Task Queue & Stronghold Sapping Rules (`objects/Units/Digger.lua`):**
   - Keep direct synchronous `Digger:digMoat(gx, gy)` and `Digger:fillMoat(gx, gy)` intact as the atomic tile mutators called upon work completion (and by `spec/defenses_spec.lua`).
   - **Strict Sapping Whitelist (`Digger.static.SAPPABLE_CLASSES`):**
     - Allowed: `StoneWall`, `WalkableWoodenWall`, `WoodenWall`, `StoneStairs`, `WoodenStairs`, `WoodenTower`, `WoodenPerimeterTower`, `PerimeterTower`.
     - Disallowed (`Digger:canUndermine(structure)` returns `false, "unsappable_fortification"`): heavy towers (`DefenseTower`, `WoodenDefenseTower`, `SquareTower`, `RoundTower`), all 4 Gatehouse classes (`StoneGate`, `StoneGateBig`, `WoodenGate`, `WoodenGateBig`), and non-fortification buildings!
   - **Moat Counterplay (`Digger:findApproachTileForSap(structure)`):**
     - Searches cardinal/adjacent ground tiles bordering `structure` from the Digger's reachable side; if an unfilled `Moat` blocks all adjacent sap positions (or sits between the approach line and `structure`'s outer face), `orderUndermine` returns `false, "blocked_by_moat"`!
   - **Animated Task Loop (`Digger:update(dt)`):**
     - `orderDigMoat(tiles)` / `orderFillMoat(tiles)`: queues `{ kind = "dig_moat" | "fill_moat", gx = x, gy = y }`, paths to an adjacent walkable ground tile, plays `body_tunnelor_dig` + `moatdig1..4` for `MOAT_WORK_DURATION = 2.5s`, executes `digMoat`/`fillMoat`, and advances to the next queued tile.
     - `orderUndermine(structure)`: paths to the unmoated adjacent sap tile, enters `state = "Undermining"`, plays `body_tunnelor_dig` + `tunnel1..4` for `SAP_DURATION = 6.0s`, then collapses the wall / small-or-perimeter tower (`structure:takeDamage(550, self)`, enough to collapse a `400 HP` `StoneWall` or `500 HP` `PerimeterTower` and trigger Phase 2 defender fall damage!).
     - Cleanly cancels queue/timer on `stop()`, `gotoUserWaypoint()`, or `die()`, and serializes `diggerQueue`, `currentTask`, and `workTimer`.
2. **Click-or-Drag `dig_moat` Tool & Context Right-Click (`Commander.lua`, `units_control.lua`):**
   - Wire `digIconButton.OnClick` in `states/ui/units/units_control.lua` to `Commander:beginDigMode()` (`commandMode = "dig_moat"`).
   - In `Commander.lua`:
     - Left-press + drag + left-release in `"dig_moat"` mode traces a Bresenham line from `(dragStartGX, dragStartGY)` to `(releaseGX, releaseGY)` (rendering cyan/amber tile preview boxes in `Commander:draw()` **without** running `selectUnitsInArea` on release!):
       - Clicking a sappable hostile/target fortification issues `orderUndermine(struct)` (showing warning tooltip if unsappable or blocked by moat).
       - Dragging over existing `Moat` tiles distributes `orderFillMoat` round-robin across selected `Digger`s.
       - Dragging over clear flat ground tiles distributes `orderDigMoat` round-robin across selected `Digger`s (skipping Keep radius, water, cliffs, and occupied structures).
     - Context right-click when `Digger`s are selected: right-click `Moat` → `orderFillMoat`; right-click sappable enemy wall / small tower → `orderUndermine`.

**Phase 5 Tasks:**
- [x] Implement `Digger.static.SAPPABLE_CLASSES`, `canUndermine`, moat-block check, animated `orderDigMoat` / `orderFillMoat` / `orderUndermine` task queue, and serialization in `objects/Units/Digger.lua`.
- [x] Wire `digIconButton` in `states/ui/units/units_control.lua` and implement click/drag Bresenham `dig_moat` mode + preview rendering + context right-click in `objects/Controllers/Commander.lua` (preserving Digger selection on drag release).
- [x] Create `spec/fortifications_phase5_digger_spec.lua` (registered in `spec/objects_spec.lua`) verifying drag-line moat dig/fill distribution, sapping `StoneWall` & `PerimeterTower` (with defender fall damage), rejection of `SquareTower`/`StoneGate` sapping, `Moat` blocking sapping until filled, selection retention after drag, and save/load round-trip.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 6: Combined-Arms Castle-Siege AI (`WaveController` & `AILordProfiles`), Localization & E2E Verification

**Goal:** Teach `WaveController` how to execute coordinated castle sieges (ladders, siege towers, moat-filling & wall-sapping diggers, rampart-clearing & gate-capturing assault infantry), enrich AI Lord siege rosters safely, add ENG/POR localization strings, and verify the complete castle-siege loop end-to-end.

**Files in Scope:**
- `objects/Controllers/WaveController.lua`
- `objects/Controllers/AILordProfiles.lua`
- `objects/Controllers/DiplomacyController.lua`
- `locale/source/strings.yaml`
- `locale/por.yaml`
- `states/ui/fortifications/gatehouse_ui.lua`
- `states/ui/units/units_control.lua`
- `spec/fortifications_phase6_siege_e2e_spec.lua` (new)
- `spec/objects_spec.lua`

**Technical Specifications:**
1. **Role-Based Combined-Arms Siege AI (`objects/Controllers/WaveController.lua`):**
   - Tactical queries:
     - `findBestWallForScaling(raider, keep)`: finds nearest unmoated living `StoneWall`/`WalkableWoodenWall` along the approach to `keep` (preferring walls with player archers or adjacent to a Gatehouse).
     - `findBlockingMoat(raider, keep)`: finds nearest unfilled `Moat` tile along the approach corridor to `keep` or blocking walls.
     - `findActiveWallBridge(raider, maxDist)`: finds nearest allied `SiegeLadder` or docked `SiegeTower` within `maxDist` (`18` tiles).
     - `findSappableFortification(raider, keep)`: finds nearest unmoated sappable wall or small/perimeter tower (`Digger:canUndermine`) blocking the approach.
     - `findCaptureableGatehouse(raider)`: finds nearest uncaptured player Gatehouse reachable along connected ramparts/overpasses.
   - Per-role execution in `WaveController:updateRaiderAI()`:
     - **`Ladderman` (`hasLadder == true`)**: orders `orderPlaceLadder(wall)` on `findBestWallForScaling`; once `hasLadder == false`, acts as light skirmisher.
     - **`SiegeTower` (`isCrewed()` & not `docked`)**: orders `orderDockWall(wall)` on `findBestWallForScaling`; once `docked == true`, holds `Docked` state as a permanent boarding ramp for the assault wave!
     - **`Digger`**: if `findBlockingMoat` finds a trench blocking the approach (or blocking a wall for scaling/sapping), calls `orderFillMoat({ { gx = mx, gy = my } })`; else targets `findSappableFortification` with `orderUndermine(target)`.
     - **Assault Infantry (`Spearman`, `Maceman`, `Swordsman`, `Pikeman`)**:
       - If already elevated (`getWalkingHeight() >= 24`): prioritize clearing elevated player defenders within `12` tiles, then advance onto `findCaptureableGatehouse` roof to capture the gatehouse and open the portcullis (or descend inner gatehouse/placed stairs into the courtyard toward the Keep!).
       - If on ground and `isPathBlockedTo(raider, keep)`: if `findActiveWallBridge(raider, 18)` exists, climb onto the connected wall/gatehouse roof instead of bashing 400-HP stone walls by hand; otherwise attack the blocking gate/wall alongside `BatteringRam`s.
2. **AI Lord Siege Escalation & Alerts (`AILordProfiles.lua`, `WaveController.lua`, `DiplomacyController.lua`):**
   - Add optional late-wave `escalationUnits` (`waveNumber >= 2` / `siegeStartWave`) on AI Lord profiles so wave-1 deterministic unit templates in `spec/freebuild_raiders_spec.lua` and `spec/military_campaign_missions_spec.lua` remain 100% intact while escalating waves bring specialists:
     - `baron_rickard`: `Ladderman` wall-scalers alongside `BatteringRam`.
     - `lady_seraphina`: `Ladderman` flanking teams alongside `Crossbowman` & `PortableShield`.
     - `duke_aldric`: `SiegeTower` boarding engines in siege waves alongside `Catapult` & heavy infantry.
     - `lord_malcor`: `Digger` moat-fillers/sappers alongside `Trebuchet` & `Pikeman`.
   - Subscribe `DiplomacyController` to `Events.OnGateCaptured` and `Events.OnGateReclaimed` for tactical HUD alerts.
3. **ENG & POR Localization (`locale/source/strings.yaml`, `locale/por.yaml`):**
   - Add `fortifications.*` keys for Gatehouse UI (`auto`, `lockOpen`, `lockClosed`, `statusOpenAuto`, `statusClosedAuto`, `statusLockedOpen`, `statusLockedClosed`, `statusContested`, `statusCaptured`, `linkedDrawbridge`), unit control tooltips (`digMoatTooltip`, `crewOilPotTooltip`), and alerts (`gateCaptured`, `gateReclaimed`, `sapBlockedByMoat`, `unsappableTarget`).
4. **Full Castle-Siege E2E Verification (`spec/fortifications_phase6_siege_e2e_spec.lua`):**
   - Build a complete castle fixture (`Keep`, crenellated `StoneWall` curtain, sheer-walled `SquareTower` + `PerimeterTower` connected to walls, courtyard-oriented `StoneGate` in `"auto"` mode + linked `Drawbridge` over `Moat`, wall `Archer`s, and `Engineer`-crewed `BoilingOilPot`) and verify:
     1. Player `Archer` climbs inner courtyard gate stairs, crosses the `layer = 1` gatehouse arch overpass while the gate below closes, fires with `+4` elevation range bonus, and receives `0.55x` crenellated cover while civilians/cavalry refuse to climb battlements.
     2. Friendly peasant retreats through `"auto"` gate before enemy arrival; gate slams at `<= 3.5` tiles (nudging any mid-passage unit out safely); distant enemy raiders recognize the `"auto"` gate as a blocking fortification and ground melee cannot hit wall archers through sheer `48`-px walls/towers.
     3. Enemy `Digger` cannot sap `StoneGate` or `SquareTower`, fills a blocking `Moat` tile, and undermines an adjacent `StoneWall` / `PerimeterTower` — inflicting collapse fall damage on the elevated defender and cascade-destroying the mounted `BoilingOilPot`.
     4. Enemy `Ladderman` places a `SiegeLadder` (climber takes boiling oil / defender push-off knock-down damage); enemy `SiegeTower` docks without hull levitation (immune to push-off) and boards an enemy `Maceman` onto the ramparts.
     5. Boarded `Maceman` marches onto the `StoneGate` roof, captures it after `4.0s` (`OnGateCaptured`), forces the portcullis open and linked `Drawbridge` lowered, and descends the inner courtyard gate stairs toward the Keep.
     6. Full `State:serialize()` / `State:load()` round-trip preserves every fortification layer, access bit, `innerSide`, `elevationLayer`, gate/drawbridge mode & underlying moats, `SiegeLadder`, docked `SiegeTower`, and `Digger` queue cleanly.

**Phase 6 Tasks:**
- [x] Implement combined-arms siege AI roles (`Ladderman`, `SiegeTower`, `Digger`, rampart-assault & gate-capturing infantry) in `objects/Controllers/WaveController.lua`.
- [x] Add wave-escalating specialist rosters (`escalationUnits`) in `objects/Controllers/AILordProfiles.lua` & `WaveController.lua` and wire `OnGateCaptured`/`OnGateReclaimed` alerts in `DiplomacyController.lua`.
- [x] Add English & Portuguese localization strings in `locale/source/strings.yaml` and `locale/por.yaml` and wire them into `gatehouse_ui.lua` and `units_control.lua`.
- [x] Create `spec/fortifications_phase6_siege_e2e_spec.lua` (registered in `spec/objects_spec.lua`) verifying the complete castle-siege battle flow and full `State` save/load round-trip.
- [x] Run final repository-wide verification (`love . --test` headless Busted suite + CI `luacheck` + strict `luacheck` on all new/modified `.lua` files).

---

## Current State

- **Archived Roadmap:** Completed 5-phase Unified Economy, Diegetic Building Controls & Feature-Gating plan archived verbatim at `archive/roadmaps/unified_economy_diegetic_ui_plan.md`.
- **Plan Status:** **All 6 Phases Complete (35/35 tasks completed)** — Castle-Siege Fortifications, Elevation Combat & Wall-Scaling Siege plan fully implemented and verified.
- **Phase 1 Summary:**
  - Replaced legacy tile-rounding (`math.round` / `math.floor(+0.5)`) in `Unit:animate()`, `PitchDitch`, `KillingPits`, and `Commander:drawHealthbar()` with `math.floor` / `Unit:getTileCoords()`, and fixed the hardcoded `0..2` obstacle-clear bug on 5x5 and 7x7 Gatehouses in `objects/buildings.lua`.
  - Created canonical `libraries/jumper/core/node_ffi.lua` (shared by `libraries/pathfinding_thread.lua`, `spec/fortifications_spec.lua`, and `spec/remaining_issues_spec.lua`) adding `accessFlags` and `layer` plus `ACCESS_ALL` / `ACCESS_AUTO_GATE_PLAYER` / `ACCESS_CLIMB_BRIDGE`.
  - Added sparse `Map.overpassHeightmap` & `Map.tileAccessMap` with `isLayerWalkable`, `getEffectiveWalkingHeight`, dual-channel `{ "overpass", ... }` / `{ "access", ... }` sync, `Map:resize()` preservation, sparse serialization/deserialization (clearing stale values on legacy saves), and full-footprint cleanup in `DestructionController:destroyAtLocation`.
  - Removed exterior `ENTRY_HEIGHT` ground ramps from all 7 Tower classes (uniform sheer-walled decks) and converted all 4 Gatehouse classes to Keep-oriented `innerSide` courtyard stairs (persisted across save/load, explicit `options.innerSide` override) with interior-arch-only `overpassHeight` (`getArchOverpassTiles()`).
  - Upgraded `grid.lua` (sparse `layer = 1` overpass nodes stored with GC-rooted `ffi.new("node[1]")` buffers, `Grid.canStepNode`, `hasOverpassNear`, `canClimb` & `ACCESS_AUTO_GATE_PLAYER` filtering), `jps.lua` (layer-aware goal matching & jump-point stops at layer/overpass-adjacency/height/access transitions), `path.lua` (`Path:fill()` preserves `layer = 1`), `pathfinder.lua`, and `pathfinding_thread.lua` (layer-aware start/end checks & `{ x, y, 1 }` serialization).
  - Partitioned `PathController` cache by `profileKey` (keeping default key `"1:1:0:0"` in `self.paths` for backwards compatibility with existing specs/callers and unified FIFO eviction). Wired `Unit.elevationLayer` (with transition tracking & clamping when overpass disappears), `Unit:canClimb()` (`true` on `Soldier`/`Lord`; `false` on `Unit`, civilians, animals, `Knight`, `SiegeEngine`), `Unit:getWalkingHeight()`, and layer-/elevation-aware `Commander:resolveClickTargetLayer` & `Commander:floodfill`.
  - Note: Because `struct node` keeps `short _g, _h, _f`, diagonal and straight steps over wide `StoneGateBig` arches tie at `_f = 4` (both remain at rampart height `48`). Also `spec/fortifications_phase1_pathing_spec.lua` guards against earlier economy specs assigning `Object.deserialize` (matching `freebuild_raiders_spec.lua` / `battle_summary_flow_spec.lua`).
- **Phase 2 Summary:**
  - Enforced deterministic mouse input priority in `objects/objects.lua`, `objects/Controllers/Commander.lua`, and `states/game.lua`: active `BuildController` forwards clicks past clickable structures; `DestructionController`, `BrushController`, and `Commander.commandMode` prevent `structure:onClick()` and civilian `unit_details` collisions; clickable `Structure`s take priority over non-`Soldier` civilians; legacy right-click `_G.selectedUnit:gotoUserWaypoint` yields when `#Commander.selectedUnits > 0` or `BuildController.active`; `Commander` consumes left/right releases after `commandMode` actions so selection is preserved; `Escape` cancels active `commandMode`.
  - Added ranged elevation bonuses/penalties (`Soldier:getElevationRangeBonus`, `getEffectiveAttackRange`, `getEffectiveAggroRange`) wired across `getScanRadius()`, `findNearestHostile()` (always checking `getEffectiveAttackRange(obj)` in `stand_ground`), `setStance()`, `takeDamage()`, and `updateAttacking()`. Fixed `Soldier:performRangedAttack` to sample units via `target:getTileCoords()` and pass `originHeight`, `targetHeight`, and `targetLayer` to `ArrowController:shootProjectile` (falling back to plain `shootArrow(self, tx, ty, onHit)` for legacy test mocks).
  - Upgraded `ArrowController` with `targetLayer` / `targetHeight` / `targetTileGX` / `targetTileGY` aiming & shadow elevation (so ground→`layer = 1` gate overpass arrows impact at `h = 48`/`36`, while ground→ground arrows fly cleanly through open gate passages) and directional cover (`0.55x` crenellated `StoneWall`, `0.80x` uncrenellated `StoneWall`, `0.60x` Stone Towers & Stone Gates including `*Alias` / subclasses / open `WoodenGate` arch fallback, `0.75x` Wood Towers/Walkable Walls/Wood Gates, bypassing cover when `attackerHeight + 12 >= targetHeight`, ignoring `IS_WALL_ATTACHMENT`, and preserving legacy 2-arg `0.6x` on crenellated `StoneWall`).
  - Added `Soldier:canMeleeReach(target)` (`|hA - hB| <= 28` for unit targets, `true` for structures), elevation-/layer-filtered `Soldier:findAdjacentWalkableTile(target)` returning `(bestX, bestY, bestLayer)`, ranged fire fallback at `dist <= 1.5` when vertically separated, `stand_ground` / non-climbing `takeDamage` aggro guards, and transient `3.0s` `unreachableTargets` drop/cooldown on missing ramp or `"No path"`.
  - Marked `BoilingOilPot.static.IS_WALL_ATTACHMENT = true`, expanded `buildings.lua` `allowedObstacleClasses` to all walkable walls/towers/gates/`*Alias` with `max(walkingHeight, overpassHeight) >= 36` and duplicate rejection (`isWallAttachment = true` skips `terrainSetHeight` and offsets preview ghost/batch highlight in `BuildController`), added `getMountedElevation()` offset in `Object.lua` (`render`/`updateVertex`) and `Structure.lua` (`animate`), updated `BoilingOilPot:canHitUnit(unit)` to hit `0`/`18`/`24` while sparing `>= 36` rampart defenders, and ensured `BoilingOilPot:load` registers into `_G.state.object` if absent so standalone `deserialize()` makes the pot discoverable.
  - Updated `DestructionController:destroyAtLocation` (plus optional 6th arg `explicitTarget` passed from `Structure:takeDamage`) so player demolition of a tile with an `IS_WALL_ATTACHMENT` removes only the attachment, while destroying a base fortification (`WALKABLE_HEIGHT >= 24`) applies armor-bypassing collapse fall damage (`max(25, floor(maxHealth * 0.45) + 15)`) to elevated units (`>= 24`, sparing `layer = 0` ground units under a collapsing gate), clears their paths/`elevationLayer`, and cascade-destroys mounted `BoilingOilPot`s (releasing surviving `Engineer`s back to `"Idle"`).
  - Wired `oilIconButton.OnClick` in `states/ui/units/units_control.lua` to `Commander:beginAssignOilPotMode()`, added `Commander:findFriendlyOilPotAtTile` (guarded for minimal test states without `state.object`) / `issueAssignOilPot` / right-click assignment, and implemented `Engineer:orderCrewOilPot(pot)` (`"Going to oil pot"` / `"Operating oil"` states, `leaveOilPot()` cleanup, and cycle-free save/load via plain `targetOilPotCoords` on `Engineer` rather than recursive `serializeObject`).
- **Verification Status (Post-Phase 2):** `1,258` Busted specs passing (`0` failures, `0` errors, `0` pending in `29.33s`), repo-wide CI `luacheck` clean (`0` warnings / `0` errors), and strict `luacheck` clean on `spec/fortifications_phase2_combat_oil_spec.lua` (`0` warnings / `0` errors).
- **Phase 3 Summary:**
  - Added `Events.OnGateCaptured = 34` and `Events.OnGateReclaimed = 35` in `objects/Enums/Events.lua`.
  - Implemented `objects/Combat/GatehouseBehavior.lua` across all 4 Gatehouse classes (`StoneGate`, `StoneGateBig`, `WoodenGate`, `WoodenGateBig`) and registered gatehouses in `DefenseController.lua` (updated before drawbridges so linked bridges react on the same frame). Supports `"auto"` (default: `isOpen = true` with `ACCESS_AUTO_GATE_PLAYER` for friendly retreat and enemy ground path blocking; slams at `<= 3.5` tiles measured to passage tile centers `(tx + 0.5, ty + 0.5)` with hysteresis band up to `4.5` tiles and `2.0s` reopen delay), `"locked_open"`, `"locked_closed"`, safe passage unit nudging on close (tie-breaking toward `innerSide` courtyard and skipping `elevationLayer ~= 0` / elevated `>= 24` arch defenders), programmatic `toggleGate()` flip between `"locked_closed"` and `"auto"`, and `4.0s` uncontested roof capture/reclaim (`canClimb` infantry at `h >= 24`, contested freeze, enemy capture forces portcullis open with `ACCESS_ALL` and lowers linked drawbridges; reclaim restores `gateMode`).
  - Updated `WaveController.lua` (`structureBlocksEnemyGroundTraffic` via `gate:blocksEnemyGroundTraffic()` in `findBlockingStructure` and `findNearestBreachTarget`, plus forwarding `raider:getPathProfile(0)` in `isPathBlockedTo`) so distant raiders and rams recognize uncaptured `"auto"` gates as valid blocking breach targets while skipping `"locked_open"` / enemy-captured gates.
  - Upgraded `Drawbridge.lua` (`DrawbridgeEast`/`DrawbridgeSouth`), `objects/buildings.lua` (captures `underlyingMoatCoords` before destroying moats), and `DestructionController.lua` (invokes `structure:onDestroyedInWorld()` after `revertWalkability` finishes) with `bridgeMode` (`"auto"`, `"locked_open"`, `"locked_closed"`), auto-linking to Gatehouses within Chebyshev distance `<= 2`, raising in sync when a linked `"auto"` gate slams (or hostiles enter `<= 3.5` tiles) with unit nudging, forcing lowered when the linked gate is enemy-captured, and race-free idempotent `Moat` restoration on combat destruction/demolition without spawning phantom moats during `destroy()` teardown.
  - Registered `STATE_GATEHOUSE = 24` across `states/ui/states.lua`, `states/ui/ActionBar.lua` (`setChosenGatehouse` and clearing on mode switch), `states/ui/init.lua`, and `states/game.lua` (`refreshUI` tick + `Escape` close), and built `states/ui/fortifications/gatehouse_ui.lua` (title, HP, live status badge, linked drawbridge/gatehouse status, `Auto`/`Lock Open`/`Lock Closed` buttons with custom `.Draw` hooks + `loveframes.basicfontsmall`, slot-12 back button, and headless `setStructure`/`selectMode`/`buildViewModel`/`refreshUI` helpers). Switched `Gate:onClick()` and `Drawbridge:onClick()` to open the panel.
  - Updated `spec/raids_and_destruction_spec.lua` (`"auto"` vs `"locked_open"` gate test), `spec/fortifications_spec.lua` and `spec/defenses_spec.lua` (cleared `gateMode`/`bridgeMode` when simulating legacy saves without `isOpen`/`isLowered`), and added `spec/fortifications_phase3_gatehouse_spec.lua` (registered in `spec/objects_spec.lua`).
  - Note: `spec/fortifications_phase3_gatehouse_spec.lua` requires `ActionBar` and `GatehouseUI` lazily inside `before_each()` to match `spec/economy_phase4_building_panels_spec.lua` (avoiding `spec/house_upgrade_spec.lua`'s load-time `mockActionBar`), and uses `StoneGateEast` (registered in `objects/buildings.lua`) for `BuildingManager:add` tests.
- **Verification Status (Post-Phase 3):** `1,266` Busted specs passing (`0` failures, `0` errors, `0` pending in `30.79s`), repo-wide CI `luacheck` clean (`0` warnings / `0` errors across `492` files), and strict `luacheck` clean on `objects/Combat/GatehouseBehavior.lua`, `states/ui/fortifications/gatehouse_ui.lua`, and `spec/fortifications_phase3_gatehouse_spec.lua` (`0` warnings / `0` errors).
- **Phase 4 Summary:**
  - Created `objects/Structures/SiegeLadder.lua` (`IS_WALL_ATTACHMENT = true`, `GROUND_MOUNTED = true`, `health = 80`, `DESTRUCTIBLE = true`, `anim_boiled_oil_ladder (1)`, `ladder_01..03` / `ladderbreak_01..02`) with strict `canPlaceAt` / `findValidTileForWall` / `place` validation for cardinal ground tiles adjacent to living `StoneWall` (`24`) or `WalkableWoodenWall` (`18`) (rejecting diagonal tiles, non-climbable walls/towers/gates, water, unfilled `Moat`s, blocking structures/stairs, elevated/overpass tiles, and duplicate bridges). Allows wall-less `SiegeLadder:new(gx, gy)` with `isBridgeActive = false` so `spec/buildings_serialization_spec.lua` passes cleanly while `SiegeLadder.static.place` remains strictly validated. Overrides `render()` / `updateVertex()` so ladders stay ground-mounted instead of lifting by `bridgeHeight`.
  - Added defender push-off counterplay in `SiegeLadder:update(dt)` (`1.5s` base for 1 elevated hostile infantry within `1.5` tiles of `(wallGX, wallGY)` at `h >= 36`, accelerating by `+0.5x` per extra defender; decays when defenders leave). On completion, `pushOff()` plays `ladderbreak_01..02`, clears paths and resets `elevationLayer = 0` for climbers on `(gx, gy)` (using `getTileCoords()`), deals `20` armor-bypassing knock-down damage, and destroys the ladder.
  - Added `siegeLadders` / `dockedSiegeTowers` registries, `getActiveBridgeAt`, `hasActiveBridgeAt`, `restoreGroundBridgeTile` (clears `walkingHeight = 0` and only the `ACCESS_CLIMB_BRIDGE` bit when no active bridge or permanent walkable structure such as `StoneStairs`/`WoodenStairs` remains), and `handleWallDestroyed(structure)` to `objects/Controllers/DefenseController.lua`, invoked for `WALKABLE_HEIGHT >= 24` collapses in `objects/Controllers/DestructionController.lua` to tear down adjacent ladders and undock adjacent siege towers.
  - Upgraded `objects/Units/Ladderman.lua` with `hasLadder` (defaults `true` on legacy saves), `orderPlaceLadder(wall)`, `body_ladder_bearer_break` (`0.5s`) placement animation, `attackTarget(wall)` redirection (falling back to melee skirmish once `hasLadder == false`), cycle-free coord serialization (`ladderTargetWallCoords`, `ladderPlaceTile`, `placeTimer`, `isPlacingLadder`), and order cancellation on movement/stop/die.
  - Removed legacy wall-bashing damage from `SiegeTower` (`UnitStats.SiegeTower.meleeDamage = 0`, `structureDamageMultiplier = 0`) and upgraded `objects/Units/SiegeTower.lua` with `orderDockWall(wall)`, `dockToWall(wall)` (reusing `SiegeLadder.static.canPlaceAt`, stamping `walkingHeight = 24`/`18` + `ACCESS_CLIMB_BRIDGE`, immune to defender push-off, zero hull levitation via `SiegeEngine:canClimb() == false` → `getWalkingHeight() == 0`), automatic `undock()` on `gotoUserWaypoint`/`attackMove`/`patrol`/`die`/`finishDeath` and wall collapse, and full save/load persistence (`docked`, `dockGX`, `dockGY`, `dockedWallCoords`, `dockedWallClassName`, `bridgeHeight`, `dockTargetWallCoords`, `dockPlaceTile`).
  - Added `Commander:findClimbableWallAtTile(gx, gy)` in `objects/Controllers/Commander.lua` so right-clicking friendly climbable walls orders selected `Ladderman`s (with `hasLadder`) and crewed `SiegeTower`s (hostile walls already route via `findHostileAtTile` → `attackTarget`).
  - Updated `spec/siege_spec.lua` (`SiegeTower` docking test asserting zero wall damage, grounded `getWalkingHeight() == 0`, and stamped ramp height `24`) and added `spec/fortifications_phase4_wall_scaling_spec.lua` (registered in `spec/objects_spec.lua`) covering placement validation, `Ladderman` loop + `Commander` right-click routing, JPS infantry climb-to-melee vs `Knight`/`Peasant` rejection, `BoilingOilPot` hitting `h = 24` climbers while sparing `h = 48` defenders, push-off + multi-defender acceleration + HP death teardown, `SiegeTower` docking/push-off immunity/undock/wall-collapse teardown, permanent `StoneStairs` preservation, and `bitser` save/load round-trips.
- **Verification Status (Post-Phase 4):** `1,283` Busted specs passing (`0` failures, `0` errors, `0` pending in `31.58s`), repo-wide CI `luacheck` clean (`0` warnings / `0` errors across `494` files), and strict `luacheck` clean on `objects/Structures/SiegeLadder.lua` and `spec/fortifications_phase4_wall_scaling_spec.lua` (`0` warnings / `0` errors).
- **Phase 5 Summary:**
  - Upgraded `objects/Units/Digger.lua` with `SAPPABLE_CLASSES` (`StoneWall`, `WalkableWoodenWall`, `WoodenWall`, `StoneStairs`, `WoodenStairs`, `WoodenTower`, `WoodenPerimeterTower`, `PerimeterTower`), `canUndermine(structure)` (returning `false, "unsappable_fortification"` for heavy towers, all 4 Gatehouse classes, and non-fortifications), and `findApproachTileForSap(structure)` (checking cardinal footprint borders and Bresenham approach lines for blocking unfilled `Moat`s, returning `nil, nil, "blocked_by_moat"`).
  - Kept synchronous `Digger:digMoat(gx, gy)` / `Digger:fillMoat(gx, gy)` intact as atomic mutators and added animated `orderDigMoat` / `orderFillMoat` (`MOAT_WORK_DURATION = 2.5s`, `body_tunnelor_dig`, `moatdig1..4`) and `orderUndermine` (`SAP_DURATION = 6.0s`, `tunnel1..4`, `SAP_DAMAGE = 550` collapsing 400-HP `StoneWall` and 500-HP `PerimeterTower` with Phase 2 defender fall damage and cascade oil/bridge teardown). Added dynamic adjacent-tile start and invalid-approach re-targeting for multi-digger moat queues, order cancellation on `stop`/`gotoUserWaypoint`/`attackTarget`/`attackMove`/`patrol`/`die`, and `bitser`-safe serialization (`diggerQueue`, `currentTask`, `workTimer`, plus legacy save defaults).
  - Wired `digIconButton.OnClick` in `states/ui/units/units_control.lua` to `Commander:beginDigMode()` and cleared dig drag state on `Escape` in `states/game.lua`.
  - Implemented click-or-drag Bresenham `"dig_moat"` mode in `objects/Controllers/Commander.lua`: round-robin `dig_moat` / `fill_moat` distribution across selected `Digger`s (skipping Keep buffer, water, cliffs via raised-edge check `nh < h` and `TerrainGrid:canPlaceFootprint`, and occupied structures), single-click undermining with `warning_tooltip` / `lastWarning` feedback on unsappable or moat-blocked targets, cyan/amber/red isometric diamond preview rendering in `Commander:drawDigPreview()`, right-click cancel, selection preservation on drag release, and context right-click routing (unfilled `Moat` → `orderFillMoat`; sappable enemy wall/small tower → `orderUndermine` without melee fallback when blocked by moat).
  - Added `spec/fortifications_phase5_digger_spec.lua` (registered in `spec/objects_spec.lua`) covering line-drag dig/fill round-robin distribution & selection retention, Keep/water/cliff/structure skipping, sapping whitelist & rejection of heavy towers/gatehouses, `StoneWall`/`PerimeterTower` undermining + defender fall damage + oil cascade, moat blocking & unlock after fill, context right-click routing, cancellation, and `bitser` save/load round-trips.
- **Verification Status (Post-Phase 5):** `1,291` Busted specs passing (`0` failures, `0` errors, `0` pending in `30.31s`), repo-wide CI `luacheck` clean (`0` warnings / `0` errors across `495` files), and strict `luacheck` clean on `spec/fortifications_phase5_digger_spec.lua` (`0` warnings / `0` errors).
- **Phase 6 Summary:**
  - Implemented combined-arms castle-siege AI in `objects/Controllers/WaveController.lua`: added `findBestWallForScaling`, `findBlockingMoat`, `findActiveWallBridge`, `findSappableFortification`, `findClosestElevatedPlayerDefender`, and bounded rampart/overpass BFS `findCaptureableGatehouse` (checking both `layer = 0` parapets and `layer = 1` arch overpasses with diagonal flank-clearance validation). Wired per-role `updateRaiderAI()` for `Ladderman` (places ladders, falls back to skirmisher once spent), `SiegeTower` (docks flush, holds `Docked` permanently), `Digger` (fills blocking moats then undermines unmoated sappable walls/small towers without resetting active `workTimer`), and assault infantry (`Spearman`/`Maceman`/`Swordsman`/`Pikeman`: climbs allied bridges within `18` tiles when `Keep` is blocked using `"Going to waypoint"` so `Soldier:update` advances smoothly without auto-aggroing ground peasants; clears elevated defenders within `12` tiles; marches onto uncaptured gatehouse roofs and holds `"Idle"` until capture; descends inner courtyard stairs toward the `Keep` after capture).
  - Added wave-escalating specialist rosters (`escalationUnits`) in `objects/Controllers/AILordProfiles.lua` (`baron_rickard` & `lady_seraphina`: `Ladderman`; `duke_aldric`: `SiegeTower`; `lord_malcor`: `Digger`) and integrated them into `WaveController:buildEndlessWave()` preserving wave-1 templates, unit caps (`14`/`20`/`28`), and siege gating — including trimming a duplicate scaled `Catapult` when `maxSiege >= 2` so `duke_aldric` brings combined `Catapult` + `SiegeTower` siege trains on wave 5+.
  - Subscribed `objects/Controllers/DiplomacyController.lua` to `Events.OnGateCaptured` (`"gate_captured"`) and `Events.OnGateReclaimed` (`"gate_reclaimed"`) with dynamic `LanguageController.lines.fortifications.alerts` lookup and clean unsubscribe handling.
  - Added matching `fortifications:` localization sections (`gatehouse`, `units`, `alerts`) in `locale/source/strings.yaml` and `locale/por.yaml`, and wired dynamic ENG/POR lookups into `states/ui/fortifications/gatehouse_ui.lua` (preserving English `GatehouseBehavior.getStatusBadge` strings), `states/ui/units/units_control.lua` (`digIconButton` & `oilIconButton` tooltips refreshed on hover), `objects/Controllers/Commander.lua` (moat-blocked / unsappable warnings), and `DiplomacyController.lua`.
  - Created `spec/fortifications_phase6_siege_e2e_spec.lua` (registered in `spec/objects_spec.lua`) covering escalation rosters & siege caps, ENG↔POR localization switching + gate diplomacy alerts, combined-arms `WaveController` role coordination, all 6 end-to-end castle siege battle stages (archer overpass + range bonus + crenellated cover, `"auto"` gate retreat/slam/nudge/breach target, moat-blocked sapping + wall collapse fall damage & oil cascade, ladder placement/oil/push-off + grounded push-off-immune `SiegeTower`, roof capture lowering drawbridge, and full `State` `bitser` round-trip).
- **Verification Status (Post-Phase 6 / Final):** `1,295` Busted specs passing (`0` failures, `0` errors, `0` pending in `29.24s`), repo-wide CI `luacheck` clean (`0` warnings / `0` errors across `496` files), and strict `luacheck` clean (`0` warnings / `0` errors) on `objects/Controllers/WaveController.lua`, `objects/Controllers/AILordProfiles.lua`, `objects/Controllers/DiplomacyController.lua`, `objects/Controllers/Commander.lua`, `states/ui/fortifications/gatehouse_ui.lua`, and `spec/fortifications_phase6_siege_e2e_spec.lua` (note: `states/ui/units/units_control.lua` retains 14 pre-existing unused shield image locals untouched by Phase 6).

---

## Important File Paths

- **Spatial, Pathfinding & Movement Core:**
  - `libraries/jumper/core/node_ffi.lua` (Phase 1, done) — Canonical FFI `struct node` + minimal tile access flags (`ACCESS_ALL`, `ACCESS_AUTO_GATE_PLAYER`, `ACCESS_CLIMB_BRIDGE`); shared by `pathfinding_thread.lua`, `fortifications_spec.lua`, and `remaining_issues_spec.lua`.
  - `libraries/jumper/grid.lua`, `libraries/jumper/search/jps.lua`, `libraries/jumper/core/path.lua`, `libraries/jumper/pathfinder.lua`, `libraries/pathfinding_thread.lua` — Dual-thread layer-aware JPS with sparse `layer = 1` interior arch overpasses and `canClimb` / auto-gate filtering.
  - `objects/Map.lua` — `collisionMap`, `walkingHeightmap`, sparse `overpassHeightmap`, sparse `tileAccessMap`, `isLayerWalkable`, `getEffectiveWalkingHeight`, dual-channel sync & serialization.
  - `objects/Controllers/PathController.lua` — Profile- & layer-partitioned path cache.
  - `objects/Units/Unit.lua`, `objects/Units/Soldier.lua`, `objects/Units/Lord.lua`, `objects/Units/Knight.lua`, `objects/Units/SiegeEngine.lua` — `getTileCoords()`, `elevationLayer`, `canClimb()`, `getWalkingHeight()`, elevation combat & reachability.
- **Fortifications, Gatehouses, Traps & Destruction:**
  - `objects/Combat/GatehouseBehavior.lua` (Phase 3, done) — Smart Stronghold `"auto"` (3.5-tile slam + friendly retreat + passage nudging), `"locked_open"`, `"locked_closed"`, roof capture/reclaim.
  - `objects/Structures/StoneWall.lua`, `objects/Structures/WalkableWoodenWall.lua`, `objects/Structures/StoneStairs.lua`, `objects/Structures/WoodenStairs.lua`.
  - `objects/Structures/StoneGate.lua`, `objects/Structures/StoneGateBig.lua`, `objects/Structures/WoodenGate.lua`, `objects/Structures/WoodenGateBig.lua`, `objects/Structures/Drawbridge.lua`, `objects/Structures/Moat.lua`.
  - `objects/Structures/SquareTower.lua`, `objects/Structures/RoundTower.lua`, `objects/Structures/PerimeterTower.lua`, `objects/Structures/DefenseTower.lua`, `objects/Structures/WoodenTower.lua`, `objects/Structures/WoodenPerimeterTower.lua`, `objects/Structures/WoodenDefenseTower.lua` (sheer exterior decks, no ground `ENTRY_HEIGHT` leaks).
  - `objects/Structures/BoilingOilPot.lua` (`IS_WALL_ATTACHMENT`), `objects/Structures/SiegeLadder.lua` (Phase 4, done), `objects/Structures/PitchDitch.lua`, `objects/Structures/KillingPits.lua`.
  - `objects/Controllers/DefenseController.lua`, `objects/Controllers/DestructionController.lua`, `objects/Controllers/BuildController.lua`, `objects/buildings.lua`.
- **Combat, Input, Siege Units & AI:**
  - `states/game.lua`, `objects/objects.lua`, `objects/Controllers/Commander.lua` — Deterministic input priority & command modes.
  - `objects/Controllers/ArrowController.lua`, `objects/Combat/UnitStats.lua`.
  - `objects/Units/Ladderman.lua`, `objects/Units/SiegeTower.lua`, `objects/Units/Digger.lua`, `objects/Units/Engineer.lua`.
  - `objects/Controllers/WaveController.lua`, `objects/Controllers/AILordProfiles.lua`, `objects/Controllers/DiplomacyController.lua`, `objects/Enums/Events.lua`.
- **UI & Localization:**
  - `states/ui/states.lua`, `states/ui/ActionBar.lua`, `states/ui/init.lua`.
  - `states/ui/fortifications/gatehouse_ui.lua` (Phase 3, done) — Diegetic Gatehouse & Drawbridge control panel (`STATE_GATEHOUSE = 24`).
  - `states/ui/units/units_control.lua` — Wired `digIconButton` and `oilIconButton`.
  - `locale/source/strings.yaml`, `locale/por.yaml`.
- **Planned Verification Specs (All Registered in `spec/objects_spec.lua`):**
  - Phase 1: `spec/fortifications_phase1_pathing_spec.lua` (done; plus updated `spec/fortifications_spec.lua` and `spec/remaining_issues_spec.lua`)
  - Phase 2: `spec/fortifications_phase2_combat_oil_spec.lua` (done; updated `objects/objects.lua`, `states/game.lua`, `objects/Controllers/Commander.lua`, `objects/Controllers/ArrowController.lua`, `objects/Controllers/DestructionController.lua`, `objects/Controllers/BuildController.lua`, `objects/Units/Soldier.lua`, `objects/Units/Engineer.lua`, `objects/Structures/BoilingOilPot.lua`, `objects/Structure.lua`, `objects/Object.lua`, `objects/buildings.lua`, `states/ui/units/units_control.lua`)
  - Phase 3: `spec/fortifications_phase3_gatehouse_spec.lua` (done; updated `objects/Enums/Events.lua`, `objects/Combat/GatehouseBehavior.lua`, `objects/Controllers/DefenseController.lua`, `objects/Controllers/DestructionController.lua`, `objects/Controllers/WaveController.lua`, `objects/Structures/StoneGate.lua`, `objects/Structures/StoneGateBig.lua`, `objects/Structures/WoodenGate.lua`, `objects/Structures/WoodenGateBig.lua`, `objects/Structures/Drawbridge.lua`, `objects/Structures/DrawbridgeEast.lua`, `objects/Structures/DrawbridgeSouth.lua`, `objects/buildings.lua`, `states/ui/states.lua`, `states/ui/ActionBar.lua`, `states/ui/init.lua`, `states/game.lua`, `states/ui/fortifications/gatehouse_ui.lua`, `spec/fortifications_spec.lua`, `spec/defenses_spec.lua`, `spec/raids_and_destruction_spec.lua`, `spec/objects_spec.lua`)
  - Phase 4: `spec/fortifications_phase4_wall_scaling_spec.lua` (done; created `objects/Structures/SiegeLadder.lua`; updated `objects/Controllers/DefenseController.lua`, `objects/Controllers/DestructionController.lua`, `objects/Units/Ladderman.lua`, `objects/Units/SiegeTower.lua`, `objects/Combat/UnitStats.lua`, `objects/Controllers/Commander.lua`, `spec/siege_spec.lua`, `spec/objects_spec.lua`)
  - Phase 5: `spec/fortifications_phase5_digger_spec.lua` (done; updated `objects/Units/Digger.lua`, `objects/Controllers/Commander.lua`, `states/ui/units/units_control.lua`, `states/game.lua`, `spec/objects_spec.lua`)
  - Phase 6: `spec/fortifications_phase6_siege_e2e_spec.lua` (done; updated `objects/Controllers/WaveController.lua`, `objects/Controllers/AILordProfiles.lua`, `objects/Controllers/DiplomacyController.lua`, `objects/Controllers/Commander.lua`, `states/ui/fortifications/gatehouse_ui.lua`, `states/ui/units/units_control.lua`, `locale/source/strings.yaml`, `locale/por.yaml`, `spec/objects_spec.lua`)
