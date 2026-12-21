# Task 2: Castle Fortifications — Stone Walls, Stairs, Gate Toggles, and Walkable Ramparts

You are working in the `stone-kingdoms-continued` LÖVE2D (Lua) repository. Upgrade castle fortifications from decorative placeholders into functional Stronghold ramparts: add stone walls and stairs, make wall/tower/gatehouse tops walkable via `walkingHeightmap`, add gate open/close toggling, and connect elevation to `ArrowController`.

## Context & Existing Scaffolding
- `objects/Controllers/WallController.lua`: Currently hardcoded to `WoodenWall` and `WalkableWoodenWall` only, and draws wood cost even for other wall types.
- `objects/Structures/WalkableWoodenWall.lua`: Sets `_G.state.map:setWalkable(self.gx, self.gy, 1)` (unwalkable!) and never sets `walkingHeightmap`.
- `objects/Structures/DefenseTower.lua`, `PerimeterTower.lua`, `SquareTower.lua`, `RoundTower.lua`, `WoodenTower.lua`, `WoodenPerimeterTower.lua`, `WoodenDefenseTower.lua`: All mark their footprint unwalkable and never populate `walkingHeightmap`.
- `objects/Structures/StoneGate.lua`, `StoneGateBig.lua`, `WoodenGate.lua`, `WoodenGateBig.lua`: Open passage tiles (`y == 2` for east, `x == 2` for south) permanently with no open/close toggle and no walkable top rampart.
- `objects/Map.lua`: Already allocates `self.walkingHeightmap` (FFI `unsigned short` 2D array) and exposes `setWalkingHeight(gx, gy, height)` (line 62). `Unit.lua` (lines 162, 193, 524) and `Commander.lua` (line 30) already offset rendered Y positions by `walkingHeightmap`, **but nothing in the codebase ever calls `setWalkingHeight` or serializes `walkingHeightmap`**.
- `objects/object_quads.lua`: Already contains `tile_buildings_stone_wall_full (1..3)`, `tile_buildings_stone_wall_empty (1..9)`, `tile_buildings_stone_wall_crenelated_empty (1..4)`, `tile_buildings_stone_wall_red`, and `tile_land3_stair_stone (1..2)`.
- `objects/buildings.lua`: Lines 636, 658, 680, 702 have `-- TODO: set allowedObstacleClasses once stone wall classes are added`.
- `states/ui/construction/level_3_castleStone.lua`: Registers stone towers and stone gates, but has no buttons for Stone Wall, Crenellations, or Stone Stairs.
- `objects/Controllers/DestructionController.lua`: Line 92 has a bug: `self:revertWalkability(structure.gx, structure.gy)` instead of `structure.gx + x, structure.gy + y`, and it never clears `walkingHeightmap` on destruction.
- `objects/Controllers/ArrowController.lua`: Line 25 has `self.altitude = 0 -- TODO: starting altitude needs to be a parameter` and `shootArrow` only reads terrain `heightmap`, ignoring `walkingHeightmap`.

## Requirements

### 1. Stone Wall, Crenellated Wall, and Stone Stairs Structures
- Create `objects/Structures/StoneWall.lua`:
  - `WIDTH = 1`, `LENGTH = 1`, `HEIGHT = 20`, `DESTRUCTIBLE = true`, `WALKABLE_HEIGHT = 48` (tune to match `tile_buildings_stone_wall_full` visual top deck), `health = 400`.
  - Support toggling/upgrading to crenellations (`self.crenelated = true/false`, using `tile_buildings_stone_wall_crenelated_empty` quads) or a dedicated `Crenellation` placement mode that upgrades an existing `StoneWall` tile in place.
  - Register `StoneWall` (cost: stone, e.g. 1–2 stone per tile, tier 3) and `StoneStairs` (cost: stone, tier 3) in `objects/buildings.lua`, and update the 4 `allowedObstacleClasses` TODOs in `objects/buildings.lua` to include `StoneWall`.
- Create `objects/Structures/StoneStairs.lua`:
  - `WIDTH = 1`, `LENGTH = 1`, `DESTRUCTIBLE = true`, using `tile_land3_stair_stone (1)` / `(2)`.
  - Acts as the vertical transition tile between ground (`walkingHeight == 0`) and adjacent rampart tiles (`StoneWall`, `WalkableWoodenWall`, tower, or gatehouse).
- Generalize `objects/Controllers/WallController.lua`:
  - Replace the boolean `self.walkable` toggle with a `wallType` config (`"WoodenWall"`, `"WalkableWoodenWall"`, `"StoneWall"`, `"StoneStairs"`), dynamically showing the right resource icon (`woodIcon` vs `stoneIcon`), cost via `_G.BuildController`, preview quad, and `offsetY`.
  - Add buttons for `StoneWall` and `StoneStairs` (and crenellations if implemented as a tool) to `states/ui/construction/level_3_castleStone.lua` with localized/fallback tooltips.

### 2. Rampart Walkability, `walkingHeightmap`, and Pathfinding Transitions
- In `objects/Map.lua`:
  - Add `getWalkingHeight(gx, gy)` helper and include `walkingHeightmap` in `Map:serialize()` / `Map:deserialize()` (sparse encoding of non-zero tiles, matching `serializeHeightmap`) so saved games preserve unit elevation on walls/towers.
- Define clean rampart walkability rules so soldiers can actually climb onto and walk along castle walls without teleporting straight up shear wall faces:
  - A tile with `walkingHeight > 0` (`StoneWall`, `WalkableWoodenWall`, tower top-deck tiles, gatehouse top-deck tiles) is walkable (`setWalkable(gx, gy, 0)`) and sets `map:setWalkingHeight(gx, gy, rampartHeight)`.
  - Enforce elevation-step transitions in `libraries/pathfinding_thread.lua` (or `PathController` neighbor checks): a unit may only step between two adjacent tiles if `math.abs(h1 - h2) <= MAX_STEP_HEIGHT` OR one of the two tiles is a stair/tower-access transition tile (mark stairs/access tiles in a lightweight grid or intermediate height like `rampartHeight / 2`, so `0 <-> 24 <-> 48` naturally passes `MAX_STEP_HEIGHT = 28` without needing a second pathfinding map!).
  - **Recommended clean design**: Set `StoneStairs` `walkingHeight = 24`, `WalkableWoodenWall` = `36` (with wooden stair or adjacent ramp), `StoneWall` / tower decks / gatehouse decks = `48`, and enforce `math.abs(hA - hB) <= 28` in `pathfinding_thread.lua` (syncing `walkingHeightmap` updates over the pathfinding channel just like `setWalkable` updates).
  - Mark interior top-deck tiles of `DefenseTower`, `PerimeterTower`, `SquareTower`, `RoundTower`, `StoneGate`, `StoneGateBig`, `WoodenGate`, and `WoodenGateBig` as walkable at rampart height, with one ground-level entry tile on towers/gatehouses set to stair height (`24`) so troops can ascend towers and gatehouses directly (just like Stronghold).
- Fix `objects/Controllers/DestructionController.lua`:
  - Fix line 92 to `self:revertWalkability(structure.gx + x, structure.gy + y)`.
  - Reset `_G.state.map:setWalkingHeight(structure.gx + x, structure.gy + y, 0)` on every tile of a destroyed structure (and in `targetAlias` branch).

### 3. Gatehouse Open/Close Toggle
- Add `self.isOpen = true` and `toggleGate()` to `StoneGate`, `StoneGateBig`, `WoodenGate`, and `WoodenGateBig`:
  - Clicking a gate (`onClick()`) toggles `isOpen`, flips the ground passage tiles (`y == 2` for east, `x == 2` for south) between `setWalkable(..., 0)` (open) and `setWalkable(..., 1)` (closed), plays `portdrop1` / `portlift1` SFX from `_G.fx`, and persists `isOpen` in `serialize()`/`deserialize()`.
  - Keep the gatehouse's upper rampart deck walkable regardless of whether the ground portcullis is open or closed (if ground passage tiles overlap, either place rampart walk tiles on the flanking parapet rows `y == 1` and `y == 3` for east / `x == 1` and `x == 3` for south so ground passage and upper wall walk never collide on the same `(gx, gy)` tile!).

### 4. Elevated Ranged Bonus in `ArrowController`
- Update `objects/Controllers/ArrowController.lua`:
  - In `shootArrow(originUnit, targetGX, targetGY, onHit)`, add `_G.state.map:getWalkingHeight(originGX, originGY)` to `elevationOffsetY` (and pass it as `originh` into `Arrow:new`, resolving the `TODO: starting altitude needs to be a parameter` on line 25).
  - Ensure `Arrow:update()` checks impact against target ground + walking height so arrows fired from walls/towers travel farther and arc realistically from the rampart height.

## Guardrails & Non-Goals
- Do NOT implement drawbridges, moats, siege towers, or boiling oil in this task.
- Do NOT rewrite terrain rendering (`terrain/terrain.lua`); keep changes focused on `Map`, `WallController`, fortification structures, `pathfinding_thread.lua`, `DestructionController`, and `ArrowController`.

## Tests & Verification
- Add `spec/fortifications_spec.lua` and register `require("spec.fortifications_spec")` in `spec/objects_spec.lua`.
- Cover with Busted tests:
  1. `Map:setWalkingHeight` / `getWalkingHeight` and sparse `serialize`/`deserialize` round-trip.
  2. Elevation transition rule: ground (`0`) cannot step directly to `StoneWall` (`48`), but ground (`0`) -> `StoneStairs` (`24`) -> `StoneWall` (`48`) succeeds.
  3. Gate `toggleGate()` flips passage walkability (`0` <-> `1`) and preserves state across `serialize`/`deserialize`.
  4. `DestructionController:destroyAtLocation` reverts walkability across the **entire** `WIDTH x LENGTH` footprint (verifying the line-92 bugfix) and zeroes `walkingHeightmap`.
  5. `ArrowController:shootArrow` achieves greater max range when `originUnit` stands on an elevated `walkingHeightmap` tile (`48`) versus ground (`0`).
- Ensure `luacheck` passes cleanly and all existing specs pass.