local b = require("busted")
local assert = require("luassert")
local ffi = require("ffi")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local StoneWall = require("objects.Structures.StoneWall")
local StoneStairs = require("objects.Structures.StoneStairs")
local WalkableWoodenWall = require("objects.Structures.WalkableWoodenWall")
local WoodenStairs = require("objects.Structures.WoodenStairs")
local DefenseTower = require("objects.Structures.DefenseTower")
local PerimeterTower = require("objects.Structures.PerimeterTower")
local SquareTower = require("objects.Structures.SquareTower")
local RoundTower = require("objects.Structures.RoundTower")
local WoodenTower = require("objects.Structures.WoodenTower")
local WoodenPerimeterTower = require("objects.Structures.WoodenPerimeterTower")
local WoodenDefenseTower = require("objects.Structures.WoodenDefenseTower")
local StoneGate = require("objects.Structures.StoneGate")
local StoneGateBig = require("objects.Structures.StoneGateBig")
local WoodenGate = require("objects.Structures.WoodenGate")
local WoodenGateBig = require("objects.Structures.WoodenGateBig")
local ArrowController = require("objects.Controllers.ArrowController")
local bitser = require("libraries.bitser")

local function ensureNodeFfi()
    require("libraries.jumper.core.node_ffi")
end

describe("castle fortifications", function()
    local savedArrowController
    local savedPlaySfx
    local savedDt

    before_each(function()
        savedArrowController = _G.ArrowController
        savedPlaySfx = _G.playSfx
        savedDt = _G.dt

        _G.state = State:new()
        _G.channel.mapUpdate:clear()
        _G.channel2.mapUpdate:clear()
        _G.state.Terrain:genTerrain(0, 0)
        _G.dt = 0.016
        _G.playSfx = function() end
        _G.ArrowController = ArrowController
    end)

    after_each(function()
        _G.ArrowController = savedArrowController
        _G.playSfx = savedPlaySfx
        _G.dt = savedDt
        if _G.state then
            _G.state:destroy()
        end
    end)

    describe("Map walking heightmap", function()
        it("gets and sets heights with bounds checking and sparse serialization", function()
            local map = _G.state.map
            local w, h = map:getMapWidthInTiles(), map:getMapHeightInTiles()

            assert.are.equal(0, map:getWalkingHeight(10, 10))
            assert.are.equal(0, map:getWalkingHeight(-1, 5))
            assert.are.equal(0, map:getWalkingHeight(w, 5))
            assert.are.equal(0, map:getWalkingHeight(5, h))

            map:setWalkingHeight(10, 10, 48)
            map:setWalkingHeight(11, 10, 24)
            map:setWalkingHeight(-5, 0, 99)
            map:setWalkingHeight(w + 1, 0, 99)

            assert.are.equal(48, map:getWalkingHeight(10, 10))
            assert.are.equal(24, map:getWalkingHeight(11, 10))
            assert.are.equal(0, map:getWalkingHeight(-5, 0))
            assert.are.equal(0, map:getWalkingHeight(w + 1, 0))

            local sparse = map:serializeWalkingHeightmap()
            assert.are.equal(2, #sparse)

            local roundTripped = bitser.loads(bitser.dumps(sparse))
            map:setWalkingHeight(12, 12, 36)
            map:setWalkingHeight(10, 10, 0)
            map:setWalkingHeight(11, 10, 0)

            local pushed1, pushed2 = {}, {}
            local origCh1, origCh2 = _G.channel.mapUpdate, _G.channel2.mapUpdate
            _G.channel.mapUpdate = {
                push = function(_, msg)
                    pushed1[#pushed1 + 1] = msg
                    return origCh1:push(msg)
                end
            }
            _G.channel2.mapUpdate = {
                push = function(_, msg)
                    pushed2[#pushed2 + 1] = msg
                    return origCh2:push(msg)
                end
            }
            local ok, err = pcall(function()
                map:deserializeWalkingHeightmap(roundTripped)
            end)
            _G.channel.mapUpdate = origCh1
            _G.channel2.mapUpdate = origCh2
            assert.is_true(ok, err)

            assert.are.equal(48, map:getWalkingHeight(10, 10))
            assert.are.equal(24, map:getWalkingHeight(11, 10))
            assert.are.equal(0, map:getWalkingHeight(12, 12))
            assert.are.equal(3, #pushed1)
            assert.are.equal(3, #pushed2)
        end)

        it("includes walkingHeightmap in full Map serialize/deserialize", function()
            local map = _G.state.map
            map:setWalkingHeight(8, 9, 48)
            local serialized = bitser.loads(bitser.dumps(map:serialize()))
            map:setWalkingHeight(8, 9, 0)
            map:deserialize(serialized)
            assert.are.equal(48, map:getWalkingHeight(8, 9))
        end)
    end)

    describe("elevation transition pathfinding", function()
        local savedMapW, savedMapH, savedCollisionMap, savedNodes
        local grid, finder, size

        before_each(function()
            ensureNodeFfi()
            savedMapW = _G.MAP_W
            savedMapH = _G.MAP_H
            savedCollisionMap = _G.collisionMap
            savedNodes = _G.nodes

            size = 20
            _G.MAP_W, _G.MAP_H = size, size
            _G.collisionMap = ffi.new("unsigned char[" .. size .. "][" .. size .. "]", {})
            local Grid = require("libraries.jumper.grid")
            local Pathfinder = require("libraries.jumper.pathfinder")
            grid = Grid(_G.collisionMap)
            finder = Pathfinder(grid, "JPS", 0)
        end)

        after_each(function()
            if _G.nodes then
                for i = 0, size - 1 do
                    ffi.C.free(_G.nodes[i])
                end
                ffi.C.free(_G.nodes)
            end
            _G.MAP_W = savedMapW
            _G.MAP_H = savedMapH
            _G.collisionMap = savedCollisionMap
            _G.nodes = savedNodes
        end)

        it("blocks shear jumps from ground to stone wall and allows stairs ascent", function()
            local Grid = require("libraries.jumper.grid")
            -- Wall line at x = 10, height 48 (shear cliff from ground height 0)
            for y = 0, size - 1 do
                _G.nodes[10][y].walkable = 0
                _G.nodes[10][y].walkingHeight = StoneWall.static.WALKABLE_HEIGHT
            end

            -- Direct step from ground (9, 5) to wall (10, 5) is blocked
            assert.is_false(Grid.canStep(_G.nodes, 9, 5, 10, 5))

            -- Without stairs, JPS finds no path onto the wall
            local blockedPath = finder:getPath(8, 5, 10, 5)
            assert.is_nil(blockedPath)

            -- Place stairs (height 24) at (9, 12) next to wall (10, 12)
            _G.nodes[9][12].walkable = 0
            _G.nodes[9][12].walkingHeight = StoneStairs.static.WALKABLE_HEIGHT

            assert.is_true(Grid.canStep(_G.nodes, 8, 12, 9, 12))
            assert.is_true(Grid.canStep(_G.nodes, 9, 12, 10, 12))

            local stairPath = finder:getPath(8, 5, 10, 5)
            assert.is_not_nil(stairPath)

            -- Every step in the returned path must satisfy canStep (elevation delta <= MAX_STEP_HEIGHT)
            local prevX, prevY
            local visitedStairs = false
            for node in stairPath:nodes() do
                local nx, ny = node._x, node._y
                if prevX then
                    assert.is_true(Grid.canStep(_G.nodes, prevX, prevY, nx, ny))
                end
                if nx == 9 and ny == 12 then
                    visitedStairs = true
                end
                prevX, prevY = nx, ny
            end
            assert.is_true(visitedStairs)
        end)

        local function syncMapToNodes(offsetX, offsetY)
            local map = _G.state.map
            for x = 0, size - 1 do
                for y = 0, size - 1 do
                    local mx, my = offsetX + x, offsetY + y
                    _G.nodes[x][y].walkable = map:getWalkable(mx, my)
                    _G.nodes[x][y].walkingHeight = map:getWalkingHeight(mx, my)
                end
            end
        end

        it("connects adjacent walls and stairs to pure sheer-walled tower decks", function()
            local Grid = require("libraries.jumper.grid")
            local ox, oy = 40, 40

            -- StoneWall flush against DefenseTower (west side)
            local dt = DefenseTower:new(ox + 5, oy + 5)
            StoneWall:new(ox + 4, oy + 5)
            syncMapToNodes(ox, oy)

            -- Wall (4,5) -> tower outer corner (5,5) directly at height 48
            assert.is_true(Grid.canStep(_G.nodes, 4, 5, 5, 5))
            local wallToTower = finder:getPath(4, 5, 7, 7)
            assert.is_not_nil(wallToTower)
            for node in wallToTower:nodes() do
                assert.are.equal(StoneWall.static.WALKABLE_HEIGHT, _G.nodes[node._x][node._y].walkingHeight)
            end

            -- Pure sheer exterior on all 4 sides: NO built-in ground entry ramp on south border
            assert.are.equal(DefenseTower.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(ox + 7, oy + 9))
            assert.is_false(Grid.canStep(_G.nodes, 4, 7, 5, 7))
            assert.is_false(Grid.canStep(_G.nodes, 6, 10, 6, 9))
            assert.is_false(Grid.canStep(_G.nodes, 7, 10, 7, 9))

            -- Attaching StoneStairs on the courtyard side grants access onto the tower deck
            StoneStairs:new(ox + 7, oy + 10)
            syncMapToNodes(ox, oy)
            assert.is_true(Grid.canStep(_G.nodes, 7, 11, 7, 10))
            assert.is_true(Grid.canStep(_G.nodes, 7, 10, 7, 9))

            -- Legacy load re-applies full sheer deck even if map tiles were cleared
            _G.state.map:setWalkable(ox + 5, oy + 5, 1)
            _G.state.map:setWalkingHeight(ox + 5, oy + 5, 0)
            local dtSaved = bitser.loads(bitser.dumps(dt:serialize()))
            dt:destroy()
            local dtRestored = DefenseTower:deserialize(dtSaved)
            assert.are.equal(0, _G.state.map:getWalkable(dtRestored.gx, dtRestored.gy))
            assert.are.equal(DefenseTower.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(dtRestored.gx, dtRestored.gy))
            assert.are.equal(DefenseTower.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(dtRestored.gx + 2, dtRestored.gy + 4))

            -- WalkableWoodenWall -> WoodenTower (2x2), pure sheer deck
            local wox, woy = 60, 60
            local wt = WoodenTower:new(wox + 5, woy + 5)
            WalkableWoodenWall:new(wox + 4, woy + 6)
            syncMapToNodes(wox, woy)

            assert.are.equal(0, _G.state.map:getWalkable(wt.gx, wt.gy + 1))
            assert.are.equal(WoodenTower.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(wt.gx, wt.gy + 1))
            assert.are.equal(WoodenTower.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(wt.gx + 1, wt.gy + 1))
            assert.is_true(Grid.canStep(_G.nodes, 4, 6, 5, 6))
            assert.is_false(Grid.canStep(_G.nodes, 5, 7, 5, 6))
            assert.is_false(Grid.canStep(_G.nodes, 6, 7, 6, 6))

            -- Attaching WoodenStairs grants ground access to WoodenTower
            WoodenStairs:new(wox + 6, woy + 7)
            syncMapToNodes(wox, woy)
            assert.is_true(Grid.canStep(_G.nodes, 6, 8, 6, 7))
            assert.is_true(Grid.canStep(_G.nodes, 6, 7, 6, 6))

            -- WalkableWoodenWall -> WoodenDefenseTower (5x5), pure sheer deck
            local wdox, wdoy = 80, 80
            WoodenDefenseTower:new(wdox + 5, wdoy + 5)
            WalkableWoodenWall:new(wdox + 4, wdoy + 6)
            syncMapToNodes(wdox, wdoy)

            assert.is_true(Grid.canStep(_G.nodes, 4, 6, 5, 6))
            local woodWallToTower = finder:getPath(4, 6, 7, 7)
            assert.is_not_nil(woodWallToTower)
            for node in woodWallToTower:nodes() do
                assert.are.equal(WalkableWoodenWall.static.WALKABLE_HEIGHT, _G.nodes[node._x][node._y].walkingHeight)
            end
            assert.is_false(Grid.canStep(_G.nodes, 6, 10, 6, 9))
            assert.is_false(Grid.canStep(_G.nodes, 7, 10, 7, 9))

            -- Smoke check load() re-applies full sheer deck on remaining tower classes
            for _, towerClass in ipairs({ PerimeterTower, SquareTower, RoundTower, WoodenPerimeterTower }) do
                local tx, ty = 100, 100
                local t = towerClass:new(tx, ty)
                _G.state.map:setWalkable(tx, ty, 1)
                _G.state.map:setWalkingHeight(tx, ty, 0)
                local tData = bitser.loads(bitser.dumps(t:serialize()))
                t:destroy()
                local tRestored = towerClass:deserialize(tData)
                for xx = 0, towerClass.static.WIDTH - 1 do
                    for yy = 0, towerClass.static.LENGTH - 1 do
                        assert.are.equal(0, _G.state.map:getWalkable(tRestored.gx + xx, tRestored.gy + yy))
                        assert.are.equal(
                            towerClass.static.WALKABLE_HEIGHT,
                            _G.state.map:getWalkingHeight(tRestored.gx + xx, tRestored.gy + yy)
                        )
                    end
                end
                tRestored:destroy()
            end
        end)

        it("connects perpendicular walls to both flanks of gates and grants ground entry to both flanks", function()
            local Grid = require("libraries.jumper.grid")
            local ox, oy = 40, 80
            local gx, gy = ox + 5, oy + 5
            StoneGate:new(gx, gy, "east")
            StoneWall:new(gx + 2, gy - 1) -- north wall flush with y == 0 flank
            StoneWall:new(gx + 2, gy + 5) -- south wall flush with y == 4 flank
            syncMapToNodes(ox, oy)

            -- Walls connect directly to both outer flanks (y==0 and y==4)
            local northPath = finder:getPath(7, 4, 7, 6)
            local southPath = finder:getPath(7, 10, 7, 8)
            assert.is_not_nil(northPath)
            assert.is_not_nil(southPath)

            -- Ground can enter BOTH flanks via (gx, gy + 1) and (gx, gy + 3)
            assert.are.equal(StoneGate.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(gx, gy + 1))
            assert.are.equal(StoneGate.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(gx, gy + 3))
            assert.is_true(Grid.canStep(_G.nodes, 4, 6, 5, 6))
            assert.is_true(Grid.canStep(_G.nodes, 5, 6, 6, 6))
            assert.is_true(Grid.canStep(_G.nodes, 4, 8, 5, 8))
            assert.is_true(Grid.canStep(_G.nodes, 5, 8, 6, 8))

            -- South orientation mirrors cleanly
            local sg = StoneGate:new(90, 20, "south")
            assert.are.equal(0, _G.state.map:getWalkable(sg.gx, sg.gy + 2))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(sg.gx, sg.gy + 2))
            assert.are.equal(0, _G.state.map:getWalkable(sg.gx + 4, sg.gy + 2))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(sg.gx + 4, sg.gy + 2))
            assert.are.equal(StoneGate.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(sg.gx + 1, sg.gy))
            assert.are.equal(StoneGate.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(sg.gx + 3, sg.gy))

            -- StoneGateBig (7x7) flanks and entries
            local sgb = StoneGateBig:new(90, 40, "east")
            assert.are.equal(0, _G.state.map:getWalkable(sgb.gx + 3, sgb.gy))
            assert.are.equal(StoneGateBig.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(sgb.gx + 3, sgb.gy))
            assert.are.equal(0, _G.state.map:getWalkable(sgb.gx + 3, sgb.gy + 6))
            assert.are.equal(StoneGateBig.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(sgb.gx + 3, sgb.gy + 6))
            assert.are.equal(StoneGateBig.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(sgb.gx, sgb.gy + 1))
            assert.are.equal(StoneGateBig.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(sgb.gx, sgb.gy + 5))

            -- WoodenGateBig (5x5) flanks and entries
            local wgb = WoodenGateBig:new(90, 60, "east")
            assert.are.equal(0, _G.state.map:getWalkable(wgb.gx + 2, wgb.gy))
            assert.are.equal(WoodenGateBig.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(wgb.gx + 2, wgb.gy))
            assert.are.equal(0, _G.state.map:getWalkable(wgb.gx + 2, wgb.gy + 4))
            assert.are.equal(WoodenGateBig.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(wgb.gx + 2, wgb.gy + 4))
            assert.are.equal(WoodenGateBig.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(wgb.gx, wgb.gy + 1))
            assert.are.equal(WoodenGateBig.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(wgb.gx, wgb.gy + 3))

            -- WoodenGate (3x3) second flank entry for both east and south
            local wge = WoodenGate:new(90, 80, "east")
            assert.are.equal(WoodenGate.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(wge.gx, wge.gy))
            assert.are.equal(WoodenGate.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(wge.gx, wge.gy + 2))
            local wgs = WoodenGate:new(95, 80, "south")
            assert.are.equal(WoodenGate.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(wgs.gx, wgs.gy))
            assert.are.equal(WoodenGate.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(wgs.gx + 2, wgs.gy))
        end)

        it("allows pathing from ground to WalkableWoodenWall via WoodenStairs", function()
            local Grid = require("libraries.jumper.grid")
            local ox, oy = 40, 100
            local stairs = WoodenStairs:new(ox + 9, oy + 10)
            WalkableWoodenWall:new(ox + 10, oy + 10)
            syncMapToNodes(ox, oy)

            assert.are.equal(0, _G.state.map:getWalkingHeight(ox + 8, oy + 10))
            assert.are.equal(18, _G.state.map:getWalkingHeight(ox + 9, oy + 10))
            assert.are.equal(36, _G.state.map:getWalkingHeight(ox + 10, oy + 10))
            assert.is_false(Grid.canStep(_G.nodes, 10, 9, 10, 10))
            assert.is_true(Grid.canStep(_G.nodes, 8, 10, 9, 10))
            assert.is_true(Grid.canStep(_G.nodes, 9, 10, 10, 10))

            local path = finder:getPath(8, 10, 10, 10)
            assert.is_not_nil(path)
            local visitedStairs = false
            local prevX, prevY
            for node in path:nodes() do
                local nx, ny = node._x, node._y
                if prevX then
                    assert.is_true(Grid.canStep(_G.nodes, prevX, prevY, nx, ny))
                end
                if nx == 9 and ny == 10 then
                    visitedStairs = true
                end
                prevX, prevY = nx, ny
            end
            assert.is_true(visitedStairs)

            -- Serialization round-trip
            local data = bitser.loads(bitser.dumps(stairs:serialize()))
            stairs:destroy()
            local restored = WoodenStairs:deserialize(data)
            assert.are.equal(WoodenStairs.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(restored.gx, restored.gy))
            assert.are.equal(100, restored.health)

            -- Registration checks
            local buildings = require("objects.buildings")
            local WallController = require("objects.Controllers.WallController")
            assert.is_not_nil(buildings["WoodenStairs"])
            assert.is_true(WallController:isWallType("WoodenStairs"))
        end)
    end)

    describe("StoneWall crenellation", function()
        it("toggles crenellation and persists across serialize/deserialize", function()
            local wall = StoneWall:new(15, 15)
            assert.is_false(wall.crenelated)
            assert.are.equal(0, _G.state.map:getWalkable(15, 15))
            assert.are.equal(StoneWall.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(15, 15))

            local stateAfterToggle = wall:toggleCrenellation()
            assert.is_true(stateAfterToggle)
            assert.is_true(wall.crenelated)

            local data = bitser.loads(bitser.dumps(wall:serialize()))
            wall:destroy()

            local restored = StoneWall:deserialize(data)
            assert.is_true(restored.crenelated)
            assert.are.equal(400, restored.health)
            assert.are.equal(StoneWall.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(15, 15))
        end)
    end)

    describe("StoneGate toggle and serialization", function()
        it("flips walkability, preserves parapets, switches portcullis overlay, and persists isOpen", function()
            local tileQuads = require("objects.object_quads")
            local gx, gy = 20, 20
            local gate = StoneGate:new(gx, gy, "east")
            assert.is_true(gate.isOpen)
            assert.is_false(gate.overlayVisible)
            assert.are.equal(tileQuads["empty"], gate.doorOverlay.tile)

            for _, tile in ipairs(gate:getPassageTiles()) do
                assert.are.equal(0, _G.state.map:getWalkable(tile[1], tile[2]))
                assert.are.equal(0, _G.state.map:getWalkingHeight(tile[1], tile[2]))
            end
            assert.are.equal(0, _G.state.map:getWalkable(gx + 0, gy + 1))
            assert.are.equal(StoneGate.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(gx + 0, gy + 1))
            assert.are.equal(0, _G.state.map:getWalkable(gx + 0, gy + 3))
            assert.are.equal(StoneGate.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(gx + 0, gy + 3))
            assert.are.equal(0, _G.state.map:getWalkable(gx + 2, gy + 1))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(gx + 2, gy + 1))
            assert.are.equal(0, _G.state.map:getWalkable(gx + 2, gy + 3))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(gx + 2, gy + 3))
            assert.are.equal(1.0, gate.shadowValue)

            local isOpenAfterClose = gate:toggleGate()
            assert.is_false(isOpenAfterClose)
            assert.is_true(gate.overlayVisible)
            assert.are.equal(1.0, gate.shadowValue)
            assert.are.equal(tileQuads["body_gate_west (6)"], gate.doorOverlay.tile)
            for _, tile in ipairs(gate:getPassageTiles()) do
                assert.are.equal(1, _G.state.map:getWalkable(tile[1], tile[2]))
            end
            -- Flanking parapets remain walkable at rampart height when closed
            assert.are.equal(0, _G.state.map:getWalkable(gx + 2, gy + 1))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(gx + 2, gy + 1))
            assert.are.equal(0, _G.state.map:getWalkable(gx + 2, gy + 3))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(gx + 2, gy + 3))

            local savedData = bitser.loads(bitser.dumps(gate:serialize()))
            local restored = StoneGate:deserialize(savedData)
            assert.is_false(restored.isOpen)
            assert.is_true(restored.overlayVisible)
            assert.are.equal(1.0, restored.shadowValue)
            assert.are.equal(tileQuads["body_gate_west (6)"], restored.doorOverlay.tile)
            for _, tile in ipairs(restored:getPassageTiles()) do
                assert.are.equal(1, _G.state.map:getWalkable(tile[1], tile[2]))
            end
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(gx + 2, gy + 1))

            -- Legacy saves without isOpen/gateMode default to open
            savedData.isOpen = nil
            savedData.gateMode = nil
            local legacyRestored = StoneGate:deserialize(savedData)
            assert.is_true(legacyRestored.isOpen)
            assert.is_false(legacyRestored.overlayVisible)
            assert.are.equal(1.0, legacyRestored.shadowValue)
            assert.are.equal(tileQuads["empty"], legacyRestored.doorOverlay.tile)
            for _, tile in ipairs(legacyRestored:getPassageTiles()) do
                assert.are.equal(0, _G.state.map:getWalkable(tile[1], tile[2]))
            end
        end)

        it("updates portcullis/door overlays on toggleGate for all gate classes and orientations", function()
            local tileQuads = require("objects.object_quads")
            for _, orientation in ipairs({ "east", "south" }) do
                local sg = StoneGate:new(30, 30, orientation)
                sg:toggleGate()
                local expectedPortcullis = orientation == "east"
                    and tileQuads["body_gate_west (6)"] or tileQuads["body_gate_north (6)"]
                assert.is_true(sg.overlayVisible)
                assert.are.equal(1.0, sg.shadowValue)
                assert.are.equal(expectedPortcullis, sg.doorOverlay.tile)
                sg:destroy()

                local sgb = StoneGateBig:new(40, 40, orientation)
                assert.is_false(sgb.overlayVisible)
                assert.are.equal(1.0, sgb.shadowValue)
                sgb:toggleGate()
                assert.is_true(sgb.overlayVisible)
                assert.are.equal(1.0, sgb.shadowValue)
                assert.are.equal("assets/tiles/generated/large_portcullis_closed.png", sgb.closedOverlayAsset)
                assert.are.equal(orientation, sgb.overlayDirection)
                assert.is_true(_G.state.stoneGateBigs[sgb] == true)
                local sgbData = bitser.loads(bitser.dumps(sgb:serialize()))
                local sgbRestored = StoneGateBig:deserialize(sgbData)
                assert.is_false(sgbRestored.isOpen)
                assert.is_true(sgbRestored.overlayVisible)
                assert.are.equal(orientation, sgbRestored.overlayDirection)
                sgb:toggleGate()
                assert.is_false(sgb.overlayVisible)
                assert.is_nil(_G.state.stoneGateBigs[sgb])
                sgbRestored:destroy()
                sgb:destroy()

                local expectedWood = orientation == "east"
                    and tileQuads["wood_door_east"] or tileQuads["wood_door_south"]
                for _, spec in ipairs({
                    { class = WoodenGate, gx = 55, gy = 40 },
                    { class = WoodenGateBig, gx = 65, gy = 40 },
                }) do
                    local gate = spec.class:new(spec.gx, spec.gy, orientation)
                    assert.is_false(gate.overlayVisible)
                    assert.are.equal(1.0, gate.shadowValue)
                    assert.are.equal(tileQuads["empty"], gate.doorOverlay.tile)
                    gate:toggleGate()
                    assert.is_true(gate.overlayVisible)
                    assert.are.equal(1.0, gate.shadowValue)
                    assert.are.equal(expectedWood, gate.doorOverlay.tile)
                    local data = bitser.loads(bitser.dumps(gate:serialize()))
                    local restored = spec.class:deserialize(data)
                    assert.is_false(restored.isOpen)
                    assert.is_true(restored.overlayVisible)
                    assert.are.equal(expectedWood, restored.doorOverlay.tile)
                    gate:toggleGate()
                    assert.is_false(gate.overlayVisible)
                    assert.are.equal(tileQuads["empty"], gate.doorOverlay.tile)
                    restored:destroy()
                    gate:destroy()
                end
            end
        end)
    end)

    describe("DestructionController footprint cleanup", function()
        it("reverts walkability and zeroes walkingHeight across full WIDTH x LENGTH footprint", function()
            local gx, gy = 25, 25
            local gate = StoneGate:new(gx, gy, "east")
            gate:toggleGate()

            -- Sanity check: passage is blocked when closed and outer/inner parapet tiles are elevated
            assert.are.equal(1, _G.state.map:getWalkable(gx + 2, gy + 2))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(gx, gy))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(gx + 4, gy + 4))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(gx + 2, gy + 1))

            _G.DestructionController:destroyAtLocation(gx + 2, gy + 2, true, false, true)

            for x = 0, StoneGate.static.WIDTH - 1 do
                for y = 0, StoneGate.static.LENGTH - 1 do
                    assert.are.equal(0, _G.state.map:getWalkable(gx + x, gy + y))
                    assert.are.equal(0, _G.state.map:getWalkingHeight(gx + x, gy + y))
                end
            end
        end)
    end)

    describe("ArrowController elevation range and impact", function()
        it("extends max range from elevated tiles and checks target walking height on impact", function()
            local map = _G.state.map
            local originGX, originGY = 10, 10
            local targetGX, targetGY = 56, 10 -- 46 tiles: out of range at h=0 (max ~43.8), in range at h=48 (max 48)
            local originUnit = {
                gx = originGX,
                gy = originGY,
                fx = originGX * 1000,
                fy = originGY * 1000
            }

            map:setWalkingHeight(originGX, originGY, 0)
            map:setWalkingHeight(targetGX, targetGY, 0)
            local groundArrow = ArrowController:shootArrow(originUnit, targetGX, targetGY)
            assert.is_nil(groundArrow)

            map:setWalkingHeight(originGX, originGY, 48)
            local elevatedArrow = ArrowController:shootArrow(originUnit, targetGX, targetGY)
            assert.is_not_nil(elevatedArrow)
            assert.are.equal(88, elevatedArrow.altitude)

            -- Impact detection includes target tile walking height
            local hitCount = 0
            local impactUnit = {
                gx = 10,
                gy = 20,
                fx = 10 * 1000,
                fy = 20 * 1000
            }
            map:setWalkingHeight(10, 20, 48)
            map:setWalkingHeight(12, 20, 48)
            local arrow = ArrowController:shootArrow(impactUnit, 12, 20, function()
                hitCount = hitCount + 1
            end)
            assert.is_not_nil(arrow)
            -- Force altitude slightly below the target tile walking height (48) while above ground (0)
            arrow.fx = 12 * 10
            arrow.fy = 20 * 10
            arrow.vsp = 0
            arrow._y = 490 - 40
            arrow:update(0.01)
            assert.is_false(arrow.flying)
            assert.are.equal(1, hitCount)
        end)

        it("reduces arrow damage by 40% for targets standing on crenellated stone walls", function()
            local wall = StoneWall:new(30, 30)
            -- Open ground: full damage
            assert.are.equal(20, ArrowController:modifyDamageForTile(20, 31, 30))
            -- Uncrenellated stone wall: full damage
            assert.are.equal(20, ArrowController:modifyDamageForTile(20, 30, 30))
            -- Crenellated stone wall: 40% reduction
            wall:setCrenelated(true)
            assert.are.equal(12, ArrowController:modifyDamageForTile(20, 30, 30))
            assert.are.equal(7, ArrowController:modifyDamageForTile(12, 30, 30))
            assert.are.equal(1, ArrowController:modifyDamageForTile(1, 30, 30))
        end)
    end)
end)
