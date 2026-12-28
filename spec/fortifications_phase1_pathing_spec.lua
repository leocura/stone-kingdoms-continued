local b = require("busted")
local assert = require("luassert")
local ffi = require("ffi")
local bitser = require("libraries.bitser")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local NodeFfi = require("libraries.jumper.core.node_ffi")
local Factions = require("objects.Enums.Factions")
local Object = require("objects.Object")
local Unit = require("objects.Units.Unit")
local Soldier = require("objects.Units.Soldier")
local Archer = require("objects.Units.Archer")
local Lord = require("objects.Units.Lord")
local Knight = require("objects.Units.Knight")
local Catapult = require("objects.Units.Catapult")
local Peasant = require("objects.Units.Peasant")
local Deer = require("objects.Units.Deer")
local StoneWall = require("objects.Structures.StoneWall")
local StoneGate = require("objects.Structures.StoneGate")
local StoneGateBig = require("objects.Structures.StoneGateBig")
local WoodenGate = require("objects.Structures.WoodenGate")
local WoodenGateBig = require("objects.Structures.WoodenGateBig")
local PitchDitch = require("objects.Structures.PitchDitch")
local KillingPits = require("objects.Structures.KillingPits")
local PathController = require("objects.Controllers.PathController").class
local Commander = require("objects.Controllers.Commander")
local buildings = require("objects.buildings")

describe("fortifications phase 1: pure geometry, two-layer overpass & profile pathing", function()
    local savedPlaySfx
    local savedDt

    before_each(function()
        savedPlaySfx = _G.playSfx
        savedDt = _G.dt
        if Object.__declaredMethods and rawget(Object.__declaredMethods, "deserialize") ~= nil then
            Object.deserialize = nil
        end
        _G.state = State:new()
        _G.channel.mapUpdate:clear()
        _G.channel2.mapUpdate:clear()
        _G.state.Terrain:genTerrain(0, 0)
        _G.dt = 0.016
        _G.playSfx = function() end
    end)

    after_each(function()
        _G.playSfx = savedPlaySfx
        _G.dt = savedDt
        if _G.state then
            _G.state:destroy()
        end
    end)

    describe("Unit tile coordinates and climbing eligibility", function()
        it("samples tile coords with math.floor so moved units at .5 stay on their real tile", function()
            local wall = StoneWall:new(35, 20)
            local archer = Archer:new(35, 20, Factions.PLAYER)
            archer.fx = 35500
            archer.fy = 20500
            archer.gx = 35.5
            archer.gy = 20.5

            local tx, ty = archer:getTileCoords()
            assert.are.equal(35, tx)
            assert.are.equal(20, ty)
            assert.are.equal(StoneWall.static.WALKABLE_HEIGHT, archer:getWalkingHeight())

            -- PitchDitch and KillingPits must not treat elevated unit at 35.5 as ground tile 36
            local ditch = PitchDitch:new(35, 20)
            ditch:ignite(10)
            local hpBefore = archer.health
            assert.are.equal(0, ditch:applyBurnDamage(10))
            assert.are.equal(hpBefore, archer.health)

            local enemyArcher = Archer:new(35, 20, Factions.ENEMY)
            enemyArcher.gx = 35.5
            enemyArcher.gy = 20.5
            local pit = KillingPits:new(35, 20)
            pit:update(0.016)
            assert.is_false(pit.triggered)

            wall:destroy()
        end)

        it("restricts canClimb and elevated walking height to unmounted military infantry", function()
            local map = _G.state.map
            map:setWalkingHeight(12, 12, 48)

            local unitObj = Unit:new(12, 12, "TestUnit")
            local archer = Archer:new(12, 12, Factions.PLAYER)
            local lord = Lord:new(12, 12, Factions.PLAYER)
            local knight = Knight:new(12, 12, Factions.PLAYER)
            local catapult = Catapult:new(12, 12, Factions.PLAYER, { preCrewed = true })
            local peasant = Peasant:new(12, 12)
            local deer = Deer:new(12, 12, 1)

            assert.is_false(unitObj:canClimb())
            assert.is_true(archer:canClimb())
            assert.is_true(Soldier.canClimb(archer))
            assert.is_true(lord:canClimb())
            assert.is_false(knight:canClimb())
            assert.is_false(catapult:canClimb())
            assert.is_false(peasant:canClimb())
            assert.is_false(deer:canClimb())

            assert.are.equal(0, unitObj:getWalkingHeight())
            assert.are.equal(48, archer:getWalkingHeight())
            assert.are.equal(48, lord:getWalkingHeight())
            assert.are.equal(0, knight:getWalkingHeight())
            assert.are.equal(0, catapult:getWalkingHeight())
            assert.are.equal(0, peasant:getWalkingHeight())
            assert.are.equal(0, deer:getWalkingHeight())
        end)
    end)

    describe("Map sparse overpass and tile access maps", function()
        it("syncs dual channels, preserves across resize, serializes sparsely, and clears on destruction", function()
            local map = _G.state.map
            map:setOverpassHeight(15, 16, 48)
            map:setTileAccess(15, 16, NodeFfi.ACCESS_AUTO_GATE_PLAYER)
            assert.are.equal(48, map:getOverpassHeight(15, 16))
            assert.are.equal(NodeFfi.ACCESS_AUTO_GATE_PLAYER, map:getTileAccess(15, 16))
            assert.is_true(map:isLayerWalkable(15, 16, 1))
            assert.is_false(map:isLayerWalkable(16, 16, 1))
            assert.are.equal(48, map:getEffectiveWalkingHeight(15, 16, 1))
            assert.are.equal(0, map:getEffectiveWalkingHeight(15, 16, 0))

            local serialized = bitser.loads(bitser.dumps(map:serialize()))
            assert.are.equal(1, #serialized.overpassHeightmap)
            assert.are.equal(1, #serialized.tileAccessMap)

            -- Legacy save without overpass/access clears stale values
            map:setOverpassHeight(20, 20, 36)
            local legacy = bitser.loads(bitser.dumps(map:serialize()))
            legacy.overpassHeightmap = nil
            legacy.tileAccessMap = nil
            map:deserialize(legacy)
            assert.are.equal(0, map:getOverpassHeight(15, 16))
            assert.are.equal(0, map:getOverpassHeight(20, 20))
            assert.are.equal(0, map:getTileAccess(15, 16))

            -- Full deserialize restores sparse entries and pushes to both channels
            local pushed1, pushed2 = {}, {}
            local origCh1, origCh2 = _G.channel.mapUpdate, _G.channel2.mapUpdate
            _G.channel.mapUpdate = {
                push = function(_, msg)
                    pushed1[#pushed1 + 1] = msg
                    return origCh1:push(msg)
                end,
            }
            _G.channel2.mapUpdate = {
                push = function(_, msg)
                    pushed2[#pushed2 + 1] = msg
                    return origCh2:push(msg)
                end,
            }
            local ok, err = pcall(function()
                map:deserialize(serialized)
            end)
            _G.channel.mapUpdate = origCh1
            _G.channel2.mapUpdate = origCh2
            assert.is_true(ok, err)
            assert.are.equal(48, map:getOverpassHeight(15, 16))
            assert.are.equal(NodeFfi.ACCESS_AUTO_GATE_PLAYER, map:getTileAccess(15, 16))
            assert.is_true(#pushed1 >= 2)
            assert.is_true(#pushed2 >= 2)

            -- Resize preserves in-bounds sparse entries and drops out-of-bounds entries
            map:setOverpassHeight(map:getMapWidthInTiles() - 1, 5, 48)
            map:resize(map:getMapWidthInTiles() - 2, map:getMapHeightInTiles())
            assert.are.equal(48, map:getOverpassHeight(15, 16))
            assert.are.equal(0, map:getOverpassHeight(map:getMapWidthInTiles() + 1, 5))

            -- Gate destruction clears overpass and access across full footprint
            local gate = StoneGate:new(30, 30, "east")
            map:setTileAccess(32, 32, NodeFfi.ACCESS_AUTO_GATE_PLAYER)
            assert.are.equal(48, map:getOverpassHeight(32, 32))
            _G.DestructionController:destroyAtLocation(32, 32, true, false, true)
            for x = 0, StoneGate.static.WIDTH - 1 do
                for y = 0, StoneGate.static.LENGTH - 1 do
                    assert.are.equal(0, map:getOverpassHeight(30 + x, 30 + y))
                    assert.are.equal(0, map:getTileAccess(30 + x, 30 + y))
                end
            end
            assert.is_not_nil(gate)
        end)
    end)

    describe("Courtyard-oriented gatehouse stairs and interior-arch overpasses", function()
        it("orients stairs toward the Keep, keeps outer face sheer, and limits overpass to interior arch", function()
            local map = _G.state.map
            _G.state.keepX = 80
            _G.state.keepY = 80

            -- Gate west of keep -> keep is on the "max" side (east / south)
            local gateE = StoneGate:new(30, 30, "east")
            assert.are.equal("max", gateE.innerSide)
            assert.are.equal(StoneGate.static.ENTRY_HEIGHT, map:getWalkingHeight(34, 31))
            assert.are.equal(StoneGate.static.ENTRY_HEIGHT, map:getWalkingHeight(34, 33))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, map:getWalkingHeight(30, 31))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, map:getWalkingHeight(30, 33))
            assert.are.equal(0, map:getOverpassHeight(30, 32))
            assert.are.equal(48, map:getOverpassHeight(31, 32))
            assert.are.equal(48, map:getOverpassHeight(32, 32))
            assert.are.equal(48, map:getOverpassHeight(33, 32))
            assert.are.equal(0, map:getOverpassHeight(34, 32))

            -- Persistence of innerSide across serialize/deserialize
            local saved = bitser.loads(bitser.dumps(gateE:serialize()))
            assert.are.equal("max", saved.innerSide)
            _G.state.keepX = 0
            _G.state.keepY = 0
            gateE:destroy()
            local restored = StoneGate:deserialize(saved)
            assert.are.equal("max", restored.innerSide)
            assert.are.equal(StoneGate.static.ENTRY_HEIGHT, map:getWalkingHeight(34, 31))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, map:getWalkingHeight(30, 31))
            assert.are.equal(48, map:getOverpassHeight(32, 32))
            restored:destroy()

            -- Check interior arch bounds on remaining 3 gate classes
            local sgb = StoneGateBig:new(40, 40, "south", { innerSide = "max" })
            assert.are.equal(StoneGateBig.static.ENTRY_HEIGHT, map:getWalkingHeight(41, 46))
            assert.are.equal(StoneGateBig.static.WALKABLE_HEIGHT, map:getWalkingHeight(41, 40))
            assert.are.equal(0, map:getOverpassHeight(43, 40))
            assert.are.equal(48, map:getOverpassHeight(43, 41))
            assert.are.equal(48, map:getOverpassHeight(43, 45))
            assert.are.equal(0, map:getOverpassHeight(43, 46))
            sgb:destroy()

            local wg = WoodenGate:new(55, 40, "east", { innerSide = "max" })
            assert.are.equal(WoodenGate.static.ENTRY_HEIGHT, map:getWalkingHeight(57, 40))
            assert.are.equal(WoodenGate.static.WALKABLE_HEIGHT, map:getWalkingHeight(55, 40))
            assert.are.equal(0, map:getOverpassHeight(55, 41))
            assert.are.equal(36, map:getOverpassHeight(56, 41))
            assert.are.equal(0, map:getOverpassHeight(57, 41))
            wg:destroy()

            local wgb = WoodenGateBig:new(65, 40, "south", { innerSide = "max" })
            assert.are.equal(WoodenGateBig.static.ENTRY_HEIGHT, map:getWalkingHeight(66, 44))
            assert.are.equal(WoodenGateBig.static.WALKABLE_HEIGHT, map:getWalkingHeight(66, 40))
            assert.are.equal(0, map:getOverpassHeight(67, 40))
            assert.are.equal(36, map:getOverpassHeight(67, 41))
            assert.are.equal(36, map:getOverpassHeight(67, 43))
            assert.are.equal(0, map:getOverpassHeight(67, 44))
            wgb:destroy()
        end)

        it("clears full gatehouse footprint obstacles in buildings.lua instead of hardcoded 3x3", function()
            local w = StoneWall:new(24, 24) -- corner (4, 4) inside 5x5 gate at (20, 20)
            local wBig = StoneWall:new(46, 46) -- corner (6, 6) inside 7x7 gate at (40, 40)
            assert.is_false(w.toBeDeleted == true)
            assert.is_false(wBig.toBeDeleted == true)

            buildings.StoneGateEast:build(20, 20)
            assert.is_true(w.toBeDeleted == true)

            buildings.StoneGateBigEast:build(40, 40)
            assert.is_true(wBig.toBeDeleted == true)
        end)
    end)

    describe("Two-layer JPS, access masks, PathController & Commander floodfill", function()
        local savedMapW, savedMapH, savedCollisionMap, savedNodes
        local grid, finder, size

        before_each(function()
            savedMapW, savedMapH = _G.MAP_W, _G.MAP_H
            savedCollisionMap, savedNodes = _G.collisionMap, _G.nodes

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
            _G.MAP_W, _G.MAP_H = savedMapW, savedMapH
            _G.collisionMap, _G.nodes = savedCollisionMap, savedNodes
        end)

        local function syncMapToGrid(ox, oy)
            local map = _G.state.map
            for x = 0, size - 1 do
                for y = 0, size - 1 do
                    local mx, my = ox + x, oy + y
                    _G.nodes[x][y].walkable = map:getWalkable(mx, my)
                    _G.nodes[x][y].walkingHeight = map:getWalkingHeight(mx, my)
                    grid:setTileAccess(x, y, map:getTileAccess(mx, my))
                    grid:setOverpassHeight(x, y, map:getOverpassHeight(mx, my))
                end
            end
        end

        it("crosses a closed gatehouse arch on layer 1 and blocks non-climbers and enemy auto-gate traffic", function()
            local ox, oy = 20, 20
            local gate = StoneGate:new(ox + 5, oy + 5, "east", { innerSide = "min" })
            for y = 0, size - 1 do
                if y < 5 or y > 9 then
                    StoneWall:new(ox + 7, oy + y)
                end
            end
            gate:toggleGate() -- close ground passage on layer 0
            syncMapToGrid(ox, oy)

            local climberProfile = { faction = Factions.PLAYER, canClimb = true, startLayer = 0, endLayer = 0 }
            local path = finder:getPath(7, 4, 7, 10, nil, false, climberProfile)
            assert.is_not_nil(path)
            local crossedOverpass = false
            for node in path:nodes() do
                if node._y == 7 and (node.layer or 0) == 1 then
                    crossedOverpass = true
                end
            end
            assert.is_true(crossedOverpass)

            -- Goal on layer 1 is distinct from blocked layer 0 directly beneath it
            local toArch = finder:getPath(7, 4, 7, 7, nil, false, {
                faction = Factions.PLAYER, canClimb = true, startLayer = 0, endLayer = 1,
            })
            assert.is_not_nil(toArch)
            local toBlockedGround = finder:getPath(7, 4, 7, 7, nil, false, {
                faction = Factions.PLAYER, canClimb = true, startLayer = 0, endLayer = 0,
            })
            assert.is_nil(toBlockedGround)

            -- Non-climber cannot ascend stairs or cross overpass
            local nonClimber = { faction = Factions.PLAYER, canClimb = false, startLayer = 0, endLayer = 0 }
            assert.is_nil(finder:getPath(4, 6, 7, 6, nil, false, nonClimber))

            -- Open gate with ACCESS_AUTO_GATE_PLAYER allows player/neutral ground, blocks enemy ground
            gate:toggleGate()
            for _, t in ipairs(gate:getPassageTiles()) do
                _G.state.map:setTileAccess(t[1], t[2], NodeFfi.ACCESS_AUTO_GATE_PLAYER)
            end
            syncMapToGrid(ox, oy)
            assert.is_not_nil(finder:getPath(3, 7, 11, 7, nil, false, nonClimber))
            assert.is_not_nil(finder:getPath(3, 7, 11, 7, nil, false, {
                faction = Factions.NEUTRAL, canClimb = false, startLayer = 0, endLayer = 0,
            }))
            assert.is_nil(finder:getPath(11, 7, 3, 7, nil, false, {
                faction = Factions.ENEMY, canClimb = false, startLayer = 0, endLayer = 0,
            }))
        end)

        it("preserves layer 1 when Path:fill() interpolates across a wide StoneGateBig arch", function()
            local Path = require("libraries.jumper.core.path")
            local ox, oy = 30, 30
            local gate = StoneGateBig:new(ox + 5, oy + 5, "east", { innerSide = "min" })
            syncMapToGrid(ox, oy)

            -- Direct Path:fill() across the 5-tile interior arch stays strictly on layer 1
            local manual = Path:new()
            manual._grid = grid
            manual:addNode(grid:getNodeAtLayer(6, 8, 1))
            manual:addNode(grid:getNodeAtLayer(10, 8, 1))
            manual:fill()
            local count = 0
            for node in manual:nodes() do
                count = count + 1
                assert.are.equal(1, node.layer or 0)
                assert.are.equal(StoneGateBig.static.WALKABLE_HEIGHT, node.walkingHeight)
            end
            assert.are.equal(5, count)

            -- JPS path across the StoneGateBig arch stays at rampart height 48 throughout
            local path = finder:getPath(6, 8, 10, 8, nil, false, {
                faction = Factions.PLAYER, canClimb = true, startLayer = 1, endLayer = 1,
            })
            assert.is_not_nil(path)
            path:fill()
            for node in path:nodes() do
                assert.are.equal(StoneGateBig.static.WALKABLE_HEIGHT, node.walkingHeight)
            end
            gate:destroy()
        end)

        it("partitions PathController cache by profile and layer with unified FIFO eviction", function()
            local ctrl = PathController:new()
            ctrl.maxCachedPaths = 2
            local pPlayer = { faction = Factions.PLAYER, canClimb = true, startLayer = 0, endLayer = 0 }
            local pEnemy = { faction = Factions.ENEMY, canClimb = true, startLayer = 0, endLayer = 0 }
            local pOverpass = { faction = Factions.PLAYER, canClimb = true, startLayer = 1, endLayer = 1 }

            _G.channel.receive:push(bitser.dumps({
                sx = 1, sy = 1, ex = 5, ey = 5, found = true,
                profileKey = PathController.makeProfileKey(pPlayer),
                nodes = { { 1, 1 }, { 5, 5 } },
            }))
            _G.channel.receive:push(bitser.dumps({
                sx = 1, sy = 1, ex = 5, ey = 5, found = false,
                profileKey = PathController.makeProfileKey(pEnemy),
            }))
            ctrl:update()
            assert.is_table(ctrl:getPath(1, 1, 5, 5, pPlayer))
            assert.are.equal(2, ctrl:getPath(1, 1, 5, 5, pEnemy))

            _G.channel.receive:push(bitser.dumps({
                sx = 1, sy = 1, ex = 5, ey = 5, found = true,
                profileKey = PathController.makeProfileKey(pOverpass),
                nodes = { { 1, 1, 1 }, { 5, 5, 1 } },
            }))
            ctrl:update()
            assert.are.equal(2, ctrl.rememberedCount)
            assert.is_false(ctrl:getPath(1, 1, 5, 5, pPlayer))
            assert.are.equal(2, ctrl:getPath(1, 1, 5, 5, pEnemy))
            assert.are.same({ { 1, 1, 1 }, { 5, 5, 1 } }, ctrl:getPath(1, 1, 5, 5, pOverpass))
        end)

        it("keeps Commander:floodfill squads on ramparts/overpass without spilling to ground", function()
            local gate = StoneGate:new(40, 40, "east", { innerSide = "min" })
            StoneWall:new(42, 39)
            StoneWall:new(42, 45)
            gate:toggleGate()
            local archer = Archer:new(42, 42, Factions.PLAYER)
            archer.elevationLayer = 1
            Commander.selectedUnits = { archer }

            assert.are.equal(1, Commander:resolveClickTargetLayer(42, 42))
            local positions = Commander:floodfill(42, 42, 8, 1)
            assert.are.equal(8, #positions)
            local sawLayer1 = false
            for _, pos in ipairs(positions) do
                local l = pos[3] or 0
                local h = _G.state.map:getEffectiveWalkingHeight(pos[1], pos[2], l)
                assert.is_true(h >= 24)
                if l == 1 then
                    sawLayer1 = true
                end
            end
            assert.is_true(sawLayer1)

            -- Ground floodfill does not spill onto elevated stairs/walls
            local groundPos = Commander:floodfill(39, 42, 6, 0)
            for _, pos in ipairs(groundPos) do
                assert.are.equal(0, pos[3] or 0)
                assert.are.equal(0, _G.state.map:getWalkingHeight(pos[1], pos[2]))
            end
        end)
    end)

    describe("live worker thread two-layer overpass & Unit elevationLayer persistence", function()
        it("paths a defender on a closed gate arch over layer 1 via worker threads and clamps on collapse", function()
            local testState = require("states.test")
            _G.channel.mapUpdate:push("final")
            _G.channel2.mapUpdate:push("final")
            testState.waitForPathfindingThreads(_G.state.thread, _G.state.thread2, 5.0)
            _G.finder:invalidateCache()

            local gate = StoneGate:new(20, 20, "east", { innerSide = "min" })
            StoneWall:new(22, 19)
            StoneWall:new(22, 25)
            gate:toggleGate() -- close layer 0

            local defender = Archer:new(22, 22, Factions.PLAYER)
            defender.elevationLayer = 1
            defender.fx = 22500
            defender.fy = 22500
            defender:updatePosition()
            assert.are.equal(1, defender.elevationLayer)
            assert.are.equal(48, defender:getWalkingHeight())

            -- Request path from closed-gate arch overpass (layer 1) to north wall (layer 0)
            assert.is_true(defender:requestPath(22, 19, nil, 0))
            local deadline = love.timer.getTime() + 3.0
            while love.timer.getTime() < deadline do
                _G.finder:update()
                defender:pathfind()
                if defender.pathState == "Found" or defender.pathState == "No path" then
                    break
                end
                love.timer.sleep(0.005)
            end
            assert.are.equal("Found", defender.pathState)
            -- Defender must not have been teleported off the arch center
            assert.are.equal(22, math.floor(defender.gx))
            assert.are.equal(22, math.floor(defender.gy))

            -- Serialize/deserialize preserves elevationLayer
            local savedUnit = bitser.loads(bitser.dumps(defender:serialize()))
            assert.are.equal(1, savedUnit.elevationLayer)
            local restoredUnit = Archer:deserialize(savedUnit)
            assert.are.equal(1, restoredUnit.elevationLayer)

            -- Destroying gate clears overpass and updatePosition clamps elevationLayer to 0
            _G.DestructionController:destroyAtLocation(22, 22, true, false, true)
            defender:updatePosition()
            assert.are.equal(0, defender.elevationLayer)
            assert.are.equal(0, defender:getWalkingHeight())
        end)
    end)
end)
