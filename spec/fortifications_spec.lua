local b = require("busted")
local assert = require("luassert")
local ffi = require("ffi")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local StoneWall = require("objects.Structures.StoneWall")
local StoneStairs = require("objects.Structures.StoneStairs")
local StoneGate = require("objects.Structures.StoneGate")
local ArrowController = require("objects.Controllers.ArrowController")
local bitser = require("libraries.bitser")

local function ensureNodeFfi()
    pcall(ffi.cdef, [[
        void *calloc(size_t nitems, size_t size);
        void free(void *ptr);
        typedef struct node node;

        struct node {
            short _x,_y,_h,_g,_f;
            unsigned char walkable;
            unsigned short walkingHeight;
            bool _opened, _closed, init;
            node* _parent;
        };
    ]])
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
        it("flips passage walkability, preserves walkable parapets, and persists isOpen", function()
            local gx, gy = 20, 20
            local gate = StoneGate:new(gx, gy, "east")
            assert.is_true(gate.isOpen)

            for _, tile in ipairs(gate:getPassageTiles()) do
                assert.are.equal(0, _G.state.map:getWalkable(tile[1], tile[2]))
                assert.are.equal(0, _G.state.map:getWalkingHeight(tile[1], tile[2]))
            end
            assert.are.equal(0, _G.state.map:getWalkable(gx + 0, gy + 1))
            assert.are.equal(StoneGate.static.ENTRY_HEIGHT, _G.state.map:getWalkingHeight(gx + 0, gy + 1))
            assert.are.equal(0, _G.state.map:getWalkable(gx + 2, gy + 1))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(gx + 2, gy + 1))
            assert.are.equal(0, _G.state.map:getWalkable(gx + 2, gy + 3))
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(gx + 2, gy + 3))

            local isOpenAfterClose = gate:toggleGate()
            assert.is_false(isOpenAfterClose)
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
            for _, tile in ipairs(restored:getPassageTiles()) do
                assert.are.equal(1, _G.state.map:getWalkable(tile[1], tile[2]))
            end
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, _G.state.map:getWalkingHeight(gx + 2, gy + 1))

            -- Legacy saves without isOpen default to open
            savedData.isOpen = nil
            local legacyRestored = StoneGate:deserialize(savedData)
            assert.is_true(legacyRestored.isOpen)
            for _, tile in ipairs(legacyRestored:getPassageTiles()) do
                assert.are.equal(0, _G.state.map:getWalkable(tile[1], tile[2]))
            end
        end)
    end)

    describe("DestructionController footprint cleanup", function()
        it("reverts walkability and zeroes walkingHeight across full WIDTH x LENGTH footprint", function()
            local gx, gy = 25, 25
            StoneGate:new(gx, gy, "east")

            -- Sanity check: perimeter corners are blocked and parapet tiles are elevated
            assert.are.equal(1, _G.state.map:getWalkable(gx, gy))
            assert.are.equal(1, _G.state.map:getWalkable(gx + 4, gy + 4))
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
    end)
end)
